// Vorinkit media engines: Video (32), Audio (28), QR & barcode (16),
// Security & privacy (24). Pure-Dart where honestly possible; the 36
// codec tools run on the native media engine via [MediaChannel]
// (Android MediaCodec pipeline). No fake success anywhere: codec or
// device limits surface as plain-language [ToolError]s.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:barcode/barcode.dart' as bc;
import 'package:crypto/crypto.dart' as cr;
import 'package:dart_pg/dart_pg.dart' as pg;
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart' as ms;
import 'package:pointycastle/export.dart' as pc;
import 'package:qr/qr.dart';

import '../core/types.dart';
import 'media_channel.dart';

/// Tools that still cannot run as a plain file engine in the base app
/// and must be badged instead of pretending they run. The 36 former
/// Media-pack codec tools now run on the built-in native media engine
/// ([MediaChannel]); only the live recorder surface remains, handled
/// by dedicated UI.
const Set<String> mediaPackTools = {'voice_recorder'};

/// Extra input fields per tool id, as 'key:Label'. The generic text box,
/// file picker, slider and choice control are provided by the UI shell.
const Map<String, List<String>> mediaFields = {
  // Video
  'trim_video': ['start:Start (seconds)', 'end:End (seconds, blank = end)'],
  'crop_video': [
    'width:Crop width (pixels)',
    'height:Crop height (pixels)',
    'x:Crop left % (blank = center)',
    'y:Crop top % (blank = center)',
  ],
  'resize_video': [
    'width:Width (pixels, blank = keep ratio)',
    'height:Height (pixels, blank = keep ratio)',
  ],
  'rotate_video': ['degrees:Rotate (90/180/270)'],
  'flip_video': ['direction:Flip (horizontal/vertical)'],
  'change_video_speed': ['speed:Speed (e.g. 1.5)'],
  'mp4_to_gif': ['fps:GIF frames per second (blank = 10)'],
  'extract_video_frames': ['every:One frame every (seconds)'],
  'video_thumbnail_maker': ['at:At (seconds)'],
  'video_watermark': ['watermark:Watermark text'],
  'burn_subtitles_into_video': [
    'srt:Paste SRT subtitles (or pick video + .srt file)',
  ],
  'change_video_fps': ['fps:Frames per second'],
  'loop_video': ['times:Repeat count (total plays)'],
  'blur_video_region': [
    'x:X % (from left)',
    'y:Y % (from top)',
    'w:Width %',
    'h:Height %',
  ],
  // Audio
  'trim_audio': ['start:Start (seconds)', 'end:End (seconds)'],
  'split_audio': ['every:Split every (seconds)'],
  'compress_audio_bitrate': [
    'rate:New sample rate (Hz, e.g. 22050)',
    'bits:Bit depth (8 or 16)',
  ],
  'audio_volume_booster': ['gain:Volume multiplier (e.g. 1.5)'],
  'audio_fade_in_out': ['fade:Fade length (seconds)'],
  'audio_speed_pitch': ['speed:Speed (e.g. 1.25)'],
  'remove_audio_silence': ['threshold:Silence level 0-1 (e.g. 0.02)'],
  'edit_audio_tags': [
    'title:Title',
    'artist:Artist',
    'album:Album',
    'year:Year',
    'genre:Genre',
    'track:Track number',
  ],
  'ringtone_maker': ['start:Start (seconds)'],
  'audio_sample_rate_converter': ['rate:New sample rate (Hz, e.g. 44100)'],
  'mono_stereo_converter': ['mode:mono or stereo'],
  'wav_to_mp3': ['bitrate:MP3 bitrate kbps (blank = 192)'],
  'm4a_to_mp3': ['bitrate:MP3 bitrate kbps (blank = 192)'],
  'flac_to_mp3': ['bitrate:MP3 bitrate kbps (blank = 192)'],
  'ogg_to_mp3': ['bitrate:MP3 bitrate kbps (blank = 192)'],
  'extract_audio_as_mp3': ['bitrate:MP3 bitrate kbps (blank = 192)'],
  // QR & barcode
  'wifi_qr_code_generator': [
    'ssid:WiFi name (SSID)',
    'password:WiFi password',
    'security:WPA, WEP or nopass',
    'hidden:Hidden network? (yes/no)',
  ],
  'contact_vcard_qr_generator': [
    'name:Full name',
    'phone:Phone',
    'email:Email',
    'org:Company',
    'title:Job title',
    'url:Website',
    'address:Address',
  ],
  'email_qr_generator': [
    'email:Email address',
    'subject:Subject',
    'body:Message',
  ],
  'sms_qr_generator': ['phone:Phone number', 'message:Message'],
  'phone_qr_generator': ['phone:Phone number'],
  'location_qr_generator': ['lat:Latitude', 'lng:Longitude', 'label:Label'],
  'calendar_event_qr_generator': [
    'title:Event title',
    'start:Start (2026-12-24 18:00)',
    'end:End (2026-12-24 19:00)',
    'location:Location',
    'description:Notes',
  ],
  'barcode_generator_ean_upc_code_128': [
    'type:EAN-13, EAN-8, UPC-A or Code 128',
  ],
  'qr_designer_colors_logo': [
    'fg:Code color (#RRGGBB)',
    'bg:Background color (#RRGGBB)',
  ],
  'scan_history_export': ['history:One scan per line (or use the text box)'],
  // Security & privacy
  'password_generator': [
    'length:Length',
    'count:How many',
    'symbols:Include symbols? (yes/no)',
  ],
  'passphrase_generator': ['words:Words per passphrase', 'count:How many'],
  'pin_generator': ['length:PIN length', 'count:How many'],
  'hmac_generator': ['key:Secret key', 'algo:SHA-256, SHA-1 or SHA-512'],
  'encrypt_text': ['password:Password'],
  'decrypt_text': ['password:Password'],
  'encrypt_file': ['password:Password'],
  'decrypt_file': ['password:Password'],
  'totp_authenticator': [
    'secret:Secret key (blank = make a new one)',
    'account:Account name',
    'issuer:Service name',
    'digits:Digits (6 or 8)',
  ],
  'backup_codes_generator': ['count:How many codes'],
  'random_hex_generator': ['bytes:How many bytes', 'count:How many'],
  'random_bytes_generator': ['bytes:How many bytes', 'count:How many'],
  'hide_text_in_image_steganography': [
    'secret:Secret text (or use the text box)',
  ],
  'secure_notes_vault': ['password:Vault password', 'mode:lock or unlock'],
  'ssh_key_generator': [
    'comment:Comment (e.g. you@example.com)',
    'bits:Bits (2048 or 3072)',
  ],
  'pgp_key_generator': [
    'name:Your name',
    'email:Email',
    'passphrase:Passphrase',
    'type:curve25519 or rsa',
  ],
  'self_signed_certificate_generator': [
    'cn:Name / domain (CN)',
    'days:Valid for (days)',
    'bits:Bits (2048 or 3072)',
  ],
  'secret_sharing_split_a_secret': [
    'shares:Number of shares',
    'threshold:Shares needed to rebuild',
    'mode:split or combine',
  ],
};

// ---------------------------------------------------------------- helpers
final _rng = Random.secure();

String _needText(ToolInput i, [String what = 'Type something first.']) {
  final t = i.text.trim();
  if (t.isEmpty) throw ToolError(what);
  return t;
}

String _needField(ToolInput i, String key, String label) {
  final v = i.field(key);
  if (v.isEmpty) throw ToolError('Fill in $label first.');
  return v;
}

int _intField(ToolInput i, String key, int fallback, int lo, int hi) =>
    (int.tryParse(i.field(key)) ?? fallback).clamp(lo, hi);

/// Numeric field that rejects NaN/Infinity (double.tryParse accepts both,
/// and comparisons against NaN are all false, slipping past range checks).
double _finiteNum(ToolInput i, String key, double fallback) {
  final raw = i.field(key);
  if (raw.isEmpty) return fallback;
  final v = double.tryParse(raw);
  if (v == null || !v.isFinite) {
    throw ToolError('Enter a plain number for "$key" (like 1.5).');
  }
  return v;
}

double _slider01(ToolInput i) =>
    i.slider.isFinite ? i.slider.clamp(0.0, 1.0) : 0.5;

/// Read a whole file only when it is small enough to hold in memory
/// (plus the copies most tools make). Honest error instead of an OOM kill.
Future<Uint8List> _readCapped(File f, int maxBytes, String what) async {
  final len = await f.length();
  if (len > maxBytes) {
    throw ToolError(
      'That file is ${fmtBytes(len)}. $what loads the whole file into '
      'memory, so it is limited to ${fmtBytes(maxBytes)} here. '
      'Use a smaller file, or split it first.',
    );
  }
  return f.readAsBytes();
}

Uint8List _randBytes(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));

String _hex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

ToolError _pack(String what) => ToolError(
  '$what is not supported for this file on this phone. '
  'Nothing was changed.',
);

// ------------------------------------------------- native media engine
// The 36 codec tools, wired to [MediaChannel]. Field values are parsed
// strictly: garbage or out-of-range input is an honest [ToolError],
// never a silent clamp. Input extensions are not hard-blocked — the
// native extractor decides what it can actually decode.

const int _maxMediaBytes = 500 * 1024 * 1024; // native engine cap

Future<File> _mediaFile(ToolInput i, [int index = 0]) async {
  if (i.files.length <= index) throw const ToolError('Pick a file first.');
  final f = i.files[index];
  if (!await f.exists()) {
    throw ToolError('That file (${baseName(f.path)}) is no longer there.');
  }
  final len = await f.length();
  if (len == 0) throw const ToolError('That file is empty.');
  if (len > _maxMediaBytes) {
    throw ToolError(
      'That file is ${fmtBytes(len)}. The media engine accepts files '
      'up to ${fmtBytes(_maxMediaBytes)}.',
    );
  }
  return f;
}

String _extOf(File f) {
  final b = baseName(f.path);
  final dot = b.lastIndexOf('.');
  return dot > 0 ? b.substring(dot + 1).toLowerCase() : '';
}

String _stem(File f) {
  final s = stemOf(f.path).trim();
  return s.isEmpty ? 'output' : s;
}

/// Strict numeric field: blank -> [fallback] (or error when null),
/// garbage / NaN / out of [min]..[max] -> honest error naming [label].
double _numOpt(
  ToolInput i,
  String key,
  String label, {
  double? fallback,
  double? min,
  double? max,
}) {
  final raw = i.field(key);
  if (raw.isEmpty) {
    if (fallback != null) return fallback;
    throw ToolError('Fill in $label first.');
  }
  final v = double.tryParse(raw);
  if (v == null || !v.isFinite) {
    throw ToolError('$label must be a plain number (like 1.5), not "$raw".');
  }
  if ((min != null && v < min) || (max != null && v > max)) {
    throw ToolError(
      '$label must be between ${min ?? '−∞'} and ${max ?? '∞'}; '
      '"$raw" is outside that.',
    );
  }
  return v;
}

int _intOpt(
  ToolInput i,
  String key,
  String label, {
  int? fallback,
  int? min,
  int? max,
}) {
  final v = _numOpt(
    i,
    key,
    label,
    fallback: fallback?.toDouble(),
    min: min?.toDouble(),
    max: max?.toDouble(),
  );
  if (v != v.roundToDouble()) {
    throw ToolError('$label must be a whole number, not "${i.field(key)}".');
  }
  return v.toInt();
}

void Function(double) _scaleProgress(
  void Function(double) p,
  double lo,
  double hi,
) =>
    (v) => p(lo + (hi - lo) * (v.isFinite ? v.clamp(0.0, 1.0) : 0));

String _fmtDur(int ms) {
  if (ms <= 0) return '';
  final s = ms / 1000;
  if (s < 60) return '${s.toStringAsFixed(1)} s';
  final m = s ~/ 60;
  return '$m min ${(s - m * 60).round()} s';
}

String? _joinNotes(String? a, String? b) {
  final parts = [
    if (a != null && a.trim().isNotEmpty) a.trim(),
    if (b != null && b.trim().isNotEmpty) b.trim(),
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

Future<T> _withTempDir<T>(Future<T> Function(Directory dir) body) async {
  final dir = await Directory.systemTemp.createTemp('vorinkit_media');
  try {
    return await body(dir);
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}

/// Shared transcode path: reserve a uniquified output in outDir, run
/// the native job forwarding progress, verify a non-empty result.
Future<ToolResult> _transcodeResult(
  ToolInput i,
  void Function(double) p, {
  required File input,
  String? suffix,
  required String ext,
  Map<String, Object?> options = const {},
  List<File>? mergeInputs,
  String? note,
}) async {
  final name = suffix == null
      ? '${_stem(input)}.$ext'
      : '${_stem(input)}-$suffix.$ext';
  final output = await MediaChannel.uniqueOutput(i.outDir, name);
  final res = await MediaChannel.transcode(
    input: mergeInputs == null ? input.path : null,
    mergeInputs: mergeInputs?.map((f) => f.path).toList(),
    output: output,
    options: options,
    onProgress: p,
  );
  final len = await output.length();
  if (len == 0) {
    try {
      await output.delete();
    } catch (_) {}
    throw const ToolError(
      'The media engine produced an empty file, so nothing was saved. '
      'That file may use a codec this phone cannot handle.',
    );
  }
  p(1);
  final labelParts = [
    if (res.width > 0 && res.height > 0) '${res.width}×${res.height}',
    if (_fmtDur(res.durationMs).isNotEmpty) _fmtDur(res.durationMs),
  ];
  return ToolResult(
    file: output,
    bigNumber: fmtBytes(len),
    bigLabel: labelParts.isEmpty ? null : labelParts.join(' · '),
    note: _joinNotes(note, res.note),
  );
}

ToolHandler _simpleTranscode(
  String? suffix,
  String ext, [
  Map<String, Object?> options = const {},
  String? note,
]) => (i, p) async {
  final f = await _mediaFile(i);
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: suffix,
    ext: ext,
    options: options,
    note: note,
  );
};

/// decodeAudio -> WAV result (mp3_to_wav, extract_audio_as_wav).
Future<ToolResult> _decodeToWav(
  ToolInput i,
  void Function(double) p, {
  String? suffix,
  String? note,
}) async {
  final f = await _mediaFile(i);
  final name = suffix == null ? '${_stem(f)}.wav' : '${_stem(f)}-$suffix.wav';
  final output = await MediaChannel.uniqueOutput(i.outDir, name);
  final res = await MediaChannel.decodeAudio(
    input: f.path,
    output: output,
    onProgress: p,
  );
  final len = await output.length();
  if (len == 0) {
    try {
      await output.delete();
    } catch (_) {}
    throw const ToolError(
      'No audio could be decoded from that file, so nothing was saved.',
    );
  }
  p(1);
  final labelParts = [
    if (res.sampleRate > 0) '${res.sampleRate} Hz',
    if (res.channels > 0) res.channels == 1 ? 'mono' : 'stereo',
    if (_fmtDur(res.durationMs).isNotEmpty) _fmtDur(res.durationMs),
  ];
  return ToolResult(
    file: output,
    bigNumber: fmtBytes(len),
    bigLabel: labelParts.isEmpty ? null : labelParts.join(' · '),
    note: note,
  );
}

int _mp3Bitrate(ToolInput i) => _intOpt(
  i,
  'bitrate',
  'MP3 bitrate (kbps)',
  fallback: 192,
  min: 64,
  max: 320,
);

/// WAV header sanity for wav_to_mp3: RIFF/WAVE with a 16-bit PCM fmt
/// chunk, which is what the MP3 encoder accepts.
Future<void> _validateWav16(File f) async {
  final head = await f
      .openRead(0, 4096)
      .fold<List<int>>(<int>[], (a, b) => a..addAll(b));
  String tag(int at) => head.length >= at + 4
      ? String.fromCharCodes(head.sublist(at, at + 4))
      : '';
  if (head.length < 44 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const ToolError(
      'That does not look like a WAV file. Pick a .wav file, or use '
      'one of the other audio converters for compressed formats.',
    );
  }
  var at = 12;
  while (at + 8 <= head.length) {
    final size = ByteData.sublistView(
      Uint8List.fromList(head),
      at + 4,
      at + 8,
    ).getUint32(0, Endian.little);
    if (tag(at) == 'fmt ' && at + 8 + 16 <= head.length) {
      final fmt = ByteData.sublistView(
        Uint8List.fromList(head),
        at + 8,
        at + 8 + 16,
      );
      final format = fmt.getUint16(0, Endian.little);
      final bits = fmt.getUint16(14, Endian.little);
      if (format != 1 || bits != 16) {
        throw ToolError(
          'That WAV is $bits-bit${format == 1 ? '' : ' (format $format)'}; '
          'the MP3 encoder needs 16-bit PCM WAV. Convert it first with '
          'a WAV tool, then try again.',
        );
      }
      return;
    }
    if (size > 1 << 30) break;
    at += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw const ToolError(
    'That WAV file has no readable format header, so it cannot be '
    'encoded to MP3 here.',
  );
}

/// *_to_mp3 / extract_audio_as_mp3: decode to a temp WAV (unless the
/// input already is one), then LAME-encode.
Future<ToolResult> _toMp3(
  ToolInput i,
  void Function(double) p, {
  String? suffix,
  bool directWav = false,
}) async {
  final f = await _mediaFile(i);
  final kbps = _mp3Bitrate(i);
  final name = suffix == null ? '${_stem(f)}.mp3' : '${_stem(f)}-$suffix.mp3';
  final output = await MediaChannel.uniqueOutput(i.outDir, name);
  try {
    if (directWav) {
      await _validateWav16(f);
      await MediaChannel.encodeMp3(
        input: f.path,
        output: output,
        bitrateKbps: kbps,
        onProgress: p,
      );
    } else {
      await _withTempDir((tmp) async {
        final wav = File('${tmp.path}${Platform.pathSeparator}decoded.wav');
        await wav.create();
        await MediaChannel.decodeAudio(
          input: f.path,
          output: wav,
          onProgress: _scaleProgress(p, 0, 0.5),
        );
        if (await wav.length() == 0) {
          throw const ToolError(
            'No audio could be decoded from that file, so nothing '
            'was saved.',
          );
        }
        await MediaChannel.encodeMp3(
          input: wav.path,
          output: output,
          bitrateKbps: kbps,
          onProgress: _scaleProgress(p, 0.5, 1),
        );
      });
    }
  } catch (_) {
    try {
      if (await output.exists() && await output.length() == 0) {
        await output.delete();
      }
    } catch (_) {}
    rethrow;
  }
  final len = await output.length();
  if (len == 0) {
    try {
      await output.delete();
    } catch (_) {}
    throw const ToolError(
      'The MP3 encoder produced an empty file, so nothing was saved.',
    );
  }
  p(1);
  return ToolResult(
    file: output,
    bigNumber: fmtBytes(len),
    bigLabel: 'MP3 · $kbps kbps',
  );
}

// ---- video tools with real field parsing / orchestration ----

Future<ToolResult> _trimVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final start = _numOpt(i, 'start', 'Start (seconds)', fallback: 0, min: 0);
  final endRaw = i.field('end');
  final end = endRaw.isEmpty
      ? null
      : _numOpt(i, 'end', 'End (seconds)', min: 0);
  if (end != null && end <= start) {
    throw const ToolError('End must be after start.');
  }
  if (start == 0 && end == null) {
    throw const ToolError(
      'Set a start or an end time first — trimming nothing would '
      'just copy the whole video.',
    );
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'trimmed',
    ext: 'mp4',
    options: {
      'trimStartMs': (start * 1000).round(),
      'trimEndMs': end == null ? 0 : (end * 1000).round(),
    },
  );
}

Future<ToolResult> _cropVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final w = _intOpt(i, 'width', 'Crop width (pixels)', min: 16, max: 3840);
  final h = _intOpt(i, 'height', 'Crop height (pixels)', min: 16, max: 2160);
  final xPct = i.field('x').isEmpty
      ? null
      : _numOpt(i, 'x', 'Crop left %', min: 0, max: 100);
  final yPct = i.field('y').isEmpty
      ? null
      : _numOpt(i, 'y', 'Crop top %', min: 0, max: 100);
  final probe = await MediaChannel.probe(f.path);
  if (probe.width <= 0 || probe.height <= 0) {
    throw const ToolError(
      'Could not read that video\'s size, so a pixel crop cannot be '
      'worked out. The file may use a codec this phone cannot decode.',
    );
  }
  if (w > probe.width || h > probe.height) {
    throw ToolError(
      'That video is ${probe.width}×${probe.height}, so a $w×$h crop '
      'does not fit inside it.',
    );
  }
  final cropW = w / probe.width;
  final cropH = h / probe.height;
  final left = xPct == null ? (1 - cropW) / 2 : xPct / 100;
  final top = yPct == null ? (1 - cropH) / 2 : yPct / 100;
  if (left + cropW > 1.0001 || top + cropH > 1.0001) {
    throw const ToolError(
      'That crop would run past the edge of the video. Move it left/'
      'up or make it smaller.',
    );
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'cropped',
    ext: 'mp4',
    options: {
      'cropLeft': left,
      'cropTop': top,
      'cropWidth': cropW,
      'cropHeight': cropH,
    },
    note: xPct == null && yPct == null
        ? 'Cropped from the center of the frame.'
        : null,
  );
}

int _even(int v) => max(2, (v / 2).round() * 2);

Future<ToolResult> _resizeVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final w = i.field('width').isEmpty
      ? null
      : _intOpt(i, 'width', 'Width (pixels)', min: 16, max: 3840);
  final h = i.field('height').isEmpty
      ? null
      : _intOpt(i, 'height', 'Height (pixels)', min: 16, max: 2160);
  if (w == null && h == null) {
    throw const ToolError('Fill in a width, a height, or both first.');
  }
  var width = w ?? 0;
  var height = h ?? 0;
  if (w == null || h == null) {
    // One side given: keep the aspect ratio from the source size.
    final probe = await MediaChannel.probe(f.path);
    if (probe.width <= 0 || probe.height <= 0) {
      throw const ToolError(
        'Could not read that video\'s size to keep its shape. Fill '
        'in both width and height instead.',
      );
    }
    if (w != null) height = _even((w * probe.height / probe.width).round());
    if (h != null) width = _even((h * probe.width / probe.height).round());
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'resized',
    ext: 'mp4',
    options: {'width': _even(width), 'height': _even(height)},
  );
}

