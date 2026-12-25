import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' as arc;
import 'package:crypto/crypto.dart' as crypto;
import 'package:path_provider/path_provider.dart';

import 'app_info.dart';

/// Extra-pack download / import system.
///
/// Packs are published as GitHub release assets (tag `packs-v1`) on
/// github.com/orindevs/Vorinkit. The manifest at [kPackManifestUrl] lists
/// each pack's zip URL, SHA-256, size and minimum app version:
///
///     {"packs":[{"id":"media","name":"Media pack","version":"1.0.0",
///       "url":"https://github.com/orindevs/Vorinkit/releases/download/packs-v1/media-1.0.0.zip",
///       "sha256":"<64 hex>","size":123456,"minAppVersion":"1.1.2",
///       "tools":["convert_video", "..."]}]}
///
/// Each pack zip must contain a `manifest.json` at its root:
/// `{"id":"media","name":"Media pack","version":"1.0.0",
///   "minAppVersion":"1.1.2","tools":[...]}` plus the pack's data files.
///
/// Honest limits: installing a pack only downloads and unpacks its data
/// into `<app support>/packs/<id>/` and records it in
/// `<app support>/packs/installed.json`. The pack *engines* are not in
/// this build yet, so pack tools keep erroring honestly even when a pack
/// is installed — nothing here claims a tool works.
///
/// Both flavors (store and simple) download directly from GitHub, and
/// only when the user taps Download. Manual zip import is also supported
/// as an extra option. No network call happens on its own: the manifest
/// is fetched when the packs page opens / the user taps refresh, and a
/// pack zip only on an explicit download tap.
///
/// Until the `packs-v1` release is published the manifest URL returns
/// 404; that surfaces as [PackErrorKind.notPublished], never fake data.

const String kPackManifestUrl =
    'https://raw.githubusercontent.com/orindevs/Vorinkit/main/packs/packs.json';

/// SHA-256 hashes of known-good pack zips, embedded in the app so a
/// manually imported zip can be verified without the online manifest.
/// Empty until the first packs are published — imports are then honestly
/// flagged "unverified source" and need explicit user confirmation.
const Map<String, String> kKnownPackSha256 = <String, String>{};

enum PackErrorKind {
  /// Manifest (or pack file) returned 404: not published yet.
  notPublished,

  /// Network failure (offline, DNS, TLS, timeout, ...).
  network,

  /// Non-200 HTTP status other than 404.
  http,

  /// Manifest JSON is malformed or fails validation.
  invalidManifest,

  /// Downloaded/imported bytes do not match the expected SHA-256/size.
  hashMismatch,

  /// Zip is damaged, missing its internal manifest.json, or its contents
  /// do not match the pack it claims to be.
  invalidPack,

  /// Zip contains a path-traversal (zip-slip) or link entry.
  zipSlip,

  /// Pack needs a newer app version than this build.
  needsNewerApp,

  /// User cancelled the download.
  cancelled,

  /// Imported zip has no known hash to verify against; the user must
  /// confirm they trust the source before installing.
  unverified,

  /// Local filesystem problem.
  io,
}

class PackException implements Exception {
  final PackErrorKind kind;
  final String message;

  /// HTTP status when [kind] is [PackErrorKind.http]/notPublished.
  final int? statusCode;
  const PackException(this.kind, this.message, {this.statusCode});
  @override
  String toString() => message;
}

/// Cooperative cancellation for a pack download.
class PackCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];
  bool get isCancelled => _cancelled;
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List.of(_listeners)) {
      try {
        l();
      } catch (_) {}
    }
    _listeners.clear();
  }

  void _onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void throwIfCancelled() {
    if (_cancelled) {
      throw const PackException(PackErrorKind.cancelled, 'Download cancelled.');
    }
  }
}

/// One HTTP response, abstracted so tests can inject a fake fetcher
/// instead of touching the network.
class PackFetchResult {
  final int statusCode;
  final Stream<List<int>> body;
  final int? contentLength;
  const PackFetchResult({
    required this.statusCode,
    required this.body,
    this.contentLength,
  });
}

