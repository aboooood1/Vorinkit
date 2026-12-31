// On-device AI image engine (AI pack): background removal (U2Net-p) and
// 4x upscaling (Real-ESRGAN general-x4v3). All preprocessing, tiling,
// stitching and compositing happen here in Dart; only the raw model
// inference crosses to the native side.
//
// Native inference contract (implemented by the Android lane):
//   MethodChannel 'vorinkit/ai', method 'runModel', arguments
//     {modelPath: String, inputName: String, input: Float32List,
//      shape: List<int>}
//   returns {data: Float32List, shape: List<int>} for the FIRST model
//   output only. Failures come back as PlatformException code
//   'ai_error' with a plain-language message, surfaced as [ToolError].
//
// Models live in the downloaded AI pack: <app support>/packs/ai/
//   u2netp.onnx               input 'input.1' [1,3,320,320], first of 7
//                             outputs is the fused mask [1,1,320,320]
//   realesr-general-x4v3.onnx input 'input' [1,3,H,W] RGB 0..1,
//                             output [1,3,4H,4W], clamp 0..1
//
// Preprocessing matches the verified reference pipeline: U2Net input is
// the image resized bilinear to 320x320, divided by 255, then ImageNet
// mean/std normalised in NCHW order; the mask is min-max normalised,
// resized bilinear back to the original size, and multiplied into the
// source alpha. ESRGAN tiles are RGB 0..1 NCHW.
//
// Honest limits: background removal accepts up to 50 MP. Upscale output
// is capped at 8192 px per side and 64 MP total (so inputs up to
// 2048 px per side / ~4 MP); bigger inputs get a plain error naming
// the cap instead of a silent downscale. Transparency is not run
// through the model: the alpha channel is resized separately and the
// result note says so. Animated inputs use the first frame only, and
// the note says so. Nothing is uploaded; models run on the phone.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../core/pack_manager.dart';
import '../core/types.dart';

/// Pack id in installed.json / `packs/<id>/` for the AI models.
const String kAiPackId = 'ai';

/// Shown whenever the AI pack (or the needed model file) is missing.
const String kAiPackMissingMessage =
    'Download the AI pack first (9.4 MB) from Packs.';

const String kU2NetModelFile = 'u2netp.onnx';
const String kU2NetInputName = 'input.1';
const int kU2NetSize = 320;

const String kEsrganModelFile = 'realesr-general-x4v3.onnx';
const String kEsrganInputName = 'input';
const int kEsrganScale = 4;

/// ESRGAN tiling: 192 px tiles, 16 px overlap, linear-ramp blend.
const int kAiTileSize = 192;
const int kAiTileOverlap = 16;

/// Background-removal input ceiling (matches the other image tools).
const int kAiMaxInputPixels = 50000000; // 50 MP

/// Upscale output ceilings: 8192 px per side, 64 MP total.
const int kAiMaxOutputSide = 8192;
const int kAiMaxOutputPixels = 64000000; // 64 MP

/// One raw model output tensor (first output only, per the contract).
class AiModelOutput {
  final Float32List data;
  final List<int> shape;
  const AiModelOutput(this.data, this.shape);
}

/// Injectable inference runner so tests can substitute a fake model.
/// The default is [channelAiModelRunner].
typedef AiModelRunner = Future<AiModelOutput> Function({
  required String modelPath,
  required String inputName,
  required Float32List input,
  required List<int> shape,
});

/// Injectable model-path resolver so tests can point at a temp pack.
typedef AiModelPathResolver = Future<String> Function(String fileName);

const MethodChannel _aiChannel = MethodChannel('vorinkit/ai');

