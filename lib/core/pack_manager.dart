import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' as arc;
import 'package:crypto/crypto.dart' as crypto;
import 'package:path_provider/path_provider.dart';

import 'app_info.dart';

/// Extra-pack download / import system.
///
/// The manifest at [kPackManifestUrl] (packs/packs.json in the
/// github.com/orindevs/Vorinkit repo) lists each pack. Two entry shapes:
///
/// 1. Multi-file pack — files downloaded directly from their official
///    upstream URLs, each verified by size + SHA-256:
///
///     {"packs":[{"id":"ai","name":"AI pack","version":"1.0.0",
///       "minAppVersion":"1.4.0",
///       "tools":["remove_image_background_ai_pack", "..."],
///       "files":[{"name":"u2netp.onnx","url":"https://…/u2netp.onnx",
///         "sha256":"<64 hex>","size":4574861}, …]}]}
///
/// 2. Zip pack (kept for compatibility) — one zip with a
///    `manifest.json` at its root plus the pack's data files:
///
///     {"packs":[{"id":"media","name":"Media pack","version":"1.0.0",
///       "url":"https://…/media-1.0.0.zip","sha256":"<64 hex>",
///       "size":123456,"minAppVersion":"1.1.2","tools":["…"]}]}
///
/// Files land in `<app support>/packs/<id>/` (multi-file packs: the
/// files at the root, plus a generated `manifest.json`) and the install
/// is recorded in `<app support>/packs/installed.json`, including every
/// file's name/size/SHA-256. Downloads go to a staging directory first
/// and are swapped into place only after *every* file verifies, so a
/// tampered, truncated or cancelled download never leaves a partial
/// pack and never destroys a working older copy.
///
/// The AI pack ([kAiPackInfo]) is also embedded in the app with its
/// known file hashes, so it can be downloaded/imported and verified
/// even if the online manifest cannot be fetched, and a manually
/// imported zip containing exactly the two model files is verified
/// against those hashes. Manual zip import is an extra option in both
/// flavors. No network call happens on its own: the manifest is
/// fetched when the packs page opens / the user taps refresh, and pack
/// files only on an explicit download tap.
///
/// Engines query installed models through [PackManager.installedPackFile]
/// / [PackManager.isPackInstalled], or the top-level [aiModelPath] /
/// [isAiPackInstalled] helpers (see their docs).

const String kPackManifestUrl =
    'https://raw.githubusercontent.com/orindevs/Vorinkit/main/packs/packs.json';

/// SHA-256 hashes of known-good pack *zips*, embedded in the app so a
/// manually imported zip can be verified without the online manifest.
/// (The AI pack is multi-file, not a zip; its per-file hashes are in
/// [kKnownPackFileSha256].)
const Map<String, String> kKnownPackSha256 = <String, String>{};

/// The AI pack: two on-device models downloaded directly from their
/// official upstream (see packs/README.md for licences/attribution).
const String kAiPackId = 'ai';
const String kAiBackgroundModelFile = 'u2netp.onnx';
const String kAiUpscaleModelFile = 'realesr-general-x4v3.onnx';
const List<String> kAiPackToolIds = [
  'remove_image_background_ai_pack',
  'upscale_image_ai_pack',
];

const List<PackFileInfo> kAiPackFiles = [
  PackFileInfo(
    name: kAiBackgroundModelFile,
    url:
        'https://github.com/danielgatis/rembg/releases/download/v0.0.0/'
        'u2netp.onnx',
    sha256: '309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8',
    size: 4574861,
  ),
  PackFileInfo(
    name: kAiUpscaleModelFile,
    url:
        'https://huggingface.co/skillsafe-ai/realesr-general-x4v3/'
        'resolve/main/model.onnx',
    sha256: 'a946f7a9397021b9b6b7e71df3d2821b04cc09ff244423b7ca79cb191ce4a00e',
    size: 4866428,
  ),
];

/// Total AI pack download size in bytes (9,441,289 = 9.4 MB).
const int kAiPackTotalSize = 9441289;