Future<ToolResult> _rotateVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final deg = _intOpt(i, 'degrees', 'Rotate (degrees)', fallback: 90);
  final norm = ((deg % 360) + 360) % 360;
  if (norm != 90 && norm != 180 && norm != 270) {
    throw const ToolError(
      'Rotate must be 90, 180 or 270 degrees (quarter turns).',
    );
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'rotated$norm',
    ext: 'mp4',
    options: {'rotationDeg': norm},
  );
}

Future<ToolResult> _flipVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final dir = i.field('direction').toLowerCase();
  final horizontal =
      dir.isEmpty || dir == 'horizontal' || dir == 'h' || dir == 'mirror';
  final vertical = dir == 'vertical' || dir == 'v';
  if (!horizontal && !vertical) {
    throw const ToolError(
      'Flip direction must be "horizontal" (mirror) or "vertical".',
    );
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: vertical ? 'flipped-vertical' : 'flipped',
    ext: 'mp4',
    options: {'flipH': horizontal, 'flipV': vertical},
  );
}

Future<ToolResult> _speedVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final speed = _numOpt(i, 'speed', 'Speed', min: 0.25, max: 4);
  if (speed == 1) {
    throw const ToolError(
      'Speed 1 is the original speed — pick something else, like '
      '0.5 for slow motion or 2 for double speed.',
    );
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'speed${speed.toString().replaceAll('.', '_')}x',
    ext: 'mp4',
    options: {'speed': speed},
    note:
        'Audio is resampled to the new speed, so voices will sound '
        '${speed > 1 ? 'higher' : 'lower'} than the original.',
  );
}

Future<ToolResult> _fpsVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final fps = _intOpt(i, 'fps', 'Frames per second', min: 1, max: 120);
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: '${fps}fps',
    ext: 'mp4',
    options: {'fps': fps},
    note:
        'Frames are dropped or repeated to reach $fps fps; raising '
        'fps does not invent new motion.',
  );
}

Future<ToolResult> _loopVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final times = _intOpt(
    i,
    'times',
    'Repeat count',
    fallback: 2,
    min: 2,
    max: 50,
  );
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'loop$times',
    ext: 'mp4',
    options: {'loopCount': times},
    note: 'The video plays $times times in total, back to back.',
  );
}

Future<ToolResult> _compressVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  // Quality slider: Small 0.2 / Balanced 0.5 / Best 0.9 -> that
  // fraction of the source bitrate.
  final slider = _slider01(i);
  final scale = slider <= 0.35
      ? 0.2
      : slider <= 0.7
      ? 0.5
      : 0.9;
  final label = scale == 0.2
      ? 'Small'
      : scale == 0.5
      ? 'Balanced'
      : 'Best';
  final options = <String, Object?>{};
  String note;
  MediaProbe? probe;
  try {
    probe = await MediaChannel.probe(f.path);
  } on ToolError {
    probe = null; // fall through to a fixed target below
  }
  if (probe != null && probe.bitrate > 0) {
    final target = max(100000, (probe.bitrate * scale).round());
    options['videoBitrate'] = target;
    options['audioBitrate'] = scale == 0.2
        ? 64000
        : scale == 0.5
        ? 96000
        : 128000;
    note =
        '$label: re-encoded at about ${(scale * 100).round()}% of '
        'the original bitrate (${(target / 1000000).toStringAsFixed(1)} '
        'Mbps video).';
  } else if (probe != null && probe.width > 0 && probe.height > 0) {
    // No bitrate reported: shrink the frame instead.
    final factor = sqrt(scale);
    options['width'] = _even((probe.width * factor).round());
    options['height'] = _even((probe.height * factor).round());
    note =
        '$label: the original bitrate was not reported, so the '
        'frame was shrunk to ${options['width']}×${options['height']} '
        'instead.';
  } else {
    final target = scale == 0.2
        ? 800000
        : scale == 0.5
        ? 2000000
        : 5000000;
    options['videoBitrate'] = target;
    note =
        '$label: re-encoded at ${(target / 1000000).toStringAsFixed(1)} '
        'Mbps (the original size could not be read first).';
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'compressed',
    ext: 'mp4',
    options: options,
    note: note,
  );
}

Future<ToolResult> _mp4ToGif(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final fps = _intOpt(
    i,
    'fps',
    'GIF frames per second',
    fallback: 10,
    min: 1,
    max: 30,
  );
  const maxFrames = 300;
  const maxWidth = 640;
  return _withTempDir((tmp) async {
    final framesDir = Directory('${tmp.path}${Platform.pathSeparator}frames');
    final frames = await MediaChannel.extractFrames(
      input: f.path,
      outputDir: framesDir,
      everyMs: max(1, (1000 / fps).round()),
      maxFrames: maxFrames,
      prefix: 'frame',
      onProgress: _scaleProgress(p, 0, 0.6),
    );
    if (frames.isEmpty) {
      throw const ToolError(
        'No frames could be decoded from that video, so no GIF was '
        'made.',
      );
    }
    final sorted = [...frames]..sort((a, b) => a.path.compareTo(b.path));
    final encoder = img.GifEncoder(delay: max(2, (100 / fps).round()));
    int? gifW;
    int? gifH;
    var used = 0;
    for (var n = 0; n < sorted.length; n++) {
      final bytes = await sorted[n].readAsBytes();
      var frame = img.decodeImage(bytes);
      if (frame == null) continue;
      if (frame.width > maxWidth) {
        frame = img.copyResize(frame, width: maxWidth);
      }
      gifW ??= frame.width;
      gifH ??= frame.height;
      if (frame.width != gifW || frame.height != gifH) {
        frame = img.copyResize(frame, width: gifW, height: gifH);
      }
      encoder.addFrame(frame);
      used++;
      p(0.6 + 0.4 * (n + 1) / sorted.length);
    }
    if (used == 0) {
      throw const ToolError(
        'The decoded frames could not be read as images, so no GIF '
        'was made.',
      );
    }
    final gif = encoder.finish();
    if (gif == null || gif.isEmpty) {
      throw const ToolError('Making the GIF failed; nothing was saved.');
    }
    final file = await writeOut(i.outDir, '${_stem(f)}.gif', gif);
    p(1);
    return ToolResult(
      file: file,
      imageBytes: gif,
      bigNumber: fmtBytes(gif.length),
      bigLabel: '$gifW×$gifH · $used frames · $fps fps',
      note: sorted.length >= maxFrames
          ? 'Stopped at $maxFrames frames (about '
                '${(maxFrames / fps).toStringAsFixed(0)} seconds) so '
                'the GIF stays a sane size. Trim the video first for '
                'a later section.'
          : 'GIFs hold at most 256 colors, so colors may look '
                'banded compared with the video.',
    );
  });
}

Future<ToolResult> _extractFramesTool(
  ToolInput i,
  void Function(double) p,
) async {
  final f = await _mediaFile(i);
  final every = _numOpt(
    i,
    'every',
    'One frame every (seconds)',
    fallback: 1,
    min: 0.1,
    max: 3600,
  );
  const maxFrames = 500;
  final dir = await MediaChannel.uniqueOutputDir(
    i.outDir,
    '${_stem(f)}-frames',
  );
  final frames = await MediaChannel.extractFrames(
    input: f.path,
    outputDir: dir,
    everyMs: max(1, (every * 1000).round()),
    maxFrames: maxFrames,
    prefix: _stem(f),
    onProgress: p,
  );
  if (frames.isEmpty) {
    throw const ToolError(
      'No frames could be decoded from that video. It may use a '
      'codec this phone cannot decode.',
    );
  }
  final sorted = [...frames]..sort((a, b) => a.path.compareTo(b.path));
  p(1);
  return ToolResult(
    file: sorted.first,
    files: sorted,
    bigNumber: '${sorted.length}',
    bigLabel: sorted.length == 1 ? 'frame saved' : 'frames saved',
    note:
        'Saved in the ${baseName(dir.path)} folder, one frame every '
        '${every.toStringAsFixed(every == every.roundToDouble() ? 0 : 1)} '
        'seconds.${sorted.length >= maxFrames ? ' Stopped at $maxFrames frames.' : ''}',
  );
}

Future<ToolResult> _thumbnailTool(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  final at = _numOpt(i, 'at', 'At (seconds)', fallback: 0, min: 0);
  final output = await MediaChannel.uniqueOutput(
    i.outDir,
    '${_stem(f)}-thumbnail.jpg',
  );
  final res = await MediaChannel.thumbnail(
    input: f.path,
    output: output,
    atMs: (at * 1000).round(),
    width: 640,
  );
  final len = await output.length();
  if (len == 0) {
    try {
      await output.delete();
    } catch (_) {}
    throw const ToolError(
      'No frame could be decoded at that time. Try a different '
      'second, inside the video.',
    );
  }
  p(1);
  return ToolResult(
    file: output,
    imageBytes: len <= 8 * 1024 * 1024 ? await output.readAsBytes() : null,
    bigNumber: fmtBytes(len),
    bigLabel: res.width > 0 && res.height > 0
        ? '${res.width}×${res.height} · at ${at.toStringAsFixed(1)} s'
        : 'at ${at.toStringAsFixed(1)} s',
  );
}

const _videoExts = {
  'mp4',
  'mov',
  'mkv',
  'webm',
  'avi',
  'm4v',
  '3gp',
  'ts',
  'mpg',
  'mpeg',
};
const _audioExts = {
  'mp3',
  'm4a',
  'wav',
  'flac',
  'ogg',
  'opus',
  'aac',
  'amr',
  'wma',
};

Future<ToolResult> _replaceVideoAudio(
  ToolInput i,
  void Function(double) p,
) async {
  if (i.files.length < 2) {
    throw const ToolError(
      'Pick two files: the video first, then the audio track to put '
      'on it (MP3, M4A, WAV, FLAC or OGG).',
    );
  }
  final files = [await _mediaFile(i, 0), await _mediaFile(i, 1)];
  var video = files.firstWhere(
    (f) => _videoExts.contains(_extOf(f)),
    orElse: () => files[0],
  );
  var audio = files.firstWhere(
    (f) => !identical(f, video) && _audioExts.contains(_extOf(f)),
    orElse: () => identical(files[0], video) ? files[1] : files[0],
  );
  if (identical(video, audio)) {
    video = files[0];
    audio = files[1];
  }
  return _transcodeResult(
    i,
    p,
    input: video,
    suffix: 'new-audio',
    ext: 'mp4',
    options: {'replaceAudioPath': audio.path},
    note:
        'Audio from ${baseName(audio.path)} replaces the original '
        'track; it is trimmed or padded to the video length.',
  );
}

Future<ToolResult> _mergeVideos(ToolInput i, void Function(double) p) async {
  if (i.files.length < 2) {
    throw const ToolError('Pick at least two videos to join.');
  }
  final files = <File>[];
  for (var n = 0; n < i.files.length; n++) {
    files.add(await _mediaFile(i, n));
  }
  return _transcodeResult(
    i,
    p,
    input: files.first,
    suffix: 'merged',
    ext: 'mp4',
    mergeInputs: files,
    note:
        '${files.length} videos joined in the order picked, '
        're-encoded to the first video\'s size and frame rate.',
  );
}

Future<ToolResult> _boomerangVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  return _withTempDir((tmp) async {
    Future<File> temp(String name) async {
      final t = File('${tmp.path}${Platform.pathSeparator}$name');
      await t.create();
      return t;
    }

    final forward = await temp('forward.mp4');
    await MediaChannel.transcode(
      input: f.path,
      output: forward,
      onProgress: _scaleProgress(p, 0, 1 / 3),
    );
    final backward = await temp('backward.mp4');
    await MediaChannel.transcode(
      input: f.path,
      output: backward,
      options: const {'reverse': true},
      onProgress: _scaleProgress(p, 1 / 3, 2 / 3),
    );
    return _transcodeResult(
      i,
      _scaleProgress(p, 2 / 3, 1),
      input: f,
      suffix: 'boomerang',
      ext: 'mp4',
      mergeInputs: [forward, backward],
      note:
          'Forward, then reversed, back to back. Boomerang is '
          'limited to clips up to 60 seconds.',
    );
  });
}

Future<ToolResult> _burnSubtitles(ToolInput i, void Function(double) p) async {
  File? video;
  File? srtFile;
  for (var n = 0; n < i.files.length; n++) {
    final f = await _mediaFile(i, n);
    if (_extOf(f) == 'srt') {
      srtFile ??= f;
    } else {
      video ??= f;
    }
  }
  if (video == null) {
    throw const ToolError(
      'Pick the video and its .srt subtitle file (two files), or '
      'pick the video and paste the SRT text in the field.',
    );
  }
  final pasted = i.fieldRaw('srt').trim().isNotEmpty
      ? i.fieldRaw('srt')
      : i.text;
  Future<ToolResult> run(String srtPath) => _transcodeResult(
    i,
    p,
    input: video!,
    suffix: 'subtitled',
    ext: 'mp4',
    options: {'subtitlesPath': srtPath},
    note:
        'Subtitles are drawn into the picture itself, so they show '
        'in every player and cannot be switched off.',
  );
  if (srtFile != null) return run(srtFile.path);
  if (!pasted.contains('-->')) {
    throw const ToolError(
      'No subtitles found. Pick the video plus its .srt file, or '
      'paste SRT text (with --> time lines) in the field.',
    );
  }
  return _withTempDir((tmp) async {
    final srt = File('${tmp.path}${Platform.pathSeparator}subs.srt');
    await srt.writeAsString(pasted, flush: true);
    return run(srt.path);
  });
}

Future<ToolResult> _blurVideoRegion(
  ToolInput i,
  void Function(double) p,
) async {
  final f = await _mediaFile(i);
  final x = _numOpt(i, 'x', 'X %', fallback: 25, min: 0, max: 100);
  final y = _numOpt(i, 'y', 'Y %', fallback: 25, min: 0, max: 100);
  final w = _numOpt(i, 'w', 'Width %', fallback: 50, min: 1, max: 100);
  final h = _numOpt(i, 'h', 'Height %', fallback: 50, min: 1, max: 100);
  if (x + w > 100 || y + h > 100) {
    throw const ToolError(
      'That region runs past the edge of the video (X + width and '
      'Y + height must each be 100 or less).',
    );
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'blurred',
    ext: 'mp4',
    options: {
      'blurX': x / 100,
      'blurY': y / 100,
      'blurW': w / 100,
      'blurH': h / 100,
    },
    note:
        'The region is pixelated in every frame. Check the result '
        'before sharing — blur is not a guarantee against every '
        'recovery attempt.',
  );
}

Future<ToolResult> _watermarkVideo(ToolInput i, void Function(double) p) async {
  final f = await _mediaFile(i);
  var text = i.field('watermark');
  if (text.isEmpty) text = i.text.trim();
  if (text.isEmpty) {
    throw const ToolError('Type the watermark text first.');
  }
  if (text.length > 80) {
    throw const ToolError('Keep the watermark to 80 characters or less.');
  }
  return _transcodeResult(
    i,
    p,
    input: f,
    suffix: 'watermarked',
    ext: 'mp4',
    options: {'watermarkText': text},
    note: 'The text is drawn into the bottom-right of every frame.',
  );
}

img.ColorRgb8 _parseColor(String s, img.ColorRgb8 fallback) {
  var t = s.trim().replaceFirst('#', '');
  if (t.length == 3) t = t.split('').map((c) => '$c$c').join();
  final v = int.tryParse(t, radix: 16);
  if (v == null || t.length != 6) return fallback;
  return img.ColorRgb8((v >> 16) & 255, (v >> 8) & 255, v & 255);
}

/// Render a QR payload to PNG bytes, modules drawn by hand.
Uint8List _qrPng(
  String payload, {
  img.ColorRgb8? fg,
  img.ColorRgb8? bg,
  Uint8List? logoBytes,
  bool highEc = false,
}) {
  if (payload.isEmpty) {
    throw const ToolError('Nothing to put in the QR code yet.');
  }
  if (payload.length > 8000) {
    throw const ToolError(
      'That is too much text for one QR code. Shorten it and try again.',
    );
  }
  final QrImage qr;
  try {
    qr = QrImage(
      QrCode.fromData(
        data: payload,
        errorCorrectLevel: (highEc || logoBytes != null)
            ? QrErrorCorrectLevel.H
            : QrErrorCorrectLevel.M,
      ),
    );
  } on InputTooLongException {
    throw const ToolError(
      'That is too much text for one QR code. Shorten it and try again.',
    );
  }
  final modules = qr.moduleCount;
  const quiet = 4;
  final scale = max(4, 880 ~/ (modules + quiet * 2));
  final size = (modules + quiet * 2) * scale;
  final image = img.Image(width: size, height: size, numChannels: 3);
  img.fill(image, color: bg ?? img.ColorRgb8(255, 255, 255));
  final dark = fg ?? img.ColorRgb8(0, 0, 0);
  for (var r = 0; r < modules; r++) {
    for (var c = 0; c < modules; c++) {
      if (qr.isDark(r, c)) {
        img.fillRect(
          image,
          x1: (c + quiet) * scale,
          y1: (r + quiet) * scale,
          x2: (c + quiet + 1) * scale - 1,
          y2: (r + quiet + 1) * scale - 1,
          color: dark,
        );
      }
    }
  }
  if (logoBytes != null) {
    final logo = img.decodeImage(logoBytes);
    if (logo == null) {
      throw const ToolError('That logo file could not be read as an image.');
    }
    final target = (size * 0.22).round();
    final resized = img.copyResize(logo, width: target, height: target);
    final pad = (target * 0.12).round();
    final x = (size - target) ~/ 2, y = (size - target) ~/ 2;
    img.fillRect(
      image,
      x1: x - pad,
      y1: y - pad,
      x2: x + target + pad,
      y2: y + target + pad,
      color: bg ?? img.ColorRgb8(255, 255, 255),
    );
    img.compositeImage(image, resized, dstX: x, dstY: y);
  }
  return img.encodePng(image);
}

ToolResult _qrResult(String payload, {String? note}) =>
    ToolResult(imageBytes: _qrPng(payload), text: payload, note: note);

String _escQr(String s) =>
    s.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');