/// Default runner: the native 'vorinkit/ai' channel. Every native
/// failure becomes a plain-language [ToolError].
Future<AiModelOutput> channelAiModelRunner({
  required String modelPath,
  required String inputName,
  required Float32List input,
  required List<int> shape,
}) async {
  final Object? res;
  try {
    res = await _aiChannel.invokeMethod<dynamic>('runModel', {
      'modelPath': modelPath,
      'inputName': inputName,
      'input': input,
      'shape': shape,
    });
  } on MissingPluginException {
    throw const ToolError(
      'The AI engine is not available in this build of the app, '
      'so this tool cannot run yet. Nothing was changed.',
    );
  } on PlatformException catch (e) {
    final msg = (e.message ?? '').trim();
    throw ToolError(
      msg.isEmpty
          ? 'The AI engine could not run that model on this phone.'
          : msg,
    );
  }
  if (res is! Map) {
    throw const ToolError(
      'The AI engine returned an unexpected result, so nothing was saved.',
    );
  }
  final rawData = res['data'];
  final Float32List data;
  if (rawData is Float32List) {
    data = rawData;
  } else if (rawData is List) {
    data = Float32List.fromList([
      for (final v in rawData) v is num ? v.toDouble() : double.nan,
    ]);
  } else {
    throw const ToolError(
      'The AI engine returned an unexpected result, so nothing was saved.',
    );
  }
  final rawShape = res['shape'];
  final outShape = <int>[
    if (rawShape is List)
      for (final v in rawShape) v is num ? v.toInt() : -1,
  ];
  return AiModelOutput(data, outShape);
}

/// Resolve a model file inside the installed AI pack
/// (`<app support>/packs/ai/<fileName>`), checking installed.json via
/// [PackManager]. Throws [ToolError] with [kAiPackMissingMessage] when
/// the pack is not installed or the model file is missing/empty.
/// [supportDir] is for tests; production uses the platform directory.
Future<String> resolveAiModelPath(
  String fileName, {
  Directory? supportDir,
}) async {
  if (fileName.isEmpty ||
      fileName.contains('/') ||
      fileName.contains('\\') ||
      fileName.contains('..')) {
    throw ArgumentError.value(fileName, 'fileName', 'Not a plain file name');
  }
  final pm = supportDir != null
      ? PackManager(supportDir: supportDir)
      : await PackManager.create();
  final InstalledPack? installed;
  try {
    installed = await pm.installedPack(kAiPackId);
  } on PackException catch (e) {
    throw ToolError(
      '$kAiPackMissingMessage '
      '(The installed-packs record could not be read: ${e.message})',
    );
  }
  final file = File('${pm.packDir(kAiPackId).path}/$fileName');
  if (installed == null || !await file.exists() || await file.length() == 0) {
    throw const ToolError(kAiPackMissingMessage);
  }
  return file.path;
}

/// Encoded PNG result of an AI image operation.
class AiImageResult {
  final Uint8List pngBytes;
  final int width;
  final int height;

  /// Plain-language honest note (alpha handling, first frame, ...).
  final String? note;
  const AiImageResult({
    required this.pngBytes,
    required this.width,
    required this.height,
    this.note,
  });
}

// ---------------------------------------------------------------------------
// Pure preprocessing / postprocessing (exported for tests)
// ---------------------------------------------------------------------------

const List<double> _imagenetMean = [0.485, 0.456, 0.406];
const List<double> _imagenetStd = [0.229, 0.224, 0.225];

/// U2Net input tensor: resize bilinear to 320x320, /255, ImageNet
/// mean/std, NCHW float32 [1,3,320,320]. Alpha is dropped (RGB only),
/// matching the reference pipeline.
Float32List u2netPreprocess(img.Image image) {
  final rgb = image.convert(
    format: img.Format.uint8,
    numChannels: 3,
    noAnimation: true,
  );
  final resized = img.copyResize(
    rgb,
    width: kU2NetSize,
    height: kU2NetSize,
    interpolation: img.Interpolation.linear,
  );
  const plane = kU2NetSize * kU2NetSize;
  final out = Float32List(3 * plane);
  var i = 0;
  for (final p in resized) {
    out[i] = (p.r / 255.0 - _imagenetMean[0]) / _imagenetStd[0];
    out[plane + i] = (p.g / 255.0 - _imagenetMean[1]) / _imagenetStd[1];
    out[2 * plane + i] = (p.b / 255.0 - _imagenetMean[2]) / _imagenetStd[2];
    i++;
  }
  return out;
}

