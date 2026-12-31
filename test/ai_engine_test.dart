import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/ai_engine.dart';
import 'package:vorinkit/engines/engines_files.dart';

/// Fake ESRGAN: nearest-neighbour 4x of the tile input, so a correct
/// stitch must reproduce the nearest-neighbour upscale of the whole
/// image exactly (weighted average of identical overlap values).
AiModelOutput _nearestUpscale(Float32List input, List<int> shape) {
  final h = shape[2], w = shape[3];
  final ow = w * 4, oh = h * 4;
  final out = Float32List(3 * ow * oh);
  for (var c = 0; c < 3; c++) {
    for (var y = 0; y < oh; y++) {
      for (var x = 0; x < ow; x++) {
        out[c * ow * oh + y * ow + x] =
            input[c * w * h + (y ~/ 4) * w + x ~/ 4];
      }
    }
  }
  return AiModelOutput(out, [1, 3, oh, ow]);
}

img.Image _pattern(int w, int h, {bool alpha = false}) {
  final image = img.Image(width: w, height: h, numChannels: alpha ? 4 : 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgba(
        x,
        y,
        (x * 37 + y * 11) % 256,
        (x * 17 + y * 53) % 256,
        (x * 91 + y * 7) % 256,
        255,
      );
    }
  }
  return image;
}