typedef PackFetch = Future<PackFetchResult> Function(
  Uri uri, {
  PackCancelToken? cancelToken,
});

/// Default fetcher: dart:io [HttpClient]. Follows redirects (GitHub
/// release downloads redirect to a signed storage URL).
Future<PackFetchResult> httpPackFetch(
  Uri uri, {
  PackCancelToken? cancelToken,
}) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Vorinkit/$kAppVersion';
  cancelToken?._onCancel(() => client.close(force: true));
  try {
    final request = await client.getUrl(uri);
    request.followRedirects = true;
    request.maxRedirects = 5;
    final response = await request.close();
    // Close the client once the body is fully consumed or errors out.
    final body = response.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleDone: (sink) {
          sink.close();
          client.close();
        },
        handleError: (e, st, sink) {
          sink.addError(e, st);
          client.close(force: true);
        },
      ),
    );
    return PackFetchResult(
      statusCode: response.statusCode,
      body: body,
      contentLength: response.contentLength < 0 ? null : response.contentLength,
    );
  } catch (e) {
    client.close(force: true);
    if (cancelToken?.isCancelled ?? false) {
      throw const PackException(PackErrorKind.cancelled, 'Download cancelled.');
    }
    if (e is PackException) rethrow;
    throw PackException(
      PackErrorKind.network,
      'Could not reach GitHub. Check your internet connection and try again. ($e)',
    );
  }
}

/// One pack entry from the online manifest.
class PackInfo {
  final String id;
  final String name;
  final String version;
  final String url;
  final String sha256;
  final int size; // zip size in bytes; 0 = not stated
  final String minAppVersion;
  final List<String> tools;
  const PackInfo({
    required this.id,
    required this.name,
    required this.version,
    required this.url,
    required this.sha256,
    required this.size,
    required this.minAppVersion,
    required this.tools,
  });

  factory PackInfo.fromJson(Map<String, dynamic> j) {
    String str(String key) => (j[key] ?? '').toString().trim();
    final id = str('id');
    if (!isSafePackId(id)) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack manifest has an invalid pack id: "$id".',
      );
    }
    final sha = str('sha256').toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack "$id" in the manifest has no valid SHA-256 hash.',
      );
    }
    final url = str('url');
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack "$id" in the manifest has no valid https download URL.',
      );
    }
    final version = str('version');
    if (version.isEmpty) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack "$id" in the manifest has no version.',
      );
    }
    return PackInfo(
      id: id,
      name: str('name').isEmpty ? id : str('name'),
      version: version,
      url: url,
      sha256: sha,
      size: (j['size'] as num?)?.toInt() ?? 0,
      minAppVersion: str('minAppVersion'),
      tools: [for (final t in (j['tools'] as List? ?? const [])) t.toString()],
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'url': url,
    'sha256': sha256,
    'size': size,
    'minAppVersion': minAppVersion,
    'tools': tools,
  };
}

/// The internal `manifest.json` inside a pack zip.
class PackZipManifest {
  final String id;
  final String name;
  final String version;
  final String minAppVersion;
  final List<String> tools;
  const PackZipManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.minAppVersion,
    required this.tools,
  });

  factory PackZipManifest.fromJson(Map<String, dynamic> j) {
    String str(String key) => (j[key] ?? '').toString().trim();
    final id = str('id');
    if (!isSafePackId(id)) {
      throw PackException(
        PackErrorKind.invalidPack,
        'This zip\'s manifest.json has an invalid pack id: "$id".',
      );
    }
    final version = str('version');
    if (version.isEmpty) {
      throw PackException(
        PackErrorKind.invalidPack,
        'This zip\'s manifest.json has no version.',
      );
    }
    return PackZipManifest(
      id: id,
      name: str('name').isEmpty ? id : str('name'),
      version: version,
      minAppVersion: str('minAppVersion'),
      tools: [for (final t in (j['tools'] as List? ?? const [])) t.toString()],
    );
  }
}