/// Min-max normalise a raw mask to 0..1. Non-finite values count as 0.
/// A (near-)constant mask has no range to stretch, so its values are
/// clamped to 0..1 as-is instead of dividing by ~0.
Float32List maskNormalize(Float32List raw) {
  var lo = double.infinity;
  var hi = double.negativeInfinity;
  for (final v in raw) {
    if (!v.isFinite) continue;
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  final out = Float32List(raw.length);
  if (!lo.isFinite || hi - lo < 1e-12) {
    for (var i = 0; i < raw.length; i++) {
      final v = raw[i];
      out[i] = v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 0.0;
    }
    return out;
  }
  final range = hi - lo;
  for (var i = 0; i < raw.length; i++) {
    final v = raw[i];
    out[i] = v.isFinite ? ((v - lo) / range).clamp(0.0, 1.0).toDouble() : 0.0;
  }
  return out;
}

/// Bilinear resize of a single-channel float mask (half-pixel centres,
/// like PIL/torchvision). Same size returns a copy.
Float32List resizeMaskBilinear(
  Float32List mask,
  int srcWidth,
  int srcHeight,
  int dstWidth,
  int dstHeight,
) {
  if (mask.length != srcWidth * srcHeight) {
    throw ArgumentError(
      'Mask has ${mask.length} values for ${srcWidth}x$srcHeight',
    );
  }
  final out = Float32List(dstWidth * dstHeight);
  if (srcWidth == dstWidth && srcHeight == dstHeight) {
    out.setAll(0, mask);
    return out;
  }
  final scaleX = srcWidth / dstWidth;
  final scaleY = srcHeight / dstHeight;
  for (var y = 0; y < dstHeight; y++) {
    final srcY = ((y + 0.5) * scaleY - 0.5).clamp(0.0, srcHeight - 1.0);
    final y0 = srcY.floor();
    final y1 = math.min(y0 + 1, srcHeight - 1);
    final fy = srcY - y0;
    for (var x = 0; x < dstWidth; x++) {
      final srcX = ((x + 0.5) * scaleX - 0.5).clamp(0.0, srcWidth - 1.0);
      final x0 = srcX.floor();
      final x1 = math.min(x0 + 1, srcWidth - 1);
      final fx = srcX - x0;
      final top =
          mask[y0 * srcWidth + x0] * (1 - fx) + mask[y0 * srcWidth + x1] * fx;
      final bottom =
          mask[y1 * srcWidth + x0] * (1 - fx) + mask[y1 * srcWidth + x1] * fx;
      out[y * dstWidth + x] = top * (1 - fy) + bottom * fy;
    }
  }
  return out;
}

/// One light 3x3 box-blur pass over a mask (optional edge feathering).
Float32List featherMask(Float32List mask, int width, int height) {
  if (mask.length != width * height) {
    throw ArgumentError('Mask has ${mask.length} values for ${width}x$height');
  }
  final out = Float32List(mask.length);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var sum = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = (y + dy).clamp(0, height - 1);
        for (var dx = -1; dx <= 1; dx++) {
          final xx = (x + dx).clamp(0, width - 1);
          sum += mask[yy * width + xx];
        }
      }
      out[y * width + x] = sum / 9.0;
    }
  }
  return out;
}

/// Composite a 0..1 [mask] (same size as [source]) into the alpha
/// channel: alpha = mask * sourceAlpha. Returns a new RGBA uint8 image
/// with metadata stripped; [source] is not modified.
img.Image compositeMask(img.Image source, Float32List mask) {
  if (mask.length != source.width * source.height) {
    throw ArgumentError(
      'Mask has ${mask.length} values for '
      '${source.width}x${source.height}',
    );
  }
  final single = source.numFrames > 1
      ? source.clone(noAnimation: true)
      : source;
  final out = single.convert(
    format: img.Format.uint8,
    numChannels: 4,
    noAnimation: true,
  );
  var i = 0;
  for (final p in out) {
    final m = mask[i++];
    final a = m.isFinite ? (m.clamp(0.0, 1.0) * p.a).round() : 0;
    p.a = a.clamp(0, 255);
  }
  return _stripMeta(out);
}