/// vCard / iCalendar text-value escaping (RFC 6350 / 5545): backslash,
/// comma, semicolon and newlines must be escaped, or a value containing
/// a newline can inject extra fields into the card/event.
String _escCard(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll('\r\n', '\\n')
    .replaceAll('\n', '\\n')
    .replaceAll('\r', '\\n')
    .replaceAll(',', '\\,')
    .replaceAll(';', '\\;');

/// Strip CR/LF from single-line fields (phone, email) so they cannot
/// inject extra lines into a QR payload.
String _oneLine(String s) => s.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

/// Fold a vCard/iCalendar line to <=75 octets with CRLF + space
/// continuations, as the specs require (long unfolded lines break
/// strict parsers).
String _foldLine(String line) {
  if (utf8.encode(line).length <= 75) return line;
  final out = StringBuffer();
  var col = 0;
  for (final rune in line.runes) {
    final ch = String.fromCharCode(rune);
    final w = utf8.encode(ch).length;
    if (col + w > 74) {
      out.write('\r\n ');
      col = 1;
    }
    out.write(ch);
    col += w;
  }
  return out.toString();
}

// ---------------------------------------------------------------- QR & barcode
Future<ToolResult> _scanImageFile(ToolInput i, String kind) async {
  if (i.files.isEmpty) {
    throw ToolError(
      'Use the camera scanner screen to scan live, or pick an image '
      'file here and $kind will be read from the picture.',
    );
  }
  final controller = ms.MobileScannerController();
  try {
    final capture = await controller.analyzeImage(i.file.path);
    final codes = capture?.barcodes ?? const <ms.Barcode>[];
    if (codes.isEmpty) {
      throw const ToolError(
        'No code was found in that image. Try a sharper, straighter photo.',
      );
    }
    final lines = codes
        .map(
          (c) =>
              '${c.format.name}: ${c.rawValue ?? c.displayValue ?? '(no text)'}',
        )
        .toList();
    return ToolResult(
      text: lines.join('\n'),
      bigNumber: '${codes.length}',
      bigLabel: codes.length == 1 ? 'code found' : 'codes found',
    );
  } on ToolError {
    rethrow;
  } catch (_) {
    throw const ToolError(
      'Reading codes from a picture is not available on this device. '
      'Use the camera scanner screen instead.',
    );
  } finally {
    await controller.dispose();
  }
}

Map<String, ToolHandler> _qrHandlers() => {
  'qr_code_generator_text': (i, p) async =>
      _qrResult(_needText(i, 'Type the text for the QR code first.')),
  'qr_code_generator_url': (i, p) async {
    var url = _needText(i, 'Type or paste the web address first.');
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(url)) {
      url = 'https://$url';
    }
    return _qrResult(url);
  },
  'wifi_qr_code_generator': (i, p) async {
    // SSID untrimmed too: leading/trailing spaces can be part of it.
    final ssid = i.fieldRaw('ssid');
    if (ssid.trim().isEmpty) {
      throw const ToolError('Fill in the WiFi name first.');
    }
    final secRaw = i.field('security', 'WPA').toUpperCase();
    final sec = secRaw.contains('WEP')
        ? 'WEP'
        : (secRaw.contains('NO') || secRaw.contains('OPEN'))
        ? 'nopass'
        : 'WPA';
    final hidden = i.field('hidden').toLowerCase().startsWith('y')
        ? 'H:true;'
        : '';
    // Password is taken untrimmed: spaces can be part of it.
    final password = i.fieldRaw('password');
    if (sec != 'nopass' && password.isEmpty) {
      throw ToolError(
        'Enter the WiFi password, or set security to nopass for an '
        'open network. A $sec code with no password will not connect.',
      );
    }
    if (sec == 'WPA' && password.length < 8) {
      throw const ToolError(
        'A WPA password is at least 8 characters. Check it, or set '
        'security to WEP/nopass if that is really the network type.',
      );
    }
    if (sec == 'WEP' && !const {5, 13, 10, 26}.contains(password.length)) {
      throw const ToolError(
        'A WEP key is 5 or 13 characters (or 10/26 hex digits). '
        'Check the key, or set security to WPA.',
      );
    }
    final payload =
        'WIFI:T:$sec;S:${_escQr(ssid)};'
        '${sec == 'nopass' ? '' : 'P:${_escQr(password)};'}$hidden;';
    return _qrResult(
      payload,
      note: 'Anyone who scans this can join that WiFi network.',
    );
  },
  'contact_vcard_qr_generator': (i, p) async {
    final name = _needField(i, 'name', 'the contact name');
    final b = StringBuffer(
      'BEGIN:VCARD\r\nVERSION:3.0\r\n${_foldLine('FN:${_escCard(name)}')}\r\n',
    );
    void add(String k, String v, {bool escape = true}) {
      if (v.isNotEmpty) {
        b.write('${_foldLine('$k:${escape ? _escCard(v) : _oneLine(v)}')}\r\n');
      }
    }

    add('TEL', i.field('phone'), escape: false);
    add('EMAIL', i.field('email'), escape: false);
    add('ORG', i.field('org'));
    add('TITLE', i.field('title'));
    add('URL', i.field('url'), escape: false);
    if (i.field('address').isNotEmpty) {
      b.write('${_foldLine('ADR:;;${_escCard(i.field('address'))};;;;')}\r\n');
    }
    b.write('END:VCARD');
    return _qrResult(b.toString());
  },
  'email_qr_generator': (i, p) async {
    final email = _needField(i, 'email', 'the email address');
    final q = <String>[
      if (i.field('subject').isNotEmpty)
        'subject=${Uri.encodeComponent(i.field('subject'))}',
      if (i.field('body').isNotEmpty)
        'body=${Uri.encodeComponent(i.field('body'))}',
    ];
    return _qrResult(
      'mailto:${_oneLine(email)}${q.isEmpty ? '' : '?${q.join('&')}'}',
    );
  },
  'sms_qr_generator': (i, p) async {
    final phone = _needField(i, 'phone', 'the phone number');
    final msg = i.field('message');
    return _qrResult(
      'SMSTO:${_oneLine(phone)}${msg.isEmpty ? '' : ':${msg.replaceAll(RegExp(r'[\r\n]+'), ' ')}'}',
    );
  },
  'phone_qr_generator': (i, p) async => _qrResult(
    'tel:${_needField(i, 'phone', 'the phone number').replaceAll(RegExp(r'[\s()-]'), '')}',
  ),
  'location_qr_generator': (i, p) async {
    final lat = double.tryParse(i.field('lat'));
    final lng = double.tryParse(i.field('lng'));
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      throw const ToolError(
        'Enter a valid latitude (-90 to 90) and longitude (-180 to 180).',
      );
    }
    final label = i.field('label');
    return _qrResult(
      'geo:$lat,$lng${label.isEmpty ? '' : '?q=$lat,$lng(${Uri.encodeComponent(label)})'}',
    );
  },
  'calendar_event_qr_generator': (i, p) async {
    final title = _needField(i, 'title', 'the event title');
    String stamp(String raw, String label) {
      final dt = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
      if (dt == null) {
        throw ToolError('Enter the $label like 2026-12-24 18:00.');
      }
      final u = dt.toUtc();
      String two(int v) => v.toString().padLeft(2, '0');
      return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
    }

    final startRaw = _needField(i, 'start', 'the start time');
    final start = stamp(startRaw, 'start');
    final endRaw = i.field('end');
    if (endRaw.isNotEmpty) {
      final s = DateTime.tryParse(startRaw.replaceFirst(' ', 'T'));
      final e = DateTime.tryParse(endRaw.replaceFirst(' ', 'T'));
      if (s != null && e != null && !e.isAfter(s)) {
        throw const ToolError('The end time must be after the start time.');
      }
    }
    String line(String k, String v) =>
        v.isEmpty ? '' : '${_foldLine('$k:${_escCard(v)}')}\r\n';
    final payload =
        'BEGIN:VEVENT\r\n${line('SUMMARY', title)}DTSTART:$start\r\n'
        '${endRaw.isEmpty ? '' : 'DTEND:${stamp(endRaw, 'end')}\r\n'}'
        '${line('LOCATION', i.field('location'))}'
        '${line('DESCRIPTION', i.field('description'))}'
        'END:VEVENT';
    return _qrResult(payload);
  },
  'qr_code_scanner': (i, p) => _scanImageFile(i, 'the QR code'),
  'barcode_scanner': (i, p) => _scanImageFile(i, 'the barcode'),
  'read_qr_from_image': (i, p) => _scanImageFile(i, 'the QR code'),
  'barcode_generator_ean_upc_code_128': (i, p) async {
    final rawData = _needText(i, 'Type the barcode number or text first.');
    final type = (i.choice.isNotEmpty ? i.choice : i.field('type', 'EAN-13'))
        .toUpperCase();
    // Spaces are real data in Code 128; only numeric codes ignore them.
    final data = type.contains('128')
        ? rawData
        : rawData.replaceAll(RegExp(r'\s'), '');
    if (type.contains('128') && data.length > 200) {
      throw const ToolError(
        'That is too long for one Code 128 barcode (200 characters max). '
        'Shorten it, or use a QR code for long text.',
      );
    }
    final bc.Barcode code;
    final String label;
    if (type.contains('128')) {
      code = bc.Barcode.code128();
      label = 'Code 128';
    } else if (type.contains('UPC')) {
      code = bc.Barcode.upcA();
      label = 'UPC-A';
    } else if (type.contains('EAN-8') || type.contains('EAN8')) {
      code = bc.Barcode.ean8();
      label = 'EAN-8';
    } else {
      code = bc.Barcode.ean13();
      label = 'EAN-13';
    }
    // Code 128 uses ~11 modules per character; widen the image so each
    // module stays at least 2 px instead of squeezing bars unscannably
    // thin into a fixed 960 px.
    final modules = label == 'Code 128' ? 11 * (data.length + 2) + 13 : 113;
    final w = max(960, modules * 2 + 80);
    const h = 360;
    final image = img.Image(width: w, height: h, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    try {
      code.verify(data);
      for (final el in code.make(
        data,
        width: w - 80.0,
        height: h - 110.0,
        drawText: false,
      )) {
        if (el is bc.BarcodeBar && el.black) {
          img.fillRect(
            image,
            x1: (40 + el.left).round(),
            y1: (30 + el.top).round(),
            x2: (40 + el.left + el.width).round() - 1,
            y2: (30 + el.top + el.height).round() - 1,
            color: img.ColorRgb8(0, 0, 0),
          );
        }
      }
    } on bc.BarcodeException catch (e) {
      throw ToolError(
        'That does not fit $label. ${e.message} Check the digits and try again.',
      );
    }
    // Caption: shrink the font, then truncate honestly, rather than
    // drawing text off the edge of the image.
    var caption = data;
    var font = img.arial24;
    var charW = 14;
    if (caption.length * charW > w - 40) {
      font = img.arial14;
      charW = 8;
    }
    var captionTruncated = false;
    if (caption.length * charW > w - 40) {
      final keep = max(1, (w - 40) ~/ charW - 1);
      caption = '${caption.substring(0, keep)}…';
      captionTruncated = true;
    }
    img.drawString(
      image,
      caption,
      font: font,
      x: max(0, (w - caption.length * charW) ~/ 2),
      y: h - 62,
      color: img.ColorRgb8(0, 0, 0),
    );
    return ToolResult(
      imageBytes: img.encodePng(image),
      text: data,
      note:
          '$label barcode. Keep the white border when printing.'
          '${captionTruncated ? ' The caption under the bars is shortened; the barcode itself holds the full text.' : ''}',
    );
  },
  'batch_qr_generator': (i, p) async {
    final lines = _needText(
      i,
      'Type one QR text per line first.',
    ).split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (lines.length > 500) {
      throw const ToolError(
        'That is more than 500 codes. Split the list and try again.',
      );
    }
    final archive = Archive();
    for (var n = 0; n < lines.length; n++) {
      final png = _qrPng(lines[n]);
      archive.addFile(
        ArchiveFile(
          'qr-${(n + 1).toString().padLeft(3, '0')}.png',
          png.length,
          png,
        ),
      );
      p((n + 1) / lines.length);
    }
    final zip = ZipEncoder().encode(archive);
    final file = await writeOut(i.outDir, 'qr-codes.zip', zip);
    return ToolResult(
      file: file,
      bigNumber: '${lines.length}',
      bigLabel: 'QR codes in the ZIP',
      note: 'One PNG per line, named qr-001.png, qr-002.png, and so on.',
    );
  },
  'qr_designer_colors_logo': (i, p) async {
    final payload = _needText(
      i,
      'Type the text or link for the QR code first.',
    );
    final fg = _parseColor(i.field('fg'), img.ColorRgb8(0, 0, 0));
    final bg = _parseColor(i.field('bg'), img.ColorRgb8(255, 255, 255));
    Uint8List? logo;
    if (i.files.isNotEmpty) {
      logo = await _readCapped(i.file, 16 * 1024 * 1024, 'Reading a logo');
    }
    return ToolResult(
      imageBytes: _qrPng(payload, fg: fg, bg: bg, logoBytes: logo),
      text: payload,
      note: logo == null
          ? 'Pick a logo image file to place it in the center. '
                'Keep strong contrast or scanners will struggle.'
          : 'Logo placed in the center with high error correction. '
                'Test-scan it before printing.',
    );
  },
  'scan_history_export': (i, p) async {
    final raw = i.field('history').isNotEmpty ? i.field('history') : i.text;
    final lines = raw
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      throw const ToolError(
        'No scans to export yet. Paste one scan per line, or scan something first.',
      );
    }
    String csvCell(String s) {
      // Neutralise spreadsheet formula injection: a scanned code starting
      // with = + - @ (or tab/CR) would run as a formula when the CSV is
      // opened in Excel/Sheets. A leading apostrophe forces text.
      final t = s.trimLeft();
      final dangerous = t.isNotEmpty && '=+-@\t\r|%'.contains(t[0]);
      final v = dangerous ? "'$s" : s;
      return '"${v.replaceAll('"', '""')}"';
    }

    final now = DateTime.now().toIso8601String();
    final csv = StringBuffer('number,scanned_text,exported_at\n');
    for (var n = 0; n < lines.length; n++) {
      csv.writeln('${n + 1},${csvCell(lines[n])},$now');
    }
    final file = await writeOut(
      i.outDir,
      'scan-history.csv',
      utf8.encode(csv.toString()),
    );
    return ToolResult(
      file: file,
      text: csv.toString(),
      bigNumber: '${lines.length}',
      bigLabel: 'scans exported',
    );
  },
};

// ---------------------------------------------------------------- security
const _words = [
  'apple',
  'river',
  'stone',
  'cloud',
  'tiger',
  'ocean',
  'maple',
  'candle',
  'harbor',
  'velvet',
  'orbit',
  'meadow',
  'copper',
  'willow',
  'falcon',
  'amber',
  'breeze',
  'canyon',
  'delta',
  'ember',
  'forest',
  'glacier',
  'harvest',
  'island',
  'juniper',
  'karma',
  'lantern',
  'magnet',
  'nectar',
  'onyx',
  'pepper',
  'quartz',
  'raven',
  'saffron',
  'tundra',
  'umbra',
  'violet',
  'walnut',
  'yonder',
  'zephyr',
  'atlas',
  'birch',
  'cobalt',
  'dune',
  'eclipse',
  'flint',
  'garnet',
  'hazel',
  'indigo',
  'jasmine',
  'kelp',
  'lunar',
  'marble',
  'nomad',
  'opal',
  'pine',
  'quiver',
  'ridge',
  'solar',
  'topaz',
  'urban',
  'voyage',
  'wheat',
  'xenon',
  'yellow',
  'zinc',
  'anchor',
  'beacon',
  'cedar',
  'drift',
  'echo',
  'fjord',
  'grove',
  'heron',
  'iris',
  'jolt',
  'keel',
  'lotus',
  'mist',
  'north',
  'oasis',
  'prism',
  'quest',
  'reef',
  'sable',
  'thorn',
  'ultra',
  'vault',
  'wisp',
  'yard',
  'zest',
  'arc',
  'bloom',
  'crest',
  'dawn',
  'elm',
  'fern',
  'glen',
  'haven',
  'isle',
  'jade',
  'kite',
  'lake',
  'moon',
  'nest',
  'oak',
  'peak',
  'rain',
  'snow',
  'tide',
  'vale',
  'wave',
  'yarn',
  'zen',
  'bold',
  'calm',
  'deep',
  'easy',
  'fair',
  'glad',
  'high',
  'iron',
  'just',
  'kind',
  'long',
  'mild',
  'neat',
  'open',
  'pure',
  'rich',
  'soft',
  'true',
  'vast',
  'warm',
  'wise',
];

Uint8List _deriveKey(String password, Uint8List salt) {
  final d = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
    ..init(pc.Pbkdf2Parameters(salt, 120000, 32));
  return d.process(Uint8List.fromList(utf8.encode(password)));
}

/// VRK1 format: magic(4) salt(16) nonce(12) ciphertext+tag.
Uint8List _encryptBytes(Uint8List plain, String password) {
  final salt = _randBytes(16), nonce = _randBytes(12);
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(
      true,
      pc.AEADParameters(
        pc.KeyParameter(_deriveKey(password, salt)),
        128,
        nonce,
        Uint8List(0),
      ),
    );
  // PointyCastle GCM process() already appends the 16-byte tag.
  final ct = cipher.process(plain);
  return Uint8List.fromList([...utf8.encode('VRK1'), ...salt, ...nonce, ...ct]);
}

Uint8List _decryptBytes(Uint8List blob, String password) {
  if (blob.length < 4 + 16 + 12 + 16 ||
      utf8.decode(blob.sublist(0, 4), allowMalformed: true) != 'VRK1') {
    throw const ToolError(
      'This was not encrypted by Vorinkit (or it is damaged), so it cannot be opened here.',
    );
  }
  final salt = blob.sublist(4, 20), nonce = blob.sublist(20, 32);
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(
      false,
      pc.AEADParameters(
        pc.KeyParameter(_deriveKey(password, salt)),
        128,
        nonce,
        Uint8List(0),
      ),
    );
  try {
    return cipher.process(blob.sublist(32));
  } catch (_) {
    throw const ToolError(
      'Wrong password, or the data was changed. Nothing was decrypted.',
    );
  }
}

String _passwordField(ToolInput i) {
  // Untrimmed: leading/trailing spaces may be part of the password, and
  // trimming here would silently change the key between lock/unlock.
  final v = i.fieldRaw('password');
  if (v.isEmpty) throw const ToolError('Fill in a password first.');
  return v;
}

pc.AsymmetricKeyPair<pc.RSAPublicKey, pc.RSAPrivateKey> _rsaKeyPair(int bits) {
  final fortuna = pc.FortunaRandom()..seed(pc.KeyParameter(_randBytes(32)));
  final gen = pc.RSAKeyGenerator()
    ..init(
      pc.ParametersWithRandom(
        pc.RSAKeyGeneratorParameters(BigInt.from(65537), bits, 64),
        fortuna,
      ),
    );
  final pair = gen.generateKeyPair();
  return pc.AsymmetricKeyPair<pc.RSAPublicKey, pc.RSAPrivateKey>(
    pair.publicKey,
    pair.privateKey,
  );
}

Uint8List _bigIntBytes(BigInt v) {
  if (v == BigInt.zero) return Uint8List.fromList([0]);
  final bytes = <int>[];
  var x = v;
  while (x > BigInt.zero) {
    bytes.add((x & BigInt.from(255)).toInt());
    x >>= 8;
  }
  return Uint8List.fromList(bytes.reversed.toList());
}

String _pem(String label, List<int> der) {
  final b64 = base64.encode(der);
  final lines = <String>[];
  for (var n = 0; n < b64.length; n += 64) {
    lines.add(b64.substring(n, min(n + 64, b64.length)));
  }
  return '-----BEGIN $label-----\n${lines.join('\n')}\n-----END $label-----\n';
}

// Shamir over GF(256), AES polynomial, generator 3.
final ({List<int> exp, List<int> log}) _gf = () {
  final exp = List<int>.filled(512, 0);
  final log = List<int>.filled(256, 0);
  var x = 1;
  for (var n = 0; n < 255; n++) {
    exp[n] = x;
    log[x] = n;
    var x2 = x << 1;
    if ((x2 & 0x100) != 0) x2 ^= 0x11b;
    x = (x2 ^ x) & 0xff; // multiply by 3
  }
  for (var n = 255; n < 512; n++) {
    exp[n] = exp[n - 255];
  }
  return (exp: exp, log: log);
}();
int _gfMul(int a, int b) =>
    (a == 0 || b == 0) ? 0 : _gf.exp[_gf.log[a] + _gf.log[b]];
int _gfDiv(int a, int b) {
  if (a == 0) return 0;
  if (b == 0) throw const ToolError('Those shares do not fit together.');
  return _gf.exp[(_gf.log[a] - _gf.log[b]) % 255];
}