/// A pack recorded in installed.json.
class InstalledPack {
  final String id;
  final String version;

  /// Bytes the unpacked pack occupies on disk.
  final int size;
  final DateTime installedAt;

  /// SHA-256 of the zip it was installed from.
  final String sha256;
  const InstalledPack({
    required this.id,
    required this.version,
    required this.size,
    required this.installedAt,
    required this.sha256,
  });

  factory InstalledPack.fromJson(Map<String, dynamic> j) => InstalledPack(
    id: (j['id'] ?? '').toString(),
    version: (j['version'] ?? '').toString(),
    size: (j['size'] as num?)?.toInt() ?? 0,
    installedAt:
        DateTime.tryParse((j['installedAt'] ?? '').toString()) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    sha256: (j['sha256'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'version': version,
    'size': size,
    'installedAt': installedAt.toUtc().toIso8601String(),
    'sha256': sha256,
  };
}

/// Result of inspecting a zip the user picked for manual import, before
/// anything is installed. [verified] is true only when the zip's SHA-256
/// matches a known hash (embedded list or a caller-supplied one).
class PackImportInspection {
  final PackZipManifest manifest;
  final String sha256;
  final int zipSize;
  final bool verified;
  const PackImportInspection({
    required this.manifest,
    required this.sha256,
    required this.zipSize,
    required this.verified,
  });
}

bool isSafePackId(String id) => RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(id);

/// Numeric dotted-version compare: -1 / 0 / 1. Build suffixes (`+11`)
/// and non-numeric tails are ignored, missing parts count as 0, so
/// `1.2` == `1.2.0` and `1.10.0` > `1.9.9`.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .split('+')
      .first
      .split('.')
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9].*$'), '')) ?? 0)
      .toList();
  final pa = parts(a), pb = parts(b);
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x < y ? -1 : 1;
  }
  return 0;
}

class PackManager {
  /// App support directory; packs live under `<supportDir>/packs/`.
  final Directory supportDir;
  final PackFetch _fetch;
  final Uri manifestUri;
  final String appVersion;
  final Map<String, String> knownSha256;

  PackManager({
    required this.supportDir,
    PackFetch? fetch,
    Uri? manifestUri,
    this.appVersion = kAppVersion,
    this.knownSha256 = kKnownPackSha256,
  }) : _fetch = fetch ?? httpPackFetch,
       manifestUri = manifestUri ?? Uri.parse(kPackManifestUrl);

  /// Real manager rooted at the platform app-support directory.
  static Future<PackManager> create({PackFetch? fetch}) async => PackManager(
    supportDir: await getApplicationSupportDirectory(),
    fetch: fetch,
  );

  Directory get packsDir => Directory('${supportDir.path}/packs');
  File get _registryFile => File('${packsDir.path}/installed.json');
  Directory packDir(String id) => Directory('${packsDir.path}/$id');

  // ---------------- Manifest ----------------