/// ESRGAN tile input tensor: RGB 0..1, NCHW float32 [1,3,H,W].
/// Alpha is dropped here; it is resized separately (see [AiEngine]).
Float32List esrganPreprocess(img.Image tile) {
  final rgb = tile.convert(
    format: img.Format.uint8,
    numChannels: 3,
    noAnimation: true,
  );
  final plane = rgb.width * rgb.height;
  final out = Float32List(3 * plane);
  var i = 0;
  for (final p in rgb) {
    out[i] = p.r / 255.0;
    out[plane + i] = p.g / 255.0;
    out[2 * plane + i] = p.b / 255.0;
    i++;
  }
  return out;
}

/// Clamp an ESRGAN output tensor to 0..1 (non-finite becomes 0).
Float32List esrganClampOutput(Float32List raw) {
  final out = Float32List(raw.length);
  for (var i = 0; i < raw.length; i++) {
    final v = raw[i];
    out[i] = v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 0.0;
  }
  return out;
}

/// One input tile rectangle for tiled upscaling.
class AiTile {
  final int x;
  final int y;
  final int width;
  final int height;
  const AiTile(this.x, this.y, this.width, this.height);

  @override
  bool operator ==(Object other) =>
      other is AiTile &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'AiTile($x,$y ${width}x$height)';
}

/// Tile origins for one axis: step [tileSize]-[overlap], last tile
/// truncated at the image edge. Covers [length] fully; neighbouring
/// tiles overlap by exactly [overlap] (except a single-tile axis).
List<(int origin, int size)> _tileAxis(int length, int tileSize, int overlap) {
  final step = tileSize - overlap;
  final out = <(int, int)>[];
  for (var origin = 0; ; origin += step) {
    out.add((origin, math.min(tileSize, length - origin)));
    if (origin + tileSize >= length) break;
  }
  return out;
}

/// Row-major tile grid covering a [width]x[height] image.
List<AiTile> tileGrid(
  int width,
  int height, {
  int tileSize = kAiTileSize,
  int overlap = kAiTileOverlap,
}) {
  if (width <= 0 || height <= 0) {
    throw ArgumentError('Image size must be positive: ${width}x$height');
  }
  if (tileSize <= 0 || overlap < 0 || overlap >= tileSize) {
    throw ArgumentError('Bad tile size $tileSize / overlap $overlap');
  }
  return [
    for (final (y, h) in _tileAxis(height, tileSize, overlap))
      for (final (x, w) in _tileAxis(width, tileSize, overlap))
        AiTile(x, y, w, h),
  ];
}

/// Linear-ramp blend weight along one axis, in output pixels: ramps
/// 0->1 over the first [overlap] px when the tile does not start at
/// the image edge, and 1->0 over the last [overlap] px when it does
/// not end at the image edge. Two neighbouring tiles' weights sum to
/// 1 across their shared overlap.
double tileAxisWeight({
  required int index,
  required int length,
  required int origin,
  required int total,
  required int overlap,
}) {
  if (overlap <= 0) return 1.0;
  var w = 1.0;
  if (origin > 0) w = math.min(w, (index + 0.5) / overlap);
  if (origin + length < total) {
    w = math.min(w, (length - index - 0.5) / overlap);
  }
  return w.clamp(0.0, 1.0).toDouble();
}

/// Incremental weighted stitcher for upscaled tiles. Tiles must be
/// added row-major (the [tileGrid] order). Only one tile-row band of
/// float accumulators is kept, so a 64 MP output does not need a
/// full-size float buffer; finished rows are written into the uint8
/// output image as the band advances.
class AiTileStitcher {
  /// Input image size; output is [scale]x this.
  final int width;
  final int height;
  final int scale;
  final int overlap;

  /// Already-resized single-channel alpha at output size, or null for
  /// an opaque RGB output.
  final img.Image? alphaImage;