String _base32Encode(Uint8List data) {
  const alpha = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final out = StringBuffer();
  var buffer = 0, bits = 0;
  for (final byte in data) {
    buffer = (buffer << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      out.write(alpha[(buffer >> (bits - 5)) & 31]);
      bits -= 5;
    }
  }
  if (bits > 0) out.write(alpha[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

Uint8List _base32Decode(String s) {
  const alpha = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final clean = s.toUpperCase().replaceAll(RegExp(r'[\s=-]'), '');
  final out = <int>[];
  var buffer = 0, bits = 0;
  for (final ch in clean.split('')) {
    final v = alpha.indexOf(ch);
    if (v < 0) {
      throw const ToolError(
        'That secret key has characters that do not belong in a TOTP secret. Copy it again from the service.',
      );
    }
    buffer = (buffer << 5) | v;
    bits += 5;
    if (bits >= 8) {
      out.add((buffer >> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  if (out.isEmpty) throw const ToolError('That secret key is empty.');
  return Uint8List.fromList(out);
}

Map<String, ToolHandler> _securityHandlers() => {
  'password_generator': (i, p) async {
    final length = _intField(i, 'length', 16, 4, 128);
    final count = _intField(i, 'count', 1, 1, 100);
    final symbols = !i.field('symbols', 'yes').toLowerCase().startsWith('n');
    var pool = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    if (symbols) pool += '!@#\$%^&*()-_=+[]{};:,.<>?';
    final out = List.generate(
      count,
      (_) =>
          List.generate(length, (_) => pool[_rng.nextInt(pool.length)]).join(),
    );
    return ToolResult(
      text: out.join('\n'),
      bigNumber: '$length',
      bigLabel: 'characters each',
      note:
          'Made on this device with a secure random generator. '
          'Look-alike characters (0/O, 1/l) are left out.',
    );
  },
  'passphrase_generator': (i, p) async {
    // Default 7 words from a ${_words.length}-word list + 3 digits:
    // about 7*log2(135)+10 = 60 bits. The old 5-word default was only
    // ~42 bits, which is not "hard to guess" offline.
    final words = _intField(i, 'words', 7, 4, 12);
    final count = _intField(i, 'count', 1, 1, 50);
    final out = List.generate(count, (_) {
      final picked = List.generate(
        words,
        (_) => _words[_rng.nextInt(_words.length)],
      );
      return '${picked.join('-')}-${_rng.nextInt(1000).toString().padLeft(3, '0')}';
    });
    final bits = (words * (log(_words.length) / ln2) + log(1000) / ln2).round();
    return ToolResult(
      text: out.join('\n'),
      bigNumber: '~$bits bits',
      bigLabel: '$words words + 3 digits',
      note:
          'About $bits bits of entropy from a ${_words.length}-word list. '
          '${bits < 55 ? 'That is on the low side for offline guessing — use more words for anything important. ' : ''}'
          'Easy to type; do not reuse it anywhere else.',
    );
  },
  'pin_generator': (i, p) async {
    final length = _intField(i, 'length', 6, 4, 12);
    final count = _intField(i, 'count', 1, 1, 100);
    const weak = {'1234', '0000', '1111', '123456', '654321', '000000'};
    final out = <String>[];
    while (out.length < count) {
      final pin = List.generate(length, (_) => _rng.nextInt(10)).join();
      if (!weak.contains(pin)) out.add(pin);
    }
    return ToolResult(text: out.join('\n'));
  },
  'password_strength_checker': (i, p) async {
    final pw = i.text;
    if (pw.isEmpty) throw const ToolError('Type the password to check first.');
    var pool = 0;
    if (RegExp(r'[a-z]').hasMatch(pw)) pool += 26;
    if (RegExp(r'[A-Z]').hasMatch(pw)) pool += 26;
    if (RegExp(r'[0-9]').hasMatch(pw)) pool += 10;
    if (RegExp(r'[^a-zA-Z0-9]').hasMatch(pw)) pool += 33;
    var entropy = pw.length * (log(max(pool, 1)) / ln2);
    // Pool math alone wildly overrates human-chosen passwords
    // (Password1! is not 66 bits). Attackers try dictionaries, leet
    // variants, keyboard walks, sequences and Capitalised+digit+symbol
    // patterns first, so cap/penalise those shapes hard.
    final lower = pw.toLowerCase();
    final leet = lower
        .replaceAll('0', 'o')
        .replaceAll('1', 'i')
        .replaceAll('3', 'e')
        .replaceAll('4', 'a')
        .replaceAll('5', 's')
        .replaceAll('7', 't')
        .replaceAll('@', 'a')
        .replaceAll('\$', 's');
    const common = [
      'password',
      'passwd',
      'qwerty',
      'letmein',
      'admin',
      'welcome',
      'iloveyou',
      'monkey',
      'dragon',
      'football',
      'baseball',
      'sunshine',
      'princess',
      'superman',
      'batman',
      'login',
      'master',
      'shadow',
      'ashley',
      'michael',
      'ninja',
      'mustang',
      'charlie',
      'jordan',
      'computer',
      'michelle',
      'jessica',
      'pepper',
      '111111',
      '123456',
      '123123',
      '654321',
      'abc123',
      'starwars',
      'whatever',
      'freedom',
      'trustno1',
      'hello',
      'secret',
      'summer',
      'winter',
      'internet',
    ];
    var commonHit = false;
    for (final bad in common) {
      if (lower.contains(bad) || leet.contains(bad)) commonHit = true;
    }
    if (commonHit) entropy = min(entropy, 28);
    // Core word + trailing digits/symbols (the Password1! shape), and
    // plain dictionary-ish single words, get little credit for the tail.
    final core = lower.replaceAll(RegExp(r'[^a-z]'), '');
    final stripped = lower.replaceAll(RegExp(r'[0-9!@#\$%^&*._-]+$'), '');
    if (RegExp(r'^[a-z]+$').hasMatch(stripped) &&
        stripped.length >= 4 &&
        stripped.length >= pw.length - 4) {
      entropy = min(entropy, 20 + stripped.length * 2.0);
    }
    if (core.length >= 4 && core.length == pw.length) {
      entropy = min(entropy, 15 + core.length * 2.0);
    }
    // Keyboard walks and ascending/descending runs.
    for (final walk in ['qwerty', 'asdf', 'zxcv', '1234', 'abcd', '0987']) {
      if (lower.contains(walk)) entropy -= 12;
    }
    var runPenalty = 0;
    for (var n = 2; n < pw.length; n++) {
      final a = pw.codeUnitAt(n - 2), b = pw.codeUnitAt(n - 1);
      final c = pw.codeUnitAt(n);
      if ((b - a == 1 && c - b == 1) || (a - b == 1 && b - c == 1)) {
        runPenalty += 3;
      }
    }
    entropy -= runPenalty;
    // A year anywhere is nearly free for an attacker to try.
    if (RegExp(r'(19|20)\d\d').hasMatch(pw)) entropy -= 8;
    // Repeated pattern (abcabc, aaaa).
    for (var unit = 1; unit <= pw.length ~/ 2; unit++) {
      if (pw.length % unit == 0 &&
          pw == pw.substring(0, unit) * (pw.length ~/ unit)) {
        entropy = min(entropy, unit * 6.0);
        break;
      }
    }
    var repeats = 0;
    for (var n = 1; n < pw.length; n++) {
      if (pw[n] == pw[n - 1]) repeats++;
    }
    entropy -= repeats * 2;
    entropy = max(entropy, 0);
    final label = entropy < 28
        ? 'Very weak'
        : entropy < 45
        ? 'Weak'
        : entropy < 65
        ? 'Okay'
        : entropy < 90
        ? 'Strong'
        : 'Very strong';
    final crack = entropy < 35
        ? 'a computer could guess this quickly'
        : entropy < 55
        ? 'hours to days for a determined attacker'
        : entropy < 75
        ? 'years for a determined attacker'
        : 'effectively out of reach for guessing';
    return ToolResult(
      text:
          '$label — roughly ${entropy.round()} bits at best; $crack. '
          'This is an estimate that penalises common words and '
          'patterns; only a randomly generated password really has '
          'the entropy its length suggests.\n'
          'Length ${pw.length}, character pool about $pool. '
          'Longer beats complicated: a 7-word passphrase is stronger '
          'than a short symbol soup. Checked only on this device; '
          'the password was not sent anywhere.',
      bigNumber: '${entropy.round()} bits',
      bigLabel: label,
    );
  },
  'md5_hash_generator': (i, p) async => _hashResult(
    i,
    cr.md5,
    'MD5',
    'MD5 is broken for security. Fine for checksums, never for passwords.',
  ),
  'sha_1_hash_generator': (i, p) async => _hashResult(
    i,
    cr.sha1,
    'SHA-1',
    'SHA-1 is retired for security. Prefer SHA-256.',
  ),
  'sha_256_hash_generator': (i, p) async =>
      _hashResult(i, cr.sha256, 'SHA-256', null),
  'sha_512_hash_generator': (i, p) async =>
      _hashResult(i, cr.sha512, 'SHA-512', null),
  'hmac_generator': (i, p) async {
    final key = i.fieldRaw('key');
    if (key.isEmpty) throw const ToolError('Fill in the secret key first.');
    final algo = i.field('algo', 'SHA-256').toUpperCase();
    final hash = algo.contains('512')
        ? cr.sha512
        : algo.contains('SHA-1') || algo == 'SHA1'
        ? cr.sha1
        : cr.sha256;
    final mac = cr.Hmac(
      hash,
      utf8.encode(key),
    ).convert(utf8.encode(_needText(i)));
    return ToolResult(text: mac.toString(), bigLabel: 'HMAC-$algo');
  },
  'encrypt_text': (i, p) async {
    final blob = _encryptBytes(
      Uint8List.fromList(utf8.encode(_needText(i))),
      _passwordField(i),
    );
    return ToolResult(
      text: base64.encode(blob),
      note:
          'AES-256-GCM with a password-derived key (PBKDF2, 120k '
          'rounds). Anyone with this text still needs your password. '
          'If you forget it, this cannot be opened.',
    );
  },
  'decrypt_text': (i, p) async {
    Uint8List blob;
    try {
      blob = base64.decode(_needText(i).replaceAll(RegExp(r'\s'), ''));
    } catch (_) {
      throw const ToolError(
        'That does not look like encrypted text from this app.',
      );
    }
    final plain = _decryptBytes(blob, _passwordField(i));
    return ToolResult(text: utf8.decode(plain, allowMalformed: true));
  },
  'encrypt_file': (i, p) async {
    final bytes = await _readCapped(
      i.file,
      128 * 1024 * 1024,
      'Encrypting a file',
    );
    p(0.3);
    final blob = _encryptBytes(bytes, _passwordField(i));
    final file = await writeOut(i.outDir, '${baseName(i.file.path)}.vrk', blob);
    p(1);
    return ToolResult(
      file: file,
      bigNumber: fmtBytes(blob.length),
      bigLabel: 'encrypted file',
      note:
          'AES-256-GCM. Keep the password somewhere safe — '
          'without it this file cannot be opened.',
    );
  },
  'decrypt_file': (i, p) async {
    final bytes = await _readCapped(
      i.file,
      128 * 1024 * 1024,
      'Decrypting a file',
    );
    p(0.3);
    final plain = _decryptBytes(bytes, _passwordField(i));
    var name = baseName(i.file.path);
    if (name.endsWith('.vrk')) name = name.substring(0, name.length - 4);
    final file = await writeOut(i.outDir, name, plain);
    p(1);
    return ToolResult(
      file: file,
      bigNumber: fmtBytes(plain.length),
      bigLabel: 'decrypted file',
    );
  },
  'totp_authenticator': (i, p) async {
    var secretText = i.fieldRaw('secret');
    var fresh = false;
    if (secretText.isEmpty && i.text.trim().isNotEmpty) {
      secretText = i.text.trim();
    }
    Uint8List secret;
    if (secretText.isEmpty) {
      secret = _randBytes(20);
      secretText = _base32Encode(secret);
      fresh = true;
    } else {
      secret = _base32Decode(secretText);
      secretText = _base32Encode(secret);
    }
    final digits = _intField(i, 'digits', 6, 6, 8) == 8 ? 8 : 6;
    final counter = DateTime.now().millisecondsSinceEpoch ~/ 30000;
    final msg = ByteData(8)..setUint64(0, counter);
    final mac = cr.Hmac(cr.sha1, secret).convert(msg.buffer.asUint8List());
    final offset = mac.bytes.last & 0x0f;
    final binary =
        ((mac.bytes[offset] & 0x7f) << 24) |
        (mac.bytes[offset + 1] << 16) |
        (mac.bytes[offset + 2] << 8) |
        mac.bytes[offset + 3];
    final code = (binary % pow(10, digits)).toString().padLeft(digits, '0');
    final account = i.field('account', 'account');
    final issuer = i.field('issuer', 'Vorinkit');
    final uri =
        'otpauth://totp/${Uri.encodeComponent(issuer)}:'
        '${Uri.encodeComponent(account)}?secret=$secretText'
        '&issuer=${Uri.encodeComponent(issuer)}&digits=$digits&period=30';
    final secondsLeft =
        30 - (DateTime.now().millisecondsSinceEpoch ~/ 1000) % 30;
    return ToolResult(
      text:
          'Code: $code  (changes in ${secondsLeft}s)\n'
          'Secret: $secretText\n$uri',
      imageBytes: _qrPng(uri),
      bigNumber: code,
      bigLabel: 'one-time code',
      note: fresh
          ? 'A new secret was made. Scan the QR with your '
                'authenticator app, or keep the secret text safe. '
                'This screen does not store it for you.'
          : 'Code for the current 30-second window.',
    );
  },
  'backup_codes_generator': (i, p) async {
    final count = _intField(i, 'count', 10, 1, 50);
    const alpha = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    String group() =>
        List.generate(4, (_) => alpha[_rng.nextInt(alpha.length)]).join();
    final codes = List.generate(count, (_) => '${group()}-${group()}');
    return ToolResult(
      text: codes.join('\n'),
      note:
          'Print or write these down and keep them offline. '
          'Each code should work only once.',
    );
  },
  'random_hex_generator': (i, p) async {
    final bytes = _intField(i, 'bytes', 16, 1, 1024);
    final count = _intField(i, 'count', 1, 1, 100);
    return ToolResult(
      text: List.generate(count, (_) => _hex(_randBytes(bytes))).join('\n'),
    );
  },
  'random_bytes_generator': (i, p) async {
    final bytes = _intField(i, 'bytes', 32, 1, 4096);
    final count = _intField(i, 'count', 1, 1, 100);
    return ToolResult(
      text: List.generate(
        count,
        (_) => base64.encode(_randBytes(bytes)),
      ).join('\n'),
      note: 'Base64 of secure random bytes, made on this device.',
    );
  },
  'hide_text_in_image_steganography': (i, p) async {
    final secret = i.fieldRaw('secret').isNotEmpty
        ? i.fieldRaw('secret')
        : (i.text.isNotEmpty
              ? i.text
              : _needText(i, 'Type the secret text first.'));
    final decoded = img.decodeImage(
      await _readCapped(i.file, 32 * 1024 * 1024, 'Hiding text in an image'),
    );
    if (decoded == null) {
      throw const ToolError('That file could not be read as an image.');
    }
    if (decoded.width * decoded.height > 60000000) {
      throw const ToolError(
        'That image is too large to process here (over 60 megapixels). '
        'Use a smaller copy.',
      );
    }
    final image = decoded.convert(numChannels: 4);
    final payload = Uint8List.fromList([
      ...utf8.encode('VRK1'),
      ...(ByteData(
        4,
      )..setUint32(0, utf8.encode(secret).length)).buffer.asUint8List(),
      ...utf8.encode(secret),
    ]);
    final capacity = image.width * image.height * 3 ~/ 8;
    if (payload.length > capacity) {
      throw ToolError(
        'That text is too long for this image. It can hide about '
        '$capacity bytes; use a bigger image or shorter text.',
      );
    }
    var bit = 0;
    final totalBits = payload.length * 8;
    outer:
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final px = image.getPixel(x, y);
        final channels = [px.r.toInt(), px.g.toInt(), px.b.toInt()];
        for (var c = 0; c < 3; c++) {
          if (bit >= totalBits) break outer;
          final b = (payload[bit >> 3] >> (7 - (bit & 7))) & 1;
          channels[c] = (channels[c] & 0xfe) | b;
          bit++;
        }
        // Preserve the original alpha instead of flattening the image
        // to fully opaque.
        image.setPixelRgba(
          x,
          y,
          channels[0],
          channels[1],
          channels[2],
          px.a.toInt(),
        );
      }
      if (y % 64 == 0) p(y / image.height);
    }
    final png = img.encodePng(image);
    final file = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-hidden.png',
      png,
    );
    return ToolResult(
      file: file,
      imageBytes: png,
      note:
          'Text hidden in the image pixels; transparency (alpha) is '
          'preserved. Send the PNG as a file — apps that recompress '
          'photos (most chats) will destroy the hidden text.',
    );
  },
  'extract_hidden_text_from_image': (i, p) async {
    final decoded = img.decodeImage(
      await _readCapped(
        i.file,
        32 * 1024 * 1024,
        'Reading hidden text from an image',
      ),
    );
    if (decoded == null) {
      throw const ToolError('That file could not be read as an image.');
    }
    if (decoded.width * decoded.height > 60000000) {
      throw const ToolError(
        'That image is too large to scan here (over 60 megapixels). '
        'Use a smaller copy.',
      );
    }
    final image = decoded.convert(numChannels: 4);
    // Stream LSBs into bytes on the fly and stop as soon as the payload
    // is read, instead of building a per-bit list for the whole image
    // (3 ints per pixel — gigabytes on a large photo).
    Iterable<int> lsbBytes() sync* {
      var acc = 0, filled = 0;
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          final px = image.getPixel(x, y);
          for (final v in [
            px.r.toInt() & 1,
            px.g.toInt() & 1,
            px.b.toInt() & 1,
          ]) {
            acc = (acc << 1) | v;
            if (++filled == 8) {
              yield acc;
              acc = 0;
              filled = 0;
            }
          }
        }
      }
    }

    final it = lsbBytes().iterator;
    Uint8List takeBytes(int count) {
      final out = Uint8List(count);
      for (var n = 0; n < count; n++) {
        if (!it.moveNext()) {
          throw const ToolError('No hidden text was found in this image.');
        }
        out[n] = it.current;
      }
      return out;
    }

    if (utf8.decode(takeBytes(4), allowMalformed: true) != 'VRK1') {
      throw const ToolError(
        'No hidden Vorinkit text was found in this image. It may '
        'have been recompressed, or nothing was hidden in it.',
      );
    }
    final len = ByteData.sublistView(takeBytes(4)).getUint32(0);
    final capacity = image.width * image.height * 3 ~/ 8 - 8;
    if (len > capacity) {
      throw const ToolError('The hidden data in this image is damaged.');
    }
    return ToolResult(text: utf8.decode(takeBytes(len), allowMalformed: true));
  },
  'secure_notes_vault': (i, p) async {
    final mode = (i.choice.isNotEmpty ? i.choice : i.field('mode', 'lock'))
        .toLowerCase();
    final password = _passwordField(i);
    if (mode.contains('unlock') || mode.contains('open')) {
      Uint8List blob;
      try {
        blob = base64.decode(_needText(i).replaceAll(RegExp(r'\s'), ''));
      } catch (_) {
        throw const ToolError('Paste a locked note made by this vault first.');
      }
      return ToolResult(
        text: utf8.decode(_decryptBytes(blob, password), allowMalformed: true),
        note: 'Unlocked on this device only.',
      );
    }
    final blob = _encryptBytes(
      Uint8List.fromList(utf8.encode(_needText(i, 'Type the note first.'))),
      password,
    );
    return ToolResult(
      text: base64.encode(blob),
      note:
          'Locked note (AES-256-GCM). Save this text wherever you '
          'like; it only opens with your vault password. The vault '
          'screen keeps your notes list — this engine locks and '
          'unlocks the note itself.',
    );
  },
  'ssh_key_generator': (i, p) => _sshKey(i, p),
  'pgp_key_generator': (i, p) async {
    final name = _needField(i, 'name', 'your name');
    final email = _needField(i, 'email', 'your email');
    final passphrase = i.fieldRaw('passphrase');
    final type = i.field('type', 'curve25519').toLowerCase();
    p(0.2);
    final key = pg.OpenPGP.generateKey(
      ['$name <$email>'],
      passphrase,
      type: type.contains('rsa') ? pg.KeyType.rsa : pg.KeyType.curve25519,
    );
    p(0.9);
    final priv = key.armor();
    final pub = key.publicKey.armor();
    final privFile = await writeOut(
      i.outDir,
      'pgp-private-key.asc',
      utf8.encode(priv),
    );
    final pubFile = await writeOut(
      i.outDir,
      'pgp-public-key.asc',
      utf8.encode(pub),
    );
    return ToolResult(
      text: 'Fingerprint: ${_hex(key.fingerprint).toUpperCase()}\n\n$pub',
      file: pubFile,
      files: [pubFile, privFile],
      note: passphrase.isEmpty
          ? 'WARNING: no passphrase was set — anyone who gets the '
                'private key file can read your mail and sign as you, '
                'with nothing else needed. Keep it secret and backed '
                'up, or regenerate with a passphrase.'
          : passphrase.length < 8
          ? 'WARNING: that passphrase is short (under 8 characters), '
                'so the private key file is only weakly protected. '
                'Share the public key freely; keep the private key secret.'
          : 'Share the public key freely. Keep the private key '
                'secret; it is protected by your passphrase.',
    );
  },
  'self_signed_certificate_generator': (i, p) => _selfSignedCert(i, p),
  'secret_sharing_split_a_secret': (i, p) async {
    final mode = (i.choice.isNotEmpty ? i.choice : i.field('mode', 'split'))
        .toLowerCase();
    if (mode.contains('combine') || mode.contains('rebuild')) {
      final shares = <(int, Uint8List)>[];
      for (final line in _needText(
        i,
        'Paste the shares, one per line.',
      ).split('\n')) {
        final token = line.trim().split(RegExp(r'\s+')).last;
        if (token.isEmpty) continue;
        Uint8List raw;
        try {
          raw = base64.decode(token);
        } catch (_) {
          continue;
        }
        if (raw.length >= 2) shares.add((raw[0], raw.sublist(1)));
      }
      if (shares.length < 2) {
        throw const ToolError('Paste at least 2 valid shares, one per line.');
      }
      final len = shares.first.$2.length;
      if (shares.any((s) => s.$2.length != len)) {
        throw const ToolError(
          'Those shares are different lengths — they do not belong together.',
        );
      }
      final secret = Uint8List(len);
      for (var byte = 0; byte < len; byte++) {
        var acc = 0;
        for (var a = 0; a < shares.length; a++) {
          var num = 1, den = 1;
          for (var b = 0; b < shares.length; b++) {
            if (a == b) continue;
            num = _gfMul(num, shares[b].$1);
            den = _gfMul(den, shares[a].$1 ^ shares[b].$1);
          }
          acc ^= _gfMul(shares[a].$2[byte], _gfDiv(num, den));
        }
        secret[byte] = acc;
      }
      return ToolResult(
        text: utf8.decode(secret, allowMalformed: true),
        note:
            'Rebuilt from ${shares.length} shares. If the text '
            'looks like nonsense, a share is wrong or missing.',
      );
    }
    final secret = utf8.encode(_needText(i, 'Type the secret first.'));
    final total = _intField(i, 'shares', 5, 2, 20);
    final threshold = _intField(i, 'threshold', 3, 2, 20);
    if (threshold > total) {
      throw const ToolError(
        'Shares needed to rebuild cannot be more than the total shares.',
      );
    }
    // Random polynomial per byte, constant term = secret byte.
    final coeffs = List.generate(
      secret.length,
      (_) => _randBytes(threshold - 1),
    );
    final lines = <String>[];
    for (var x = 1; x <= total; x++) {
      final y = Uint8List(secret.length);
      for (var byte = 0; byte < secret.length; byte++) {
        var acc = secret[byte];
        var xPow = x;
        for (var c = 0; c < threshold - 1; c++) {
          acc ^= _gfMul(coeffs[byte][c], xPow);
          xPow = _gfMul(xPow, x);
        }
        y[byte] = acc;
      }
      lines.add('Share $x: ${base64.encode([x, ...y])}');
      p(x / total);
    }
    return ToolResult(
      text: lines.join('\n'),
      bigNumber: '$threshold of $total',
      bigLabel: 'shares needed',
      note:
          'Give each share to a different person or place. Any '
          '$threshold shares rebuild the secret; fewer reveal '
          'nothing. To rebuild, set mode to combine and paste the '
          'shares one per line.',
    );
  },
};

class _DigestSink implements Sink<cr.Digest> {
  cr.Digest? value;
  @override
  void add(cr.Digest data) => value = data;
  @override
  void close() {}
}

Future<ToolResult> _hashResult(
  ToolInput i,
  cr.Hash hash,
  String label,
  String? note,
) async {
  if (i.files.isNotEmpty) {
    // Stream the file through the hash in chunks: any size works and
    // memory stays flat, unlike readAsBytes + convert.
    final sink = _DigestSink();
    final input = hash.startChunkedConversion(sink);
    await for (final chunk in i.file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return ToolResult(
      text: sink.value.toString(),
      bigLabel: '$label of ${baseName(i.file.path)}',
      note: note,
    );
  }
  return ToolResult(
    text: hash.convert(utf8.encode(_needText(i))).toString(),
    bigLabel: label,
    note: note,
  );
}

Uint8List _sshString(List<int> b) => Uint8List.fromList([
  ...(ByteData(4)..setUint32(0, b.length)).buffer.asUint8List(),
  ...b,
]);
Uint8List _sshMpint(BigInt v) {
  var bytes = _bigIntBytes(v);
  if ((bytes.first & 0x80) != 0) bytes = Uint8List.fromList([0, ...bytes]);
  return _sshString(bytes);
}

Future<ToolResult> _sshKey(ToolInput i, void Function(double) p) async {
  final bits = _intField(i, 'bits', 3072, 2048, 4096);
  final comment = i.field('comment', 'vorinkit');
  p(0.1);
  final pair = _rsaKeyPair(bits);
  p(0.8);
  final pub = pair.publicKey, priv = pair.privateKey;
  final pubBlob = Uint8List.fromList([
    ..._sshString(utf8.encode('ssh-rsa')),
    ..._sshMpint(pub.publicExponent!),
    ..._sshMpint(pub.modulus!),
  ]);
  final pubLine = 'ssh-rsa ${base64.encode(pubBlob)} $comment';
  final check = _rng.nextInt(0xffffffff);
  final iqmp = priv.q!.modInverse(priv.p!);
  var privBlock = Uint8List.fromList([
    ...(ByteData(4)..setUint32(0, check)).buffer.asUint8List(),
    ...(ByteData(4)..setUint32(0, check)).buffer.asUint8List(),
    ..._sshString(utf8.encode('ssh-rsa')),
    ..._sshMpint(priv.modulus!),
    ..._sshMpint(pub.publicExponent!),
    ..._sshMpint(priv.privateExponent!),
    ..._sshMpint(iqmp),
    ..._sshMpint(priv.p!),
    ..._sshMpint(priv.q!),
    ..._sshString(utf8.encode(comment)),
  ]);
  final padLen = 8 - (privBlock.length % 8);
  privBlock = Uint8List.fromList([
    ...privBlock,
    ...List.generate(padLen, (n) => n + 1),
  ]);
  final blob = Uint8List.fromList([
    ...utf8.encode('openssh-key-v1\u0000'),
    ..._sshString(utf8.encode('none')),
    ..._sshString(utf8.encode('none')),
    ..._sshString(const []),
    ...(ByteData(4)..setUint32(0, 1)).buffer.asUint8List(),
    ..._sshString(pubBlob),
    ..._sshString(privBlock),
  ]);
  final privPem = _pem('OPENSSH PRIVATE KEY', blob);
  final privFile = await writeOut(i.outDir, 'id_rsa', utf8.encode(privPem));
  final pubFile = await writeOut(
    i.outDir,
    'id_rsa.pub',
    utf8.encode('$pubLine\n'),
  );
  p(1);
  return ToolResult(
    text: pubLine,
    file: pubFile,
    files: [pubFile, privFile],
    bigNumber: 'RSA $bits',
    bigLabel: 'SSH key pair',
    note:
        'Add the public key (shown) to your server. The private key '
        'file id_rsa has no passphrase — keep it secret, and set its '
        'permissions to owner-only (chmod 600) on the computer.',
  );
}

// Minimal DER writer for the self-signed certificate.
Uint8List _der(int tag, List<int> content) {
  final len = content.length;
  final lenBytes = len < 128
      ? [len]
      : len < 256
      ? [0x81, len]
      : [0x82, len >> 8, len & 255];
  return Uint8List.fromList([tag, ...lenBytes, ...content]);
}

Uint8List _derSeq(List<List<int>> parts) =>
    _der(0x30, parts.expand((e) => e).toList());
Uint8List _derSet(List<List<int>> parts) =>
    _der(0x31, parts.expand((e) => e).toList());
Uint8List _derInt(BigInt v) {
  var bytes = _bigIntBytes(v);
  if ((bytes.first & 0x80) != 0) bytes = Uint8List.fromList([0, ...bytes]);
  return _der(0x02, bytes);
}

Uint8List _derOid(List<int> arcs) {
  final out = <int>[arcs[0] * 40 + arcs[1]];
  for (final arc in arcs.skip(2)) {
    final stack = <int>[arc & 0x7f];
    var v = arc >> 7;
    while (v > 0) {
      stack.add(0x80 | (v & 0x7f));
      v >>= 7;
    }
    out.addAll(stack.reversed);
  }
  return _der(0x06, out);
}

Uint8List _derUtf8(String s) => _der(0x0c, utf8.encode(s));
Uint8List _derNull() => Uint8List.fromList([0x05, 0x00]);
Uint8List _derBitString(List<int> b) => _der(0x03, [0, ...b]);
Uint8List _derUtc(DateTime dt) {
  final u = dt.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return _der(
    0x17,
    ascii.encode(
      '${two(u.year % 100)}${two(u.month)}${two(u.day)}${two(u.hour)}${two(u.minute)}${two(u.second)}Z',
    ),
  );
}

Future<ToolResult> _selfSignedCert(ToolInput i, void Function(double) p) async {
  final cn = _needField(i, 'cn', 'a name or domain');
  final days = _intField(i, 'days', 365, 1, 3650);
  final bits = _intField(i, 'bits', 2048, 2048, 4096);
  p(0.1);
  final pair = _rsaKeyPair(bits);
  p(0.7);
  final pub = pair.publicKey, priv = pair.privateKey;
  final sha256Rsa = _derSeq([
    _derOid([1, 2, 840, 113549, 1, 1, 11]),
    _derNull(),
  ]);
  final name = _derSeq([
    _derSet([
      _derSeq([
        _derOid([2, 5, 4, 3]),
        _derUtf8(cn),
      ]),
    ]),
  ]);
  final now = DateTime.now();
  final spki = _derSeq([
    _derSeq([
      _derOid([1, 2, 840, 113549, 1, 1, 1]),
      _derNull(),
    ]),
    _derBitString(
      _derSeq([_derInt(pub.modulus!), _derInt(pub.publicExponent!)]),
    ),
  ]);
  final extensions = _der(0xa3, [
    ..._derSeq([
      // basicConstraints CA:FALSE
      _derSeq([
        _derOid([2, 5, 29, 19]),
        _der(0x04, _derSeq([])),
      ]),
      // subjectAltName DNS:cn (only if it looks like a hostname)
      if (RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(cn) && cn.contains('.'))
        _derSeq([
          _derOid([2, 5, 29, 17]),
          _der(0x04, _derSeq([_der(0x82, ascii.encode(cn))])),
        ]),
    ]),
  ]);
  final serialBytes = _randBytes(16);
  serialBytes[0] &= 0x7f;
  final tbs = _derSeq([
    _der(0xa0, _derInt(BigInt.two)),
    _derInt(BigInt.parse(_hex(serialBytes), radix: 16)),
    sha256Rsa,
    name,
    _derSeq([
      _derUtc(now.subtract(const Duration(days: 1))),
      _derUtc(now.add(Duration(days: days))),
    ]),
    name,
    spki,
    extensions,
  ]);
  final signer = pc.RSASigner(pc.SHA256Digest(), '0609608648016503040201')
    ..init(true, pc.PrivateKeyParameter<pc.RSAPrivateKey>(priv));
  final signature = signer.generateSignature(tbs).bytes;
  final cert = _derSeq([tbs, sha256Rsa, _derBitString(signature)]);
  final certPem = _pem('CERTIFICATE', cert);
  // PKCS#1 private key.
  final dp = priv.privateExponent! % (priv.p! - BigInt.one);
  final dq = priv.privateExponent! % (priv.q! - BigInt.one);
  final qinv = priv.q!.modInverse(priv.p!);
  final keyDer = _derSeq([
    _derInt(BigInt.zero),
    _derInt(priv.modulus!),
    _derInt(pub.publicExponent!),
    _derInt(priv.privateExponent!),
    _derInt(priv.p!),
    _derInt(priv.q!),
    _derInt(dp),
    _derInt(dq),
    _derInt(qinv),
  ]);
  final keyPem = _pem('RSA PRIVATE KEY', keyDer);
  final certFile = await writeOut(
    i.outDir,
    'certificate.crt',
    utf8.encode(certPem),
  );
  final keyFile = await writeOut(
    i.outDir,
    'private-key.key',
    utf8.encode(keyPem),
  );
  p(1);
  return ToolResult(
    text: certPem,
    file: certFile,
    files: [certFile, keyFile],
    bigNumber: '$days days',
    bigLabel: 'self-signed for $cn',
    note:
        'Self-signed: browsers will warn visitors because no trusted '
        'authority vouches for it. Fine for your own server, testing, '
        'or local HTTPS. Keep private-key.key secret.',
  );
}

// ---------------------------------------------------------------- audio (WAV)
class _Wav {
  int sampleRate;
  int channels;
  Float64List samples; // interleaved, -1..1
  _Wav(this.sampleRate, this.channels, this.samples);
  int get frames => samples.length ~/ channels;
  double get seconds => frames / sampleRate;
}

bool _isWav(Uint8List b) =>
    b.length > 44 &&
    ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
    ascii.decode(b.sublist(8, 12), allowInvalid: true) == 'WAVE';

_Wav _parseWav(Uint8List b, String fileName) {
  if (!_isWav(b)) {
    throw ToolError(
      '"$fileName" is not a WAV file. This tool works on WAV audio in '
      'this tool; convert it to WAV first with the MP3/M4A/FLAC/OGG '
      'to WAV tools.',
    );
  }
  final view = ByteData.sublistView(b);
  int? format, channels, rate, bits;
  Uint8List? data;
  var pos = 12;
  while (pos + 8 <= b.length) {
    final id = ascii.decode(b.sublist(pos, pos + 4), allowInvalid: true);
    final size = view.getUint32(pos + 4, Endian.little);
    final start = pos + 8;
    final available = b.length - start;
    if (id == 'fmt ') {
      if (size < 16 || available < 16) {
        throw const ToolError(
          'That WAV file looks damaged — its format header is cut off.',
        );
      }
      format = view.getUint16(start, Endian.little);
      channels = view.getUint16(start + 2, Endian.little);
      rate = view.getUint32(start + 4, Endian.little);
      bits = view.getUint16(start + 14, Endian.little);
      if (format == 65534 && size >= 26 && available >= 26) {
        format = view.getUint16(start + 24, Endian.little);
      }
    } else if (id == 'data') {
      // A declared size past the end of file means a truncated file:
      // take what is actually there rather than reading out of bounds.
      data = b.sublist(start, start + min(size, available));
      if (size > available) break;
    }
    if (size > available) break; // truncated trailing chunk
    pos = start + size + (size.isOdd ? 1 : 0);
  }
  if (data == null || format == null || channels == null || rate == null) {
    throw const ToolError(
      'That WAV file looks damaged — no audio data was found.',
    );
  }
  if (channels < 1 || channels > 8 || rate < 1000 || rate > 384000) {
    throw const ToolError(
      'That WAV file looks damaged — its channel count or sample rate '
      'is not believable.',
    );
  }
  // Only PCM (1) and IEEE float (3) are decoded here. Anything else
  // (A-law, MP3-in-WAV, ADPCM...) must not be silently treated as PCM.
  if (format != 1 && format != 3) {
    throw ToolError(
      'That WAV uses audio format $format, which this tool cannot '
      'decode yet (only plain PCM and float WAV). Convert it to '
      'standard WAV first.',
    );
  }
  final bitDepth = bits ?? 16;
  final validBits = format == 3 ? const {32, 64} : const {8, 16, 24, 32};
  if (!validBits.contains(bitDepth)) {
    throw ToolError(
      'That WAV uses $bitDepth-bit samples, which this tool cannot read yet.',
    );
  }
  final bytesPerSample = bitDepth ~/ 8;
  // Whole frames only: a partial final frame is dropped, not misread.
  final frames = data.length ~/ (bytesPerSample * channels);
  if (frames == 0) {
    throw const ToolError('That WAV file has no complete audio frames.');
  }
  final count = frames * channels;
  final samples = Float64List(count);
  final dv = ByteData.sublistView(data);
  for (var n = 0; n < count; n++) {
    final o = n * bytesPerSample;
    double v;
    if (format == 3) {
      v = bitDepth == 64
          ? dv.getFloat64(o, Endian.little)
          : dv.getFloat32(o, Endian.little);
    } else if (bitDepth == 8) {
      v = (data[o] - 128) / 128;
    } else if (bitDepth == 16) {
      v = dv.getInt16(o, Endian.little) / 32768;
    } else if (bitDepth == 24) {
      var s = data[o] | (data[o + 1] << 8) | (data[o + 2] << 16);
      if ((s & 0x800000) != 0) s -= 0x1000000;
      v = s / 8388608;
    } else {
      v = dv.getInt32(o, Endian.little) / 2147483648;
    }
    samples[n] = v.isFinite ? v.clamp(-1.0, 1.0) : 0;
  }
  return _Wav(rate, channels, samples);
}

Uint8List _writeWav(_Wav w, {int bits = 16}) {
  final bytesPerSample = bits ~/ 8;
  final dataLen = w.samples.length * bytesPerSample;
  final out = ByteData(44 + dataLen);
  void tag(int o, String s) {
    for (var n = 0; n < 4; n++) {
      out.setUint8(o + n, s.codeUnitAt(n));
    }
  }

  tag(0, 'RIFF');
  out.setUint32(4, 36 + dataLen, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, w.channels, Endian.little);
  out.setUint32(24, w.sampleRate, Endian.little);
  out.setUint32(28, w.sampleRate * w.channels * bytesPerSample, Endian.little);
  out.setUint16(32, w.channels * bytesPerSample, Endian.little);
  out.setUint16(34, bits, Endian.little);
  tag(36, 'data');
  out.setUint32(40, dataLen, Endian.little);
  for (var n = 0; n < w.samples.length; n++) {
    final v = w.samples[n].clamp(-1.0, 1.0);
    if (bits == 8) {
      out.setUint8(44 + n, ((v * 127) + 128).round().clamp(0, 255));
    } else {
      out.setInt16(44 + n * 2, (v * 32767).round(), Endian.little);
    }
  }
  return out.buffer.asUint8List();
}

Future<_Wav> _loadWav(ToolInput i, [int index = 0]) async {
  if (i.files.length <= index) throw const ToolError('Pick a WAV file first.');
  final f = i.files[index];
  return _parseWav(
    await _readCapped(f, 128 * 1024 * 1024, 'Editing WAV audio'),
    baseName(f.path),
  );
}

Future<ToolResult> _saveWav(
  ToolInput i,
  _Wav w,
  String suffix, {
  String? note,
  int bits = 16,
}) async {
  final bytes = _writeWav(w, bits: bits);
  final file = await writeOut(
    i.outDir,
    '${stemOf(i.file.path)}-$suffix.wav',
    bytes,
  );
  return ToolResult(
    file: file,
    bigNumber: '${w.seconds.toStringAsFixed(1)} s',
    bigLabel:
        '${w.sampleRate} Hz · ${w.channels == 1 ? 'mono' : 'stereo'} · ${fmtBytes(bytes.length)}',
    note: note,
  );
}

_Wav _resample(_Wav w, int newRate) {
  if (newRate == w.sampleRate) return w;
  final newFrames = (w.frames * newRate / w.sampleRate).round();
  final out = Float64List(newFrames * w.channels);
  for (var f = 0; f < newFrames; f++) {
    final srcPos = f * w.sampleRate / newRate;
    final idx = srcPos.floor();
    final frac = srcPos - idx;
    for (var c = 0; c < w.channels; c++) {
      final a = w.samples[min(idx, w.frames - 1) * w.channels + c];
      final b = w.samples[min(idx + 1, w.frames - 1) * w.channels + c];
      out[f * w.channels + c] = a + (b - a) * frac;
    }
  }
  return _Wav(newRate, w.channels, out);
}

_Wav _toChannels(_Wav w, int channels) {
  if (w.channels == channels) return w;
  final out = Float64List(w.frames * channels);
  for (var f = 0; f < w.frames; f++) {
    if (channels == 1) {
      var sum = 0.0;
      for (var c = 0; c < w.channels; c++) {
        sum += w.samples[f * w.channels + c];
      }
      out[f] = sum / w.channels;
    } else {
      final v = w.samples[f * w.channels];
      out[f * 2] = v;
      out[f * 2 + 1] = v;
    }
  }
  return _Wav(w.sampleRate, channels, out);
}

// Iterative radix-2 FFT (in place).
void _fft(Float64List re, Float64List im) {
  final n = re.length;
  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    for (; (j & bit) != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      var t = re[i];
      re[i] = re[j];
      re[j] = t;
      t = im[i];
      im[i] = im[j];
      im[j] = t;
    }
  }
  for (var len = 2; len <= n; len <<= 1) {
    final ang = -2 * pi / len;
    final wr = cos(ang), wi = sin(ang);
    for (var i = 0; i < n; i += len) {
      var cwr = 1.0, cwi = 0.0;
      for (var k = 0; k < len ~/ 2; k++) {
        final ur = re[i + k], ui = im[i + k];
        final vr = re[i + k + len ~/ 2] * cwr - im[i + k + len ~/ 2] * cwi;
        final vi = re[i + k + len ~/ 2] * cwi + im[i + k + len ~/ 2] * cwr;
        re[i + k] = ur + vr;
        im[i + k] = ui + vi;
        re[i + k + len ~/ 2] = ur - vr;
        im[i + k + len ~/ 2] = ui - vi;
        final nwr = cwr * wr - cwi * wi;
        cwi = cwr * wi + cwi * wr;
        cwr = nwr;
      }
    }
  }
}

// ---------------------------------------------------------------- ID3 tags
class _Id3 {
  final int version; // 3 or 4
  final List<(String, Uint8List)> frames; // id, raw payload
  final int audioStart;
  _Id3(this.version, this.frames, this.audioStart);
}

_Id3? _parseId3(Uint8List b) {
  if (b.length < 10 ||
      ascii.decode(b.sublist(0, 3), allowInvalid: true) != 'ID3') {
    return null;
  }
  final version = b[3];
  if (version != 3 && version != 4) return null;
  final flags = b[5];
  final size =
      ((b[6] & 0x7f) << 21) |
      ((b[7] & 0x7f) << 14) |
      ((b[8] & 0x7f) << 7) |
      (b[9] & 0x7f);
  if (10 + size > b.length) {
    throw const ToolError(
      'That MP3 tag header claims more data than the file has — '
      'the file looks truncated or damaged.',
    );
  }
  // Footer flag (v2.4): a 10-byte footer follows the tag body and is
  // not audio; skipping it matters or it gets copied into the output.
  final hasFooter = version == 4 && (flags & 0x10) != 0;
  final audioStart = 10 + size + (hasFooter ? 10 : 0);
  if (audioStart > b.length) {
    throw const ToolError('That MP3 file looks truncated or damaged.');
  }
  var body = b.sublist(10, 10 + size);
  // Unsynchronisation: 0xFF 0x00 in the stored tag means a literal 0xFF.
  // De-unsynchronise before parsing or frame sizes/payloads are wrong.
  if ((flags & 0x80) != 0) {
    final out = <int>[];
    for (var n = 0; n < body.length; n++) {
      out.add(body[n]);
      if (body[n] == 0xff && n + 1 < body.length && body[n + 1] == 0) n++;
    }
    body = Uint8List.fromList(out);
  }
  var pos = 0;
  // Extended header: skip it instead of misreading it as a frame.
  if ((flags & 0x40) != 0 && body.length >= 4) {
    final extSize = version == 4
        ? ((body[0] & 0x7f) << 21) |
              ((body[1] & 0x7f) << 14) |
              ((body[2] & 0x7f) << 7) |
              (body[3] & 0x7f)
        : ByteData.sublistView(body).getUint32(0) + 4;
    if (extSize >= 4 && extSize <= body.length) pos = extSize;
  }
  final frames = <(String, Uint8List)>[];
  final view = ByteData.sublistView(body);
  while (pos + 10 <= body.length) {
    final id = ascii.decode(body.sublist(pos, pos + 4), allowInvalid: true);
    if (!RegExp(r'^[A-Z0-9]{4}$').hasMatch(id)) break;
    final len = version == 4
        ? ((body[pos + 4] & 0x7f) << 21) |
              ((body[pos + 5] & 0x7f) << 14) |
              ((body[pos + 6] & 0x7f) << 7) |
              (body[pos + 7] & 0x7f)
        : view.getUint32(pos + 4);
    if (len < 0 || pos + 10 + len > body.length) break;
    frames.add((id, body.sublist(pos + 10, pos + 10 + len)));
    pos += 10 + len;
  }
  return _Id3(version, frames, audioStart);
}

/// True when real MPEG audio frames start at/near [start]. A renamed
/// non-MP3 file must not get ID3 tags written into it with a success
/// message. Checks sync bits plus sane version/layer/bitrate/rate.
bool _looksLikeMp3(Uint8List b, int start) {
  final limit = min(b.length - 4, start + 4096);
  for (var n = start; n <= limit; n++) {
    if (b[n] != 0xff || (b[n + 1] & 0xe0) != 0xe0) continue;
    final versionBits = (b[n + 1] >> 3) & 3;
    final layerBits = (b[n + 1] >> 1) & 3;
    final bitrateIdx = (b[n + 2] >> 4) & 0xf;
    final rateIdx = (b[n + 2] >> 2) & 3;
    if (versionBits != 1 &&
        layerBits != 0 &&
        bitrateIdx != 0 &&
        bitrateIdx != 15 &&
        rateIdx != 3) {
      return true;
    }
  }
  return false;
}

String _id3Text(Uint8List payload) {
  if (payload.isEmpty) return '';
  final enc = payload[0];
  final body = payload.sublist(1);
  String s;
  if (enc == 3) {
    s = utf8.decode(body, allowMalformed: true);
  } else if (enc == 1 || enc == 2) {
    final units = <int>[];
    final little =
        enc == 1 && body.length >= 2 && body[0] == 0xff && body[1] == 0xfe;
    final start = enc == 1 && body.length >= 2 ? 2 : 0;
    for (var n = start; n + 1 < body.length; n += 2) {
      units.add(
        little ? body[n] | (body[n + 1] << 8) : (body[n] << 8) | body[n + 1],
      );
    }
    s = String.fromCharCodes(units);
  } else {
    s = latin1.decode(body);
  }
  return s.replaceAll('\u0000', '').trim();
}

Uint8List _buildId3(List<(String, Uint8List)> frames) {
  final body = BytesBuilder();
  for (final (id, payload) in frames) {
    body.add(ascii.encode(id));
    final len = payload.length;
    body.add([
      (len >> 21) & 0x7f,
      (len >> 14) & 0x7f,
      (len >> 7) & 0x7f,
      len & 0x7f,
    ]); // v2.4 syncsafe
    body.add([0, 0]);
    body.add(payload);
  }
  final bodyBytes = body.toBytes();
  final size = bodyBytes.length;
  return Uint8List.fromList([
    ...ascii.encode('ID3'),
    4,
    0,
    0,
    (size >> 21) & 0x7f,
    (size >> 14) & 0x7f,
    (size >> 7) & 0x7f,
    size & 0x7f,
    ...bodyBytes,
  ]);
}

Uint8List _id3TextFrame(String text) =>
    Uint8List.fromList([3, ...utf8.encode(text)]);

const _tagNames = {
  'TIT2': 'Title',
  'TPE1': 'Artist',
  'TALB': 'Album',
  'TYER': 'Year',
  'TDRC': 'Year',
  'TCON': 'Genre',
  'TRCK': 'Track',
  'TPE2': 'Album artist',
  'TCOM': 'Composer',
  'TPOS': 'Disc',
  'TBPM': 'BPM',
  'TKEY': 'Key',
  'COMM': 'Comment',
  'USLT': 'Lyrics',
};

Map<String, ToolHandler> _audioHandlers() => {
  'mp3_to_wav': (i, p) => _decodeToWav(i, p),
  'wav_to_mp3': (i, p) => _toMp3(i, p, directWav: true),
  'm4a_to_mp3': (i, p) => _toMp3(i, p),
  'flac_to_mp3': (i, p) => _toMp3(i, p),
  'ogg_to_mp3': (i, p) => _toMp3(i, p),
  'mp3_to_ogg': _simpleTranscode(
    null,
    'ogg',
    {'audioOnly': true, 'container': 'ogg', 'audioCodec': 'opus'},
    'This is Opus audio in an Ogg container (.ogg). Vorbis '
        'encoding is not available on Android, so Opus is used — most '
        'modern players handle it.',
  ),
  'mp3_to_aac': _simpleTranscode(
    null,
    'm4a',
    {'audioOnly': true, 'container': 'm4a', 'audioCodec': 'aac'},
    'AAC audio lives in an M4A container, so the file ends in '
        '.m4a — that is the standard name for AAC audio files.',
  ),
  'mp3_to_opus': _simpleTranscode(null, 'opus', {
    'audioOnly': true,
    'container': 'ogg',
    'audioCodec': 'opus',
  }),
  'voice_recorder': (i, p) async => throw const ToolError(
    'Recording happens on the recorder screen with the microphone. '
    'Open Voice recorder there; recordings save as WAV so every '
    'other audio tool here can edit them.',
  ),
  'trim_audio': (i, p) async {
    final w = await _loadWav(i);
    final start = _finiteNum(i, 'start', 0);
    final end = _finiteNum(i, 'end', w.seconds);
    if (start < 0 || end <= start || start >= w.seconds || w.frames == 0) {
      throw ToolError(
        'Pick a start and end inside the file (it is ${w.seconds.toStringAsFixed(1)} seconds long).',
      );
    }
    final s = (start * w.sampleRate).floor() * w.channels;
    final e = min((end * w.sampleRate).ceil() * w.channels, w.samples.length);
    return _saveWav(
      i,
      _Wav(w.sampleRate, w.channels, w.samples.sublist(s, e)),
      'trimmed',
    );
  },
  'merge_audio': (i, p) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick at least two WAV files to merge.');
    }
    if (i.files.length > 50) {
      throw const ToolError('Merge at most 50 files at a time.');
    }
    _Wav? base;
    final all = <double>[];
    for (var n = 0; n < i.files.length; n++) {
      var w = await _loadWav(i, n);
      base ??= w;
      w = _toChannels(_resample(w, base.sampleRate), base.channels);
      if (all.length + w.samples.length > 120000000) {
        throw const ToolError(
          'Those files together are too long to merge in memory here. '
          'Merge fewer or shorter files.',
        );
      }
      all.addAll(w.samples);
      p((n + 1) / i.files.length);
    }
    return _saveWav(
      i,
      _Wav(base!.sampleRate, base.channels, Float64List.fromList(all)),
      'merged',
      note: 'Files were matched to the first file\'s sample rate and channels, then joined end to end.',
    );
  },
  'split_audio': (i, p) async {
    final w = await _loadWav(i);
    final every = _finiteNum(i, 'every', 60);
    if (every <= 0) {
      throw const ToolError('Enter how many seconds each part should be.');
    }
    // A tiny interval rounds to 0 frames and the loop below would never
    // advance; also cap the number of parts written.
    if (every < 0.1) {
      throw const ToolError(
        'Each part must be at least 0.1 seconds. Enter a larger split '
        'interval.',
      );
    }
    final partFrames = max(1, (every * w.sampleRate).round());
    final partCount = (w.frames + partFrames - 1) ~/ partFrames;
    if (partCount > 1000) {
      throw ToolError(
        'That would make $partCount parts. Split into at most 1000 '
        'parts — use a larger interval.',
      );
    }
    if (partFrames >= w.frames) {
      throw ToolError(
        'That is longer than the file (${w.seconds.toStringAsFixed(1)} s), so there is nothing to split.',
      );
    }
    final files = <File>[];
    var part = 1;
    for (var start = 0; start < w.frames; start += partFrames) {
      final end = min(start + partFrames, w.frames);
      final slice = _Wav(
        w.sampleRate,
        w.channels,
        w.samples.sublist(start * w.channels, end * w.channels),
      );
      files.add(
        await writeOut(
          i.outDir,
          '${stemOf(i.file.path)}-part${part.toString().padLeft(2, '0')}.wav',
          _writeWav(slice),
        ),
      );
      p(end / w.frames);
      part++;
    }
    return ToolResult(
      files: files,
      file: files.first,
      bigNumber: '${files.length}',
      bigLabel: 'parts',
    );
  },
  'compress_audio_bitrate': (i, p) async {
    final w = await _loadWav(i);
    final rate = _intField(i, 'rate', 22050, 8000, 48000);
    final bits = _intField(i, 'bits', 16, 8, 16) == 8 ? 8 : 16;
    final out = _resample(w, rate);
    return _saveWav(
      i,
      out,
      'smaller',
      bits: bits,
      note:
          'WAV made smaller by lowering the sample rate'
          '${bits == 8 ? ' and bit depth' : ''}. Smaller file, '
          'slightly duller sound. For true MP3-style compression use '
          'WAV to MP3.',
    );
  },
  'normalize_audio_loudness': (i, p) async {
    final w = await _loadWav(i);
    var peak = 0.0;
    for (final s in w.samples) {
      peak = max(peak, s.abs());
    }
    if (peak < 0.001) {
      throw const ToolError(
        'That file is silent, so there is nothing to normalize.',
      );
    }
    final gain = 0.98 / peak;
    for (var n = 0; n < w.samples.length; n++) {
      w.samples[n] = (w.samples[n] * gain).clamp(-1.0, 1.0);
      if (n % 200000 == 0) p(n / w.samples.length);
    }
    return _saveWav(
      i,
      w,
      'normalized',
      note:
          'Loudest peak raised to -0.2 dB (gain x${gain.toStringAsFixed(2)}).',
    );
  },
  'audio_volume_booster': (i, p) async {
    final w = await _loadWav(i);
    // The slider is live: with no typed multiplier it maps 0..1 to
    // x0.1..x3 (middle = x1.5). A typed gain overrides the slider.
    final gain = i.field('gain').isNotEmpty
        ? _finiteNum(i, 'gain', 1.5)
        : 0.1 + _slider01(i) * 2.9;
    if (gain <= 0 || gain > 10) {
      throw const ToolError(
        'Enter a volume multiplier between 0.1 and 10 (1.5 = half as loud again).',
      );
    }
    var clipped = 0;
    for (var n = 0; n < w.samples.length; n++) {
      final v = w.samples[n] * gain;
      if (v.abs() > 1) clipped++;
      w.samples[n] = v.clamp(-1.0, 1.0);
    }
    return _saveWav(
      i,
      w,
      'louder',
      note: clipped > 0
          ? 'Warning: the loudest parts clipped (flattened) — that can sound harsh. Try a smaller multiplier.'
          : 'Volume multiplied by ${gain.toStringAsFixed(2)} with no clipping.',
    );
  },
  'audio_fade_in_out': (i, p) async {
    final w = await _loadWav(i);
    final fadeSec = _finiteNum(i, 'fade', 2);
    if (fadeSec <= 0) {
      throw const ToolError('Enter the fade length in seconds.');
    }
    final fadeFrames = min(
      max(1, (fadeSec * w.sampleRate).round()),
      max(1, w.frames ~/ 2),
    );
    for (var f = 0; f < fadeFrames; f++) {
      final g = f / fadeFrames;
      for (var c = 0; c < w.channels; c++) {
        w.samples[f * w.channels + c] *= g;
        w.samples[(w.frames - 1 - f) * w.channels + c] *= g;
      }
    }
    return _saveWav(i, w, 'faded');
  },
  'audio_speed_pitch': (i, p) async {
    final w = await _loadWav(i);
    final speed = _finiteNum(i, 'speed', 1.25);
    if (speed < 0.25 || speed > 4) {
      throw const ToolError(
        'Enter a speed between 0.25 and 4 (1.25 = 25% faster).',
      );
    }
    // Resample the waveform, keep the sample rate: faster = higher pitch.
    final newFrames = (w.frames / speed).round();
    final out = Float64List(newFrames * w.channels);
    for (var f = 0; f < newFrames; f++) {
      final src = f * speed;
      final idx = min(src.floor(), w.frames - 1);
      final frac = src - src.floor();
      for (var c = 0; c < w.channels; c++) {
        final a = w.samples[idx * w.channels + c];
        final b = w.samples[min(idx + 1, w.frames - 1) * w.channels + c];
        out[f * w.channels + c] = a + (b - a) * frac;
      }
      if (f % 200000 == 0) p(f / newFrames);
    }
    return _saveWav(
      i,
      _Wav(w.sampleRate, w.channels, out),
      'speed',
      note:
          'Speed and pitch change together, like a record '
          'spinning faster. Keeping pitch while changing speed is '
          'not supported yet.',
    );
  },
  'reverse_audio': (i, p) async {
    final w = await _loadWav(i);
    final out = Float64List(w.samples.length);
    for (var f = 0; f < w.frames; f++) {
      for (var c = 0; c < w.channels; c++) {
        out[f * w.channels + c] =
            w.samples[(w.frames - 1 - f) * w.channels + c];
      }
    }
    return _saveWav(i, _Wav(w.sampleRate, w.channels, out), 'reversed');
  },
  'remove_audio_silence': (i, p) async {
    final w = await _loadWav(i);
    final threshold = _finiteNum(i, 'threshold', 0.02).clamp(0.001, 0.9);
    const windowMs = 30;
    final window = max(1, w.sampleRate * windowMs ~/ 1000);
    final keep = <double>[];
    var removedFrames = 0;
    for (var start = 0; start < w.frames; start += window) {
      final end = min(start + window, w.frames);
      var peak = 0.0;
      for (var f = start; f < end; f++) {
        for (var c = 0; c < w.channels; c++) {
          peak = max(peak, w.samples[f * w.channels + c].abs());
        }
      }
      if (peak >= threshold) {
        keep.addAll(w.samples.sublist(start * w.channels, end * w.channels));
      } else {
        removedFrames += end - start;
      }
      if (start % (window * 100) == 0) p(start / w.frames);
    }
    if (keep.isEmpty) {
      throw const ToolError(
        'Everything was below that silence level. Lower the level and try again.',
      );
    }
    return _saveWav(
      i,
      _Wav(w.sampleRate, w.channels, Float64List.fromList(keep)),
      'no-silence',
      note:
          'Removed ${(removedFrames / w.sampleRate).toStringAsFixed(1)} s of quiet parts. '
          'Cuts can sound abrupt where speech pauses mid-sentence.',
    );
  },
  'view_audio_tags': (i, p) async {
    final bytes = await _readCapped(
      i.file,
      128 * 1024 * 1024,
      'Reading audio tags',
    );
    final lines = <String>[];
    final id3 = _parseId3(bytes);
    if (id3 != null) {
      for (final (id, payload) in id3.frames) {
        if (id == 'APIC') {
          lines.add('Cover art: yes (${fmtBytes(payload.length)})');
        } else if (_tagNames.containsKey(id)) {
          var value = _id3Text(payload);
          if ((id == 'COMM' || id == 'USLT') && payload.length > 4) {
            value = _id3Text(
              Uint8List.fromList([payload[0], ...payload.sublist(4)]),
            );
          }
          if (value.isNotEmpty) lines.add('${_tagNames[id]}: $value');
        }
      }
    }
    if (_isWav(bytes)) {
      final w = _parseWav(bytes, baseName(i.file.path));
      lines.addAll([
        'Format: WAV (PCM)',
        'Length: ${w.seconds.toStringAsFixed(1)} s',
        'Sample rate: ${w.sampleRate} Hz',
        'Channels: ${w.channels == 1 ? 'mono' : 'stereo (${w.channels})'}',
      ]);
      // LIST INFO tags.
      final view = ByteData.sublistView(bytes);
      var pos = 12;
      while (pos + 8 <= bytes.length) {
        final id = ascii.decode(
          bytes.sublist(pos, pos + 4),
          allowInvalid: true,
        );
        final size = view.getUint32(pos + 4, Endian.little);
        if (id == 'LIST' &&
            pos + 12 <= bytes.length &&
            size >= 4 &&
            ascii.decode(
                  bytes.sublist(pos + 8, pos + 12),
                  allowInvalid: true,
                ) ==
                'INFO') {
          var inner = pos + 12;
          final innerEnd = min(pos + 8 + size, bytes.length);
          while (inner + 8 <= innerEnd) {
            final subId = ascii.decode(
              bytes.sublist(inner, inner + 4),
              allowInvalid: true,
            );
            final subSize = view.getUint32(inner + 4, Endian.little);
            final value = latin1
                .decode(
                  bytes.sublist(
                    inner + 8,
                    min(inner + 8 + subSize, bytes.length),
                  ),
                )
                .replaceAll('\u0000', '')
                .trim();
            if (value.isNotEmpty) lines.add('$subId: $value');
            if (subSize > innerEnd - inner) break;
            inner += 8 + subSize + (subSize.isOdd ? 1 : 0);
          }
        }
        if (size > bytes.length - pos) break;
        pos += 8 + size + (size.isOdd ? 1 : 0);
      }
    } else if (id3 == null) {
      // ID3v1 fallback + MP3 frame sniff.
      if (bytes.length >= 128 &&
          ascii.decode(
                bytes.sublist(bytes.length - 128, bytes.length - 125),
                allowInvalid: true,
              ) ==
              'TAG') {
        String field(int o, int len) => latin1
            .decode(
              bytes.sublist(
                bytes.length - 128 + o,
                bytes.length - 128 + o + len,
              ),
            )
            .replaceAll('\u0000', '')
            .trim();
        lines.addAll([
          if (field(3, 30).isNotEmpty) 'Title: ${field(3, 30)}',
          if (field(33, 30).isNotEmpty) 'Artist: ${field(33, 30)}',
          if (field(63, 30).isNotEmpty) 'Album: ${field(63, 30)}',
          if (field(93, 4).isNotEmpty) 'Year: ${field(93, 4)}',
        ]);
      }
      lines.add('File size: ${fmtBytes(bytes.length)}');
    }
    if (lines.isEmpty) {
      lines.add('No tags found in this file.');
    }
    return ToolResult(text: lines.join('\n'));
  },
  'edit_audio_tags': (i, p) async {
    final bytes = await _readCapped(
      i.file,
      128 * 1024 * 1024,
      'Editing audio tags',
    );
    final updates = <String, String>{
      if (i.field('title').isNotEmpty) 'TIT2': i.field('title'),
      if (i.field('artist').isNotEmpty) 'TPE1': i.field('artist'),
      if (i.field('album').isNotEmpty) 'TALB': i.field('album'),
      if (i.field('year').isNotEmpty) 'TDRC': i.field('year'),
      if (i.field('genre').isNotEmpty) 'TCON': i.field('genre'),
      if (i.field('track').isNotEmpty) 'TRCK': i.field('track'),
    };
    if (updates.isEmpty) {
      throw const ToolError('Fill in at least one tag to change.');
    }
    final id3 = _parseId3(bytes);
    // Verify by content, not by file name: a renamed WAV/text file must
    // not have ID3 frames spliced into it.
    if (!_looksLikeMp3(bytes, id3?.audioStart ?? 0)) {
      throw const ToolError(
        'Tags can be edited in MP3 files here. No MP3 audio frames '
        'were found in this file, whatever its name says.',
      );
    }
    final frames = <(String, Uint8List)>[
      for (final f in id3?.frames ?? const <(String, Uint8List)>[])
        // Keep the old TYER year unless a new year replaces it (TDRC);
        // previously editing any tag silently deleted the year.
        if (!updates.containsKey(f.$1) &&
            !(f.$1 == 'TYER' && updates.containsKey('TDRC')))
          f,
      for (final e in updates.entries) (e.key, _id3TextFrame(e.value)),
    ];
    final audio = bytes.sublist(id3?.audioStart ?? 0);
    final out = Uint8List.fromList([..._buildId3(frames), ...audio]);
    final file = await writeOut(i.outDir, baseName(i.file.path), out);
    return ToolResult(
      file: file,
      text: updates.entries
          .map((e) => '${_tagNames[e.key]}: ${e.value}')
          .join('\n'),
      note: 'Saved as a copy with ID3v2.4 tags; the original is untouched.',
    );
  },
  'add_audio_cover_art': (i, p) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick the MP3 first, then the cover image.');
    }
    final bytes = await _readCapped(
      i.files[0],
      128 * 1024 * 1024,
      'Editing audio tags',
    );
    final imageBytes = await _readCapped(
      i.files[1],
      32 * 1024 * 1024,
      'Reading a cover image',
    );
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw const ToolError('The second file could not be read as an image.');
    }
    final cover = img.encodeJpg(
      img.copyResize(decoded, width: min(decoded.width, 800)),
      quality: 88,
    );
    final id3 = _parseId3(bytes);
    if (!_looksLikeMp3(bytes, id3?.audioStart ?? 0)) {
      throw const ToolError(
        'Cover art can be added to MP3 files here. No MP3 audio '
        'frames were found in the first file.',
      );
    }
    final apic = Uint8List.fromList([
      3, // UTF-8
      ...ascii.encode('image/jpeg'), 0,
      3, // front cover
      0, // empty description
      ...cover,
    ]);
    final frames = <(String, Uint8List)>[
      for (final f in id3?.frames ?? const <(String, Uint8List)>[])
        if (f.$1 != 'APIC') f,
      ('APIC', apic),
    ];
    final out = Uint8List.fromList([
      ..._buildId3(frames),
      ...bytes.sublist(id3?.audioStart ?? 0),
    ]);
    final file = await writeOut(i.outDir, baseName(i.files[0].path), out);
    return ToolResult(
      file: file,
      imageBytes: cover,
      note: 'Cover embedded in the MP3 (ID3 APIC). Saved as a copy.',
    );
  },
  'ringtone_maker': (i, p) async {
    final w = await _loadWav(i);
    final start = _finiteNum(i, 'start', 0);
    if (start < 0 || start >= w.seconds) {
      throw ToolError(
        'Pick a start inside the file (${w.seconds.toStringAsFixed(1)} s long).',
      );
    }
    final s = (start * w.sampleRate).floor() * w.channels;
    final e = min(s + 30 * w.sampleRate * w.channels, w.samples.length);
    final slice = _Wav(w.sampleRate, w.channels, w.samples.sublist(s, e));
    // Short fades so it does not click when it loops.
    final fade = min(w.sampleRate ~/ 4, slice.frames ~/ 2);
    for (var f = 0; f < fade; f++) {
      final g = f / fade;
      for (var c = 0; c < w.channels; c++) {
        slice.samples[f * w.channels + c] *= g;
        slice.samples[(slice.frames - 1 - f) * w.channels + c] *= g;
      }
    }
    return _saveWav(
      i,
      slice,
      'ringtone',
      note:
          'Up to 30 seconds of WAV. Set it as your ringtone from '
          'your phone\'s sound settings; some phones want MP3/OGG '
          'instead — convert with WAV to MP3.',
    );
  },
  'audio_waveform_image': (i, p) async {
    final w = await _loadWav(i);
    const width = 1200, height = 400;
    final image = img.Image(width: width, height: height, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(18, 18, 22));
    final mono = _toChannels(w, 1);
    final perPixel = max(1, mono.frames ~/ width);
    for (var x = 0; x < width; x++) {
      var peak = 0.0;
      final start = x * perPixel;
      for (var f = start; f < min(start + perPixel, mono.frames); f++) {
        peak = max(peak, mono.samples[f].abs());
      }
      final half = (peak * (height / 2 - 8)).round();
      img.fillRect(
        image,
        x1: x,
        y1: height ~/ 2 - half,
        x2: x,
        y2: height ~/ 2 + half,
        color: img.ColorRgb8(245, 165, 36),
      );
      if (x % 200 == 0) p(x / width);
    }
    return ToolResult(
      imageBytes: img.encodePng(image),
      bigNumber: '${w.seconds.toStringAsFixed(1)} s',
      bigLabel: 'waveform',
    );
  },
  'audio_spectrogram': (i, p) async {
    final w = _toChannels(await _loadWav(i), 1);
    const fftSize = 1024, hop = 512, height = 512;
    final columns = max(1, (w.frames - fftSize) ~/ hop);
    final width = min(columns, 1600);
    final colStep = max(1, columns ~/ width);
    final image = img.Image(width: width, height: height, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(10, 10, 16));
    final re = Float64List(fftSize), im = Float64List(fftSize);
    for (var x = 0; x < width; x++) {
      final start = x * colStep * hop;
      for (var n = 0; n < fftSize; n++) {
        final idx = start + n;
        final window = 0.5 - 0.5 * cos(2 * pi * n / (fftSize - 1));
        re[n] = (idx < w.frames ? w.samples[idx] : 0) * window;
        im[n] = 0;
      }
      _fft(re, im);
      for (var bin = 0; bin < height; bin++) {
        final mag = sqrt(re[bin] * re[bin] + im[bin] * im[bin]) / fftSize;
        final db = (20 * log(max(mag, 1e-9)) / ln10).clamp(-90.0, 0.0);
        final t = (db + 90) / 90;
        image.setPixelRgb(
          x,
          height - 1 - bin,
          (255 * pow(t, 1.6)).round(),
          (165 * pow(t, 2.4)).round(),
          (60 + 120 * (1 - t) * t).round(),
        );
      }
      if (x % 100 == 0) p(x / width);
    }
    return ToolResult(
      imageBytes: img.encodePng(image),
      bigLabel: 'spectrogram (time →, pitch ↑)',
      note: 'Brighter = louder at that pitch and moment.',
    );
  },
  'audio_noise_reduction': (i, p) async {
    final w = await _loadWav(i);
    const fftSize = 2048, hop = 1024;
    final strength = (0.3 + _slider01(i) * 0.65).clamp(0.1, 0.95);
    final outChannels = <Float64List>[];
    for (var c = 0; c < w.channels; c++) {
      final mono = Float64List(w.frames);
      for (var f = 0; f < w.frames; f++) {
        mono[f] = w.samples[f * w.channels + c];
      }
      // Noise floor per bin from the quietest frames.
      final noise = Float64List(fftSize ~/ 2 + 1);
      final re = Float64List(fftSize), im = Float64List(fftSize);
      void loadFrame(int start) {
        for (var n = 0; n < fftSize; n++) {
          final idx = start + n;
          final window = 0.5 - 0.5 * cos(2 * pi * n / (fftSize - 1));
          re[n] = (idx < w.frames ? mono[idx] : 0) * window;
          im[n] = 0;
        }
      }

      var framesSeen = 0;
      for (var start = 0; start + fftSize <= w.frames; start += hop * 4) {
        loadFrame(start);
        _fft(re, im);
        for (var bin = 0; bin <= fftSize ~/ 2; bin++) {
          final mag = sqrt(re[bin] * re[bin] + im[bin] * im[bin]);
          if (framesSeen == 0 || mag < noise[bin]) noise[bin] = mag;
        }
        framesSeen++;
      }
      final cleaned = Float64List(w.frames);
      final weights = Float64List(w.frames);
      for (var start = 0; start < w.frames; start += hop) {
        loadFrame(start);
        _fft(re, im);
        for (var bin = 0; bin < fftSize; bin++) {
          final b = bin <= fftSize ~/ 2 ? bin : fftSize - bin;
          final mag = sqrt(re[bin] * re[bin] + im[bin] * im[bin]);
          if (mag > 0) {
            final gain = max(0.0, 1 - strength * 1.8 * noise[b] / mag);
            re[bin] *= gain;
            im[bin] *= gain;
          }
        }
        // Inverse FFT via conjugate trick.
        for (var n = 0; n < fftSize; n++) {
          im[n] = -im[n];
        }
        _fft(re, im);
        for (var n = 0; n < fftSize; n++) {
          final idx = start + n;
          if (idx >= w.frames) break;
          final window = 0.5 - 0.5 * cos(2 * pi * n / (fftSize - 1));
          cleaned[idx] += (re[n] / fftSize) * window;
          weights[idx] += window * window;
        }
        if (start % (hop * 50) == 0) p(start / w.frames);
      }
      for (var f = 0; f < w.frames; f++) {
        if (weights[f] > 0.01) cleaned[f] /= weights[f];
      }
      outChannels.add(cleaned);
    }
    final out = Float64List(w.samples.length);
    for (var f = 0; f < w.frames; f++) {
      for (var c = 0; c < w.channels; c++) {
        out[f * w.channels + c] = outChannels[c][f].clamp(-1.0, 1.0);
      }
    }
    return _saveWav(
      i,
      _Wav(w.sampleRate, w.channels, out),
      'cleaned',
      note:
          'Steady background noise (fans, hiss, hum) reduced with '
          'a spectral gate. It cannot remove voices or music in the '
          'background, and strong settings can sound watery — the '
          'slider controls strength.',
    );
  },
  'mono_stereo_converter': (i, p) async {
    final w = await _loadWav(i);
    final mode = (i.choice.isNotEmpty ? i.choice : i.field('mode'))
        .toLowerCase();
    final target = mode.contains('mono')
        ? 1
        : mode.contains('stereo')
        ? 2
        : (w.channels == 1 ? 2 : 1);
    if (target == w.channels) {
      throw ToolError(
        'That file is already ${target == 1 ? 'mono' : 'stereo'}.',
      );
    }
    return _saveWav(i, _toChannels(w, target), target == 1 ? 'mono' : 'stereo');
  },
  'audio_sample_rate_converter': (i, p) async {
    final w = await _loadWav(i);
    final rate = _intField(i, 'rate', 44100, 8000, 192000);
    if (rate == w.sampleRate) {
      throw ToolError('That file is already $rate Hz.');
    }
    return _saveWav(
      i,
      _resample(w, rate),
      '$rate',
      note:
          'Resampled from ${w.sampleRate} Hz to $rate Hz. '
          'Pitch and length stay the same.',
    );
  },
};

