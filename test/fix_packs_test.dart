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
  }) => PackManager(
    supportDir: supportDir,
    fetch: fetch,
    appVersion: appVersion,
    knownSha256: knownSha256,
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
}