  final img.Image _out;
  Float32List _acc = Float32List(0); // RGB accumulators, band rows
  Float32List _wsum = Float32List(0); // weight sums, band rows
  int _bandTop = 0; // output y of band row 0
  int _bandCapacity = 0; // band rows allocated
  int _lastTileY = -1;
  bool _finished = false;

  AiTileStitcher({
    required this.width,
    required this.height,
    this.scale = kEsrganScale,
    this.overlap = kAiTileOverlap,
    this.alphaImage,
  }) : _out = img.Image(
         width: width * scale,
         height: height * scale,
         numChannels: alphaImage != null ? 4 : 3,
       ) {
    if (alphaImage != null &&
        (alphaImage!.width != _out.width ||
            alphaImage!.height != _out.height)) {
      throw ArgumentError(
        'Alpha image is ${alphaImage!.width}x${alphaImage!.height}, '
        'output is ${_out.width}x${_out.height}',
      );
    }
  }

  int get outWidth => _out.width;
  int get outHeight => _out.height;

  /// Add one tile's model output ([1,3,scale*h,scale*w] NCHW floats).
  void addTile(AiTile tile, Float32List data) {
    if (_finished) throw StateError('Stitcher already finished');
    if (tile.y < _lastTileY) {
      throw ArgumentError('Tiles must be added row-major: $tile');
    }
    final tw = tile.width * scale;
    final th = tile.height * scale;
    if (data.length != 3 * tw * th) {
      throw ArgumentError(
        'Tile output has ${data.length} values, expected ${3 * tw * th} '
        'for $tile at ${scale}x',
      );
    }
    final outX = tile.x * scale;
    final outY = tile.y * scale;
    final overlapOut = overlap * scale;
    _ensureBand(outY, th);
    final bandRow0 = outY - _bandTop;
    final wx = Float32List(tw);
    for (var x = 0; x < tw; x++) {
      wx[x] = tileAxisWeight(
        index: x,
        length: tw,
        origin: outX,
        total: outWidth,
        overlap: overlapOut,
      );
    }
    final plane = tw * th;
    for (var y = 0; y < th; y++) {
      final wy = tileAxisWeight(
        index: y,
        length: th,
        origin: outY,
        total: outHeight,
        overlap: overlapOut,
      );
      if (wy <= 0) continue;
      final accRow = ((bandRow0 + y) * outWidth + outX) * 3;
      final wRow = (bandRow0 + y) * outWidth + outX;
      final srcRow = y * tw;
      for (var x = 0; x < tw; x++) {
        final w = wx[x] * wy;
        if (w <= 0) continue;
        final s = srcRow + x;
        final a = accRow + x * 3;
        final r = data[s];
        final g = data[plane + s];
        final b = data[2 * plane + s];
        _acc[a] += w * (r.isFinite ? r : 0.0);
        _acc[a + 1] += w * (g.isFinite ? g : 0.0);
        _acc[a + 2] += w * (b.isFinite ? b : 0.0);
        _wsum[wRow + x] += w;
      }
    }
    _lastTileY = tile.y;
  }

  /// Flush all rows and return the stitched image.
  img.Image finish() {
    if (!_finished) {
      if (_bandCapacity > 0) _flushTo(outHeight);
      _finished = true;
    }
    return _stripMeta(_out);
  }

  void _ensureBand(int outY, int tileOutHeight) {
    if (_bandCapacity == 0) {
      _bandTop = outY;
      _bandCapacity = math.max(tileOutHeight, kAiTileSize * scale);
      _acc = Float32List(outWidth * _bandCapacity * 3);
      _wsum = Float32List(outWidth * _bandCapacity);
      return;
    }
    if (outY > _bandTop) _flushTo(outY);
    final needed = outY + tileOutHeight - _bandTop;
    if (needed > _bandCapacity) {
      final keptRows = math.min(_bandCapacity, outHeight - _bandTop);
      final newAcc = Float32List(outWidth * needed * 3);
      final newWsum = Float32List(outWidth * needed);
      newAcc.setRange(0, outWidth * keptRows * 3, _acc);
      newWsum.setRange(0, outWidth * keptRows, _wsum);
      _acc = newAcc;
      _wsum = newWsum;
      _bandCapacity = needed;
    }
  }