// ---------------------------------------------------------------- video (MP4)
class _Box {
  final String type;
  final int start; // header start
  final int size; // total incl. header
  final int header;
  const _Box(this.type, this.start, this.size, this.header);
  int get contentStart => start + header;
  int get end => start + size;
}

/// Boxes whose payload is a sequence of child boxes. Anything else is a
/// leaf: its payload must never be scanned for child boxes, or random
/// media bytes that look like 'stco' get "patched" and corrupted.
const _mp4Containers = {
  'moov',
  'trak',
  'mdia',
  'minf',
  'stbl',
  'edts',
  'dinf',
  'moof',
  'traf',
  'mvex',
};

/// Parse sibling boxes in [start, end). Strictly bounds-checked: a box
/// claiming to run past its parent/file is treated as truncated and
/// stops the scan instead of being clamped into a fake complete box.
List<_Box> _boxes(Uint8List b, int start, int end) {
  final out = <_Box>[];
  final view = ByteData.sublistView(b);
  final limit = min(end, b.length);
  var pos = max(start, 0);
  while (pos + 8 <= limit) {
    var size = view.getUint32(pos);
    final type = latin1.decode(b.sublist(pos + 4, pos + 8));
    var header = 8;
    if (size == 1) {
      if (pos + 16 > limit) break;
      size = view.getUint64(pos + 8);
      header = 16;
      if (size < 0) break; // >2^63: not a believable box
    } else if (size == 0) {
      size = limit - pos; // box extends to end of parent/file
    }
    if (size < header || pos + size > limit) break;
    out.add(_Box(type, pos, size, header));
    pos += size;
  }
  return out;
}