/// The embedded AI pack entry — identical to packs/packs.json. Used as
/// the download source when the online manifest is unreachable, and to
/// verify manually imported model zips.
const PackInfo kAiPackInfo = PackInfo(
  id: kAiPackId,
  name: 'AI pack',
  version: '1.0.0',
  url: '',
  sha256: '',
  size: kAiPackTotalSize,
  minAppVersion: '1.4.0',
  tools: kAiPackToolIds,
  files: kAiPackFiles,
);

/// Known multi-file packs embedded in the app, by pack id.
const Map<String, PackInfo> kKnownMultiFilePacks = {kAiPackId: kAiPackInfo};

/// Known-good per-file SHA-256 hashes by pack id, then file name.
const Map<String, Map<String, String>> kKnownPackFileSha256 = {
  kAiPackId: {
    kAiBackgroundModelFile:
        '309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8',
    kAiUpscaleModelFile:
        'a946f7a9397021b9b6b7e71df3d2821b04cc09ff244423b7ca79cb191ce4a00e',
  },
};

/// Human pack size in decimal MB (9441289 -> "9.4 MB"), matching how
/// download sizes are usually quoted.
String formatPackSize(int bytes) {
  if (bytes < 1000) return '$bytes B';
  if (bytes < 1000 * 1000) return '${(bytes / 1000).toStringAsFixed(1)} KB';
  if (bytes < 1000 * 1000 * 1000) {
    return '${(bytes / (1000 * 1000)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1000 * 1000 * 1000)).toStringAsFixed(2)} GB';
}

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

/// One file of a multi-file pack: downloaded directly from [url] and
/// installed at the pack root as [name]. [size] and [sha256] are both
/// verified before the pack is installed.
class PackFileInfo {
  final String name;
  final String url;
  final String sha256;
  final int size;
  const PackFileInfo({
    required this.name,
    required this.url,
    required this.sha256,
    required this.size,
  });

  factory PackFileInfo.fromJson(Map<String, dynamic> j, String packId) {
    String str(String key) => (j[key] ?? '').toString().trim();
    final name = str('name');
    if (!isSafePackFileName(name)) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack "$packId" in the manifest has an invalid file name: "$name".',
      );
    }
    final sha = str('sha256').toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'File "$name" of pack "$packId" in the manifest has no valid '
        'SHA-256 hash.',
      );
    }
    final url = str('url');
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'File "$name" of pack "$packId" in the manifest has no valid '
        'https download URL.',
      );
    }
    final size = (j['size'] as num?)?.toInt() ?? 0;
    if (size <= 0) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'File "$name" of pack "$packId" in the manifest has no valid size.',
      );
    }
    return PackFileInfo(name: name, url: url, sha256: sha, size: size);
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'sha256': sha256,
    'size': size,
  };
}

/// A pack file name must be a plain file name at the pack root — no
/// directories, no traversal, no reserved registry/manifest names.
bool isSafePackFileName(String name) =>
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').hasMatch(name) &&
    !name.contains('..') &&
    name != 'manifest.json' &&
    name != 'installed.json';

/// One pack entry from the online manifest. Either a zip pack
/// ([url]/[sha256]/[size] describe the zip, [files] empty) or a
/// multi-file pack ([files] non-empty, [url]/[sha256] empty, [size] is
/// the sum of the file sizes).
class PackInfo {
  final String id;
  final String name;
  final String version;
  final String url;
  final String sha256;
  final int size; // total download size in bytes; 0 = not stated (zip)
  final String minAppVersion;
  final List<String> tools;
  final List<PackFileInfo> files;
  const PackInfo({
    required this.id,
    required this.name,
    required this.version,
    required this.url,
    required this.sha256,
    required this.size,
    required this.minAppVersion,
    required this.tools,
    this.files = const [],
  });

  bool get isMultiFile => files.isNotEmpty;

  /// Total bytes to download (sum of files, else the zip size).
  int get totalSize =>
      isMultiFile ? files.fold(0, (sum, f) => sum + f.size) : size;