  /// Write band rows above [flushToY] into the output, then shift the
  /// remaining band rows up and zero the tail.
  void _flushTo(int flushToY) {
    final target = math.min(flushToY, outHeight);
    final rows = target - _bandTop;
    if (rows <= 0) return;
    for (var y = 0; y < rows; y++) {
      final outY = _bandTop + y;
      final accRow = y * outWidth * 3;
      final wRow = y * outWidth;
      for (var x = 0; x < outWidth; x++) {
        final w = _wsum[wRow + x];
        final a = accRow + x * 3;
        int chan(double v) =>
            w > 0 ? ((v / w).clamp(0.0, 1.0) * 255).round() : 0;
        final alpha = alphaImage?.getPixel(x, outY).r.toInt() ?? 255;
        _out.setPixelRgba(
          x,
          outY,
          chan(_acc[a]),
          chan(_acc[a + 1]),
          chan(_acc[a + 2]),
          alpha,
        );
      }
    }
    final keptRows = _bandCapacity - rows;
    if (keptRows > 0) {
      _acc.setRange(0, outWidth * keptRows * 3, _acc, outWidth * rows * 3);
      _wsum.setRange(0, outWidth * keptRows, _wsum, outWidth * rows);
    }
    final tailRows = keptRows > 0 ? keptRows : 0;
    _acc.fillRange(outWidth * tailRows * 3, _acc.length, 0);
    _wsum.fillRange(outWidth * tailRows, _wsum.length, 0);
    _bandTop = target;
  }
}

/// Stitch a complete set of tile outputs in one call (see
/// [AiTileStitcher] for the streaming version used by [AiEngine]).
img.Image stitchUpscaledTiles({
  required int width,
  required int height,
  required List<AiTile> tiles,
  required List<Float32List> outputs,
  int scale = kEsrganScale,
  int overlap = kAiTileOverlap,
  img.Image? alphaImage,
}) {
  if (tiles.length != outputs.length) {
    throw ArgumentError('${tiles.length} tiles but ${outputs.length} outputs');
  }
  final stitcher = AiTileStitcher(
    width: width,
    height: height,
    scale: scale,
    overlap: overlap,
    alphaImage: alphaImage,
  );
  for (var i = 0; i < tiles.length; i++) {
    stitcher.addTile(tiles[i], outputs[i]);
  }
  return stitcher.finish();
}

img.Image _stripMeta(img.Image image) {
  image.exif = img.ExifData();
  image.textData = null;
  image.iccProfile = null;
  return image;
}

// ---------------------------------------------------------------------------
// Engine
// ---------------------------------------------------------------------------

/// Background removal + 4x upscale over an injectable model runner.
class AiEngine {
  final AiModelRunner _runner;
  final AiModelPathResolver _resolveModel;

  AiEngine({
    this._runner = channelAiModelRunner,
    AiModelPathResolver? modelPathResolver,
  }) : _resolveModel = modelPathResolver ?? resolveAiModelPath;