_Box? _findBox(Uint8List b, List<_Box> boxes, String type) {
  for (final box in boxes) {
    if (box.type == type) return box;
  }
  return null;
}

String _handlerOf(Uint8List b, _Box trak) {
  for (final mdia in _boxes(b, trak.contentStart, trak.end)) {
    if (mdia.type != 'mdia') continue;
    for (final child in _boxes(b, mdia.contentStart, mdia.end)) {
      if (child.type == 'hdlr' && child.contentStart + 12 <= child.end) {
        return latin1.decode(
          b.sublist(child.contentStart + 8, child.contentStart + 12),
        );
      }
    }
  }
  return '';
}

bool _isMp4(Uint8List b) =>
    b.length > 12 && latin1.decode(b.sublist(4, 8)) == 'ftyp';

/// Read a stco/co64/stsz/stsc/stts-style table body with the entry count
/// validated against the actual box size, so a corrupt count cannot
/// drive reads (or allocations) past the box.
List<int> _tableU32(Uint8List b, _Box box, int headerBytes, int entryBytes) {
  final view = ByteData.sublistView(b);
  if (box.contentStart + headerBytes > box.end) {
    throw const ToolError('That MP4 track table is damaged.');
  }
  final count = view.getUint32(box.contentStart + headerBytes - 4);
  final maxEntries = (box.end - box.contentStart - headerBytes) ~/ entryBytes;
  if (count > maxEntries) {
    throw const ToolError(
      'That MP4 track table claims more entries than the file holds — '
      'it looks damaged.',
    );
  }
  // Each entry is entryBytes wide and holds entryBytes/4 u32 values
  // (stsc entries hold 3); return every value, in order.
  return [
    for (var n = 0; n < count * (entryBytes ~/ 4); n++)
      view.getUint32(box.contentStart + headerBytes + n * 4),
  ];
}

