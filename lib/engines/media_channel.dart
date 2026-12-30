// Typed Dart client for the native media engine (Android MediaCodec
// pipeline behind MethodChannel `vorinkit/media`, progress on
// EventChannel `vorinkit/media_progress`). Contract: see the 1.3.0
// media engine spec. Every native failure becomes a plain-language
// [ToolError]; nothing here fakes success.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/types.dart';

class MediaProbe {
  final int durationMs;
  final int width;
  final int height;
  final int rotation;
  final String? videoMime;
  final String? audioMime;
  final bool hasVideo;
  final bool hasAudio;
  final double frameRate;
  final int bitrate;
  const MediaProbe({
    this.durationMs = 0,
    this.width = 0,
    this.height = 0,
    this.rotation = 0,
    this.videoMime,
    this.audioMime,
    this.hasVideo = false,
    this.hasAudio = false,
    this.frameRate = 0,
    this.bitrate = 0,
  });
}

class MediaTranscodeResult {
  final File file;
  final int durationMs;
  final int width;
  final int height;
  final String? note;
  const MediaTranscodeResult(
    this.file, {
    this.durationMs = 0,
    this.width = 0,
    this.height = 0,
    this.note,
  });
}

class MediaAudioResult {
  final File file;
  final int sampleRate;
  final int channels;
  final int durationMs;
  const MediaAudioResult(
    this.file, {
    this.sampleRate = 0,
    this.channels = 0,
    this.durationMs = 0,
  });
}

/// Static client; one native job per call, identified by a unique id
/// that progress events and [cancel] refer to.
abstract final class MediaChannel {
  static const MethodChannel _method = MethodChannel('vorinkit/media');
  static const EventChannel _progress = EventChannel('vorinkit/media_progress');

