import 'dart:io';
import 'dart:typed_data';

/// Input handed to every tool engine.
class ToolInput {
  final String text;
  final List<File> files;
  final Map<String, String> fields;
  final double slider; // 0..1 generic quality/amount slider
  final String choice; // generic segmented choice label
  final Directory outDir;
  const ToolInput({
    this.text = '',
    this.files = const [],
    this.fields = const {},
    this.slider = 0.5,
    this.choice = '',
    required this.outDir,
  });
  String field(String key, [String fallback = '']) =>
      (fields[key] ?? fallback).trim();

  /// Untrimmed field value, for passwords/secrets where spaces matter.
  String fieldRaw(String key, [String fallback = '']) =>
      fields[key] ?? fallback;
  double numField(String key, [double fallback = 0]) =>
      double.tryParse(field(key)) ?? fallback;
  File get file {
    if (files.isEmpty) throw const ToolError('Pick a file first.');
    return files.first;
  }
}

/// Result every tool engine returns. No fake success: engines throw
/// [ToolError] with a plain-language message when they cannot do the job.
class ToolResult {
  final String? text;
  final File? file;
  final List<File> files;
  final Uint8List? imageBytes;
  final String? bigNumber; // oversized tactile result, e.g. "3.1 MB"
  final String? bigLabel; // small label under/above bigNumber
  final String? note; // plain-language honest note
  const ToolResult({
    this.text,
    this.file,
    this.files = const [],
    this.imageBytes,
    this.bigNumber,
    this.bigLabel,
    this.note,
  });
}

class ToolError implements Exception {
  final String message;
  const ToolError(this.message);
  @override
  String toString() => message;
}

typedef ToolHandler = Future<ToolResult> Function(
  ToolInput input,
  void Function(double progress) onProgress,
);

String fmtBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String baseName(String path) => path.split(Platform.pathSeparator).last;
String stemOf(String path) {
  final b = baseName(path);
  final i = b.lastIndexOf('.');
  return i > 0 ? b.substring(0, i) : b;
}

/// Write an output file without ever overwriting an earlier result:
/// `name.ext`, then `name-2.ext`, `name-3.ext`, ... The name is
/// sanitized so a crafted input filename cannot escape [dir].
Future<File> writeOut(Directory dir, String name, List<int> bytes) async {
  await dir.create(recursive: true);
  var safe = name.split(RegExp(r'[/\\]')).last.trim();
  safe = safe.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_');
  if (safe.isEmpty || safe == '.' || safe == '..') safe = 'output';
  final dot = safe.lastIndexOf('.');
  final stem = dot > 0 ? safe.substring(0, dot) : safe;
  final ext = dot > 0 ? safe.substring(dot) : '';
  for (var n = 1; ; n++) {
    final candidate = n == 1 ? safe : '$stem-$n$ext';
    final f = File('${dir.path}${Platform.pathSeparator}$candidate');
    try {
      // exclusive create: fails instead of overwriting an existing file
      await f.create(exclusive: true);
    } on FileSystemException {
      if (await f.exists()) continue;
      rethrow;
    }
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }
}