/// Rebuild an MP4 dropping boxes matched by [drop] (type, parentType),
/// then fix stco/co64 chunk offsets for the shift of the mdat box.
/// When [newMdatPayload] is given, the (single) mdat payload is replaced
/// with it and chunk offsets are left for the caller to rewrite.
Uint8List _rebuildMp4(
  Uint8List b,
  bool Function(String type, String parent, _Box box) drop, {
  Uint8List? newMdatPayload,
}) {
  final top = _boxes(b, 0, b.length);
  final mdat = _findBox(b, top, 'mdat');
  if (mdat == null) {
    throw const ToolError(
      'That video file has no media data (mdat) — it may be damaged.',
    );
  }
  // Refuse to silently drop bytes: top-level boxes must cover the file
  // (a truncated final box would otherwise vanish from the output).
  var covered = 0;
  for (final box in top) {
    if (box.start != covered) break;
    covered = box.end;
  }
  if (covered < b.length && b.sublist(covered).any((byte) => byte != 0)) {
    throw const ToolError(
      'That MP4 looks truncated or damaged, so it was left unchanged.',
    );
  }
  Uint8List rebuild(int start, int end, String parent) {
    final out = BytesBuilder();
    final children = _boxes(b, start, end);
    if (parent.isNotEmpty) {
      // A container whose children do not cover it holds something we
      // do not understand; refuse rather than silently dropping bytes.
      var coveredInner = start;
      for (final box in children) {
        if (box.start != coveredInner) break;
        coveredInner = box.end;
      }
      if (coveredInner < end &&
          b.sublist(coveredInner, end).any((byte) => byte != 0)) {
        throw const ToolError(
          'That MP4 has a structure this tool cannot rewrite safely, '
          'so it was left unchanged.',
        );
      }
    }
    for (final box in children) {
      if (drop(box.type, parent, box)) continue;
      if (box.type == 'mdat' && parent.isEmpty && newMdatPayload != null) {
        final header = ByteData(4)..setUint32(0, 8 + newMdatPayload.length);
        out.add(header.buffer.asUint8List());
        out.add(latin1.encode('mdat'));
        out.add(newMdatPayload);
      } else if (_mp4Containers.contains(box.type)) {
        final inner = rebuild(box.contentStart, box.end, box.type);
        final header = ByteData(4)..setUint32(0, 8 + inner.length);
        out.add(header.buffer.asUint8List());
        out.add(latin1.encode(box.type));
        out.add(inner);
      } else {
        out.add(b.sublist(box.start, box.end));
      }
    }
    return out.toBytes();
  }

  final rebuilt = rebuild(0, b.length, '');
  if (newMdatPayload != null) return rebuilt;
  final newTop = _boxes(rebuilt, 0, rebuilt.length);
  final newMdat = _findBox(rebuilt, newTop, 'mdat');
  if (newMdat == null) return rebuilt;
  final delta = newMdat.start - mdat.start;
  if (delta == 0) return rebuilt;
  final out = Uint8List.fromList(rebuilt);
  _patchChunkOffsets(out, delta);
  return out;
}

/// Shift stco/co64 entries by [delta], but only where they really live:
/// moov > trak > mdia > minf > stbl > stco/co64. Leaf payloads are
/// never scanned, so media bytes resembling a table stay untouched.
void _patchChunkOffsets(Uint8List out, int delta) {
  final view = ByteData.sublistView(out);
  void walk(int start, int end, List<String> path) {
    for (final box in _boxes(out, start, end)) {
      if ((box.type == 'stco' || box.type == 'co64') &&
          path.join('/') == 'moov/trak/mdia/minf/stbl') {
        final entryBytes = box.type == 'stco' ? 4 : 8;
        if (box.contentStart + 8 > box.end) continue;
        final count = view.getUint32(box.contentStart + 4);
        final maxEntries = (box.end - box.contentStart - 8) ~/ entryBytes;
        if (count > maxEntries) {
          throw const ToolError('That MP4 track table is damaged.');
        }
        for (var n = 0; n < count; n++) {
          final o = box.contentStart + 8 + n * entryBytes;
          if (entryBytes == 4) {
            final v = view.getUint32(o) + delta;
            if (v < 0 || v > 0xffffffff) {
              throw const ToolError(
                'That MP4 is too large to rewrite safely here.',
              );
            }
            view.setUint32(o, v);
          } else {
            view.setUint64(o, view.getUint64(o) + delta);
          }
        }
      } else if (_mp4Containers.contains(box.type)) {
        walk(box.contentStart, box.end, [...path, box.type]);
      }
    }
  }

  walk(0, out.length, const []);
}

/// Zero creation/modification times in mvhd/tkhd/mdhd (found via the
/// proper container hierarchy), so "metadata removed" includes dates.
void _zeroMp4Times(Uint8List b) {
  void zeroTimes(_Box box) {
    if (box.contentStart >= box.end) return;
    final version = b[box.contentStart];
    final fields = version == 1
        ? [(4, 8), (12, 8)] // 64-bit creation, modification
        : [(4, 4), (8, 4)]; // 32-bit
    for (final (offset, len) in fields) {
      final start = box.contentStart + offset;
      if (start + len <= box.end) {
        b.fillRange(start, start + len, 0);
      }
    }
  }

  void walk(int start, int end) {
    for (final box in _boxes(b, start, end)) {
      if (box.type == 'mvhd' || box.type == 'tkhd' || box.type == 'mdhd') {
        zeroTimes(box);
      } else if (_mp4Containers.contains(box.type)) {
        walk(box.contentStart, box.end);
      }
    }
  }

  walk(0, b.length);
}

class _TrackSamples {
  final _Box trak;
  final List<int> sizes;
  final List<int> chunkOffsets;
  final List<(int, int)> stsc; // firstChunk, samplesPerChunk
  const _TrackSamples(this.trak, this.sizes, this.chunkOffsets, this.stsc);

  /// (offset, size, chunkIndex) for every sample, or null if the tables
  /// do not add up (missing samples, offsets outside the file).
  List<(int, int, int)>? extents(int fileLength) {
    final out = <(int, int, int)>[];
    var sample = 0;
    for (var chunk = 1; chunk <= chunkOffsets.length; chunk++) {
      var perChunk = 1;
      for (final (first, per) in stsc) {
        if (first <= chunk) perChunk = per;
      }
      if (perChunk < 0 || perChunk > sizes.length) return null;
      var offset = chunkOffsets[chunk - 1];
      for (var s = 0; s < perChunk; s++) {
        if (sample >= sizes.length) return null;
        final size = sizes[sample];
        if (offset < 0 || size < 0 || offset + size > fileLength) {
          return null;
        }
        out.add((offset, size, chunk - 1));
        offset += size;
        sample++;
      }
    }
    if (sample != sizes.length) return null;
    return out;
  }
}

_TrackSamples? _parseTrackSamples(Uint8List b, _Box trak) {
  _Box? stbl;
  for (final mdia in _boxes(b, trak.contentStart, trak.end)) {
    if (mdia.type != 'mdia') continue;
    for (final minf in _boxes(b, mdia.contentStart, mdia.end)) {
      if (minf.type != 'minf') continue;
      for (final child in _boxes(b, minf.contentStart, minf.end)) {
        if (child.type == 'stbl') stbl = child;
      }
    }
  }
  if (stbl == null) return null;
  final view = ByteData.sublistView(b);
  List<int>? sizes;
  List<int>? chunkOffsets;
  final stsc = <(int, int)>[];
  try {
    for (final box in _boxes(b, stbl.contentStart, stbl.end)) {
      switch (box.type) {
        case 'stsz':
          if (box.contentStart + 12 > box.end) return null;
          final fixed = view.getUint32(box.contentStart + 4);
          final count = view.getUint32(box.contentStart + 8);
          if (count > 5000000) return null;
          if (fixed != 0) {
            sizes = List.filled(count, fixed);
          } else {
            sizes = _tableU32(b, box, 12, 4);
          }
        case 'stco':
          chunkOffsets = _tableU32(b, box, 8, 4);
        case 'co64':
          if (box.contentStart + 8 > box.end) return null;
          final count = view.getUint32(box.contentStart + 4);
          if (count > (box.end - box.contentStart - 8) ~/ 8) return null;
          chunkOffsets = [
            for (var n = 0; n < count; n++)
              view.getUint64(box.contentStart + 8 + n * 8),
          ];
        case 'stsc':
          final entries = _tableU32(b, box, 8, 12);
          for (var n = 0; n + 2 < entries.length; n += 3) {
            stsc.add((entries[n], entries[n + 1]));
          }
      }
    }
  } on ToolError {
    return null;
  }
  if (sizes == null || chunkOffsets == null || stsc.isEmpty) return null;
  return _TrackSamples(trak, sizes, chunkOffsets, stsc);
}