  static int _seq = 0;
  static String _newId() =>
      'vk${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  /// Reserve a unique output path in [dir] for [name] (`name.ext`,
  /// then `name-2.ext`, ...), pre-creating an empty file exclusively
  /// so no earlier result is ever overwritten. The native side writes
  /// exactly to this path. Name is sanitized like [writeOut].
  static Future<File> uniqueOutput(Directory dir, String name) async {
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
        await f.create(exclusive: true);
        return f;
      } on FileSystemException {
        if (await f.exists()) continue;
        rethrow;
      }
    }
  }

  /// Reserve a unique sub-directory of [dir] (for extracted frames).
  static Future<Directory> uniqueOutputDir(Directory dir, String name) async {
    await dir.create(recursive: true);
    var safe = name.split(RegExp(r'[/\\]')).last.trim();
    safe = safe.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_');
    if (safe.isEmpty || safe == '.' || safe == '..') safe = 'output';
    for (var n = 1; ; n++) {
      final candidate = n == 1 ? safe : '$safe-$n';
      final d = Directory('${dir.path}${Platform.pathSeparator}$candidate');
      if (await d.exists() || await File(d.path).exists()) continue;
      try {
        await d.create();
        return d;
      } on FileSystemException {
        if (await d.exists()) continue;
        rethrow;
      }
    }
  }

  static ToolError _mapError(Object e) {
    if (e is ToolError) return e;
    if (e is MissingPluginException) {
      return const ToolError(
        'The media engine is not available in this build of the app, '
        'so this tool cannot run yet. Nothing was changed.',
      );
    }
    if (e is PlatformException) {
      if (e.code == 'cancelled') {
        return const ToolError('Stopped. Nothing was saved.');
      }
      final msg = (e.message ?? '').trim();
      return ToolError(
        msg.isEmpty
            ? 'The media engine could not process that file. It may '
                  'use a codec this phone cannot decode or encode.'
            : msg,
      );
    }
    return ToolError('The media engine could not process that file. ($e)');
  }

  /// Run one job: subscribe to progress for its id, invoke, always
  /// unsubscribe. Progress-stream problems never fail the job.
  static Future<Map<dynamic, dynamic>> _job(
    String method,
    Map<String, Object?> Function(String id) args,
    void Function(double progress)? onProgress, {
    void Function(String id)? onJobId,
  }) async {
    final id = _newId();
    onJobId?.call(id);
    StreamSubscription<dynamic>? sub;
    if (onProgress != null) {
      try {
        sub = _progress.receiveBroadcastStream().listen(
          (event) {
            if (event is Map && event['id'] == id) {
              final p = event['progress'];
              if (p is num && p.isFinite) {
                onProgress(p.toDouble().clamp(0.0, 1.0));
              }
            }
          },
          onError: (_) {}, // progress is best-effort only
        );
      } catch (_) {
        sub = null;
      }
    }
    try {
      final res = await _method.invokeMethod<dynamic>(method, args(id));
      if (res is Map) return res;
      return const {};
    } catch (e) {
      throw _mapError(e);
    } finally {
      await sub?.cancel();
    }
  }

  static int _intOf(Map<dynamic, dynamic> m, String key) {
    final v = m[key];
    return v is num ? v.toInt() : 0;
  }

  static Future<MediaProbe> probe(String path) async {
    final Map<dynamic, dynamic> res;
    try {
      final r = await _method.invokeMethod<dynamic>('probe', {'path': path});
      res = r is Map ? r : const {};
    } catch (e) {
      throw _mapError(e);
    }
    final fps = res['frameRate'];
    return MediaProbe(
      durationMs: _intOf(res, 'durationMs'),
      width: _intOf(res, 'width'),
      height: _intOf(res, 'height'),
      rotation: _intOf(res, 'rotation'),
      videoMime: res['videoMime'] as String?,
      audioMime: res['audioMime'] as String?,
      hasVideo: res['hasVideo'] == true,
      hasAudio: res['hasAudio'] == true,
      frameRate: fps is num ? fps.toDouble() : 0,
      bitrate: _intOf(res, 'bitrate'),
    );
  }

  /// Transcode [input] (or sequential [mergeInputs]) to [output],
  /// which the caller reserved with [uniqueOutput]. On failure the
  /// reserved/partial output is removed so no empty file is left
  /// looking like a result.
  static Future<MediaTranscodeResult> transcode({
    String? input,
    List<String>? mergeInputs,
    required File output,
    Map<String, Object?> options = const {},
    void Function(double progress)? onProgress,
    void Function(String id)? onJobId,
  }) async {
    try {
      final res = await _job(
        'transcode',
        (id) => {
          'id': id,
          if (mergeInputs != null)
            'mergeInputs': mergeInputs
          else
            'input': input,
          'output': output.path,
          'options': options,
        },
        onProgress,
        onJobId: onJobId,
      );
      final note = (res['note'] as String?)?.trim();
      return MediaTranscodeResult(
        output,
        durationMs: _intOf(res, 'durationMs'),
        width: _intOf(res, 'width'),
        height: _intOf(res, 'height'),
        note: (note == null || note.isEmpty) ? null : note,
      );
    } catch (_) {
      await _deleteQuietly(output);
      rethrow;
    }
  }

  static Future<List<File>> extractFrames({
    required String input,
    required Directory outputDir,
    required int everyMs,
    required int maxFrames,
    required String prefix,
    void Function(double progress)? onProgress,
    void Function(String id)? onJobId,
  }) async {
    await outputDir.create(recursive: true);
    final res = await _job(
      'extractFrames',
      (id) => {
        'id': id,
        'input': input,
        'outputDir': outputDir.path,
        'everyMs': everyMs,
        'maxFrames': maxFrames,
        'prefix': prefix,
      },
      onProgress,
      onJobId: onJobId,
    );
    final files = res['files'];
    if (files is List) {
      return [
        for (final f in files)
          if (f is String && f.isNotEmpty) File(f),
      ];
    }
    return const [];
  }

  static Future<({File file, int width, int height})> thumbnail({
    required String input,
    required File output,
    required int atMs,
    int width = 640,
  }) async {
    try {
      final res = await _job(
        'thumbnail',
        (id) => {
          'id': id,
          'input': input,
          'output': output.path,
          'atMs': atMs,
          'width': width,
        },
        null,
      );
      return (
        file: output,
        width: _intOf(res, 'width'),
        height: _intOf(res, 'height'),
      );
    } catch (_) {
      await _deleteQuietly(output);
      rethrow;
    }
  }

  /// Decode any supported audio (or a video's audio track) to a
  /// 16-bit PCM WAV at [output].
  static Future<MediaAudioResult> decodeAudio({
    required String input,
    required File output,
    void Function(double progress)? onProgress,
    void Function(String id)? onJobId,
  }) async {
    try {
      final res = await _job(
        'decodeAudio',
        (id) => {'id': id, 'input': input, 'output': output.path},
        onProgress,
        onJobId: onJobId,
      );
      return MediaAudioResult(
        output,
        sampleRate: _intOf(res, 'sampleRate'),
        channels: _intOf(res, 'channels'),
        durationMs: _intOf(res, 'durationMs'),
      );
    } catch (_) {
      await _deleteQuietly(output);
      rethrow;
    }
  }

  /// Encode a 16-bit PCM WAV [input] to MP3 at [output].
  static Future<File> encodeMp3({
    required String input,
    required File output,
    int bitrateKbps = 192,
    void Function(double progress)? onProgress,
    void Function(String id)? onJobId,
  }) async {
    try {
      await _job(
        'encodeMp3',
        (id) => {
          'id': id,
          'input': input,
          'output': output.path,
          'bitrateKbps': bitrateKbps,
        },
        onProgress,
        onJobId: onJobId,
      );
      return output;
    } catch (_) {
      await _deleteQuietly(output);
      rethrow;
    }
  }

  /// Ask the native side to cancel job [id] (from an onJobId
  /// callback). No cancel UI exists yet; this is here for when one
  /// lands. Returns false if the job is unknown/already done.
  static Future<bool> cancel(String id) async {
    try {
      return await _method.invokeMethod<bool>('cancel', {'id': id}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