  /// Remove the background of [source]; returns a transparent PNG at
  /// the original size. EXIF orientation is baked in first. Inputs
  /// over 50 MP are rejected with a plain [ToolError].
  Future<AiImageResult> removeBackground(
    img.Image source, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    bool feather = false,
  }) async {
    _checkInputPixels(source); // before copying/baking a huge image
    final (image, animated) = _prepare(source);
    onProgress?.call(0.05);
    final modelPath = await _resolveModel(kU2NetModelFile);
    _throwIfCancelled(isCancelled);
    final input = u2netPreprocess(image);
    onProgress?.call(0.15);
    final output = await _run(
      modelPath: modelPath,
      inputName: kU2NetInputName,
      input: input,
      shape: const [1, 3, kU2NetSize, kU2NetSize],
    );
    onProgress?.call(0.8);
    final (maskW, maskH) = _maskShape(output);
    var mask = maskNormalize(output.data);
    mask = resizeMaskBilinear(mask, maskW, maskH, image.width, image.height);
    if (feather) mask = featherMask(mask, image.width, image.height);
    final out = compositeMask(image, mask);
    final png = img.encodePng(out);
    onProgress?.call(0.98);
    return AiImageResult(
      pngBytes: png,
      width: out.width,
      height: out.height,
      note: animated
          ? 'Background removed on this phone. The image was animated, '
                'so only the first frame was used.'
          : 'Background removed on this phone. '
                'The result is a transparent PNG.',
    );
  }

  /// Upscale [source] 4x with the ESRGAN model, tiled at
  /// [kAiTileSize] px with [kAiTileOverlap] px overlap and a
  /// linear-ramp blend. Output is capped at [kAiMaxOutputSide] px per
  /// side and 64 MP; larger inputs throw a [ToolError] naming the cap.
  /// Transparency is resized separately, not modelled, and the result
  /// note says so when the source actually has transparent pixels.
  Future<AiImageResult> upscale(
    img.Image source, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    _checkUpscaleCaps(source); // before copying/baking a huge image
    final (image, animated) = _prepare(source);
    onProgress?.call(0.02);
    final modelPath = await _resolveModel(kEsrganModelFile);
    final tiles = tileGrid(image.width, image.height);
    final alpha = _resizedAlpha(image);
    final stitcher = AiTileStitcher(
      width: image.width,
      height: image.height,
      alphaImage: alpha,
    );
    for (var t = 0; t < tiles.length; t++) {
      _throwIfCancelled(isCancelled);
      final tile = tiles[t];
      final crop = img.copyCrop(
        image,
        x: tile.x,
        y: tile.y,
        width: tile.width,
        height: tile.height,
      );
      final output = await _run(
        modelPath: modelPath,
        inputName: kEsrganInputName,
        input: esrganPreprocess(crop),
        shape: [1, 3, tile.height, tile.width],
      );
      _checkTileOutput(output, tile);
      stitcher.addTile(tile, output.data);
      onProgress?.call(0.05 + 0.9 * (t + 1) / tiles.length);
    }
    final out = stitcher.finish();
    final png = img.encodePng(out);
    onProgress?.call(0.98);
    final notes = <String>[
      'Upscaled 4x on this phone to ${out.width}x${out.height}.',
      if (alpha != null)
        'Transparency was resized separately, not upscaled by the model.',
      if (animated) 'The image was animated, so only the first frame was used.',
    ];
    return AiImageResult(
      pngBytes: png,
      width: out.width,
      height: out.height,
      note: notes.join(' '),
    );
  }

  Future<AiImageResult> removeBackgroundBytes(
    Uint8List bytes, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    bool feather = false,
  }) => removeBackground(
    _decode(bytes),
    onProgress: onProgress,
    isCancelled: isCancelled,
    feather: feather,
  );

  Future<AiImageResult> upscaleBytes(
    Uint8List bytes, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) =>
      upscale(_decode(bytes), onProgress: onProgress, isCancelled: isCancelled);

  Future<AiImageResult> removeBackgroundFile(
    File file, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    bool feather = false,
  }) async => removeBackgroundBytes(
    await file.readAsBytes(),
    onProgress: onProgress,
    isCancelled: isCancelled,
    feather: feather,
  );

  Future<AiImageResult> upscaleFile(
    File file, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async => upscaleBytes(
    await file.readAsBytes(),
    onProgress: onProgress,
    isCancelled: isCancelled,
  );

  // -- internals ------------------------------------------------------------

  /// First frame only + EXIF orientation baked in. Returns the image
  /// and whether the source was animated.
  (img.Image, bool) _prepare(img.Image source) {
    final animated = source.numFrames > 1;
    final single = animated ? source.clone(noAnimation: true) : source;
    return (img.bakeOrientation(single), animated);
  }

  img.Image _decode(Uint8List bytes) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) {
      throw const ToolError(
        'Could not read that image. It may be damaged or in a format '
        'this tool cannot open.',
      );
    }
    _checkInputPixels(decoded);
    return decoded;
  }

  void _checkInputPixels(img.Image image) {
    if (image.width <= 0 ||
        image.height <= 0 ||
        image.width * image.height > kAiMaxInputPixels) {
      throw ToolError(
        'This image is too large to process safely '
        '(${image.width}x${image.height}, over 50 megapixels). '
        'Resize it smaller first.',
      );
    }
  }

  void _checkUpscaleCaps(img.Image image) {
    final outW = image.width * kEsrganScale;
    final outH = image.height * kEsrganScale;
    if (image.width <= 0 ||
        image.height <= 0 ||
        outW > kAiMaxOutputSide ||
        outH > kAiMaxOutputSide ||
        outW * outH > kAiMaxOutputPixels) {
      throw ToolError(
        'This image is ${image.width}x${image.height}. AI upscale '
        'makes it 4x (${outW}x$outH), over the limit of '
        '$kAiMaxOutputSide px per side and 64 megapixels output. '
        'Resize it to at most ${kAiMaxOutputSide ~/ kEsrganScale} px '
        'per side (about 4 megapixels) first.',
      );
    }
  }

  void _throwIfCancelled(bool Function()? isCancelled) {
    if (isCancelled?.call() ?? false) {
      throw const ToolError('Stopped. Nothing was saved.');
    }
  }

  Future<AiModelOutput> _run({
    required String modelPath,
    required String inputName,
    required Float32List input,
    required List<int> shape,
  }) async {
    try {
      return await _runner(
        modelPath: modelPath,
        inputName: inputName,
        input: input,
        shape: shape,
      );
    } on ToolError {
      rethrow;
    } on PlatformException catch (e) {
      final msg = (e.message ?? '').trim();
      throw ToolError(
        msg.isEmpty
            ? 'The AI engine could not run that model on this phone.'
            : msg,
      );
    } on MissingPluginException {
      throw const ToolError(
        'The AI engine is not available in this build of the app, '
        'so this tool cannot run yet. Nothing was changed.',
      );
    } catch (e) {
      throw ToolError('The AI engine could not process that image. ($e)');
    }
  }

  /// Validate the U2Net mask output and return its (width, height).
  (int, int) _maskShape(AiModelOutput output) {
    final s = output.shape;
    if (s.length == 4 &&
        s[0] == 1 &&
        s[1] == 1 &&
        s[2] > 0 &&
        s[3] > 0 &&
        output.data.length == s[2] * s[3]) {
      return (s[3], s[2]);
    }
    if (output.data.length == kU2NetSize * kU2NetSize) {
      return (kU2NetSize, kU2NetSize);
    }
    throw const ToolError(
      'The AI background model returned an unexpected result, '
      'so nothing was saved.',
    );
  }

  void _checkTileOutput(AiModelOutput output, AiTile tile) {
    final expectedW = tile.width * kEsrganScale;
    final expectedH = tile.height * kEsrganScale;
    final s = output.shape;
    final shapeOk =
        s.length == 4 &&
        s[0] == 1 &&
        s[1] == 3 &&
        s[2] == expectedH &&
        s[3] == expectedW;
    if (!shapeOk || output.data.length != 3 * expectedW * expectedH) {
      throw const ToolError(
        'The AI upscale model returned an unexpected result, '
        'so nothing was saved.',
      );
    }
  }

  /// Source alpha resized (bilinear) to output size as a single
  /// channel image, or null when the source is fully opaque.
  img.Image? _resizedAlpha(img.Image image) {
    if (!image.hasAlpha) return null;
    final rgba = image.convert(
      format: img.Format.uint8,
      numChannels: 4,
      noAnimation: true,
    );
    final alpha = img.Image(
      width: rgba.width,
      height: rgba.height,
      numChannels: 1,
    );
    var anyTransparent = false;
    final dst = alpha.iterator;
    for (final p in rgba) {
      dst.moveNext();
      dst.current.r = p.a;
      if (p.a < 255) anyTransparent = true;
    }
    if (!anyTransparent) return null;
    return img.copyResize(
      alpha,
      width: image.width * kEsrganScale,
      height: image.height * kEsrganScale,
      interpolation: img.Interpolation.linear,
    );
  }
}
