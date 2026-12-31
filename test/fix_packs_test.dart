import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' as arc;
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:vorinkit/core/pack_manager.dart';

/// Build a real pack zip in memory: manifest.json + data files.
List<int> packZip({
  String id = 'media',
  String name = 'Media pack',
  String version = '1.0.0',
  String minAppVersion = '1.0.0',
  Map<String, List<int>> files = const {
    'engine.bin': [1, 2, 3, 4, 5],
    'data/table.txt': [104, 105],
  },
  List<String> extraEntryNames = const [],
}) {
  final archive = arc.Archive();
  final manifest = utf8.encode(
    jsonEncode({
      'id': id,
      'name': name,
      'version': version,
      'minAppVersion': minAppVersion,
      'tools': ['convert_video'],
    }),
  );
  archive.addFile(arc.ArchiveFile('manifest.json', manifest.length, manifest));
  files.forEach((path, bytes) {
    archive.addFile(arc.ArchiveFile(path, bytes.length, bytes));
  });
  for (final entryName in extraEntryNames) {
    archive.addFile(arc.ArchiveFile(entryName, 3, [9, 9, 9]));
  }
  return arc.ZipEncoder().encode(archive);
}

String shaOf(List<int> bytes) => crypto.sha256.convert(bytes).toString();

Map<String, dynamic> manifestJson(List<int> zip, {String version = '1.0.0'}) =>
    {
      'packs': [
        {
          'id': 'media',
          'name': 'Media pack',
          'version': version,
          'url':
              'https://github.com/orindevs/Vorinkit/releases/download/'
              'packs-v1/media-$version.zip',
          'sha256': shaOf(zip),
          'size': zip.length,
          'minAppVersion': '1.0.0',
          'tools': ['convert_video'],
        },
      ],
    };

/// Fake fetcher: serves [routes] by URL suffix, records every request.
/// No real network is ever touched.
class FakeFetch {
  final Map<String, (int, List<int>)> routes;
  final List<Uri> requests = [];
  FakeFetch(this.routes);

  Future<PackFetchResult> call(Uri uri, {PackCancelToken? cancelToken}) async {
    requests.add(uri);
    for (final entry in routes.entries) {
      if (uri.toString().endsWith(entry.key)) {
        final (status, bytes) = entry.value;
        // Two chunks so progress callbacks see more than one step.
        final mid = bytes.length ~/ 2;
        return PackFetchResult(
          statusCode: status,
          contentLength: bytes.length,
          body: Stream.fromIterable([
            bytes.sublist(0, mid),
            bytes.sublist(mid),
          ]),
        );
      }
    }
    return PackFetchResult(
      statusCode: 404,
      body: Stream.value(utf8.encode('Not Found')),
    );
  }
}