AiEngine _engine(AiModelRunner runner, {AiModelPathResolver? resolver}) =>
    AiEngine(
      runner: runner,
      modelPathResolver: resolver ?? ((file) async => '/packs/ai/$file'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('pure preprocessing', () {
    test('u2netPreprocess: ImageNet-normalised NCHW of known pixels', () {
      final image = img.Image(width: 320, height: 320, numChannels: 3);
      img.fill(image, color: img.ColorRgb8(255, 0, 128));
      image.setPixelRgb(0, 0, 10, 20, 30);
      final t = u2netPreprocess(image);
      const plane = 320 * 320;
      expect(t.length, 3 * plane);
      // Pixel (0,0) = (10,20,30): (v/255 - mean) / std per channel.
      expect(t[0], closeTo((10 / 255 - 0.485) / 0.229, 1e-6));
      expect(t[plane], closeTo((20 / 255 - 0.456) / 0.224, 1e-6));
      expect(t[2 * plane], closeTo((30 / 255 - 0.406) / 0.225, 1e-6));
      // Solid fill elsewhere: (255,0,128).
      expect(t[1], closeTo((1.0 - 0.485) / 0.229, 1e-6));
      expect(t[plane + 1], closeTo((0.0 - 0.456) / 0.224, 1e-6));
      expect(t[2 * plane + 1], closeTo((128 / 255 - 0.406) / 0.225, 1e-6));
    });

    test('u2netPreprocess: small solid image resizes to same values', () {
      final image = img.Image(width: 4, height: 2, numChannels: 4);
      img.fill(image, color: img.ColorRgba8(0, 255, 0, 40));
      final t = u2netPreprocess(image);
      const plane = 320 * 320;
      expect(t[0], closeTo((0.0 - 0.485) / 0.229, 1e-6));
      expect(t[plane + plane - 1], closeTo((1.0 - 0.456) / 0.224, 1e-6));
    });

    test('esrganPreprocess: RGB 0..1 NCHW', () {
      final tile = img.Image(width: 2, height: 1, numChannels: 3);
      tile.setPixelRgb(0, 0, 255, 128, 0);
      tile.setPixelRgb(1, 0, 0, 64, 255);
      final t = esrganPreprocess(tile);
      expect(t, hasLength(6));
      expect(t[0], 1.0);
      expect(t[1], 0.0);
      expect(t[2], closeTo(128 / 255, 1e-7));
      expect(t[3], closeTo(64 / 255, 1e-7));
      expect(t[4], 0.0);
      expect(t[5], 1.0);
    });

    test('esrganClampOutput clamps and zeroes non-finite', () {
      final out = esrganClampOutput(
        Float32List.fromList([-1, 0.5, 2, double.nan, double.infinity]),
      );
      expect(out, [0.0, 0.5, 1.0, 0.0, 0.0]);
    });

    test('maskNormalize min-max, constant and NaN handling', () {
      expect(maskNormalize(Float32List.fromList([2, 4, 6])), [0.0, 0.5, 1.0]);
      // Constant mask: no range, values clamped as-is (not erased).
      final constant = maskNormalize(Float32List.fromList([0.9, 0.9]));
      expect(constant[0], closeTo(0.9, 1e-6));
      expect(constant[1], closeTo(0.9, 1e-6));
      expect(maskNormalize(Float32List.fromList([double.nan, 1, 3])), [
        0.0,
        0.0,
        1.0,
      ]);
    });

    test('resizeMaskBilinear identity and known interpolation', () {
      final mask = Float32List.fromList([0, 1, 1, 0]); // 2x2
      expect(resizeMaskBilinear(mask, 2, 2, 2, 2), mask);
      final up = resizeMaskBilinear(mask, 2, 2, 4, 4);
      // Corners clamp to source corners; centre is the average-ish.
      expect(up[0], 0.0);
      expect(up[3], 1.0);
      expect(up[12], 1.0);
      expect(up[15], 0.0);
      expect(up[5], closeTo(0.375, 1e-6));
      expect(up[6], closeTo(0.625, 1e-6));
    });

    test('featherMask keeps a constant mask constant', () {
      final mask = Float32List.fromList(List.filled(9, 0.4));
      for (final v in featherMask(mask, 3, 3)) {
        expect(v, closeTo(0.4, 1e-6));
      }
    });
  });

  group('tiling and stitching', () {
    test('tileGrid covers the image with exact 16px overlaps', () {
      final tiles = tileGrid(500, 400);
      final covered = List.filled(500 * 400, false);
      for (final t in tiles) {
        for (var y = t.y; y < t.y + t.height; y++) {
          for (var x = t.x; x < t.x + t.width; x++) {
            covered[y * 500 + x] = true;
          }
        }
      }
      expect(covered.every((c) => c), isTrue);
      final xs = tiles.where((t) => t.y == 0).toList();
      expect(xs.map((t) => t.x), [0, 176, 352]);
      expect(xs.map((t) => t.width), [192, 192, 148]);
      // Neighbour overlap is exactly the tile overlap.
      expect(xs[0].x + xs[0].width - xs[1].x, kAiTileOverlap);
      expect(xs[1].x + xs[1].width - xs[2].x, kAiTileOverlap);
    });

    test('tileGrid edge cases', () {
      expect(tileGrid(100, 50), [const AiTile(0, 0, 100, 50)]);
      expect(tileGrid(192, 192), [const AiTile(0, 0, 192, 192)]);
      expect(tileGrid(193, 10), [
        const AiTile(0, 0, 192, 10),
        const AiTile(176, 0, 17, 10),
      ]);
    });

    test('tileAxisWeight ramps complement to 1 across an overlap', () {
      // Output-space: tile A [0,768), tile B starts at 704, overlap 64.
      for (var j = 0; j < 64; j++) {
        final a = tileAxisWeight(
          index: 704 + j,
          length: 768,
          origin: 0,
          total: 1408,
          overlap: 64,
        );
        final b = tileAxisWeight(
          index: j,
          length: 704,
          origin: 704,
          total: 1408,
          overlap: 64,
        );
        expect(a + b, closeTo(1.0, 1e-9), reason: 'overlap px $j');
      }
      // Image edges are full weight.
      expect(
        tileAxisWeight(
          index: 0,
          length: 768,
          origin: 0,
          total: 1408,
          overlap: 64,
        ),
        1.0,
      );
      expect(
        tileAxisWeight(
          index: 703,
          length: 704,
          origin: 704,
          total: 1408,
          overlap: 64,
        ),
        1.0,
      );
    });

    test('stitch identity with nearest-upscale tile outputs', () {
      const w = 37, h = 29;
      final src = _pattern(w, h);
      final tiles = tileGrid(w, h, tileSize: 16, overlap: 4);
      final outputs = [
        for (final t in tiles)
          _nearestUpscale(
            esrganPreprocess(
              img.copyCrop(
                src,
                x: t.x,
                y: t.y,
                width: t.width,
                height: t.height,
              ),
            ),
            [1, 3, t.height, t.width],
          ).data,
      ];
      final out = stitchUpscaledTiles(
        width: w,
        height: h,
        tiles: tiles,
        outputs: outputs,
        overlap: 4,
      );
      expect(out.width, w * 4);
      expect(out.height, h * 4);
      var mismatches = 0;
      for (var y = 0; y < out.height; y++) {
        for (var x = 0; x < out.width; x++) {
          final p = out.getPixel(x, y);
          final s = src.getPixel(x ~/ 4, y ~/ 4);
          if (p.r != s.r || p.g != s.g || p.b != s.b) mismatches++;
        }
      }
      expect(mismatches, 0);
    });
  });

  group('engine with mock inference', () {
    test('removeBackground composites mask into alpha', () async {
      final calls = <(String, String, List<int>)>[];
      final engine = _engine(({
        required modelPath,
        required inputName,
        required input,
        required shape,
      }) async {
        calls.add((modelPath, inputName, shape));
        expect(input.length, 3 * 320 * 320);
        // Left half background (0), right half subject (1).
        final mask = Float32List(320 * 320);
        for (var y = 0; y < 320; y++) {
          for (var x = 160; x < 320; x++) {
            mask[y * 320 + x] = 1;
          }
        }
        return AiModelOutput(mask, const [1, 1, 320, 320]);
      });
      final src = img.Image(width: 8, height: 4, numChannels: 4);
      img.fill(src, color: img.ColorRgba8(200, 100, 50, 128));
      final progress = <double>[];
      final result = await engine.removeBackground(
        src,
        onProgress: progress.add,
      );
      expect(calls, hasLength(1));
      expect(calls.single.$1, '/packs/ai/u2netp.onnx');
      expect(calls.single.$2, 'input.1');
      expect(calls.single.$3, [1, 3, 320, 320]);
      expect(result.width, 8);
      expect(result.height, 4);
      final out = img.decodePng(result.pngBytes)!;
      // alpha = mask * sourceAlpha (128): left 0, right 128.
      expect(out.getPixel(0, 0).a, 0);
      expect(out.getPixel(3, 0).a, 0);
      expect(out.getPixel(4, 0).a, 128);
      expect(out.getPixel(7, 3).a, 128);
      expect(out.getPixel(7, 3).r, 200);
      expect(progress.last, greaterThan(0.9));
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
      }
    });

    test(
      'upscale stitches tiles into nearest identity, per-tile progress',
      () async {
        var calls = 0;
        final shapes = <List<int>>[];
        final engine = _engine(({
          required modelPath,
          required inputName,
          required input,
          required shape,
        }) async {
          calls++;
          shapes.add(shape);
          expect(modelPath, '/packs/ai/realesr-general-x4v3.onnx');
          expect(inputName, 'input');
          return _nearestUpscale(input, shape);
        });
        final src = _pattern(200, 180);
        final progress = <double>[];
        final result = await engine.upscale(src, onProgress: progress.add);
        // 200 wide -> tiles 192 + 24; 180 tall -> one row.
        expect(calls, 2);
        expect(shapes, [
          [1, 3, 180, 192],
          [1, 3, 180, 24],
        ]);
        expect(result.width, 800);
        expect(result.height, 720);
        final out = img.decodePng(result.pngBytes)!;
        var mismatches = 0;
        for (var y = 0; y < out.height; y++) {
          for (var x = 0; x < out.width; x++) {
            final p = out.getPixel(x, y);
            final s = src.getPixel(x ~/ 4, y ~/ 4);
            if (p.r != s.r || p.g != s.g || p.b != s.b) mismatches++;
          }
        }
        expect(mismatches, 0);
        expect(result.note, contains('800x720'));
        expect(progress.length, greaterThan(calls));
      },
    );

    test('upscale resizes alpha separately and notes it', () async {
      final engine = _engine(
        ({
          required modelPath,
          required inputName,
          required input,
          required shape,
        }) async => _nearestUpscale(input, shape),
      );
      final src = img.Image(width: 2, height: 1, numChannels: 4);
      src.setPixelRgba(0, 0, 255, 0, 0, 0);
      src.setPixelRgba(1, 0, 0, 0, 255, 255);
      final result = await engine.upscale(src);
      expect(result.note, contains('Transparency was resized separately'));
      final out = img.decodePng(result.pngBytes)!;
      expect(out.width, 8);
      expect(out.getPixel(0, 0).a, lessThan(out.getPixel(7, 0).a));
      expect(out.getPixel(7, 0).a, 255);
    });

    test('upscale cancellation between tiles', () async {
      var calls = 0;
      var cancelled = false;
      final engine = _engine(({
        required modelPath,
        required inputName,
        required input,
        required shape,
      }) async {
        calls++;
        cancelled = true; // user taps stop during the first tile
        return _nearestUpscale(input, shape);
      });
      await expectLater(
        engine.upscale(_pattern(400, 100), isCancelled: () => cancelled),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            contains('Stopped'),
          ),
        ),
      );
      expect(calls, 1);
    });

    test('native ai_error surfaces as plain ToolError', () async {
      final engine = _engine(({
        required modelPath,
        required inputName,
        required input,
        required shape,
      }) async {
        throw PlatformException(
          code: 'ai_error',
          message: 'The AI model file is damaged. Download the AI pack again.',
        );
      });
      await expectLater(
        engine.removeBackground(_pattern(4, 4)),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            contains('damaged'),
          ),
        ),
      );
    });

    test('unexpected model output is an honest error', () async {
      final engine = _engine(
        ({
          required modelPath,
          required inputName,
          required input,
          required shape,
        }) async => AiModelOutput(Float32List(10), const [1, 1, 320, 320]),
      );
      await expectLater(
        engine.removeBackground(_pattern(4, 4)),
        throwsA(isA<ToolError>()),
      );
    });
  });

  group('pack resolution and caps', () {
    test('missing pack gives the exact download message', () async {
      final tmp = await Directory.systemTemp.createTemp('vk_ai_missing');
      addTearDown(() => tmp.delete(recursive: true));
      await expectLater(
        resolveAiModelPath(kU2NetModelFile, supportDir: tmp),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            kAiPackMissingMessage,
          ),
        ),
      );
      // Registry entry without the model file is still missing.
      final packs = Directory('${tmp.path}/packs')..createSync();
      File('${packs.path}/installed.json').writeAsStringSync(
        jsonEncode({
          'packs': [
            {
              'id': 'ai',
              'version': '1.0.0',
              'size': 1,
              'installedAt': '2026-01-01T00:00:00Z',
              'sha256': '',
            },
          ],
        }),
      );
      await expectLater(
        resolveAiModelPath(kEsrganModelFile, supportDir: tmp),
        throwsA(isA<ToolError>()),
      );
      // Installed entry + model file resolves to packs/ai/<file>.
      final aiDir = Directory('${packs.path}/ai')..createSync();
      File('${aiDir.path}/$kEsrganModelFile').writeAsBytesSync([1, 2, 3]);
      expect(
        await resolveAiModelPath(kEsrganModelFile, supportDir: tmp),
        '${aiDir.path}/$kEsrganModelFile',
      );
    });

    test('engine with empty support dir reports missing pack', () async {
      final tmp = await Directory.systemTemp.createTemp('vk_ai_engine');
      addTearDown(() => tmp.delete(recursive: true));
      final engine = _engine(
        ({
          required modelPath,
          required inputName,
          required input,
          required shape,
        }) => throw StateError('runner must not be called'),
        resolver: (file) => resolveAiModelPath(file, supportDir: tmp),
      );
      await expectLater(
        engine.upscale(_pattern(8, 8)),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            kAiPackMissingMessage,
          ),
        ),
      );
    });

    test('upscale caps name the limit and fail before inference', () async {
      final engine = _engine(
        ({
          required modelPath,
          required inputName,
          required input,
          required shape,
        }) => throw StateError('runner must not be called'),
        resolver: (file) => throw StateError('resolver must not be called'),
      );
      // Side cap: 2049 * 4 = 8196 > 8192.
      await expectLater(
        engine.upscale(img.Image(width: 2049, height: 10, numChannels: 3)),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            allOf(contains('8192'), contains('2049x10')),
          ),
        ),
      );
      // Pixel cap: 2048x2048 -> 8192x8192 = 67.1 MP > 64 MP.
      await expectLater(
        engine.upscale(img.Image(width: 2048, height: 2048, numChannels: 3)),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            contains('64 megapixels'),
          ),
        ),
      );
    });

    test('removeBackground rejects over 50 MP', () async {
      final engine = _engine(
        ({
          required modelPath,
          required inputName,
          required input,
          required shape,
        }) => throw StateError('runner must not be called'),
      );
      await expectLater(
        engine.removeBackground(
          img.Image(width: 10001, height: 5000, numChannels: 1),
        ),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            contains('50 megapixels'),
          ),
        ),
      );
    });
  });

  group('handler wiring', () {
    test('both AI handlers report the missing pack honestly', () async {
      final tmp = await Directory.systemTemp.createTemp('vk_ai_handler');
      addTearDown(() => tmp.delete(recursive: true));
      // Point path_provider at an empty support dir (no AI pack).
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => tmp.path);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final png = File('${tmp.path}/photo.png')
        ..writeAsBytesSync(img.encodePng(_pattern(8, 8)));
      for (final id in [
        'remove_image_background_ai_pack',
        'upscale_image_ai_pack',
      ]) {
        await expectLater(
          fileHandlers()[id]!(ToolInput(files: [png], outDir: tmp), (_) {}),
          throwsA(
            isA<ToolError>().having(
              (e) => e.message,
              'message',
              kAiPackMissingMessage,
            ),
          ),
          reason: id,
        );
      }
    });
  });
}