/// Remove audio tracks for real: rebuild mdat from only the kept
/// tracks' samples (compacting the file and rewriting chunk offsets).
/// If the sample tables cannot be trusted, fall back to overwriting the
/// audio sample bytes with zeros. Either way no recoverable audio data
/// is left behind; the note says which happened.
(Uint8List, String) _removeAudioMp4(
  Uint8List bytes,
  List<_Box> traks,
  Set<int> audioStarts,
) {
  final top = _boxes(bytes, 0, bytes.length);
  final mdats = top.where((x) => x.type == 'mdat').toList();
  final kept = <_TrackSamples>[];
  final audio = <_TrackSamples>[];
  var tablesOk = mdats.length == 1;
  for (final trak in traks) {
    final parsed = _parseTrackSamples(bytes, trak);
    if (parsed == null) {
      tablesOk = false;
      break;
    }
    (audioStarts.contains(trak.start) ? audio : kept).add(parsed);
  }
  if (tablesOk) {
    final mdat = mdats.single;
    final keptExtents = <(int, int, int, int)>[]; // off,size,chunk,trackIdx
    for (var t = 0; t < kept.length; t++) {
      final ext = kept[t].extents(bytes.length);
      if (ext == null ||
          ext.any((e) => e.$1 < mdat.contentStart || e.$1 + e.$2 > mdat.end)) {
        tablesOk = false;
        break;
      }
      keptExtents.addAll(ext.map((e) => (e.$1, e.$2, e.$3, t)));
    }
    if (tablesOk) {
      keptExtents.sort((a, b) => a.$1.compareTo(b.$1));
      // Overlapping kept samples would be duplicated by compaction.
      for (var n = 1; n < keptExtents.length; n++) {
        if (keptExtents[n].$1 < keptExtents[n - 1].$1 + keptExtents[n - 1].$2) {
          tablesOk = false;
          break;
        }
      }
    }
    if (tablesOk) {
      final payload = BytesBuilder();
      final relChunkOffset = <(int, int), int>{};
      var written = 0;
      for (final (offset, size, chunk, trackIdx) in keptExtents) {
        relChunkOffset.putIfAbsent((trackIdx, chunk), () => written);
        payload.add(bytes.sublist(offset, offset + size));
        written += size;
      }
      final out = _rebuildMp4(
        bytes,
        (type, parent, box) =>
            type == 'trak' && audioStarts.contains(box.start),
        newMdatPayload: payload.toBytes(),
      );
      final newMdat = _findBox(out, _boxes(out, 0, out.length), 'mdat');
      final moov = _findBox(out, _boxes(out, 0, out.length), 'moov');
      if (newMdat == null || moov == null) {
        throw const ToolError('That MP4 could not be rewritten safely.');
      }
      // Rewrite kept tracks' chunk offsets to the compacted positions.
      final view = ByteData.sublistView(out);
      final newTraks = _boxes(
        out,
        moov.contentStart,
        moov.end,
      ).where((x) => x.type == 'trak').toList();
      if (newTraks.length != kept.length) {
        throw const ToolError('That MP4 could not be rewritten safely.');
      }
      for (var t = 0; t < kept.length; t++) {
        void walk(int start, int end) {
          for (final box in _boxes(out, start, end)) {
            if (box.type == 'stco' || box.type == 'co64') {
              final entryBytes = box.type == 'stco' ? 4 : 8;
              final count = box.contentStart + 8 <= box.end
                  ? view.getUint32(box.contentStart + 4)
                  : -1;
              if (count != kept[t].chunkOffsets.length) {
                throw const ToolError(
                  'That MP4 could not be rewritten safely.',
                );
              }
              for (var c = 0; c < count; c++) {
                final rel = relChunkOffset[(t, c)];
                if (rel == null) {
                  throw const ToolError(
                    'That MP4 could not be rewritten safely.',
                  );
                }
                final absolute = newMdat.contentStart + rel;
                final o = box.contentStart + 8 + c * entryBytes;
                if (entryBytes == 4) {
                  if (absolute > 0xffffffff) {
                    throw const ToolError(
                      'That MP4 is too large to rewrite safely here.',
                    );
                  }
                  view.setUint32(o, absolute);
                } else {
                  view.setUint64(o, absolute);
                }
              }
            } else if (_mp4Containers.contains(box.type)) {
              walk(box.contentStart, box.end);
            }
          }
        }

        walk(newTraks[t].contentStart, newTraks[t].end);
      }
      return (
        out,
        'Audio track and its sound data removed without re-encoding '
            'the video, so quality is unchanged and the file is smaller.',
      );
    }
  }
  // Fallback: drop the track, then overwrite the audio bytes with zeros
  // so they cannot be recovered from the file.
  final out = _rebuildMp4(
    bytes,
    (type, parent, box) => type == 'trak' && audioStarts.contains(box.start),
  );
  final oldMdat = _findBox(bytes, top, 'mdat');
  final newMdat = _findBox(out, _boxes(out, 0, out.length), 'mdat');
  var zeroed = false;
  if (oldMdat != null && newMdat != null) {
    final delta = newMdat.start - oldMdat.start;
    for (final trak in traks.where((t) => audioStarts.contains(t.start))) {
      final parsed = _parseTrackSamples(bytes, trak);
      final ext = parsed?.extents(bytes.length);
      if (ext == null) continue;
      for (final (offset, size, _) in ext) {
        final start = offset + delta;
        if (start >= newMdat.contentStart && start + size <= newMdat.end) {
          out.fillRange(start, start + size, 0);
          zeroed = true;
        }
      }
    }
  }
  return (
    out,
    zeroed
        ? 'Audio track removed and its sound data overwritten with '
              'zeros, so it cannot be recovered. The file size stays '
              'the same; the video was not re-encoded.'
        : 'Audio track removed so the video plays silent. This file\'s '
              'sample tables could not be verified, so old audio bytes '
              'may still be recoverable inside the file — do not share '
              'it where the audio must stay private.',
  );
}

Future<ToolResult> _videoInfo(ToolInput i) async {
  final bytes = await _readCapped(
    i.file,
    512 * 1024 * 1024,
    'Reading video info',
  );
  final name = baseName(i.file.path);
  if (!_isMp4(bytes)) {
    return ToolResult(
      text:
          'File: $name\nSize: ${fmtBytes(bytes.length)}\n'
          'Detailed info (duration, resolution, codecs) is read from '
          'MP4/MOV files in the base app. This format needs the Media '
          'pack for a full report.',
      bigNumber: fmtBytes(bytes.length),
      bigLabel: name,
    );
  }
  final view = ByteData.sublistView(bytes);
  final top = _boxes(bytes, 0, bytes.length);
  final lines = <String>['File: $name', 'Size: ${fmtBytes(bytes.length)}'];
  final ftyp = _findBox(bytes, top, 'ftyp');
  if (ftyp != null && ftyp.contentStart + 4 <= ftyp.end) {
    lines.add(
      'Container: ${latin1.decode(bytes.sublist(ftyp.contentStart, ftyp.contentStart + 4)).trim()} (MP4/MOV family)',
    );
  }
  final moov = _findBox(bytes, top, 'moov');
  if (moov == null) {
    throw const ToolError(
      'That MP4 has no movie header — it may be damaged or still recording.',
    );
  }
  double? durationSec;
  for (final child in _boxes(bytes, moov.contentStart, moov.end)) {
    if (child.type == 'mvhd' && child.contentStart < child.end) {
      final version = bytes[child.contentStart];
      final o = child.contentStart + (version == 1 ? 20 : 12);
      final need = version == 1 ? 12 : 8;
      if (o + need <= child.end) {
        final timescale = view.getUint32(o);
        final duration = version == 1
            ? view.getUint64(o + 4)
            : view.getUint32(o + 4);
        if (timescale > 0 && duration >= 0) {
          durationSec = duration / timescale;
        }
      }
    }
  }
  if (durationSec != null) {
    final d = Duration(seconds: durationSec.round());
    lines.add(
      'Duration: ${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')} (${durationSec.toStringAsFixed(1)} s)',
    );
    if (durationSec > 0) {
      lines.add(
        'Overall bitrate: ${(bytes.length * 8 / durationSec / 1000000).toStringAsFixed(2)} Mbps',
      );
    }
  }
  var trackNo = 0;
  for (final trak in _boxes(
    bytes,
    moov.contentStart,
    moov.end,
  ).where((b) => b.type == 'trak')) {
    trackNo++;
    final handler = _handlerOf(bytes, trak);
    final kind = handler == 'vide'
        ? 'Video'
        : handler == 'soun'
        ? 'Audio'
        : handler == 'text' || handler == 'sbtl' || handler == 'subt'
        ? 'Subtitles'
        : 'Track ($handler)';
    String? codec;
    int? width, height, sampleRate, channels;
    void walk(int start, int end) {
      for (final box in _boxes(bytes, start, end)) {
        if (box.type == 'tkhd' && box.end - 8 >= box.contentStart) {
          width = view.getUint32(box.end - 8) >> 16;
          height = view.getUint32(box.end - 4) >> 16;
        } else if (box.type == 'stsd' && box.contentStart + 16 <= box.end) {
          final entryStart = box.contentStart + 8;
          codec = latin1.decode(bytes.sublist(entryStart + 4, entryStart + 8));
          if (handler == 'soun' && entryStart + 36 <= box.end) {
            channels = view.getUint16(entryStart + 24);
            sampleRate = view.getUint32(entryStart + 32) >> 16;
          }
        } else if (_mp4Containers.contains(box.type)) {
          walk(box.contentStart, box.end);
        }
      }
    }

    walk(trak.contentStart, trak.end);
    final parts = <String>['Track $trackNo: $kind'];
    if (codec != null) parts.add('codec $codec');
    if ((width ?? 0) > 0) parts.add('${width}x$height');
    if (sampleRate != null && sampleRate! > 0) {
      parts.add(
        '$sampleRate Hz, ${channels == 1 ? 'mono' : '$channels channels'}',
      );
    }
    lines.add(parts.join(' · '));
  }
  return ToolResult(
    text: lines.join('\n'),
    bigNumber: durationSec == null
        ? fmtBytes(bytes.length)
        : '${durationSec.toStringAsFixed(0)} s',
    bigLabel: name,
  );
}

Future<ToolResult> _extractSubtitles(ToolInput i) async {
  final bytes = await _readCapped(
    i.file,
    512 * 1024 * 1024,
    'Extracting subtitles',
  );
  if (!_isMp4(bytes)) {
    throw _pack('Reading subtitle tracks from this format');
  }
  final view = ByteData.sublistView(bytes);
  final moov = _findBox(bytes, _boxes(bytes, 0, bytes.length), 'moov');
  if (moov == null) throw const ToolError('That MP4 has no movie header.');
  for (final trak in _boxes(
    bytes,
    moov.contentStart,
    moov.end,
  ).where((b) => b.type == 'trak')) {
    final handler = _handlerOf(bytes, trak);
    if (!['text', 'sbtl', 'subt'].contains(handler)) continue;
    var timescale = 1000;
    final sizes = <int>[];
    final chunkOffsets = <int>[];
    final stsc = <(int, int)>[]; // firstChunk, samplesPerChunk
    final durations = <int>[];
    void walk(int start, int end) {
      for (final box in _boxes(bytes, start, end)) {
        switch (box.type) {
          case 'mdhd':
            if (box.contentStart < box.end) {
              final version = bytes[box.contentStart];
              final o = box.contentStart + (version == 1 ? 20 : 12);
              if (o + 4 <= box.end) timescale = view.getUint32(o);
            }
          case 'stsz':
            if (box.contentStart + 12 > box.end) {
              throw const ToolError('That MP4 subtitle table is damaged.');
            }
            final count = view.getUint32(box.contentStart + 8);
            final fixed = view.getUint32(box.contentStart + 4);
            if (count > 1000000) {
              throw const ToolError('That MP4 subtitle table is damaged.');
            }
            if (fixed != 0) {
              sizes.addAll(List.filled(count, fixed));
            } else {
              sizes.addAll(_tableU32(bytes, box, 12, 4));
            }
          case 'stco':
            chunkOffsets.addAll(_tableU32(bytes, box, 8, 4));
          case 'co64':
            if (box.contentStart + 8 > box.end) {
              throw const ToolError('That MP4 subtitle table is damaged.');
            }
            final count = view.getUint32(box.contentStart + 4);
            if (count > (box.end - box.contentStart - 8) ~/ 8) {
              throw const ToolError('That MP4 subtitle table is damaged.');
            }
            for (var n = 0; n < count; n++) {
              chunkOffsets.add(view.getUint64(box.contentStart + 8 + n * 8));
            }
          case 'stsc':
            final entries = _tableU32(bytes, box, 8, 12);
            for (var n = 0; n + 2 < entries.length; n += 3) {
              stsc.add((entries[n], entries[n + 1]));
            }
          case 'stts':
            final entries = _tableU32(bytes, box, 8, 8);
            for (var n = 0; n + 1 < entries.length; n += 2) {
              final repeat = entries[n];
              // Cap expansion: a corrupt repeat count must not allocate
              // billions of durations.
              if (durations.length + repeat > 2000000) {
                throw const ToolError(
                  'That MP4 subtitle timing table is damaged.',
                );
              }
              durations.addAll(List.filled(repeat, entries[n + 1]));
            }
          default:
            if (_mp4Containers.contains(box.type)) {
              walk(box.contentStart, box.end);
            }
        }
      }
    }

    walk(trak.contentStart, trak.end);
    if (sizes.isEmpty || chunkOffsets.isEmpty) continue;
    // Sample offsets from chunk table.
    final offsets = <int>[];
    var sample = 0;
    for (
      var chunk = 1;
      chunk <= chunkOffsets.length && sample < sizes.length;
      chunk++
    ) {
      var perChunk = 1;
      for (final (first, per) in stsc) {
        if (first <= chunk) perChunk = per;
      }
      var offset = chunkOffsets[chunk - 1];
      for (var s = 0; s < perChunk && sample < sizes.length; s++) {
        offsets.add(offset);
        offset += sizes[sample];
        sample++;
      }
    }
    String stamp(double sec) {
      final ms = (sec * 1000).round();
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(ms ~/ 3600000)}:${two((ms ~/ 60000) % 60)}:'
          '${two((ms ~/ 1000) % 60)},${(ms % 1000).toString().padLeft(3, '0')}';
    }

    final srt = StringBuffer();
    var time = 0.0;
    var cue = 0;
    for (var n = 0; n < offsets.length; n++) {
      final dur =
          (n < durations.length ? durations[n] : timescale) / max(timescale, 1);
      final start = offsets[n];
      if (start >= 0 && start + 2 <= bytes.length) {
        final len = view.getUint16(start);
        final sampleEnd = n < sizes.length
            ? min(start + sizes[n], bytes.length)
            : bytes.length;
        final textEnd = min(start + 2 + len, sampleEnd);
        final text = utf8
            .decode(bytes.sublist(start + 2, textEnd), allowMalformed: true)
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .trim();
        if (text.isNotEmpty) {
          cue++;
          srt.writeln('$cue\n${stamp(time)} --> ${stamp(time + dur)}\n$text\n');
        }
      }
      time += dur;
    }
    if (cue == 0) {
      throw const ToolError(
        'A subtitle track exists but no readable text cues were found in it.',
      );
    }
    final file = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}.srt',
      utf8.encode(srt.toString()),
    );
    return ToolResult(
      file: file,
      text: srt.toString(),
      bigNumber: '$cue',
      bigLabel: 'subtitle cues',
      note: 'Extracted as an SRT file, timings from the track itself.',
    );
  }
  throw const ToolError(
    'No subtitle track was found in this video. Burned-in subtitles '
    '(part of the picture) cannot be extracted as text.',
  );
}

Map<String, ToolHandler> _videoHandlers() => {
  'mov_to_mp4': _simpleTranscode(null, 'mp4'),
  'mkv_to_mp4': _simpleTranscode(null, 'mp4'),
  'webm_to_mp4': _simpleTranscode(null, 'mp4'),
  'avi_to_mp4': _simpleTranscode(
    null,
    'mp4',
    const {},
    'AVI support depends on the codecs inside the file; older '
        'DivX/Xvid AVIs may not decode on this phone.',
  ),
  'mp4_to_webm': _simpleTranscode(
    null,
    'webm',
    {'container': 'webm', 'videoCodec': 'vp9', 'audioCodec': 'opus'},
    'WebM (VP9 + Opus) needs Android 10 or newer and a VP9 '
        'encoder; if this phone lacks one you will get an honest '
        'error instead of a broken file.',
  ),
  'mp4_to_gif': _mp4ToGif,
  'gif_to_mp4': _simpleTranscode(null, 'mp4', {
    'gifInput': true,
  }, 'The GIF animation becomes an MP4 video (no audio).'),
  'compress_video': _compressVideo,
  'trim_video': _trimVideo,
  'crop_video': _cropVideo,
  'resize_video': _resizeVideo,
  'rotate_video': _rotateVideo,
  'flip_video': _flipVideo,
  'change_video_speed': _speedVideo,
  'reverse_video': _simpleTranscode('reversed', 'mp4', {
    'reverse': true,
  }, 'Reversing is limited to clips up to 60 seconds / 720p.'),
  'extract_audio_as_mp3': (i, p) => _toMp3(i, p, suffix: 'audio'),
  'extract_audio_as_wav': (i, p) => _decodeToWav(i, p, suffix: 'audio'),
  'extract_video_frames': _extractFramesTool,
  'video_thumbnail_maker': _thumbnailTool,
  'replace_video_audio': _replaceVideoAudio,
  'merge_videos': _mergeVideos,
  'video_watermark': _watermarkVideo,
  'burn_subtitles_into_video': _burnSubtitles,
  'change_video_fps': _fpsVideo,
  'loop_video': _loopVideo,
  'boomerang_video': _boomerangVideo,
  'blur_video_region': _blurVideoRegion,
  'convert_video_to_hevc': _simpleTranscode(
    'hevc',
    'mp4',
    {'videoCodec': 'hevc'},
    'HEVC/H.265 files are smaller but do not play everywhere; '
        'this needs a phone with an HEVC encoder.',
  ),
  'video_info_viewer': (i, p) => _videoInfo(i),
  'remove_video_metadata': (i, p) async {
    final bytes = await _readCapped(
      i.file,
      256 * 1024 * 1024,
      'Removing video metadata',
    );
    if (!_isMp4(bytes)) {
      throw _pack('Removing metadata from this video format');
    }
    p(0.3);
    const metaBoxes = {'udta', 'meta', '©too', '©day', '©nam', 'Xtra', 'uuid'};
    final out = _rebuildMp4(
      bytes,
      (type, parent, box) => metaBoxes.contains(type),
    );
    // Creation/modification dates live in mvhd/tkhd/mdhd, not in the
    // dropped tag boxes — zero them too.
    _zeroMp4Times(out);
    final file = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-clean.mp4',
      out,
    );
    p(1);
    return ToolResult(
      file: file,
      bigNumber: fmtBytes(bytes.length - out.length),
      bigLabel: 'metadata removed',
      note:
          'Title, location and encoder tags were stripped and the '
          'creation/modification dates in the MP4 headers were zeroed. '
          'The video and audio themselves were not re-encoded, so '
          'quality is unchanged.',
    );
  },
  'remove_video_audio': (i, p) async {
    final bytes = await _readCapped(
      i.file,
      256 * 1024 * 1024,
      'Removing video audio',
    );
    if (!_isMp4(bytes)) {
      throw _pack('Removing the audio track from this video format');
    }
    final moov = _findBox(bytes, _boxes(bytes, 0, bytes.length), 'moov');
    if (moov == null) throw const ToolError('That MP4 has no movie header.');
    final traks = _boxes(
      bytes,
      moov.contentStart,
      moov.end,
    ).where((b) => b.type == 'trak').toList();
    final audioTraks = traks
        .where((t) => _handlerOf(bytes, t) == 'soun')
        .toSet();
    if (audioTraks.isEmpty) {
      throw const ToolError('That video has no audio track to remove.');
    }
    if (audioTraks.length == traks.length) {
      throw const ToolError(
        'That file is only audio — removing it would leave nothing.',
      );
    }
    p(0.3);
    final audioStarts = audioTraks.map((t) => t.start).toSet();
    final (out, note) = _removeAudioMp4(bytes, traks, audioStarts);
    final file = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-no-audio.mp4',
      out,
    );
    p(1);
    return ToolResult(
      file: file,
      bigNumber: fmtBytes(out.length),
      bigLabel: 'silent video',
      note: note,
    );
  },
  'extract_subtitles_from_video': (i, p) => _extractSubtitles(i),
};

/// All 100 handlers: Video 32 + Audio 28 + QR & barcode 16 + Security 24.
Map<String, ToolHandler> mediaHandlers() => {
  ..._videoHandlers(),
  ..._audioHandlers(),
  ..._qrHandlers(),
  ..._securityHandlers(),
};