  static List<PackInfo> parseManifest(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'The pack list from GitHub is not valid JSON. ($e)',
      );
    }
    if (decoded is! Map<String, dynamic> || decoded['packs'] is! List) {
      throw const PackException(
        PackErrorKind.invalidManifest,
        'The pack list from GitHub has an unexpected format.',
      );
    }
    final packs = <PackInfo>[];
    final seen = <String>{};
    for (final entry in decoded['packs'] as List) {
      if (entry is! Map<String, dynamic>) {
        throw const PackException(
          PackErrorKind.invalidManifest,
          'The pack list from GitHub has an unexpected format.',
        );
      }
      final info = PackInfo.fromJson(entry);
      if (!seen.add(info.id)) {
        throw PackException(
          PackErrorKind.invalidManifest,
          'The pack list lists pack "${info.id}" twice.',
        );
      }
      packs.add(info);
    }
    return packs;
  }

  /// Fetch the online pack list. A 404 means the `packs-v1` release has
  /// not been published yet ([PackErrorKind.notPublished]).
  Future<List<PackInfo>> fetchManifest({PackCancelToken? cancelToken}) async {
    final result = await _fetch(manifestUri, cancelToken: cancelToken);
    if (result.statusCode == 404) {
      await _drainQuietly(result.body);
      throw const PackException(
        PackErrorKind.notPublished,
        'Packs are not published yet — the pack list is not on GitHub.',
        statusCode: 404,
      );
    }
    if (result.statusCode != 200) {
      await _drainQuietly(result.body);
      throw PackException(
        PackErrorKind.http,
        'GitHub returned HTTP ${result.statusCode} for the pack list.',
        statusCode: result.statusCode,
      );
    }
    final bytes = <int>[];
    try {
      await for (final chunk in result.body) {
        cancelToken?.throwIfCancelled();
        bytes.addAll(chunk);
        if (bytes.length > 1024 * 1024) {
          throw const PackException(
            PackErrorKind.invalidManifest,
            'The pack list from GitHub is unexpectedly large.',
          );
        }
      }
    } on PackException {
      rethrow;
    } catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        throw const PackException(
          PackErrorKind.cancelled,
          'Download cancelled.',
        );
      }
      throw PackException(
        PackErrorKind.network,
        'Could not download the pack list from GitHub. ($e)',
      );
    }
    return parseManifest(utf8.decode(bytes, allowMalformed: true));
  }

  static Future<void> _drainQuietly(Stream<List<int>> body) async {
    try {
      await body.drain<void>();
    } catch (_) {}
  }

  // ---------------- Registry ----------------

  Future<List<InstalledPack>> installedPacks() async {
    final file = _registryFile;
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic> || decoded['packs'] is! List) {
        throw const FormatException('unexpected shape');
      }
      return [
        for (final e in decoded['packs'] as List)
          if (e is Map<String, dynamic> &&
              isSafePackId((e['id'] ?? '').toString()))
            InstalledPack.fromJson(e),
      ];
    } catch (e) {
      throw PackException(
        PackErrorKind.io,
        'The installed-packs record on this phone is damaged. ($e)',
      );
    }
  }

  Future<InstalledPack?> installedPack(String id) async {
    for (final p in await installedPacks()) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _writeRegistry(List<InstalledPack> packs) async {
    await packsDir.create(recursive: true);
    final tmp = File('${_registryFile.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'packs': [for (final p in packs) p.toJson()],
      }),
      flush: true,
    );
    await tmp.rename(_registryFile.path);
  }

  // ---------------- Update / version checks ----------------

  bool needsNewerApp(String minAppVersion) =>
      minAppVersion.isNotEmpty &&
      compareVersions(appVersion, minAppVersion) < 0;

  void _checkMinAppVersion(String packName, String minAppVersion) {
    if (needsNewerApp(minAppVersion)) {
      throw PackException(
        PackErrorKind.needsNewerApp,
        '$packName needs Vorinkit $minAppVersion or newer. '
        'This is Vorinkit $appVersion — update the app first.',
      );
    }
  }

  /// True when [info] is newer than the [installed] copy (or the pack is
  /// not installed at all, this returns false — that is "available",
  /// not "update").
  static bool isUpdateAvailable(PackInfo info, InstalledPack? installed) =>
      installed != null && compareVersions(info.version, installed.version) > 0;

  /// Packs from [manifest] that have a newer version than installed.
  List<PackInfo> updatesFor(
    List<PackInfo> manifest,
    List<InstalledPack> installed,
  ) {
    final byId = {for (final p in installed) p.id: p};
    return [
      for (final info in manifest)
        if (isUpdateAvailable(info, byId[info.id])) info,
    ];
  }

  /// Fetch the manifest and return which installed packs have updates.
  Future<List<PackInfo>> checkForUpdates({PackCancelToken? cancelToken}) async {
    final manifest = await fetchManifest(cancelToken: cancelToken);
    return updatesFor(manifest, await installedPacks());
  }

  // ---------------- Download + install ----------------

  /// Download [info]'s zip from GitHub, verify size + SHA-256, unpack it
  /// into `packs/<id>/` and record it in installed.json.
  ///
  /// [onProgress] receives (receivedBytes, totalBytes) where total is the
  /// manifest size when known, else the HTTP content length, else null.
  Future<InstalledPack> downloadAndInstall(
    PackInfo info, {
    void Function(int received, int? total)? onProgress,
    PackCancelToken? cancelToken,
  }) async {
    _checkMinAppVersion(info.name, info.minAppVersion);
    final uri = Uri.parse(info.url);
    final result = await _fetch(uri, cancelToken: cancelToken);
    if (result.statusCode == 404) {
      await _drainQuietly(result.body);
      throw PackException(
        PackErrorKind.notPublished,
        '${info.name} is not published yet — GitHub has no file for it.',
        statusCode: 404,
      );
    }
    if (result.statusCode != 200) {
      await _drainQuietly(result.body);
      throw PackException(
        PackErrorKind.http,
        'GitHub returned HTTP ${result.statusCode} downloading ${info.name}.',
        statusCode: result.statusCode,
      );
    }
    await packsDir.create(recursive: true);
    final partFile = File('${packsDir.path}/.${info.id}.zip.part');
    final total = info.size > 0 ? info.size : result.contentLength;
    var received = 0;
    IOSink? sink;
    try {
      sink = partFile.openWrite();
      await for (final chunk in result.body) {
        cancelToken?.throwIfCancelled();
        received += chunk.length;
        if (info.size > 0 && received > info.size) {
          throw PackException(
            PackErrorKind.hashMismatch,
            '${info.name} download is larger than the pack list says '
            '($received > ${info.size} bytes). It was not installed.',
          );
        }
        sink.add(chunk);
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      await _deleteQuietly(partFile);
      if (e is PackException) rethrow;
      if (cancelToken?.isCancelled ?? false) {
        throw const PackException(
          PackErrorKind.cancelled,
          'Download cancelled.',
        );
      }
      throw PackException(
        PackErrorKind.network,
        'Downloading ${info.name} failed. Check your connection and '
        'try again. ($e)',
      );
    }
    try {
      if (info.size > 0 && received != info.size) {
        throw PackException(
          PackErrorKind.hashMismatch,
          '${info.name} download is incomplete ($received of '
          '${info.size} bytes). It was not installed.',
        );
      }
      final bytes = await partFile.readAsBytes();
      final digest = crypto.sha256.convert(bytes).toString();
      if (digest != info.sha256.toLowerCase()) {
        throw PackException(
          PackErrorKind.hashMismatch,
          '${info.name} failed its SHA-256 check, so it was not '
          'installed. The file on GitHub may be damaged or changed.',
        );
      }
      return await _installZipBytes(
        bytes,
        expectedId: info.id,
        expectedVersion: info.version,
        zipSha256: digest,
      );
    } finally {
      await _deleteQuietly(partFile);
    }
  }

  // ---------------- Manual import ----------------

  /// Inspect a user-picked pack zip without installing anything: reads
  /// its internal manifest.json and hashes the file. [expectedSha256]
  /// (e.g. from the online manifest) wins over the embedded known list.
  Future<PackImportInspection> inspectImport(
    File zipFile, {
    String? expectedSha256,
  }) async {
    final bytes = await _readZipFile(zipFile);
    final manifest = _zipManifestOf(bytes);
    final digest = crypto.sha256.convert(bytes).toString();
    final known = (expectedSha256 ?? knownSha256[manifest.id])?.toLowerCase();
    return PackImportInspection(
      manifest: manifest,
      sha256: digest,
      zipSize: bytes.length,
      verified: known != null && known == digest,
    );
  }

  /// Install a user-picked pack zip.
  ///
  /// If a known hash exists (embedded list or [expectedSha256]) and does
  /// not match, this throws [PackErrorKind.hashMismatch]. If no known
  /// hash exists and [allowUnverified] is false, it throws
  /// [PackErrorKind.unverified] so the UI can warn and ask first; call
  /// again with `allowUnverified: true` only after the user confirms.
  Future<InstalledPack> importZipFile(
    File zipFile, {
    String? expectedSha256,
    bool allowUnverified = false,
  }) async {
    final bytes = await _readZipFile(zipFile);
    final manifest = _zipManifestOf(bytes);
    _checkMinAppVersion(manifest.name, manifest.minAppVersion);
    final digest = crypto.sha256.convert(bytes).toString();
    final known = (expectedSha256 ?? knownSha256[manifest.id])?.toLowerCase();
    if (known != null && known != digest) {
      throw PackException(
        PackErrorKind.hashMismatch,
        'This file does not match the known SHA-256 for '
        '${manifest.name}, so it was not installed. It may be damaged '
        'or not the real pack.',
      );
    }
    if (known == null && !allowUnverified) {
      throw PackException(
        PackErrorKind.unverified,
        'Vorinkit has no known SHA-256 for ${manifest.name} '
        '${manifest.version}, so this file\'s source cannot be '
        'verified. Only import packs you downloaded from the official '
        'Vorinkit GitHub releases.',
      );
    }
    return _installZipBytes(
      bytes,
      expectedId: manifest.id,
      expectedVersion: manifest.version,
      zipSha256: digest,
    );
  }

  Future<List<int>> _readZipFile(File zipFile) async {
    try {
      return await zipFile.readAsBytes();
    } catch (e) {
      throw PackException(PackErrorKind.io, 'Could not read that file. ($e)');
    }
  }

  // ---------------- Delete ----------------

  /// Delete an installed pack's files and registry entry. Returns false
  /// when the pack was not installed.
  Future<bool> deletePack(String id) async {
    if (!isSafePackId(id)) {
      throw PackException(PackErrorKind.invalidPack, 'Invalid pack id: "$id".');
    }
    final installed = await installedPacks();
    final wasInstalled = installed.any((p) => p.id == id);
    final dir = packDir(id);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      throw PackException(
        PackErrorKind.io,
        'Could not delete the pack files. ($e)',
      );
    }
    if (wasInstalled) {
      await _writeRegistry([
        for (final p in installed)
          if (p.id != id) p,
      ]);
    }
    return wasInstalled;
  }

  // ---------------- Zip handling ----------------

  static const int _maxEntries = 10000;
  static const int _maxUnpackedBytes = 2 * 1024 * 1024 * 1024;

  arc.Archive _decodeZip(List<int> bytes) {
    try {
      return arc.ZipDecoder().decodeBytes(bytes, verify: true);
    } catch (e) {
      throw PackException(
        PackErrorKind.invalidPack,
        'That file is not a readable pack zip. ($e)',
      );
    }
  }

  PackZipManifest _zipManifestOf(List<int> bytes) {
    final archive = _decodeZip(bytes);
    for (final entry in archive.files) {
      if (entry.isFile && _normaliseEntryName(entry.name) == 'manifest.json') {
        try {
          final decoded = jsonDecode(utf8.decode(entry.content as List<int>));
          if (decoded is Map<String, dynamic>) {
            return PackZipManifest.fromJson(decoded);
          }
        } on PackException {
          rethrow;
        } catch (e) {
          throw PackException(
            PackErrorKind.invalidPack,
            'This pack\'s manifest.json is damaged. ($e)',
          );
        }
        throw const PackException(
          PackErrorKind.invalidPack,
          'This pack\'s manifest.json has an unexpected format.',
        );
      }
    }
    throw const PackException(
      PackErrorKind.invalidPack,
      'That zip has no manifest.json, so it is not a Vorinkit pack.',
    );
  }

  /// Normalise a zip entry name to a safe relative path, or throw
  /// [PackErrorKind.zipSlip] for absolute paths, drive letters, `..`
  /// segments (with either slash) — the whole pack is rejected, never
  /// silently rewritten.
  static String _normaliseEntryName(String name) {
    final unified = name.replaceAll('\\', '/');
    if (unified.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(unified)) {
      throw PackException(
        PackErrorKind.zipSlip,
        'This pack contains an unsafe file path ("$name"), so it was '
        'not installed.',
      );
    }
    final segments = <String>[];
    for (final seg in unified.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        throw PackException(
          PackErrorKind.zipSlip,
          'This pack contains an unsafe file path ("$name"), so it was '
          'not installed.',
        );
      }
      segments.add(seg);
    }
    return segments.join('/');
  }

  Future<InstalledPack> _installZipBytes(
    List<int> bytes, {
    required String expectedId,
    required String expectedVersion,
    required String zipSha256,
  }) async {
    final archive = _decodeZip(bytes);
    final manifest = _zipManifestOf(bytes);
    if (manifest.id != expectedId || manifest.version != expectedVersion) {
      throw PackException(
        PackErrorKind.invalidPack,
        'This zip is ${manifest.name} ${manifest.version}, not the '
        'expected pack ($expectedId $expectedVersion). It was not '
        'installed.',
      );
    }
    _checkMinAppVersion(manifest.name, manifest.minAppVersion);

    // Validate every entry before writing anything.
    final files = <(String, List<int>)>[];
    final seenPaths = <String>{};
    var totalBytes = 0;
    for (final entry in archive.files) {
      final safe = _normaliseEntryName(entry.name);
      if (safe.isEmpty) continue;
      if (entry.isSymbolicLink || entry.isHardLink) {
        throw PackException(
          PackErrorKind.zipSlip,
          'This pack contains a link ("${entry.name}"), so it was not '
          'installed.',
        );
      }
      if (!entry.isFile) continue;
      if (!seenPaths.add(safe)) {
        throw PackException(
          PackErrorKind.invalidPack,
          'This pack contains "$safe" twice, so it was not installed.',
        );
      }
      final content = entry.content as List<int>;
      totalBytes += content.length;
      if (files.length >= _maxEntries || totalBytes > _maxUnpackedBytes) {
        throw const PackException(
          PackErrorKind.invalidPack,
          'This pack is larger than Vorinkit will unpack safely, so it '
          'was not installed.',
        );
      }
      files.add((safe, content));
    }
    if (files.isEmpty) {
      throw const PackException(
        PackErrorKind.invalidPack,
        'That pack zip is empty.',
      );
    }

    // Unpack into a staging dir, then swap into place, so a failed
    // install never destroys a working older copy.
    await packsDir.create(recursive: true);
    final staging = Directory(
      '${packsDir.path}/.staging-$expectedId-'
      '${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      for (final (path, content) in files) {
        final out = File('${staging.path}/$path');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(content, flush: true);
      }
      final target = packDir(expectedId);
      if (await target.exists()) await target.delete(recursive: true);
      await staging.rename(target.path);
    } catch (e) {
      try {
        if (await staging.exists()) await staging.delete(recursive: true);
      } catch (_) {}
      if (e is PackException) rethrow;
      throw PackException(
        PackErrorKind.io,
        'Could not unpack ${manifest.name} on this phone. ($e)',
      );
    }

    final installed = InstalledPack(
      id: expectedId,
      version: expectedVersion,
      size: totalBytes,
      installedAt: DateTime.now().toUtc(),
      sha256: zipSha256,
    );
    final registry = [
      for (final p in await installedPacks())
        if (p.id != expectedId) p,
      installed,
    ]..sort((a, b) => a.id.compareTo(b.id));
    await _writeRegistry(registry);
    return installed;
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