void main() {
  late Directory tempDir;
  late Directory supportDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vorinkit-packs-test');
    supportDir = Directory('${tempDir.path}/support');
    await supportDir.create(recursive: true);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  PackManager managerWith(
    PackFetch fetch, {
    String appVersion = '1.1.2',
    Map<String, String> knownSha256 = const {},
    Map<String, PackInfo>? knownMultiFilePacks,
  }) => PackManager(
    supportDir: supportDir,
    fetch: fetch,
    appVersion: appVersion,
    knownSha256: knownSha256,
    knownMultiFilePacks: knownMultiFilePacks ?? kKnownMultiFilePacks,
  );

  group('manifest parsing', () {
    test('parses the documented packs.json format', () {
      final zip = packZip();
      final packs = PackManager.parseManifest(jsonEncode(manifestJson(zip)));
      expect(packs, hasLength(1));
      expect(packs.single.id, 'media');
      expect(packs.single.sha256, shaOf(zip));
      expect(packs.single.size, zip.length);
      expect(packs.single.tools, ['convert_video']);
    });

    test('empty packs list is valid (template before publishing)', () {
      expect(PackManager.parseManifest('{"packs":[]}'), isEmpty);
    });

    test('rejects malformed JSON, bad hash, non-https URL, duplicate ids', () {
      expect(
        () => PackManager.parseManifest('not json'),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.invalidManifest,
          ),
        ),
      );
      final badHash = manifestJson(packZip());
      (badHash['packs'] as List).first['sha256'] = 'xyz';
      expect(
        () => PackManager.parseManifest(jsonEncode(badHash)),
        throwsA(isA<PackException>()),
      );
      final badUrl = manifestJson(packZip());
      (badUrl['packs'] as List).first['url'] = 'http://example.com/x.zip';
      expect(
        () => PackManager.parseManifest(jsonEncode(badUrl)),
        throwsA(isA<PackException>()),
      );
      final dup = manifestJson(packZip());
      (dup['packs'] as List).add((dup['packs'] as List).first);
      expect(
        () => PackManager.parseManifest(jsonEncode(dup)),
        throwsA(isA<PackException>()),
      );
    });

    test('404 manifest is a graceful notPublished, not a crash', () async {
      final fake = FakeFetch({});
      final manager = managerWith(fake.call);
      await expectLater(
        manager.fetchManifest(),
        throwsA(
          isA<PackException>()
              .having((e) => e.kind, 'kind', PackErrorKind.notPublished)
              .having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
      expect(fake.requests.single.toString(), kPackManifestUrl);
    });
  });

  group('download -> verify -> install -> registry -> delete', () {
    test('full flow with a real zip and progress callbacks', () async {
      final zip = packZip();
      final fake = FakeFetch({
        'packs.json': (200, utf8.encode(jsonEncode(manifestJson(zip)))),
        'media-1.0.0.zip': (200, zip),
      });
      final manager = managerWith(fake.call);

      final manifest = await manager.fetchManifest();
      final progress = <(int, int?)>[];
      final installed = await manager.downloadAndInstall(
        manifest.single,
        onProgress: (received, total) => progress.add((received, total)),
      );

      expect(installed.id, 'media');
      expect(installed.version, '1.0.0');
      expect(installed.sha256, shaOf(zip));
      expect(progress, isNotEmpty);
      expect(progress.last.$1, zip.length);
      expect(progress.last.$2, zip.length);

      // Files landed under <support>/packs/media/ with subdirs kept.
      final engine = File('${supportDir.path}/packs/media/engine.bin');
      expect(await engine.readAsBytes(), [1, 2, 3, 4, 5]);
      expect(
        await File('${supportDir.path}/packs/media/data/table.txt')
            .readAsBytes(),
        [104, 105],
      );
      expect(
        await File('${supportDir.path}/packs/media/manifest.json').exists(),
        isTrue,
      );

      // Registry records id/version/size/installedAt/sha256.
      final registry = jsonDecode(
        await File('${supportDir.path}/packs/installed.json').readAsString(),
      ) as Map<String, dynamic>;
      final entry = (registry['packs'] as List).single as Map<String, dynamic>;
      expect(entry['id'], 'media');
      expect(entry['version'], '1.0.0');
      expect(entry['sha256'], shaOf(zip));
      expect(entry['size'], greaterThan(0));
      expect(DateTime.parse(entry['installedAt'] as String).isUtc, isTrue);
      expect((await manager.installedPacks()).single.id, 'media');

      // Delete removes files + registry entry; second delete is false.
      expect(await manager.deletePack('media'), isTrue);
      expect(
        await Directory('${supportDir.path}/packs/media').exists(),
        isFalse,
      );
      expect(await manager.installedPacks(), isEmpty);
      expect(await manager.deletePack('media'), isFalse);
    });

    test(
      'tampered download (hash mismatch) is rejected, nothing kept',
      () async {
        final zip = packZip();
        final tampered = [...zip];
        tampered[tampered.length - 30] ^= 0xFF;
        final fake = FakeFetch({
          'packs.json': (200, utf8.encode(jsonEncode(manifestJson(zip)))),
          'media-1.0.0.zip': (200, tampered),
        });
        final manager = managerWith(fake.call);
        final manifest = await manager.fetchManifest();
        await expectLater(
          manager.downloadAndInstall(manifest.single),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.hashMismatch,
            ),
          ),
        );
        expect(await manager.installedPacks(), isEmpty);
        expect(
          await Directory('${supportDir.path}/packs/media').exists(),
          isFalse,
        );
        // No leftover .part file.
        final leftovers = await Directory('${supportDir.path}/packs')
            .list()
            .toList();
        expect(leftovers.where((e) => e.path.endsWith('.part')), isEmpty);
      },
    );

    test('zip-slip entries are rejected whole', () async {
      for (final evil in ['../evil.txt', 'a/../../evil.txt', '/abs.txt']) {
        final zip = packZip(extraEntryNames: [evil]);
        final fake = FakeFetch({
          'packs.json': (200, utf8.encode(jsonEncode(manifestJson(zip)))),
          'media-1.0.0.zip': (200, zip),
        });
        final manager = managerWith(fake.call);
        final manifest = await manager.fetchManifest();
        await expectLater(
          manager.downloadAndInstall(manifest.single),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.zipSlip,
            ),
          ),
          reason: evil,
        );
        expect(await File('${tempDir.path}/evil.txt').exists(), isFalse);
        expect(await manager.installedPacks(), isEmpty);
      }
    });

    test('cancelled download installs nothing', () async {
      final zip = packZip();
      final token = PackCancelToken()..cancel();
      final fake = FakeFetch({
        'packs.json': (200, utf8.encode(jsonEncode(manifestJson(zip)))),
        'media-1.0.0.zip': (200, zip),
      });
      final manager = managerWith(fake.call);
      final manifest = await manager.fetchManifest();
      await expectLater(
        manager.downloadAndInstall(manifest.single, cancelToken: token),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.cancelled,
          ),
        ),
      );
      expect(await manager.installedPacks(), isEmpty);
    });

    test('pack needing a newer app is refused before downloading', () async {
      final zip = packZip(minAppVersion: '9.9.9');
      final json = manifestJson(zip);
      (json['packs'] as List).first['minAppVersion'] = '9.9.9';
      final fake = FakeFetch({
        'packs.json': (200, utf8.encode(jsonEncode(json))),
        'media-1.0.0.zip': (200, zip),
      });
      final manager = managerWith(fake.call);
      final manifest = await manager.fetchManifest();
      expect(manager.needsNewerApp(manifest.single.minAppVersion), isTrue);
      await expectLater(
        manager.downloadAndInstall(manifest.single),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.needsNewerApp,
          ),
        ),
      );
      // Only the manifest was fetched; the zip was never requested.
      expect(fake.requests, hasLength(1));
    });

    test('update check compares manifest vs installed versions', () async {
      final zipV1 = packZip(version: '1.0.0');
      final zipV2 = packZip(version: '1.1.0');
      var currentZip = zipV1;
      var currentVersion = '1.0.0';
      Future<PackFetchResult> fetch(
        Uri uri, {
        PackCancelToken? cancelToken,
      }) async {
        if (uri.toString().endsWith('packs.json')) {
          return PackFetchResult(
            statusCode: 200,
            body: Stream.value(
              utf8.encode(
                jsonEncode(manifestJson(currentZip, version: currentVersion)),
              ),
            ),
          );
        }
        return PackFetchResult(
          statusCode: 200,
          contentLength: currentZip.length,
          body: Stream.value(currentZip),
        );
      }

      final manager = managerWith(fetch);
      var manifest = await manager.fetchManifest();
      expect(await manager.checkForUpdates(), isEmpty); // not installed yet
      await manager.downloadAndInstall(manifest.single);
      expect(await manager.checkForUpdates(), isEmpty); // up to date

      currentZip = zipV2;
      currentVersion = '1.1.0';
      final updates = await manager.checkForUpdates();
      expect(updates.single.version, '1.1.0');
      manifest = await manager.fetchManifest();
      final updated = await manager.downloadAndInstall(manifest.single);
      expect(updated.version, '1.1.0');
      expect((await manager.installedPacks()).single.version, '1.1.0');
      expect(await manager.checkForUpdates(), isEmpty);
    });
  });

  group('manual import (extra option in both flavors)', () {
    Future<File> writeZip(List<int> bytes, [String name = 'pack.zip']) async {
      final file = File('${tempDir.path}/$name');
      await file.writeAsBytes(bytes);
      return file;
    }

    test('verified import via embedded known hash', () async {
      final zip = packZip();
      final file = await writeZip(zip);
      final manager = managerWith(
        FakeFetch({}).call,
        knownSha256: {'media': shaOf(zip)},
      );
      final inspection = await manager.inspectImport(file);
      expect(inspection.verified, isTrue);
      expect(inspection.manifest.id, 'media');
      final installed = await manager.importZipFile(file);
      expect(installed.version, '1.0.0');
      expect(
        await File('${supportDir.path}/packs/media/engine.bin').exists(),
        isTrue,
      );
    });

    test(
      'unverified import warns first, installs only after confirm',
      () async {
        final zip = packZip();
        final file = await writeZip(zip);
        final manager = managerWith(FakeFetch({}).call); // no known hashes
        final inspection = await manager.inspectImport(file);
        expect(inspection.verified, isFalse);
        await expectLater(
          manager.importZipFile(file),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.unverified,
            ),
          ),
        );
        expect(await manager.installedPacks(), isEmpty);
        final installed = await manager.importZipFile(
          file,
          allowUnverified: true,
        );
        expect(installed.id, 'media');
      },
    );

    test(
      'import with wrong known hash is rejected even if confirmed',
      () async {
        final zip = packZip();
        final file = await writeZip(zip);
        final manager = managerWith(
          FakeFetch({}).call,
          knownSha256: {'media': '0' * 64},
        );
        await expectLater(
          manager.importZipFile(file, allowUnverified: true),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.hashMismatch,
            ),
          ),
        );
        expect(await manager.installedPacks(), isEmpty);
      },
    );

    test('zip without manifest.json is not a pack', () async {
      final archive = arc.Archive()
        ..addFile(arc.ArchiveFile('hello.txt', 2, [104, 105]));
      final file = await writeZip(arc.ZipEncoder().encode(archive));
      final manager = managerWith(FakeFetch({}).call);
      await expectLater(
        manager.inspectImport(file),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.invalidPack,
          ),
        ),
      );
    });
  });

  group('version compare', () {
    test('numeric dotted compare', () {
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('1.1.2+11', '1.1.2'), 0);
      expect(compareVersions('2.0.0', '10.0.0'), lessThan(0));
    });
  });

  group('multi-file AI pack', () {
    // Small stand-ins for the real models, with the real file names.
    final modelA = List<int>.generate(120, (i) => i % 251);
    final modelB = List<int>.generate(90, (i) => (i * 7) % 251);

    PackInfo fakeAi({String version = '1.0.0'}) => PackInfo(
      id: 'ai',
      name: 'AI pack',
      version: version,
      url: '',
      sha256: '',
      size: modelA.length + modelB.length,
      minAppVersion: '1.0.0',
      tools: kAiPackToolIds,
      files: [
        PackFileInfo(
          name: kAiBackgroundModelFile,
          url: 'https://example.com/models/$kAiBackgroundModelFile',
          sha256: shaOf(modelA),
          size: modelA.length,
        ),
        PackFileInfo(
          name: kAiUpscaleModelFile,
          url: 'https://example.com/models/$kAiUpscaleModelFile',
          sha256: shaOf(modelB),
          size: modelB.length,
        ),
      ],
    );

    Map<String, dynamic> aiManifestJson({String version = '1.0.0'}) => {
      'packs': [
        {
          'id': 'ai',
          'name': 'AI pack',
          'version': version,
          'minAppVersion': '1.0.0',
          'tools': kAiPackToolIds,
          'files': [
            {
              'name': kAiBackgroundModelFile,
              'url': 'https://example.com/models/$kAiBackgroundModelFile',
              'sha256': shaOf(modelA),
              'size': modelA.length,
            },
            {
              'name': kAiUpscaleModelFile,
              'url': 'https://example.com/models/$kAiUpscaleModelFile',
              'sha256': shaOf(modelB),
              'size': modelB.length,
            },
          ],
          'size': modelA.length + modelB.length,
        },
      ],
    };

    FakeFetch aiFetch({List<int>? bOverride, int bStatus = 200}) => FakeFetch({
      'packs.json': (200, utf8.encode(jsonEncode(aiManifestJson()))),
      kAiBackgroundModelFile: (200, modelA),
      kAiUpscaleModelFile: (bStatus, bOverride ?? modelB),
    });

    PackManager aiManager(PackFetch fetch) => managerWith(
      fetch,
      appVersion: '1.4.0',
      knownMultiFilePacks: {'ai': fakeAi()},
    );

    test('embedded AI entry matches packs/packs.json exactly', () async {
      final text = await File('packs/packs.json').readAsString();
      final packs = PackManager.parseManifest(text);
      expect(packs, hasLength(1));
      final ai = packs.single;
      expect(ai.id, kAiPackId);
      expect(ai.version, kAiPackInfo.version);
      expect(ai.minAppVersion, '1.4.0');
      expect(ai.tools, kAiPackToolIds);
      expect(ai.isMultiFile, isTrue);
      expect(ai.totalSize, kAiPackTotalSize);
      expect(formatPackSize(ai.totalSize), '9.4 MB');
      for (var i = 0; i < ai.files.length; i++) {
        expect(ai.files[i].name, kAiPackFiles[i].name);
        expect(ai.files[i].url, kAiPackFiles[i].url);
        expect(ai.files[i].sha256, kAiPackFiles[i].sha256);
        expect(ai.files[i].size, kAiPackFiles[i].size);
        expect(
          kKnownPackFileSha256[kAiPackId]![ai.files[i].name],
          ai.files[i].sha256,
        );
      }
    });

    test('multi-file manifest parse + rejections', () {
      final packs = PackManager.parseManifest(jsonEncode(aiManifestJson()));
      expect(packs.single.isMultiFile, isTrue);
      expect(packs.single.totalSize, modelA.length + modelB.length);
      expect(packs.single.url, isEmpty);

      Map<String, dynamic> mutated(void Function(Map<String, dynamic>) f) {
        final j = aiManifestJson();
        f((j['packs'] as List).first as Map<String, dynamic>);
        return j;
      }

      final bad = <Map<String, dynamic>>[
        mutated((e) => e['url'] = 'https://example.com/ai.zip'),
        mutated((e) => e['files'] = const []),
        mutated((e) => e['size'] = 1),
        mutated((e) => (e['files'] as List).add((e['files'] as List).first)),
        mutated((e) => ((e['files'] as List).first as Map)['sha256'] = 'xyz'),
        mutated(
          (e) => ((e['files'] as List).first as Map)['name'] = '../evil.onnx',
        ),
        mutated(
          (e) => ((e['files'] as List).first as Map)['url'] =
              'http://example.com/x.onnx',
        ),
        mutated((e) => ((e['files'] as List).first as Map)['size'] = 0),
      ];
      for (final j in bad) {
        expect(
          () => PackManager.parseManifest(jsonEncode(j)),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.invalidManifest,
            ),
          ),
        );
      }
    });

    test('download both files, verify, install, query, delete', () async {
      final fake = aiFetch();
      final manager = aiManager(fake.call);
      final manifest = await manager.fetchManifest();
      final progress = <(int, int?)>[];
      final installed = await manager.downloadAndInstall(
        manifest.single,
        onProgress: (received, total) => progress.add((received, total)),
      );

      expect(installed.id, 'ai');
      expect(installed.size, modelA.length + modelB.length);
      expect(installed.files, hasLength(2));
      expect(installed.files.first.sha256, shaOf(modelA));
      expect(progress.last.$1, modelA.length + modelB.length);
      expect(progress.last.$2, modelA.length + modelB.length);
      // Sequential: model A requested before model B.
      final urls = fake.requests.map((u) => u.toString()).toList();
      expect(
        urls.indexWhere((u) => u.endsWith(kAiBackgroundModelFile)),
        lessThan(urls.indexWhere((u) => u.endsWith(kAiUpscaleModelFile))),
      );

      // Files at pack root + generated manifest.json.
      expect(
        await File('${supportDir.path}/packs/ai/$kAiBackgroundModelFile')
            .readAsBytes(),
        modelA,
      );
      expect(
        await File('${supportDir.path}/packs/ai/$kAiUpscaleModelFile')
            .readAsBytes(),
        modelB,
      );
      expect(
        await File('${supportDir.path}/packs/ai/manifest.json').exists(),
        isTrue,
      );

      // Registry records files + hashes.
      final registry = jsonDecode(
        await File('${supportDir.path}/packs/installed.json').readAsString(),
      ) as Map<String, dynamic>;
      final entry = (registry['packs'] as List).single as Map<String, dynamic>;
      final regFiles = entry['files'] as List;
      expect(regFiles, hasLength(2));
      expect((regFiles.first as Map)['name'], kAiBackgroundModelFile);
      expect((regFiles.first as Map)['sha256'], shaOf(modelA));

      // Engines API.
      expect(await manager.isPackInstalled('ai'), isTrue);
      expect(await manager.isPackInstalled('media'), isFalse);
      final file = await manager.installedPackFile(
        'ai',
        kAiBackgroundModelFile,
        verifyHash: true,
      );
      expect(file, isNotNull);
      expect(
        await manager.installedPackFilePath('ai', kAiUpscaleModelFile),
        endsWith('/packs/ai/$kAiUpscaleModelFile'),
      );
      expect(await manager.installedPackFile('ai', 'nope.onnx'), isNull);
      expect(
        await manager.installedPackFile('ai', '../installed.json'),
        isNull,
      );

      // Update check: same version no update, newer manifest yes.
      expect(PackManager.isUpdateAvailable(fakeAi(), installed), isFalse);
      expect(
        PackManager.isUpdateAvailable(fakeAi(version: '1.1.0'), installed),
        isTrue,
      );

      expect(await manager.deletePack('ai'), isTrue);
      expect(await manager.isPackInstalled('ai'), isFalse);
      expect(
        await manager.installedPackFile('ai', kAiBackgroundModelFile),
        isNull,
      );
    });

    test('tampered second file rejects whole pack, no partial', () async {
      final tamperedB = [...modelB];
      tamperedB[0] ^= 0xFF;
      final manager = aiManager(aiFetch(bOverride: tamperedB).call);
      final manifest = await manager.fetchManifest();
      await expectLater(
        manager.downloadAndInstall(manifest.single),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.hashMismatch,
          ),
        ),
      );
      expect(await manager.installedPacks(), isEmpty);
      expect(await Directory('${supportDir.path}/packs/ai').exists(), isFalse);
      final leftovers = await Directory('${supportDir.path}/packs')
          .list()
          .toList();
      expect(leftovers.where((e) => e.path.contains('.staging')), isEmpty);
    });

    test('failed update keeps the working older copy', () async {
      final good = aiManager(aiFetch().call);
      await good.downloadAndInstall(fakeAi());
      final tamperedB = [...modelB];
      tamperedB[1] ^= 0xFF;
      final bad = aiManager(aiFetch(bOverride: tamperedB).call);
      await expectLater(
        bad.downloadAndInstall(fakeAi(version: '1.1.0')),
        throwsA(isA<PackException>()),
      );
      final installed = await good.installedPack('ai');
      expect(installed!.version, '1.0.0');
      expect(
        await File('${supportDir.path}/packs/ai/$kAiUpscaleModelFile')
            .readAsBytes(),
        modelB,
      );
    });

    test('404 on second file is notPublished, nothing installed', () async {
      final manager = aiManager(aiFetch(bStatus: 404).call);
      await expectLater(
        manager.downloadAndInstall(fakeAi()),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.notPublished,
          ),
        ),
      );
      expect(await manager.installedPacks(), isEmpty);
      expect(await Directory('${supportDir.path}/packs/ai').exists(), isFalse);
    });

    test('cancel mid-download installs nothing', () async {
      final token = PackCancelToken();
      Future<PackFetchResult> fetch(
        Uri uri, {
        PackCancelToken? cancelToken,
      }) async {
        if (uri.toString().endsWith(kAiBackgroundModelFile)) {
          return PackFetchResult(
            statusCode: 200,
            contentLength: modelA.length,
            body: Stream.value(modelA),
          );
        }
        Stream<List<int>> body() async* {
          yield modelB.sublist(0, 10);
          token.cancel();
          yield modelB.sublist(10);
        }

        return PackFetchResult(
          statusCode: 200,
          contentLength: modelB.length,
          body: body(),
        );
      }

      final manager = aiManager(fetch);
      await expectLater(
        manager.downloadAndInstall(fakeAi(), cancelToken: token),
        throwsA(
          isA<PackException>().having(
            (e) => e.kind,
            'kind',
            PackErrorKind.cancelled,
          ),
        ),
      );
      expect(await manager.installedPacks(), isEmpty);
      expect(await Directory('${supportDir.path}/packs/ai').exists(), isFalse);
    });

    group('manual model-zip import', () {
      List<int> modelZip({
        Map<String, List<int>>? files,
        bool withManifest = false,
        String prefix = '',
      }) {
        final archive = arc.Archive();
        if (withManifest) {
          final manifest = utf8.encode(
            jsonEncode({
              'id': 'ai',
              'name': 'AI pack',
              'version': '1.0.0',
              'minAppVersion': '1.0.0',
              'tools': kAiPackToolIds,
            }),
          );
          archive.addFile(
            arc.ArchiveFile(
              '${prefix}manifest.json',
              manifest.length,
              manifest,
            ),
          );
        }
        (files ?? {kAiBackgroundModelFile: modelA, kAiUpscaleModelFile: modelB})
            .forEach((name, bytes) {
              archive.addFile(
                arc.ArchiveFile('$prefix$name', bytes.length, bytes),
              );
            });
        return arc.ZipEncoder().encode(archive);
      }

      Future<File> writeZip(List<int> bytes, String name) async {
        final file = File('${tempDir.path}/$name');
        await file.writeAsBytes(bytes);
        return file;
      }

      test('zip with the two models (no manifest) installs verified', () async {
        final file = await writeZip(modelZip(), 'models.zip');
        final manager = aiManager(FakeFetch({}).call);
        final inspection = await manager.inspectImport(file);
        expect(inspection.isModelZip, isTrue);
        expect(inspection.verified, isTrue);
        expect(inspection.manifest.id, 'ai');
        final installed = await manager.importZipFile(file);
        expect(installed.files, hasLength(2));
        expect(
          await File('${supportDir.path}/packs/ai/$kAiBackgroundModelFile')
              .readAsBytes(),
          modelA,
        );
        expect(await manager.isPackInstalled('ai'), isTrue);
      });

      test('zip with folder + manifest.json also installs', () async {
        final file = await writeZip(
          modelZip(withManifest: true, prefix: 'ai-pack/'),
          'models2.zip',
        );
        final manager = aiManager(FakeFetch({}).call);
        final installed = await manager.importZipFile(file);
        expect(installed.version, '1.0.0');
        expect(
          await File('${supportDir.path}/packs/ai/$kAiUpscaleModelFile')
              .exists(),
          isTrue,
        );
      });

      test('tampered model zip rejected even if confirmed', () async {
        final tampered = [...modelB];
        tampered[0] ^= 0xFF;
        final file = await writeZip(
          modelZip(
            files: {
              kAiBackgroundModelFile: modelA,
              kAiUpscaleModelFile: tampered,
            },
          ),
          'tampered.zip',
        );
        final manager = aiManager(FakeFetch({}).call);
        await expectLater(
          manager.inspectImport(file),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.hashMismatch,
            ),
          ),
        );
        await expectLater(
          manager.importZipFile(file, allowUnverified: true),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.hashMismatch,
            ),
          ),
        );
        expect(await manager.installedPacks(), isEmpty);
      });

      test('incomplete / extra-file model zips are rejected', () async {
        final manager = aiManager(FakeFetch({}).call);
        final incomplete = await writeZip(
          modelZip(files: {kAiBackgroundModelFile: modelA}),
          'incomplete.zip',
        );
        await expectLater(
          manager.importZipFile(incomplete, allowUnverified: true),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.invalidPack,
            ),
          ),
        );
        final extra = await writeZip(
          modelZip(
            files: {
              kAiBackgroundModelFile: modelA,
              kAiUpscaleModelFile: modelB,
              'evil.sh': [1, 2, 3],
            },
          ),
          'extra.zip',
        );
        await expectLater(
          manager.importZipFile(extra, allowUnverified: true),
          throwsA(
            isA<PackException>().having(
              (e) => e.kind,
              'kind',
              PackErrorKind.invalidPack,
            ),
          ),
        );
        expect(await manager.installedPacks(), isEmpty);
      });
    });
  });
}
