// Native media engine wiring: the 36 former Media-pack tools call
// the vorinkit/media channel with correctly parsed fields, map
// PlatformExceptions to honest ToolErrors, and assemble GIFs in Dart.
// The native side is mocked; no device needed.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vorinkit/core/kinds.dart';
import 'package:vorinkit/core/registry_data.dart';
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/engines_media.dart';

const _method = MethodChannel('vorinkit/media');
const _events = EventChannel('vorinkit/media_progress');

final List<MethodCall> calls = [];
Map<String, Object?> probeResult = {};
Object? Function(MethodCall call)? override;
MockStreamHandlerEventSink? progressSink;
String? capturedSrt;

Map<dynamic, dynamic> argsOf(MethodCall c) =>
    (c.arguments as Map).cast<dynamic, dynamic>();
Map<dynamic, dynamic> optionsOf(MethodCall c) =>
    (argsOf(c)['options'] as Map).cast<dynamic, dynamic>();
MethodCall callNamed(String method) =>
    calls.firstWhere((c) => c.method == method);

Future<Object?> _mockHandler(MethodCall call) async {
  calls.add(call);
  final o = override?.call(call);
  if (o != null) return o;
  final args = argsOf(call);
  switch (call.method) {
    case 'probe':
      return {
        'durationMs': 60000,
        'width': 1920,
        'height': 1080,
        'rotation': 0,
        'videoMime': 'video/avc',
        'audioMime': 'audio/mp4a-latm',
        'hasVideo': true,
        'hasAudio': true,
        'frameRate': 30.0,
        'bitrate': 10000000,
        ...probeResult,
      };
    case 'transcode':
      final opts = optionsOf(call);
      final srt = opts['subtitlesPath'];
      if (srt is String) capturedSrt = await File(srt).readAsString();
      await File(args['output'] as String).writeAsBytes(List.filled(2048, 7));
      // A real job takes time: give the progress-stream listen a
      // chance to register, emit mid-job, and let the event deliver
      // before the job ends (as on device).
      await Future<void>.delayed(const Duration(milliseconds: 20));
      progressSink?.success({'id': args['id'], 'progress': 0.5});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return {
        'output': args['output'],
        'durationMs': 30000,
        'width': 1920,
        'height': 1080,
      };
    case 'decodeAudio':
      await File(args['output'] as String).writeAsBytes(List.filled(4096, 3));
      return {
        'output': args['output'],
        'sampleRate': 44100,
        'channels': 2,
        'durationMs': 30000,
      };
    case 'encodeMp3':
      await File(args['output'] as String).writeAsBytes(List.filled(1024, 5));
      return {'output': args['output']};
    case 'thumbnail':
      final frame = img.Image(width: 640, height: 360);
      img.fill(frame, color: img.ColorRgb8(20, 40, 60));
      await File(args['output'] as String).writeAsBytes(img.encodeJpg(frame));
      return {'output': args['output'], 'width': 640, 'height': 360};
    case 'extractFrames':
      final dir = Directory(args['outputDir'] as String);
      await dir.create(recursive: true);
      final files = <String>[];
      for (var n = 0; n < 3; n++) {
        final frame = img.Image(width: 800, height: 400);
        img.fill(frame, color: img.ColorRgb8(80 * n, 200 - 80 * n, 40));
        final f = File(
          '${dir.path}/${args['prefix']}-${n.toString().padLeft(3, '0')}.jpg',
        );
        await f.writeAsBytes(img.encodeJpg(frame));
        files.add(f.path);
      }
      return {'files': files};
    case 'cancel':
      return true;
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Directory outDir;

  setUp(() async {
    calls.clear();
    probeResult = {};
    override = null;
    capturedSrt = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_method, _mockHandler);
    messenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(
        onListen: (args, sink) => progressSink = sink,
        onCancel: (args) => progressSink = null,
      ),
    );
    dir = await Directory.systemTemp.createTemp('vk_media_test');
    outDir = Directory('${dir.path}/out');
    await outDir.create();
  });

  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_method, null);
    messenger.setMockStreamHandler(_events, null);
    await dir.delete(recursive: true);
  });

  Future<File> inputFile(String name, [List<int>? bytes]) async {
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes ?? List.filled(512, 1));
    return f;
  }

  ToolInput input(
    List<File> files, {
    Map<String, String> fields = const {},
    double slider = 0.5,
    String text = '',
  }) => ToolInput(
    files: files,
    fields: fields,
    slider: slider,
    text: text,
    outDir: outDir,
  );

  Future<ToolResult> run(String id, ToolInput i, [void Function(double)? p]) =>
      mediaHandlers()[id]!(i, p ?? (_) {});

  Matcher toolError(String part) => throwsA(
    isA<ToolError>().having((e) => e.message, 'message', contains(part)),
  );

  group('registration', () {
    test('mediaPackTools shrank to voice_recorder only', () {
      expect(mediaPackTools, {'voice_recorder'});
    });

    test('all 36 codec tools have handlers', () {
      const ids = [
        'mp3_to_wav',
        'wav_to_mp3',
        'm4a_to_mp3',
        'flac_to_mp3',
        'ogg_to_mp3',
        'mp3_to_ogg',
        'mp3_to_aac',
        'mp3_to_opus',
        'mov_to_mp4',
        'mkv_to_mp4',
        'webm_to_mp4',
        'avi_to_mp4',
        'mp4_to_webm',
        'mp4_to_gif',
        'gif_to_mp4',
        'compress_video',
        'trim_video',
        'crop_video',
        'resize_video',
        'rotate_video',
        'flip_video',
        'change_video_speed',
        'reverse_video',
        'extract_audio_as_mp3',
        'extract_audio_as_wav',
        'extract_video_frames',
        'video_thumbnail_maker',
        'replace_video_audio',
        'merge_videos',
        'video_watermark',
        'burn_subtitles_into_video',
        'change_video_fps',
        'loop_video',
        'boomerang_video',
        'blur_video_region',
        'convert_video_to_hevc',
      ];
      expect(ids.length, 36);
      for (final id in ids) {
        expect(mediaHandlers()[id], isNotNull, reason: id);
      }
    });

    test('kinds: slider + multi-pick tools', () {
      const compress = ToolDef('compress_video', 'Compress', 'Video');
      const replace = ToolDef('replace_video_audio', 'Replace', 'Video');
      const burn = ToolDef('burn_subtitles_into_video', 'Burn', 'Video');
      const trim = ToolDef('trim_video', 'Trim', 'Video');
      expect(hasQualitySlider(compress), isTrue);
      expect(kindOf(replace), ToolKind.files);
      expect(kindOf(burn), ToolKind.files);
      expect(kindOf(trim), ToolKind.file);
    });
  });

  group('field validation', () {
    test('trim: garbage, end<=start, empty all error before channel', () async {
      final f = await inputFile('clip.mp4');
      await expectLater(
        run('trim_video', input([f], fields: {'start': 'abc'})),
        toolError('plain number'),
      );
      await expectLater(
        run('trim_video', input([f], fields: {'start': '5', 'end': '5'})),
        toolError('End must be after start'),
      );
      await expectLater(
        run('trim_video', input([f], fields: {'start': '-1'})),
        toolError('between'),
      );
      await expectLater(
        run('trim_video', input([f])),
        toolError('Set a start'),
      );
      expect(calls, isEmpty);
    });

    test('trim: valid fields become milliseconds', () async {
      final f = await inputFile('clip.mp4');
      final r = await run(
        'trim_video',
        input([f], fields: {'start': '1.5', 'end': '4'}),
      );
      final opts = optionsOf(callNamed('transcode'));
      expect(opts['trimStartMs'], 1500);
      expect(opts['trimEndMs'], 4000);
      expect(r.file!.path, endsWith('clip-trimmed.mp4'));
    });

    test('speed: garbage / out of range / 1 error; 1.5 passes', () async {
      final f = await inputFile('clip.mp4');
      for (final bad in ['fast', '0.1', '5', '1', '']) {
        await expectLater(
          run('change_video_speed', input([f], fields: {'speed': bad})),
          throwsA(isA<ToolError>()),
          reason: 'speed=$bad',
        );
      }
      expect(calls, isEmpty);
      final r = await run(
        'change_video_speed',
        input([f], fields: {'speed': '1.5'}),
      );
      expect(optionsOf(callNamed('transcode'))['speed'], 1.5);
      expect(r.note, contains('higher'));
    });

    test('fps and loop validation', () async {
      final f = await inputFile('clip.mp4');
      for (final bad in ['abc', '0', '121', '24.5']) {
        await expectLater(
          run('change_video_fps', input([f], fields: {'fps': bad})),
          throwsA(isA<ToolError>()),
          reason: 'fps=$bad',
        );
      }
      for (final bad in ['many', '1', '51']) {
        await expectLater(
          run('loop_video', input([f], fields: {'times': bad})),
          throwsA(isA<ToolError>()),
          reason: 'times=$bad',
        );
      }
      expect(calls, isEmpty);
      await run('change_video_fps', input([f], fields: {'fps': '24'}));
      expect(optionsOf(calls.last)['fps'], 24);
      await run('loop_video', input([f], fields: {'times': '3'}));
      expect(optionsOf(calls.last)['loopCount'], 3);
    });

    test('rotate / flip / blur validation and args', () async {
      final f = await inputFile('clip.mp4');
      await expectLater(
        run('rotate_video', input([f], fields: {'degrees': '45'})),
        toolError('90, 180 or 270'),
      );
      await run('rotate_video', input([f], fields: {'degrees': '270'}));
      expect(optionsOf(calls.last)['rotationDeg'], 270);

      await expectLater(
        run('flip_video', input([f], fields: {'direction': 'diagonal'})),
        toolError('horizontal'),
      );
      await run('flip_video', input([f], fields: {'direction': 'vertical'}));
      expect(optionsOf(calls.last)['flipV'], isTrue);
      expect(optionsOf(calls.last)['flipH'], isFalse);

      await expectLater(
        run('blur_video_region', input([f], fields: {'x': '80', 'w': '30'})),
        toolError('past the edge'),
      );
      await run(
        'blur_video_region',
        input([f], fields: {'x': '10', 'y': '20', 'w': '30', 'h': '40'}),
      );
      final opts = optionsOf(calls.last);
      expect(opts['blurX'], 0.1);
      expect(opts['blurY'], 0.2);
      expect(opts['blurW'], 0.3);
      expect(opts['blurH'], 0.4);
    });

    test('crop normalizes via probe; oversize errors', () async {
      final f = await inputFile('clip.mp4');
      await expectLater(
        run(
          'crop_video',
          input([f], fields: {'width': '3000', 'height': '100'}),
        ),
        toolError('does not fit'),
      );
      calls.clear();
      await run(
        'crop_video',
        input([f], fields: {'width': '960', 'height': '540'}),
      );
      final opts = optionsOf(callNamed('transcode'));
      expect(opts['cropWidth'], 0.5);
      expect(opts['cropHeight'], 0.5);
      expect(opts['cropLeft'], 0.25);
      expect(opts['cropTop'], 0.25);
    });

    test('resize one side keeps aspect via probe', () async {
      final f = await inputFile('clip.mp4');
      await expectLater(run('resize_video', input([f])), toolError('width'));
      await run('resize_video', input([f], fields: {'width': '640'}));
      final opts = optionsOf(callNamed('transcode'));
      expect(opts['width'], 640);
      expect(opts['height'], 360);
    });

    test('watermark requires text', () async {
      final f = await inputFile('clip.mp4');
      await expectLater(
        run('video_watermark', input([f])),
        toolError('watermark'),
      );
      await run('video_watermark', input([f], fields: {'watermark': '@orin'}));
      expect(optionsOf(callNamed('transcode'))['watermarkText'], '@orin');
    });
  });

  group('channel args per tool', () {
    test('audio containers and honest notes', () async {
      final f = await inputFile('song.mp3');
      var r = await run('mp3_to_ogg', input([f]));
      var opts = optionsOf(calls.last);
      expect(opts['container'], 'ogg');
      expect(opts['audioCodec'], 'opus');
      expect(opts['audioOnly'], isTrue);
      expect(r.file!.path, endsWith('song.ogg'));
      expect(r.note, contains('Opus'));

      r = await run('mp3_to_aac', input([f]));
      opts = optionsOf(calls.last);
      expect(opts['container'], 'm4a');
      expect(opts['audioCodec'], 'aac');
      expect(r.file!.path, endsWith('song.m4a'));
      expect(r.note, contains('M4A'));

      r = await run('mp3_to_opus', input([f]));
      expect(r.file!.path, endsWith('song.opus'));
    });

    test('video containers / codecs / gif input', () async {
      final f = await inputFile('clip.mp4');
      await run('mp4_to_webm', input([f]));
      var opts = optionsOf(calls.last);
      expect(opts['container'], 'webm');
      expect(opts['videoCodec'], 'vp9');
      expect(opts['audioCodec'], 'opus');

      await run('convert_video_to_hevc', input([f]));
      expect(optionsOf(calls.last)['videoCodec'], 'hevc');

      final g = await inputFile('anim.gif');
      final r = await run('gif_to_mp4', input([g]));
      expect(optionsOf(calls.last)['gifInput'], isTrue);
      expect(r.file!.path, endsWith('anim.mp4'));

      await run('reverse_video', input([f]));
      expect(optionsOf(calls.last)['reverse'], isTrue);
    });

    test('compress slider scales source bitrate', () async {
      final f = await inputFile('clip.mp4');
      var r = await run('compress_video', input([f], slider: 0.2));
      var opts = optionsOf(callNamed('transcode'));
      expect(opts['videoBitrate'], 2000000); // 20% of 10 Mbps
      expect(opts['audioBitrate'], 64000);
      expect(r.note, contains('Small'));

      calls.clear();
      r = await run('compress_video', input([f], slider: 0.9));
      opts = optionsOf(callNamed('transcode'));
      expect(opts['videoBitrate'], 9000000);
      expect(r.note, contains('Best'));
    });

    test('compress falls back to frame shrink without bitrate', () async {
      probeResult = {'bitrate': 0};
      final f = await inputFile('clip.mp4');
      await run('compress_video', input([f], slider: 0.5));
      final opts = optionsOf(callNamed('transcode'));
      expect(opts['videoBitrate'], isNull);
      // sqrt(0.5) of 1920x1080, evened
      expect(opts['width'], 1358);
      expect(opts['height'], 764);
    });

    test('m4a_to_mp3 decodes then encodes; bitrate validated', () async {
      final f = await inputFile('song.m4a');
      await expectLater(
        run('m4a_to_mp3', input([f], fields: {'bitrate': '999'})),
        toolError('between'),
      );
      expect(calls, isEmpty);
      final r = await run('m4a_to_mp3', input([f]));
      expect(calls.map((c) => c.method), ['decodeAudio', 'encodeMp3']);
      expect(argsOf(calls[1])['input'], endsWith('decoded.wav'));
      expect(argsOf(calls[1])['bitrateKbps'], 192);
      expect(r.file!.path, endsWith('song.mp3'));
    });

    test('wav_to_mp3 validates WAV, encodes directly', () async {
      final bad = await inputFile('song.wav', List.filled(512, 9));
      await expectLater(
        run('wav_to_mp3', input([bad])),
        toolError('does not look like a WAV'),
      );
      expect(calls, isEmpty);

      final wav = BytesBuilder()
        ..add('RIFF'.codeUnits)
        ..add([36, 0, 0, 0])
        ..add('WAVE'.codeUnits)
        ..add('fmt '.codeUnits)
        ..add([16, 0, 0, 0])
        ..add([1, 0, 2, 0]) // PCM, stereo
        ..add([0x44, 0xAC, 0, 0]) // 44100
        ..add([0x10, 0xB1, 2, 0])
        ..add([4, 0, 16, 0]) // block align, 16-bit
        ..add('data'.codeUnits)
        ..add([0, 0, 0, 0]);
      final good = await inputFile('real.wav', wav.toBytes());
      final r = await run(
        'wav_to_mp3',
        input([good], fields: {'bitrate': '128'}),
      );
      expect(calls.map((c) => c.method), ['encodeMp3']);
      expect(argsOf(calls.single)['input'], good.path);
      expect(argsOf(calls.single)['bitrateKbps'], 128);
      expect(r.file!.path, endsWith('real.mp3'));
    });

    test('mp3_to_wav / extract audio use decodeAudio', () async {
      final f = await inputFile('song.mp3');
      var r = await run('mp3_to_wav', input([f]));
      expect(calls.single.method, 'decodeAudio');
      expect(r.file!.path, endsWith('song.wav'));
      expect(r.bigLabel, contains('44100 Hz'));

      final v = await inputFile('clip.mp4');
      r = await run('extract_audio_as_wav', input([v]));
      expect(r.file!.path, endsWith('clip-audio.wav'));
      r = await run('extract_audio_as_mp3', input([v]));
      expect(r.file!.path, endsWith('clip-audio.mp3'));
    });

    test('merge needs 2+, sends mergeInputs without input', () async {
      final a = await inputFile('a.mp4');
      await expectLater(run('merge_videos', input([a])), toolError('two'));
      final b = await inputFile('b.mp4');
      final r = await run('merge_videos', input([a, b]));
      final args = argsOf(callNamed('transcode'));
      expect(args.containsKey('input'), isFalse);
      expect(args['mergeInputs'], [a.path, b.path]);
      expect(r.file!.path, endsWith('a-merged.mp4'));
    });

    test('replace audio identifies video/audio in any order', () async {
      final v = await inputFile('clip.mp4');
      await expectLater(
        run('replace_video_audio', input([v])),
        toolError('two files'),
      );
      final a = await inputFile('track.mp3');
      await run('replace_video_audio', input([a, v]));
      final args = argsOf(callNamed('transcode'));
      expect(args['input'], v.path);
      expect(optionsOf(callNamed('transcode'))['replaceAudioPath'], a.path);
    });

    test('burn subtitles: srt file, pasted SRT, and missing', () async {
      final v = await inputFile('clip.mp4');
      await expectLater(
        run('burn_subtitles_into_video', input([v])),
        toolError('No subtitles'),
      );
      final srt = await inputFile(
        'subs.srt',
        '1\n00:00:01,000 --> 00:00:02,000\nHi\n'.codeUnits,
      );
      await run('burn_subtitles_into_video', input([v, srt]));
      expect(optionsOf(callNamed('transcode'))['subtitlesPath'], srt.path);

      calls.clear();
      const pasted = '1\n00:00:01,000 --> 00:00:02,000\nHello\n';
      await run(
        'burn_subtitles_into_video',
        input([v], fields: {'srt': pasted}),
      );
      expect(capturedSrt, pasted);
    });

    test('boomerang = forward + reverse + merge', () async {
      final f = await inputFile('clip.mp4');
      final r = await run('boomerang_video', input([f]));
      expect(calls.length, 3);
      expect(calls.every((c) => c.method == 'transcode'), isTrue);
      expect(optionsOf(calls[1])['reverse'], isTrue);
      final merge = argsOf(calls[2])['mergeInputs'] as List;
      expect(merge.length, 2);
      expect(r.file!.path, endsWith('clip-boomerang.mp4'));
    });

    test('extract frames and thumbnail results', () async {
      final f = await inputFile('clip.mp4');
      var r = await run(
        'extract_video_frames',
        input([f], fields: {'every': '2'}),
      );
      expect(argsOf(callNamed('extractFrames'))['everyMs'], 2000);
      expect(r.files.length, 3);
      expect(r.bigNumber, '3');

      r = await run('video_thumbnail_maker', input([f], fields: {'at': '1.5'}));
      expect(argsOf(callNamed('thumbnail'))['atMs'], 1500);
      expect(r.imageBytes, isNotNull);
      expect(r.file!.path, endsWith('clip-thumbnail.jpg'));
    });

    test('output uniquified, never overwrites', () async {
      final existing = File('${outDir.path}/clip.mp4');
      await existing.writeAsBytes([1, 2, 3]);
      final f = await inputFile('clip.mov');
      final r = await run('mov_to_mp4', input([f]));
      expect(r.file!.path, endsWith('clip-2.mp4'));
      expect(await existing.readAsBytes(), [1, 2, 3]);
    });

    test('progress events forwarded to onProgress', () async {
      final f = await inputFile('clip.mp4');
      final seen = <double>[];
      await run('mov_to_mp4', input([f]), seen.add);
      expect(seen, contains(0.5));
      expect(seen.last, 1.0);
    });
  });

  group('errors', () {
    test('PlatformException becomes ToolError, placeholder removed', () async {
      override = (call) => throw PlatformException(
        code: 'media_error',
        message: 'This phone has no HEVC encoder.',
      );
      final f = await inputFile('clip.mp4');
      await expectLater(
        run('convert_video_to_hevc', input([f])),
        toolError('no HEVC encoder'),
      );
      expect(await outDir.list().toList(), isEmpty);
    });

    test('cancelled code maps to plain message', () async {
      override = (call) =>
          throw PlatformException(code: 'cancelled', message: 'x');
      final f = await inputFile('clip.mp4');
      await expectLater(run('mov_to_mp4', input([f])), toolError('Stopped'));
    });
  });

  group('mp4_to_gif assembly', () {
    test('frames -> animated GIF capped at 640 wide', () async {
      final f = await inputFile('clip.mp4');
      final r = await run('mp4_to_gif', input([f], fields: {'fps': '10'}));
      final args = argsOf(callNamed('extractFrames'));
      expect(args['everyMs'], 100);
      expect(args['maxFrames'], 300);
      expect(r.file!.path, endsWith('clip.gif'));
      final gif = img.decodeGif(await r.file!.readAsBytes());
      expect(gif, isNotNull);
      expect(gif!.width, 640); // 800-wide frames capped
      expect(gif.height, 320);
      expect(gif.numFrames, 3);
      expect(r.bigLabel, contains('3 frames'));
    });

    test('fps garbage errors before channel', () async {
      final f = await inputFile('clip.mp4');
      await expectLater(
        run('mp4_to_gif', input([f], fields: {'fps': 'fast'})),
        toolError('plain number'),
      );
      await expectLater(
        run('mp4_to_gif', input([f], fields: {'fps': '60'})),
        toolError('between'),
      );
      expect(calls, isEmpty);
    });
  });
}