  factory PackInfo.fromJson(Map<String, dynamic> j) {
    String str(String key) => (j[key] ?? '').toString().trim();
    final id = str('id');
    if (!isSafePackId(id)) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack manifest has an invalid pack id: "$id".',
      );
    }
    final version = str('version');
    if (version.isEmpty) {
      throw PackException(
        PackErrorKind.invalidManifest,
        'Pack "$id" in the manifest has no version.',
      );
    }
    final tools = [
      for (final t in (j['tools'] as List? ?? const [])) t.toString(),
    ];
    final name = str('name').isEmpty ? id : str('name');
    final minAppVersion = str('minAppVersion');

    if (j.containsKey('files')) {
      // Multi-file pack. A single-zip url/sha256 alongside files would
      // be ambiguous, so reject it rather than guess.
      if (str('url').isNotEmpty || str('sha256').isNotEmpty) {
        throw PackException(
          PackErrorKind.invalidManifest,
          'Pack "$id" in the manifest lists both files and a zip '
          'url/sha256; it must use one form only.',
        );
      }
      final rawFiles = j['files'];
      if (rawFiles is! List || rawFiles.isEmpty) {
        throw PackException(
          PackErrorKind.invalidManifest,
          'Pack "$id" in the manifest has an empty files list.',
        );
      }
      final files = <PackFileInfo>[];
      final seenNames = <String>{};
      for (final entry in rawFiles) {
        if (entry is! Map<String, dynamic>) {
          throw PackException(
            PackErrorKind.invalidManifest,
            'Pack "$id" in the manifest has a malformed files entry.',
          );
        }
        final file = PackFileInfo.fromJson(entry, id);
        if (!seenNames.add(file.name)) {
          throw PackException(
            PackErrorKind.invalidManifest,
            'Pack "$id" in the manifest lists file "${file.name}" twice.',
          );
        }
        files.add(file);
      }
      final total = files.fold(0, (sum, f) => sum + f.size);
      final statedSize = (j['size'] as num?)?.toInt();
      if (statedSize != null && statedSize != total) {
        throw PackException(
          PackErrorKind.invalidManifest,
          'Pack "$id" in the manifest states size $statedSize but its '
          'files add up to $total.',
        );
      }
      return PackInfo(
        id: id,
        name: name,
        version: version,
        url: '',
        sha256: '',
        size: total,
        minAppVersion: minAppVersion,
        tools: tools,
        files: files,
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
    return PackInfo(
      id: id,
      name: name,
      version: version,
      url: url,
      sha256: sha,
      size: (j['size'] as num?)?.toInt() ?? 0,
      minAppVersion: minAppVersion,
      tools: tools,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    if (isMultiFile)
      'files': [for (final f in files) f.toJson()]
    else ...{
      'url': url,
      'sha256': sha256,
    },
    'size': totalSize,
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

/// One installed file of a multi-file pack, as recorded in
/// installed.json.
class InstalledPackFile {
  final String name;
  final String sha256;
  final int size;
  const InstalledPackFile({
    required this.name,
    required this.sha256,
    required this.size,
  });

  factory InstalledPackFile.fromJson(Map<String, dynamic> j) =>
      InstalledPackFile(
        name: (j['name'] ?? '').toString(),
        sha256: (j['sha256'] ?? '').toString().toLowerCase(),
        size: (j['size'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'sha256': sha256,
    'size': size,
  };
}

/// A pack recorded in installed.json.
class InstalledPack {
  final String id;
  final String version;

  /// Bytes the pack occupies on disk (multi-file packs: sum of the
  /// pack files; the generated manifest.json is not counted).
  final int size;
  final DateTime installedAt;

  /// Zip packs: SHA-256 of the zip it was installed from. Multi-file
  /// packs: a fingerprint hash over the sorted `name:sha256` lines of
  /// [files] (the per-file hashes themselves are in [files]).
  final String sha256;

  /// Installed files with their hashes (multi-file packs; empty for
  /// zip packs).
  final List<InstalledPackFile> files;
  const InstalledPack({
    required this.id,
    required this.version,
    required this.size,
    required this.installedAt,
    required this.sha256,
    this.files = const [],
  });

  factory InstalledPack.fromJson(Map<String, dynamic> j) => InstalledPack(
    id: (j['id'] ?? '').toString(),
    version: (j['version'] ?? '').toString(),
    size: (j['size'] as num?)?.toInt() ?? 0,
    installedAt:
        DateTime.tryParse((j['installedAt'] ?? '').toString()) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    sha256: (j['sha256'] ?? '').toString(),
    files: [
      for (final e in (j['files'] as List? ?? const []))
        if (e is Map<String, dynamic> &&
            isSafePackFileName((e['name'] ?? '').toString()))
          InstalledPackFile.fromJson(e),
    ],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'version': version,
    'size': size,
    'installedAt': installedAt.toUtc().toIso8601String(),
    'sha256': sha256,
    if (files.isNotEmpty) 'files': [for (final f in files) f.toJson()],
  };
}

/// Result of inspecting a zip the user picked for manual import, before
/// anything is installed. [verified] is true only when the zip's SHA-256
/// matches a known hash (embedded list or a caller-supplied one), or —
/// for a model zip ([isModelZip]) — when every model file inside
/// matches its known size + SHA-256.
class PackImportInspection {
  final PackZipManifest manifest;
  final String sha256;
  final int zipSize;
  final bool verified;

  /// True when the zip contains exactly the known model files of a
  /// multi-file pack (e.g. the two AI models), verified per file.
  final bool isModelZip;
  const PackImportInspection({
    required this.manifest,
    required this.sha256,
    required this.zipSize,
    required this.verified,
    this.isModelZip = false,
  });
}

/// A verified model zip ready to install: the known pack entry plus
/// its file contents by root file name.
class _ModelZip {
  final PackInfo info;
  final Map<String, List<int>> contents;
  final PackZipManifest manifest;
  const _ModelZip({
    required this.info,
    required this.contents,
    required this.manifest,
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

  /// Known multi-file packs (embedded entries with per-file hashes),
  /// used to verify manually imported model zips. Injectable for tests.
  final Map<String, PackInfo> knownMultiFilePacks;

  PackManager({
    required this.supportDir,
    PackFetch? fetch,
    Uri? manifestUri,
    this.appVersion = kAppVersion,
    this.knownSha256 = kKnownPackSha256,
    this.knownMultiFilePacks = kKnownMultiFilePacks,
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

  /// True when [packId] is recorded in installed.json. (Async because
  /// the registry is a file; there is deliberately no sync variant.)
  Future<bool> isPackInstalled(String packId) async =>
      isSafePackId(packId) && await installedPack(packId) != null;

  /// The installed file [fileName] of pack [packId]
  /// (`<app support>/packs/<packId>/<fileName>`), or null when the pack
  /// is not installed, the file is not one of the pack's recorded
  /// files, or it is missing on disk. This is the API engines use to
  /// locate model files.
  ///
  /// With [verifyHash] the file's size + SHA-256 are re-checked against
  /// the registry record before returning it (reads the whole file;
  /// off by default because installs already verify).
  Future<File?> installedPackFile(
    String packId,
    String fileName, {
    bool verifyHash = false,
  }) async {
    if (!isSafePackId(packId) || !isSafePackFileName(fileName)) return null;
    final installed = await installedPack(packId);
    if (installed == null) return null;
    InstalledPackFile? record;
    for (final f in installed.files) {
      if (f.name == fileName) record = f;
    }
    // Multi-file packs only expose their recorded files.
    if (installed.files.isNotEmpty && record == null) return null;
    final file = File('${packDir(packId).path}/$fileName');
    if (!await file.exists()) return null;
    if (verifyHash && record != null) {
      final bytes = await file.readAsBytes();
      if (bytes.length != record.size ||
          crypto.sha256.convert(bytes).toString() != record.sha256) {
        return null;
      }
    }
    return file;
  }

  /// Path variant of [installedPackFile] for engines/native code that
  /// take a path string.
  Future<String?> installedPackFilePath(
    String packId,
    String fileName, {
    bool verifyHash = false,
  }) async =>
      (await installedPackFile(packId, fileName, verifyHash: verifyHash))?.path;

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

  /// Download [info] and install it into `packs/<id>/`, recording it in
  /// installed.json. Zip packs: download the zip, verify size +
  /// SHA-256, unpack. Multi-file packs: download each file
  /// sequentially from its own URL, verify each file's size + SHA-256,
  /// then swap the staged files into place — any failure or cancel
  /// rejects the whole pack with no partial install.
  ///
  /// [onProgress] receives (receivedBytes, totalBytes) overall across
  /// all files; total is the manifest size when known, else the HTTP
  /// content length, else null.
  Future<InstalledPack> downloadAndInstall(
    PackInfo info, {
    void Function(int received, int? total)? onProgress,
    PackCancelToken? cancelToken,
  }) async {
    _checkMinAppVersion(info.name, info.minAppVersion);
    if (info.isMultiFile) {
      return _downloadMultiFile(
        info,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }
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

  /// Multi-file download: each file sequentially into a staging dir,
  /// per-file size + SHA-256 verification, then one atomic swap into
  /// `packs/<id>/`. Any failure deletes staging and leaves any existing
  /// installed copy untouched.
  Future<InstalledPack> _downloadMultiFile(
    PackInfo info, {
    void Function(int received, int? total)? onProgress,
    PackCancelToken? cancelToken,
  }) async {
    await packsDir.create(recursive: true);
    final staging = _newStagingDir(info.id);
    final total = info.totalSize;
    var receivedBefore = 0;
    try {
      await staging.create(recursive: true);
      for (final file in info.files) {
        cancelToken?.throwIfCancelled();
        await _downloadPackFile(
          info,
          file,
          staging,
          onProgress: (received, _) =>
              onProgress?.call(receivedBefore + received, total),
          cancelToken: cancelToken,
        );
        receivedBefore += file.size;
        onProgress?.call(receivedBefore, total);
      }
      cancelToken?.throwIfCancelled();
      return await _installStagedMultiFile(info, staging);
    } catch (_) {
      try {
        if (await staging.exists()) await staging.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  /// Download one pack file into [staging] as `<name>.part`, verify its
  /// exact size + SHA-256, then rename to `<name>`. Throws a
  /// [PackException] on any problem; the caller cleans up staging.
  Future<void> _downloadPackFile(
    PackInfo info,
    PackFileInfo file,
    Directory staging, {
    void Function(int received, int? total)? onProgress,
    PackCancelToken? cancelToken,
  }) async {
    final result = await _fetch(Uri.parse(file.url), cancelToken: cancelToken);
    if (result.statusCode == 404) {
      await _drainQuietly(result.body);
      throw PackException(
        PackErrorKind.notPublished,
        '${info.name} file ${file.name} is not published yet — the '
        'download server has no file for it.',
        statusCode: 404,
      );
    }
    if (result.statusCode != 200) {
      await _drainQuietly(result.body);
      throw PackException(
        PackErrorKind.http,
        'The download server returned HTTP ${result.statusCode} '
        'downloading ${file.name}.',
        statusCode: result.statusCode,
      );
    }
    final partFile = File('${staging.path}/${file.name}.part');
    var received = 0;
    IOSink? sink;
    try {
      sink = partFile.openWrite();
      await for (final chunk in result.body) {
        cancelToken?.throwIfCancelled();
        received += chunk.length;
        if (received > file.size) {
          throw PackException(
            PackErrorKind.hashMismatch,
            '${file.name} download is larger than the pack list says '
            '($received > ${file.size} bytes). ${info.name} was not '
            'installed.',
          );
        }
        sink.add(chunk);
        onProgress?.call(received, file.size);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      if (e is PackException) rethrow;
      if (cancelToken?.isCancelled ?? false) {
        throw const PackException(
          PackErrorKind.cancelled,
          'Download cancelled.',
        );
      }
      throw PackException(
        PackErrorKind.network,
        'Downloading ${file.name} failed. Check your connection and '
        'try again. ($e)',
      );
    }
    if (received != file.size) {
      throw PackException(
        PackErrorKind.hashMismatch,
        '${file.name} download is incomplete ($received of ${file.size} '
        'bytes). ${info.name} was not installed.',
      );
    }
    final digest = crypto.sha256
        .convert(await partFile.readAsBytes())
        .toString();
    if (digest != file.sha256.toLowerCase()) {
      throw PackException(
        PackErrorKind.hashMismatch,
        '${file.name} failed its SHA-256 check, so ${info.name} was not '
        'installed. The file on the server may be damaged or changed.',
      );
    }
    await partFile.rename('${staging.path}/${file.name}');
  }

  Directory _newStagingDir(String id) => Directory(
    '${packsDir.path}/.staging-$id-'
    '${DateTime.now().microsecondsSinceEpoch}',
  );

  /// Fingerprint over a multi-file pack's sorted `name:sha256` lines,
  /// stored as the registry sha256 for multi-file packs.
  static String packFilesFingerprint(List<InstalledPackFile> files) {
    final lines = [for (final f in files) '${f.name}:${f.sha256}']..sort();
    return crypto.sha256.convert(utf8.encode(lines.join('\n'))).toString();
  }

  /// Finish a staged multi-file install: write a self-describing
  /// manifest.json into staging, swap it into `packs/<id>/`, and record
  /// the install (files + hashes) in installed.json. [staging] must
  /// already contain exactly the verified pack files at its root.
  Future<InstalledPack> _installStagedMultiFile(
    PackInfo info,
    Directory staging,
  ) async {
    final manifestJson = const JsonEncoder.withIndent('  ').convert({
      'id': info.id,
      'name': info.name,
      'version': info.version,
      'minAppVersion': info.minAppVersion,
      'tools': info.tools,
      'files': [for (final f in info.files) f.toJson()],
    });
    await File('${staging.path}/manifest.json')
        .writeAsString(manifestJson, flush: true);
    await _swapIntoPlace(staging, info.id, info.name);
    final installedFiles = [
      for (final f in info.files)
        InstalledPackFile(
          name: f.name,
          sha256: f.sha256.toLowerCase(),
          size: f.size,
        ),
    ];
    final installed = InstalledPack(
      id: info.id,
      version: info.version,
      size: info.totalSize,
      installedAt: DateTime.now().toUtc(),
      sha256: packFilesFingerprint(installedFiles),
      files: installedFiles,
    );
    await _recordInstalled(installed);
    return installed;
  }

  /// Atomically move [staging] to `packs/<id>/`: an existing copy is
  /// renamed aside first and only deleted once the new copy is in
  /// place (restored if the swap fails), so a failed install never
  /// destroys a working older copy.
  Future<void> _swapIntoPlace(
    Directory staging,
    String id,
    String displayName,
  ) async {
    final target = packDir(id);
    final aside = Directory(
      '${packsDir.path}/.old-$id-${DateTime.now().microsecondsSinceEpoch}',
    );
    var movedAside = false;
    try {
      if (await target.exists()) {
        await target.rename(aside.path);
        movedAside = true;
      }
      await staging.rename(target.path);
    } catch (e) {
      // Roll back the previous copy if the new one did not land.
      try {
        if (movedAside && !await target.exists() && await aside.exists()) {
          await aside.rename(target.path);
          movedAside = false;
        }
      } catch (_) {}
      if (e is PackException) rethrow;
      throw PackException(
        PackErrorKind.io,
        'Could not install $displayName on this phone. ($e)',
      );
    } finally {
      if (movedAside) {
        try {
          if (await aside.exists()) await aside.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _recordInstalled(InstalledPack installed) async {
    final registry = [
      for (final p in await installedPacks())
        if (p.id != installed.id) p,
      installed,
    ]..sort((a, b) => a.id.compareTo(b.id));
    await _writeRegistry(registry);
  }

  // ---------------- Manual import ----------------

  /// Inspect a user-picked pack zip without installing anything.
  ///
  /// Two shapes are accepted: a zip containing exactly the known model
  /// files of a multi-file pack (e.g. the two AI models, with or
  /// without a manifest.json) — verified per file against the embedded
  /// hashes, [PackImportInspection.isModelZip] true — and a classic
  /// pack zip with a manifest.json, whose whole-zip SHA-256 is compared
  /// with [expectedSha256] (e.g. from the online manifest) or the
  /// embedded known list.
  Future<PackImportInspection> inspectImport(
    File zipFile, {
    String? expectedSha256,
  }) async {
    final bytes = await _readZipFile(zipFile);
    final digest = crypto.sha256.convert(bytes).toString();
    final modelZip = _detectModelZip(bytes);
    if (modelZip != null) {
      return PackImportInspection(
        manifest: modelZip.manifest,
        sha256: digest,
        zipSize: bytes.length,
        verified: true,
        isModelZip: true,
      );
    }
    final manifest = _zipManifestOf(bytes);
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
  /// A model zip (exactly the known model files of a multi-file pack)
  /// is verified per file and installed at the pack root; a tampered
  /// or incomplete model zip is rejected and can never be installed
  /// via [allowUnverified].
  ///
  /// For a classic pack zip: if a known hash exists (embedded list or
  /// [expectedSha256]) and does not match, this throws
  /// [PackErrorKind.hashMismatch]. If no known hash exists and
  /// [allowUnverified] is false, it throws [PackErrorKind.unverified]
  /// so the UI can warn and ask first; call again with
  /// `allowUnverified: true` only after the user confirms.
  Future<InstalledPack> importZipFile(
    File zipFile, {
    String? expectedSha256,
    bool allowUnverified = false,
  }) async {
    final bytes = await _readZipFile(zipFile);
    final modelZip = _detectModelZip(bytes);
    if (modelZip != null) {
      _checkMinAppVersion(modelZip.info.name, modelZip.info.minAppVersion);
      await packsDir.create(recursive: true);
      final staging = _newStagingDir(modelZip.info.id);
      try {
        await staging.create(recursive: true);
        for (final entry in modelZip.contents.entries) {
          await File('${staging.path}/${entry.key}')
              .writeAsBytes(entry.value, flush: true);
        }
        return await _installStagedMultiFile(modelZip.info, staging);
      } catch (_) {
        try {
          if (await staging.exists()) await staging.delete(recursive: true);
        } catch (_) {}
        rethrow;
      }
    }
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

  /// Detect a model zip: a zip containing exactly the known files of a
  /// multi-file pack (at the root, or all inside one top folder),
  /// optionally with a manifest.json. Returns null when the zip is not
  /// a model zip at all (classic pack-zip flow applies). Throws when it
  /// *claims* to be one but is incomplete, has extra files, or any
  /// model fails its known size + SHA-256 — such a zip is never
  /// installable, verified or not.
  _ModelZip? _detectModelZip(List<int> bytes) {
    final archive = _decodeZip(bytes);
    // Validate every entry name up front (zip-slip rejects whole).
    final entries = <String, List<int>>{};
    for (final entry in archive.files) {
      final safe = _normaliseEntryName(entry.name);
      if (safe.isEmpty || !entry.isFile) continue;
      if (entry.isSymbolicLink || entry.isHardLink) {
        throw PackException(
          PackErrorKind.zipSlip,
          'This pack contains a link ("${entry.name}"), so it was not '
          'installed.',
        );
      }
      if (entries.containsKey(safe)) {
        throw PackException(
          PackErrorKind.invalidPack,
          'This zip contains "$safe" twice, so it was not installed.',
        );
      }
      entries[safe] = entry.content as List<int>;
    }

    // A manifest.json for some other pack means classic zip flow.
    PackZipManifest? zipManifest;
    for (final path in entries.keys) {
      if (path == 'manifest.json' || path.endsWith('/manifest.json')) {
        zipManifest = _parseZipManifest(entries[path]!);
        break;
      }
    }
    if (zipManifest != null &&
        !knownMultiFilePacks.containsKey(zipManifest.id)) {
      return null;
    }

    for (final info in knownMultiFilePacks.values) {
      if (zipManifest != null && zipManifest.id != info.id) continue;
      final wanted = {for (final f in info.files) f.name: f};
      // Model files may sit at the root or in one shared top folder.
      final found = <String, (String, List<int>)>{}; // name -> (path, bytes)
      for (final e in entries.entries) {
        final base = e.key.split('/').last;
        if (!wanted.containsKey(base)) continue;
        if (found.containsKey(base)) {
          throw PackException(
            PackErrorKind.invalidPack,
            'This zip contains "$base" twice, so it was not installed.',
          );
        }
        found[base] = (e.key, e.value);
      }
      if (found.isEmpty) {
        if (zipManifest != null) {
          throw PackException(
            PackErrorKind.invalidPack,
            'This zip claims to be ${info.name} but contains none of '
            'its model files (${wanted.keys.join(', ')}), so it was '
            'not installed.',
          );
        }
        continue;
      }
      final missing = [
        for (final name in wanted.keys)
          if (!found.containsKey(name)) name,
      ];
      if (missing.isNotEmpty) {
        throw PackException(
          PackErrorKind.invalidPack,
          'This zip is missing ${missing.join(', ')}, so ${info.name} '
          'cannot be installed from it. It needs all of: '
          '${wanted.keys.join(', ')}.',
        );
      }
      // Nothing else may ride along besides the models + manifest.json.
      final modelPaths = {for (final v in found.values) v.$1};
      for (final path in entries.keys) {
        if (modelPaths.contains(path)) continue;
        if (path == 'manifest.json' || path.endsWith('/manifest.json')) {
          continue;
        }
        throw PackException(
          PackErrorKind.invalidPack,
          'This zip contains an unexpected file ("$path") besides the '
          '${info.name} model files, so it was not installed.',
        );
      }
      if (zipManifest != null && zipManifest.version != info.version) {
        throw PackException(
          PackErrorKind.invalidPack,
          'This zip claims to be ${info.name} ${zipManifest.version}, '
          'but its model files are the known ${info.version} models. '
          'It was not installed.',
        );
      }
      // Per-file size + SHA-256 against the embedded known hashes.
      final contents = <String, List<int>>{};
      for (final file in info.files) {
        final content = found[file.name]!.$2;
        if (content.length != file.size ||
            crypto.sha256.convert(content).toString() !=
                file.sha256.toLowerCase()) {
          throw PackException(
            PackErrorKind.hashMismatch,
            '${file.name} in this zip does not match the known '
            'SHA-256 for ${info.name}, so it was not installed. It '
            'may be damaged or not the real model.',
          );
        }
        contents[file.name] = content;
      }
      return _ModelZip(
        info: info,
        contents: contents,
        manifest:
            zipManifest ??
            PackZipManifest(
              id: info.id,
              name: info.name,
              version: info.version,
              minAppVersion: info.minAppVersion,
              tools: info.tools,
            ),
      );
    }
    return null;
  }

  PackZipManifest _parseZipManifest(List<int> content) {
    try {
      final decoded = jsonDecode(utf8.decode(content));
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
        return _parseZipManifest(entry.content as List<int>);
      }
    }
    throw const PackException(
      PackErrorKind.invalidPack,
      'That zip has no manifest.json and does not contain the known '
      'AI pack model files, so it is not a Vorinkit pack.',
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
    final staging = _newStagingDir(expectedId);
    try {
      for (final (path, content) in files) {
        final out = File('${staging.path}/$path');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(content, flush: true);
      }
      await _swapIntoPlace(staging, expectedId, manifest.name);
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
    await _recordInstalled(installed);
    return installed;
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// Path of an installed AI model file ([kAiBackgroundModelFile] or
/// [kAiUpscaleModelFile]) in `<app support>/packs/ai/`, or null when
/// the AI pack is not installed (or the file is missing). This is the
/// helper the AI engines call before running; a null result means
/// "ask the user to download the AI pack", never a fake fallback.
Future<String?> aiModelPath(String fileName, {bool verifyHash = false}) async {
  final manager = await PackManager.create();
  return manager.installedPackFilePath(
    kAiPackId,
    fileName,
    verifyHash: verifyHash,
  );
}

/// True when the AI pack is installed (both models recorded; use
/// [aiModelPath] to also confirm a model file exists on disk).
Future<bool> isAiPackInstalled() async {
  final manager = await PackManager.create();
  return manager.isPackInstalled(kAiPackId);
}
