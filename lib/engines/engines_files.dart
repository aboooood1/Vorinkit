// Vorinkit file engines: PDF (45), Image (54), Archive & files (25),
// OCR & scanning (14), Office & documents (20) = 158 tools.
//
// Strategy notes (honest limits are also surfaced in each ToolResult.note):
//  * Page surgery (merge/split/extract/delete/reorder/rotate/unlock/repair)
//    uses pdfrx/PDFium page assembly, so vector content and text survive.
//  * Visual edits (compress, watermark, stamp, sign, redact, flatten,
//    grayscale, crop, page numbers, protect) rasterize pages with PDFium
//    and rebuild with the `pdf` package. Redaction is therefore true
//    redaction: the covered pixels/text no longer exist in the output.
//  * Protect implements the PDF Standard security handler (V2/R3, RC4-128)
//    on the rebuilt document. Unlock opens with the known password in
//    PDFium and re-encodes with security removed.
//  * WebP output is a hand-written VP8L (lossless) encoder: the `image`
//    package can decode WebP but cannot encode it. Files are valid but
//    larger than a libwebp encode because no LZ77 matching is done.
//  * HEIC/AVIF decoding goes through the platform codec (dart:ui).
//  * Office conversions are zip+XML text extraction; layout is approximate.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' as arc;
import 'package:crypto/crypto.dart' as crypto;
import 'package:csv/csv.dart' as csvpkg;
import 'package:exif/exif.dart' as exifpkg;
import 'package:flutter_svg/flutter_svg.dart' as fsvg;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/num.dart' as pdfnum;
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/string.dart' as pdfstr;
import 'package:pdfrx/pdfrx.dart' as px;
import 'package:xml/xml.dart' as xmlpkg;

import '../core/types.dart';
import 'ai_engine.dart';
import 'sevenz.dart';

/// Tools that honestly cannot run in the base build. Empty: the AI tools
/// run once the user downloads the AI model pack (tool screen gates them
/// via isAiPackTool), everything else is built in.
const Set<String> filePackTools = {};

/// Extra text fields the UI should show per tool, as 'key:Label'.
const Map<String, List<String>> fileFields = {
  'split_pdf': ['every:Pages per file (blank = 1)'],
  'extract_pdf_pages': ['pages:Pages, e.g. 1,3-5'],
  'delete_pdf_pages': ['pages:Pages to delete, e.g. 2,4-6'],
  'reorder_pdf_pages': ['order:New order, e.g. 3,1,2'],
  'rotate_pdf_pages': [
    'pages:Pages (blank = all)',
    'degrees:Degrees (90, 180, -90)',
  ],
  'pdf_to_jpg': [
    'dpi:Resolution DPI (blank = 150)',
    'password:PDF password (if protected)',
  ],
  'compress_pdf': ['password:PDF password (if protected)'],
  'flatten_pdf': ['password:PDF password (if protected)'],
  'grayscale_pdf': ['password:PDF password (if protected)'],
  'flatten_pdf_form_fields': ['password:PDF password (if protected)'],
  'svg_to_png': ['width:Width px (blank = 1024)'],
  'svg_to_jpg': ['width:Width px (blank = 1024)'],
  'pdf_to_png': [
    'dpi:Resolution DPI (blank = 150)',
    'password:PDF password (if protected)',
  ],
  'pdf_to_webp': [
    'dpi:Resolution DPI (blank = 150)',
    'password:PDF password (if protected)',
  ],
  'edit_pdf_metadata': [
    'title:Title (blank = keep, - = clear)',
    'author:Author (blank = keep, - = clear)',
    'subject:Subject (blank = keep, - = clear)',
    'keywords:Keywords (blank = keep, - = clear)',
  ],
  'add_pdf_page_numbers': [
    'start:Start number (blank = 1)',
    'password:PDF password (if protected)',
  ],
  'pdf_text_watermark': [
    'watermark:Watermark text',
    'password:PDF password (if protected)',
  ],
  'protect_pdf_with_password': ['password:Password to set'],
  'unlock_pdf_known_password_only': ['password:Current password'],
  'change_pdf_page_size': [
    'size:Page size (A4, A5, A3, Letter, Legal)',
    'password:PDF password (if protected)',
  ],
  'crop_pdf_pages': [
    'left:Cut left %',
    'top:Cut top %',
    'right:Cut right %',
    'bottom:Cut bottom %',
    'password:PDF password (if protected)',
  ],
  'resize_pdf_pages': [
    'scale:Scale % (blank = 70)',
    'password:PDF password (if protected)',
  ],
  'pdf_contact_sheet': [
    'cols:Columns (blank = 3)',
    'password:PDF password (if protected)',
  ],
  'pdf_image_watermark': ['password:PDF password (if protected)'],
  'find_text_in_pdf': ['query:Text to find'],
  'fill_pdf_form': ['values:One per line: field=value (blank = list fields)'],
  'sign_pdf_signature_stamp': [
    'name:Your name',
    'password:PDF password (if protected)',
  ],
  'add_pdf_stamp_annotation': [
    'stamp:Stamp text (e.g. APPROVED)',
    'password:PDF password (if protected)',
  ],
  'redact_pdf_true_redaction': [
    'words:Words to black out, comma separated',
    'boxes:Boxes page:x,y,w,h % separated by ;',
    'password:PDF password (if protected)',
  ],
  'resize_image': ['width:Width px', 'height:Height px', 'percent:Or scale %'],
  'crop_image': ['x:Left %', 'y:Top %', 'w:Width %', 'h:Height %'],
  'rotate_image': ['degrees:Degrees (blank = 90)'],
  'flip_image': ['direction:horizontal, vertical or both'],
  'straighten_image': ['degrees:Angle in degrees (e.g. -2.5)'],
  'perspective_correction': [
    'corners:Corners % TL,TR,BR,BL as x,y;x,y;x,y;x,y',
  ],
  'image_watermark': ['watermark:Watermark text'],
  'blur_image_region': ['x:Left %', 'y:Top %', 'w:Width %', 'h:Height %'],
  'pixelate_image': ['block:Block size px (blank = 16)'],
  'add_image_border_frame': [
    'width:Border px (blank = 24)',
    'color:Color hex (blank = #111111)',
  ],
  'rounded_image_corners': ['radius:Corner radius % (blank = 12)'],
  'brightness_contrast': [
    'brightness:Brightness -100..100',
    'contrast:Contrast -100..100',
  ],
  'saturation_hue': [
    'saturation:Saturation -100..100',
    'hue:Hue shift degrees',
  ],
  'photo_filters': ['filter:vivid, mono, warm, cool, fade or noir'],
  'photo_collage_maker': ['cols:Columns (blank = 2)'],
  'meme_generator': ['top:Top text', 'bottom:Bottom text'],
  'split_image_into_grid': [
    'rows:Rows (blank = 2)',
    'cols:Columns (blank = 2)',
  ],
  'gif_maker_from_images': ['delay:Delay per frame ms (blank = 300)'],
  'color_to_transparent': ['color:Color hex to remove (e.g. #FFFFFF)'],
  'image_to_ascii_art': ['width:Width in characters (blank = 100)'],
  'extract_zip': ['password:Password (if protected)'],
  'password_protected_zip': ['password:Password to set'],
  'split_file': ['size:Chunk size MB (blank = 10)'],
  'verify_file_checksum': ['expected:Expected hash'],
  'batch_rename_files': [
    'pattern:Pattern, {name} and {n} (blank = {name}-{n})',
  ],
  'change_file_extension_rename_only': ['ext:New extension (e.g. txt)'],
  'text_encoding_converter': [
    'from:From (utf8, latin1, ascii, utf16le, utf16be)',
    'to:To (utf8, latin1, ascii, utf16le, utf16be)',
  ],
  'line_ending_converter': ['style:LF, CRLF or CR'],
  'scan_enhance_deskew': ['degrees:Deskew angle (blank = 0)'],
  'translate_scanned_text_language_pack': ['language:Target language'],
};

// ---------------------------------------------------------------------------
// Small shared helpers
// ---------------------------------------------------------------------------

String _ext(String path) {
  final b = baseName(path);
  final i = b.lastIndexOf('.');
  return i < 0 ? '' : b.substring(i + 1).toLowerCase();
}

int _intField(ToolInput i, String key, int fallback) =>
    int.tryParse(i.field(key)) ?? fallback;

/// Numeric field that rejects NaN/Infinity instead of crashing downstream.
double _num(ToolInput i, String key, [double fallback = 0]) {
  final v = i.numField(key, fallback);
  if (!v.isFinite) throw ToolError('The "$key" value must be a normal number.');
  return v;
}

const int _maxPixels = 50000000; // 50 MP decode/encode ceiling
const int _maxArchiveEntries = 5000;
const int _maxArchiveBytes = 250 * 1024 * 1024;

void _checkPixels(int w, int h, [String what = 'image']) {
  if (w <= 0 || h <= 0 || w * h > _maxPixels) {
    throw ToolError(
      'This $what is too large to process safely (${w}x$h). '
      'Resize it smaller first.',
    );
  }
}

/// Make [name] unique within [used] (case-insensitive), keeping extension.
String _uniqueName(String name, Set<String> used) {
  var candidate = name;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var n = 2;
  while (used.contains(candidate.toLowerCase())) {
    candidate = '$stem-${n++}$ext';
  }
  used.add(candidate.toLowerCase());
  return candidate;
}

/// Truncate a file name to a filesystem-safe length, keeping extension.
String _capName(String name, [int maxLen = 180]) {
  if (name.length <= maxLen) return name;
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 && name.length - dot <= 12 ? name.substring(dot) : '';
  return name.substring(0, maxLen - ext.length) + ext;
}

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final b in data) {
    crc ^= b;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Strip EXIF (incl. GPS), text chunks and ICC profile from an in-memory
/// image so no encoder can leak them into an output file.
img.Image _stripMeta(img.Image image) {
  for (final frame in image.frames) {
    frame.exif = img.ExifData();
    frame.textData = null;
    frame.iccProfile = null;
  }
  return image;
}

/// Strip metadata segments/chunks from already-encoded JPG/PNG bytes
/// (used when copying embedded images out of PDFs/DOCX files).
List<int> _stripEncodedMeta(List<int> bytes, String ext) {
  final e = ext.toLowerCase();
  if (e == 'jpg' || e == 'jpeg') {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return bytes;
    final out = BytesBuilder()..add([0xFF, 0xD8]);
    var at = 2;
    while (at + 4 <= bytes.length) {
      if (bytes[at] != 0xFF) break;
      final marker = bytes[at + 1];
      if (marker == 0xDA) {
        // Start of scan: copy the rest verbatim.
        out.add(bytes.sublist(at));
        return out.toBytes();
      }
      final len = (bytes[at + 2] << 8) | bytes[at + 3];
      if (len < 2 || at + 2 + len > bytes.length) break;
      // Drop APP1 (EXIF/XMP), APP2 (ICC), APP13 (Photoshop IRB), COM.
      if (marker != 0xE1 &&
          marker != 0xE2 &&
          marker != 0xED &&
          marker != 0xFE) {
        out.add(bytes.sublist(at, at + 2 + len));
      }
      at += 2 + len;
    }
    out.add(bytes.sublist(at));
    return out.toBytes();
  }
  if (e == 'png') {
    const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    if (bytes.length < 8) return bytes;
    for (var k = 0; k < 8; k++) {
      if (bytes[k] != sig[k]) return bytes;
    }
    const drop = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'iCCP', 'tIME'};
    final out = BytesBuilder()..add(sig);
    var at = 8;
    while (at + 12 <= bytes.length) {
      final len =
          (bytes[at] << 24) |
          (bytes[at + 1] << 16) |
          (bytes[at + 2] << 8) |
          bytes[at + 3];
      final type = String.fromCharCodes(bytes.sublist(at + 4, at + 8));
      final end = at + 12 + len;
      if (len < 0 || end > bytes.length) break;
      if (!drop.contains(type)) out.add(bytes.sublist(at, end));
      at = end;
      if (type == 'IEND') break;
    }
    return out.toBytes();
  }
  return bytes;
}

bool _hasNonLatin1(String s) => s.runes.any((r) => r > 0xFF);

String _pdfTextNote(String base, String text) => _hasNonLatin1(text)
    ? '$base Note: characters outside Latin-1 (e.g. Urdu, Arabic, emoji) '
          'cannot be shown in this PDF font and appear as ?. The original '
          'text is unchanged in the source file.'
    : base;

Future<String> _readTextFile(File f) async {
  final text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
  return text.startsWith('\uFEFF') ? text.substring(1) : text;
}

List<int> _parsePages(String spec, int total, {bool allowAll = false}) {
  final s = spec.trim();
  if (s.isEmpty) {
    if (allowAll) return List.generate(total, (i) => i);
    throw const ToolError('Type the pages first, like 1,3-5.');
  }
  final out = <int>[];
  for (final part in s.split(',')) {
    final p = part.trim();
    if (p.isEmpty) continue;
    final m = RegExp(r'^(\d+)\s*-\s*(\d+)$').firstMatch(p);
    if (m != null) {
      var a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
      if (a > b) (a, b) = (b, a);
      if (a < 1 || b > total) {
        throw ToolError(
          'Pages $a-$b are not all in this PDF (it has $total pages).',
        );
      }
      for (var n = a; n <= b; n++) {
        out.add(n - 1);
      }
    } else {
      final n = int.tryParse(p);
      if (n == null || n < 1 || n > total) {
        throw ToolError('Page "$p" is not in this PDF (it has $total pages).');
      }
      out.add(n - 1);
    }
  }
  if (out.isEmpty) throw const ToolError('No valid pages were given.');
  return out;
}

String _sanitizePdfText(String s) =>
    String.fromCharCodes(s.runes.map((r) => r <= 0xFF ? r : 0x3F));

Future<ToolResult> _outFile(
  ToolInput i,
  String name,
  List<int> bytes, {
  String? note,
  String? text,
  Uint8List? imageBytes,
  String? bigNumber,
  String? bigLabel,
}) async {
  final f = await writeOut(i.outDir, name, bytes);
  return ToolResult(
    file: f,
    note: note,
    text: text,
    imageBytes: imageBytes,
    bigNumber: bigNumber,
    bigLabel: bigLabel,
  );
}

// ---------------------------------------------------------------------------
// Image decode / encode
// ---------------------------------------------------------------------------

Future<img.Image> _decodeImageBytes(Uint8List bytes, String name) async {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded != null) {
    _checkPixels(decoded.width, decoded.height);
    return img.bakeOrientation(decoded);
  }
  // HEIC / AVIF / anything the platform codec knows.
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    if (data != null) {
      final d = img.decodePng(data.buffer.asUint8List());
      if (d != null) {
        _checkPixels(d.width, d.height);
        return d;
      }
    }
  } catch (_) {
    /* fall through */
  }
  throw ToolError(
    'Could not read "$name". It may be damaged or in a format this phone cannot open.',
  );
}

Future<img.Image> _loadImage(File f) async =>
    _decodeImageBytes(await f.readAsBytes(), baseName(f.path));

img.Image _flatten(img.Image src) {
  if (!src.hasAlpha) return src;
  final bg = img.Image(width: src.width, height: src.height, numChannels: 3);
  img.fill(bg, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(bg, src);
  return bg;
}

Uint8List _jpg(img.Image image, {int quality = 88}) =>
    img.encodeJpg(_flatten(_stripMeta(image)), quality: quality);

Uint8List _png(img.Image image) => img.encodePng(_stripMeta(image));

Uint8List _encodeImage(img.Image image, String format, {int quality = 88}) {
  _stripMeta(image);
  switch (format) {
    case 'jpg':
    case 'jpeg':
      return _jpg(image, quality: quality);
    case 'png':
      return _png(image);
    case 'gif':
      return img.encodeGif(image);
    case 'bmp':
      return img.encodeBmp(_flatten(image));
    case 'tiff':
    case 'tif':
      return img.encodeTiff(image);
    case 'ico':
      return img.encodeIco(image);
    case 'webp':
      return _encodeWebpLossless(image);
    default:
      return _png(image);
  }
}

/// Minimal VP8L (WebP lossless) encoder: fixed-length Huffman codes, literal
/// pixels only (no LZ77 / transforms / color cache). Valid WebP, just not
/// as small as libwebp output.
Uint8List _encodeWebpLossless(img.Image src) {
  final image = src.numChannels == 4 ? src : src.convert(numChannels: 4);
  final w = image.width, h = image.height;
  if (w > 16384 || h > 16384) {
    throw const ToolError('This image is too large for WebP (max 16384 px).');
  }
  final bits = <int>[]; // bytes being filled LSB-first
  var cur = 0, curBits = 0;
  void put(int value, int count) {
    cur |= (value & ((1 << count) - 1)) << curBits;
    curBits += count;
    while (curBits >= 8) {
      bits.add(cur & 0xFF);
      cur >>= 8;
      curBits -= 8;
    }
  }

  int reverse(int code, int len) {
    var r = 0;
    for (var i = 0; i < len; i++) {
      r = (r << 1) | ((code >> i) & 1);
    }
    return r;
  }

  // Canonical codes for a length table; returns (code,len) per symbol.
  List<(int, int)> canonical(List<int> lengths) {
    final maxLen = lengths.fold(0, math.max);
    final blCount = List.filled(maxLen + 1, 0);
    for (final l in lengths) {
      if (l > 0) blCount[l]++;
    }
    final next = List.filled(maxLen + 1, 0);
    var code = 0;
    for (var b = 1; b <= maxLen; b++) {
      code = (code + blCount[b - 1]) << 1;
      next[b] = code;
    }
    return [for (final l in lengths) l == 0 ? (0, 0) : (next[l]++, l)];
  }

  void putHuff((int, int) c) => put(reverse(c.$1, c.$2), c.$2);

  // Write one Huffman code definition (non-simple form) for [lengths],
  // encoding the length sequence with a tiny code-length code.
  void writeCode(List<int> lengths) {
    put(0, 1); // not simple
    // Build run-length encoding of the lengths using symbols: literal
    // length, 16 = repeat previous 3-6 (+2 extra bits).
    final seq = <(int, int)>[]; // (symbol, extraValue) extra=-1 none
    var i = 0;
    while (i < lengths.length) {
      var run = 1;
      while (i + run < lengths.length && lengths[i + run] == lengths[i]) {
        run++;
      }
      seq.add((lengths[i], -1));
      var left = run - 1;
      while (left >= 3) {
        final take = math.min(left, 6);
        seq.add((16, take - 3));
        left -= take;
      }
      for (var k = 0; k < left; k++) {
        seq.add((lengths[i], -1));
      }
      i += run;
    }
    final used = seq.map((e) => e.$1).toSet().toList()..sort();
    // Code-length code lengths: give every used symbol a fixed length.
    final clLen = List.filled(19, 0);
    if (used.length == 1) {
      clLen[used.first] = 1;
      // A second dummy symbol keeps the code complete for strict decoders.
      clLen[used.first == 0 ? 1 : 0] = 1;
    } else {
      final l = (math.log(used.length) / math.ln2).ceil();
      // Complete-code assignment: 2^l - used symbols get length l-1.
      final shortCount = (1 << l) - used.length;
      for (var k = 0; k < used.length; k++) {
        clLen[used[k]] = k < shortCount ? l - 1 : l;
      }
      if (l == 1) {
        for (final u in used) {
          clLen[u] = 1;
        }
      }
    }
    const order = [
      17,
      18,
      0,
      1,
      2,
      3,
      4,
      5,
      16,
      6,
      7,
      8,
      9,
      10,
      11,
      12,
      13,
      14,
      15,
    ];
    var num = order.length;
    while (num > 4 && clLen[order[num - 1]] == 0) {
      num--;
    }
    put(num - 4, 4);
    for (var k = 0; k < num; k++) {
      put(clLen[order[k]], 3);
    }
    put(0, 1); // encode all code lengths (no truncated length)
    final clCodes = canonical(clLen);
    for (final (sym, extra) in seq) {
      putHuff(clCodes[sym]);
      if (extra >= 0) put(extra, 2);
    }
  }

  void writeSimpleCode(int symbol) {
    put(1, 1); // simple
    put(0, 1); // one symbol
    if (symbol <= 1) {
      put(0, 1);
      put(symbol, 1);
    } else {
      put(1, 1);
      put(symbol, 8);
    }
  }

  // RIFF header is patched in at the end; start with VP8L payload.
  put(0x2F, 8); // VP8L signature
  put(w - 1, 14);
  put(h - 1, 14);
  put(1, 1); // alpha used
  put(0, 3); // version
  put(0, 1); // no transforms
  put(0, 1); // no color cache
  put(0, 1); // no meta Huffman (single group)

  // Green alphabet = 256 literals + 24 length codes = 280.
  // 232 symbols at 8 bits + 48 at 9 bits is a complete code.
  final greenLens = [for (var i = 0; i < 280; i++) i < 232 ? 8 : 9];
  final chanLens = List.filled(256, 8);
  writeCode(greenLens); // green
  writeCode(chanLens); // red
  writeCode(chanLens); // blue
  final hasAlpha = src.hasAlpha;
  if (hasAlpha) {
    writeCode(chanLens);
  } else {
    writeSimpleCode(255);
  }
  writeSimpleCode(0); // distance code (never used)

  final greenCodes = canonical(greenLens);
  final chanCodes = canonical(chanLens);
  for (final p in image) {
    putHuff(greenCodes[p.g.toInt().clamp(0, 255)]);
    putHuff(chanCodes[p.r.toInt().clamp(0, 255)]);
    putHuff(chanCodes[p.b.toInt().clamp(0, 255)]);
    if (hasAlpha) putHuff(chanCodes[p.a.toInt().clamp(0, 255)]);
  }
  if (curBits > 0) bits.add(cur & 0xFF);

  final payload = Uint8List.fromList(bits);
  final out = BytesBuilder();
  void tag(String s) => out.add(s.codeUnits);
  void u32(int v) =>
      out.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  tag('RIFF');
  u32(4 + 8 + payload.length + (payload.length.isOdd ? 1 : 0));
  tag('WEBP');
  tag('VP8L');
  u32(payload.length);
  out.add(payload);
  if (payload.length.isOdd) out.addByte(0);
  return out.toBytes();
}

// ---------------------------------------------------------------------------
// PDF helpers (pdfrx / PDFium + pdf package rebuilds)
// ---------------------------------------------------------------------------

Future<px.PdfDocument> _openPdf(File f, {String? password}) async {
  final px.PdfDocument doc;
  try {
    doc = await px.PdfDocument.openFile(
      f.path,
      passwordProvider: password == null
          ? null
          : px.createSimplePasswordProvider(password),
      firstAttemptByEmptyPassword: password == null,
    );
  } catch (e) {
    throw ToolError(
      password != null
          ? 'Could not open this PDF. The password may be wrong.'
          : 'Could not open this PDF. It may be damaged or password protected.',
    );
  }
  if (doc.pages.isEmpty) {
    await doc.dispose();
    throw const ToolError('This PDF has no pages.');
  }
  if (doc.pages.length > 2000) {
    await doc.dispose();
    throw const ToolError(
      'This PDF has over 2000 pages, too many to process safely here.',
    );
  }
  return doc;
}

Future<img.Image> _renderPage(px.PdfPage page, double dpi) async {
  var scale = dpi / 72.0;
  final pxW = page.width * scale, pxH = page.height * scale;
  const maxRenderPixels = 25000000; // 25 MP per rendered page
  if (pxW * pxH > maxRenderPixels) {
    scale *= math.sqrt(maxRenderPixels / (pxW * pxH));
  }
  final rendered = await page.render(
    fullWidth: page.width * scale,
    fullHeight: page.height * scale,
  );
  if (rendered == null) throw const ToolError('A page could not be drawn.');
  // PdfImage pixels are BGRA.
  final bgra = Uint8List.fromList(rendered.pixels);
  final w = rendered.width, h = rendered.height;
  rendered.dispose();
  for (var i = 0; i < bgra.length; i += 4) {
    final b = bgra[i];
    bgra[i] = bgra[i + 2];
    bgra[i + 2] = b;
    bgra[i + 3] = 255;
  }
  return img.Image.fromBytes(
    width: w,
    height: h,
    bytes: bgra.buffer,
    numChannels: 4,
  );
}

/// Rasterize [pages] (0-based indices, default all) and rebuild a PDF.
/// [decorate] may draw on each page image / add overlay widgets per page.
Future<Uint8List> _rebuildPdf(
  px.PdfDocument doc,
  void Function(double) onProgress, {
  List<int>? pages,
  double dpi = 170,
  int quality = 82,
  img.Image Function(img.Image image, int pageIndex)? transform,
  List<pw.Widget> Function(int pageIndex, double w, double h)? overlay,
  pdf.PdfPageFormat Function(double w, double h)? formatFor,
  void Function(pw.Document doc)? setup,
  bool fitContain = false,
}) async {
  final indices = pages ?? List.generate(doc.pages.length, (i) => i);
  if (indices.length > 500) {
    throw const ToolError(
      'This PDF has over 500 pages. Split it first, then run this tool on each part.',
    );
  }
  final out = pw.Document();
  setup?.call(out);
  for (var n = 0; n < indices.length; n++) {
    final page = doc.pages[indices[n]];
    var image = await _renderPage(page, dpi);
    if (transform != null) image = transform(image, indices[n]);
    final format =
        formatFor?.call(page.width, page.height) ??
        pdf.PdfPageFormat(page.width, page.height);
    final jpeg = _jpg(image, quality: quality);
    out.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.zero,
        build: (ctx) => pw.Stack(
          children: [
            if (fitContain)
              pw.Center(
                child: pw.Image(
                  pw.MemoryImage(jpeg),
                  width: format.width,
                  height: format.height,
                  fit: pw.BoxFit.contain,
                ),
              )
            else
              pw.Positioned.fill(
                child: pw.Image(pw.MemoryImage(jpeg), fit: pw.BoxFit.fill),
              ),
            ...?overlay?.call(indices[n], format.width, format.height),
          ],
        ),
      ),
    );
    onProgress((n + 1) / indices.length);
  }
  return out.save();
}

Future<ToolResult> _rasterTool(
  ToolInput i,
  void Function(double) prog,
  String suffix, {
  double dpi = 170,
  int quality = 82,
  img.Image Function(img.Image, int)? transform,
  List<pw.Widget> Function(int, double, double)? overlay,
  pdf.PdfPageFormat Function(double, double)? formatFor,
  String? note,
  bool fitContain = false,
}) async {
  final doc = await _openPdf(
    i.file,
    password: i.field('password').isEmpty ? null : i.field('password'),
  );
  try {
    final bytes = await _rebuildPdf(
      doc,
      prog,
      dpi: dpi,
      quality: quality,
      transform: transform,
      overlay: overlay,
      formatFor: formatFor,
      fitContain: fitContain,
    );
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-$suffix.pdf',
      bytes,
      note:
          note ??
          'Pages were rebuilt as images, so text is no longer selectable.',
    );
  } finally {
    await doc.dispose();
  }
}

/// Assemble selected pages from one or more documents, keeping vectors/text.
Future<Uint8List> _assemblePdf(
  List<(px.PdfDocument, List<px.PdfPage>)> parts,
) async {
  if (parts.length == 1) {
    final doc = parts.first.$1;
    doc.pages = parts.first.$2;
    return doc.encodePdf();
  }
  final out = await px.PdfDocument.createNew(
    sourceName: 'vorinkit-${DateTime.now().microsecondsSinceEpoch}',
  );
  try {
    out.pages = [for (final p in parts) ...p.$2];
    return await out.encodePdf();
  } finally {
    await out.dispose();
  }
}

Future<List<String>> _pdfTexts(
  px.PdfDocument doc,
  void Function(double) prog,
) async {
  final texts = <String>[];
  for (var n = 0; n < doc.pages.length; n++) {
    final t = await doc.pages[n].loadText();
    texts.add(t?.fullText ?? '');
    prog((n + 1) / doc.pages.length);
  }
  return texts;
}

/// Build a text PDF (A4, flowing paragraphs). Lines starting with '# ' are
/// headings, '- ' bullets. Non-Latin-1 characters become '?'.
Future<Uint8List> _textPdf(String text, {String? title}) async {
  if (text.length > 5000000) {
    throw const ToolError(
      'This text is too long to turn into a PDF here (5 million characters max).',
    );
  }
  final doc = pw.Document(title: title);
  final widgets = <pw.Widget>[];
  for (final raw in text.split('\n')) {
    final line = _sanitizePdfText(raw.trimRight());
    if (line.trim().isEmpty) {
      widgets.add(pw.SizedBox(height: 8));
    } else if (line.startsWith('## ')) {
      widgets.add(pw.Header(level: 1, text: line.substring(3)));
    } else if (line.startsWith('# ')) {
      widgets.add(pw.Header(level: 0, text: line.substring(2)));
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      widgets.add(pw.Bullet(text: line.substring(2)));
    } else {
      widgets.add(pw.Paragraph(text: line));
    }
  }
  if (widgets.isEmpty) widgets.add(pw.Paragraph(text: ''));
  doc.addPage(
    pw.MultiPage(pageFormat: pdf.PdfPageFormat.a4, build: (_) => widgets),
  );
  return doc.save();
}

Future<Uint8List> _imagesPdf(
  List<img.Image> images,
  void Function(double) prog, {
  int quality = 85,
}) async {
  final doc = pw.Document();
  for (var n = 0; n < images.length; n++) {
    final image = images[n];
    // Fit inside A4-ish bounds keeping the image's own shape.
    final scale = math.min(595.0 / image.width, 842.0 / image.height);
    final w = image.width * scale, h = image.height * scale;
    doc.addPage(
      pw.Page(
        pageFormat: pdf.PdfPageFormat(w, h),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(
          pw.MemoryImage(_jpg(image, quality: quality)),
          fit: pw.BoxFit.fill,
        ),
      ),
    );
    prog((n + 1) / images.length);
  }
  return doc.save();
}

// --- Raw PDF object helpers (metadata / attachments / forms / images) ------

class _PdfObj {
  final int num;
  final String dict; // latin1 text before stream/endobj
  final Uint8List? stream;
  _PdfObj(this.num, this.dict, this.stream);
}

List<_PdfObj> _parsePdfObjects(Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  final objs = <_PdfObj>[];
  final re = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
  for (final m in re.allMatches(text)) {
    final start = m.end;
    final endObj = text.indexOf('endobj', start);
    if (endObj < 0) continue;
    final streamAt = text.indexOf('stream', start);
    if (streamAt >= 0 && streamAt < endObj) {
      var dataStart = streamAt + 6;
      if (text.startsWith('\r\n', dataStart)) {
        dataStart += 2;
      } else if (dataStart < text.length &&
          (text[dataStart] == '\n' || text[dataStart] == '\r')) {
        dataStart += 1;
      }
      final endStream = text.indexOf('endstream', dataStart);
      if (endStream < 0) continue;
      var dataEnd = endStream;
      while (dataEnd > dataStart &&
          (bytes[dataEnd - 1] == 0x0A || bytes[dataEnd - 1] == 0x0D)) {
        dataEnd--;
      }
      objs.add(
        _PdfObj(
          int.parse(m.group(1)!),
          text.substring(start, streamAt),
          Uint8List.sublistView(bytes, dataStart, dataEnd),
        ),
      );
    } else {
      objs.add(
        _PdfObj(int.parse(m.group(1)!), text.substring(start, endObj), null),
      );
    }
  }
  return objs;
}

Uint8List? _decodePdfStream(_PdfObj o) {
  final s = o.stream;
  if (s == null) return null;
  if (o.dict.contains('FlateDecode')) {
    try {
      return Uint8List.fromList(ZLibDecoder().convert(s));
    } catch (_) {
      try {
        return Uint8List.fromList(ZLibDecoder(raw: true).convert(s));
      } catch (_) {
        return null;
      }
    }
  }
  if (o.dict.contains('ASCIIHexDecode')) {
    final hex = latin1.decode(s).replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    final out = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      out.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return Uint8List.fromList(out);
  }
  if (o.dict.contains('ASCII85Decode')) {
    final body = latin1.decode(s).replaceAll(RegExp(r'\s'), '');
    final out = <int>[];
    var group = <int>[];
    for (final c in body.codeUnits) {
      if (c == 0x7A && group.isEmpty) {
        out.addAll([0, 0, 0, 0]);
        continue;
      }
      if (c < 33 || c > 117) continue;
      group.add(c - 33);
      if (group.length == 5) {
        var v = 0;
        for (final g in group) {
          v = v * 85 + g;
        }
        out.addAll([(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]);
        group = [];
      }
    }
    if (group.length > 1) {
      while (group.length < 5) {
        group.add(84);
      }
      var v = 0;
      for (final g in group) {
        v = v * 85 + g;
      }
      out.addAll(
        [
          (v >> 24) & 255,
          (v >> 16) & 255,
          (v >> 8) & 255,
        ].take(group.length - 1),
      );
    }
    return Uint8List.fromList(out);
  }
  return s;
}

String? _pdfStringValue(String dict, String key) {
  final hex = RegExp('/$key\\s*<([0-9A-Fa-f\\s]+)>').firstMatch(dict);
  if (hex != null) {
    final h = hex.group(1)!.replaceAll(RegExp(r'\s'), '');
    final bytes = <int>[];
    for (var i = 0; i + 1 < h.length; i += 2) {
      bytes.add(int.parse(h.substring(i, i + 2), radix: 16));
    }
    return _decodePdfDocString(bytes);
  }
  final lit = RegExp('/$key\\s*\\(((?:\\\\.|[^\\\\()])*)\\)').firstMatch(dict);
  if (lit == null) return null;
  final raw = lit.group(1)!;
  final bytes = <int>[];
  for (var i = 0; i < raw.length; i++) {
    if (raw[i] == '\\' && i + 1 < raw.length) {
      final n = raw[++i];
      bytes.add(switch (n) {
        'n' => 10,
        'r' => 13,
        't' => 9,
        'b' => 8,
        'f' => 12,
        _ => n.codeUnitAt(0),
      });
    } else {
      bytes.add(raw.codeUnitAt(i) & 0xFF);
    }
  }
  return _decodePdfDocString(bytes);
}

String _decodePdfDocString(List<int> bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }
  return latin1.decode(bytes, allowInvalid: true);
}

String _pdfLiteral(String s) {
  // UTF-16BE hex string: safe for any text.
  final units = s.codeUnits;
  final hex = StringBuffer('<FEFF');
  for (final u in units) {
    hex.write(u.toRadixString(16).padLeft(4, '0').toUpperCase());
  }
  hex.write('>');
  return hex.toString();
}

class _Trailer {
  final int rootNum, size, prevXref;
  final int? infoNum;
  _Trailer(this.rootNum, this.size, this.prevXref, this.infoNum);
}

_Trailer? _parseTrailer(Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  final sx = RegExp(r'startxref\s*(\d+)').allMatches(text).lastOrNull;
  if (sx == null) return null;
  final prevXref = int.parse(sx.group(1)!);
  final root = RegExp(r'/Root\s+(\d+)\s+\d+\s+R').allMatches(text).lastOrNull;
  if (root == null) return null;
  final size = RegExp(r'/Size\s+(\d+)').allMatches(text).lastOrNull;
  final info = RegExp(r'/Info\s+(\d+)\s+\d+\s+R').allMatches(text).lastOrNull;
  return _Trailer(
    int.parse(root.group(1)!),
    size == null ? 0 : int.parse(size.group(1)!),
    prevXref,
    info == null ? null : int.parse(info.group(1)!),
  );
}

/// Append an incremental update with [newObjects] (num -> body bytes).
/// [trailerExtra] is added to the trailer dict (e.g. /Info reference).
Uint8List _incrementalUpdate(
  Uint8List orig,
  Map<int, List<int>> newObjects, {
  String trailerExtra = '',
}) {
  final trailer = _parseTrailer(orig);
  if (trailer == null) {
    throw const ToolError('This PDF structure is not supported for editing.');
  }
  final out = BytesBuilder()..add(orig);
  if (orig.isEmpty || orig.last != 0x0A) out.addByte(0x0A);
  final offsets = <int, int>{};
  final nums = newObjects.keys.toList()..sort();
  for (final n in nums) {
    offsets[n] = out.length;
    out.add(latin1.encode('$n 0 obj\n'));
    out.add(newObjects[n]!);
    out.add(latin1.encode('\nendobj\n'));
  }
  final xrefAt = out.length;
  final maxNum = math.max(trailer.size - 1, nums.last);
  out.add(latin1.encode('xref\n'));
  // One subsection per contiguous run.
  var i = 0;
  while (i < nums.length) {
    var j = i;
    while (j + 1 < nums.length && nums[j + 1] == nums[j] + 1) {
      j++;
    }
    out.add(latin1.encode('${nums[i]} ${j - i + 1}\n'));
    for (var k = i; k <= j; k++) {
      out.add(
        latin1.encode(
          '${offsets[nums[k]]!.toString().padLeft(10, '0')} 00000 n \n',
        ),
      );
    }
    i = j + 1;
  }
  out.add(
    latin1.encode(
      'trailer\n<< /Size ${maxNum + 1} '
      '/Root ${trailer.rootNum} 0 R /Prev ${trailer.prevXref} '
      '$trailerExtra >>\nstartxref\n$xrefAt\n%%EOF\n',
    ),
  );
  return out.toBytes();
}

Future<bool> _pdfOpens(Uint8List bytes) async {
  try {
    final doc = await px.PdfDocument.openData(
      bytes,
      sourceName: 'check-${DateTime.now().microsecondsSinceEpoch}',
    );
    final ok = doc.pages.isNotEmpty;
    await doc.dispose();
    return ok;
  } catch (_) {
    return false;
  }
}

// --- PDF Standard security handler (V2/R3, RC4-128) for protect -----------

List<int> _rc4(List<int> key, List<int> data) {
  final s = List.generate(256, (i) => i);
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 0xFF;
    final t1 = s[i];
    s[i] = s[j];
    s[j] = t1;
  }
  var a = 0, b = 0;
  final out = List<int>.filled(data.length, 0);
  for (var n = 0; n < data.length; n++) {
    a = (a + 1) & 0xFF;
    b = (b + s[a]) & 0xFF;
    final t2 = s[a];
    s[a] = s[b];
    s[b] = t2;
    out[n] = data[n] ^ s[(s[a] + s[b]) & 0xFF];
  }
  return out;
}

const _pwPadding = [
  0x28,
  0xBF,
  0x4E,
  0x5E,
  0x4E,
  0x75,
  0x8A,
  0x41,
  0x64,
  0x00,
  0x4E,
  0x56,
  0xFF,
  0xFA,
  0x01,
  0x08,
  0x2E,
  0x2E,
  0x00,
  0xB6,
  0xD0,
  0x68,
  0x3E,
  0x80,
  0x2F,
  0x0C,
  0xA9,
  0xFE,
  0x64,
  0x53,
  0x69,
  0x7A,
];

/// PDF R3 passwords are byte strings, max 32 bytes. Latin-1 passwords keep
/// their classic encoding; anything else (Arabic, Urdu, emoji) is UTF-8
/// encoded instead of crashing latin1.encode. Truncation is by bytes.
List<int> _pwBytes(String pw) {
  final bytes = pw.runes.every((r) => r <= 0xFF)
      ? latin1.encode(pw)
      : utf8.encode(pw);
  return bytes.length > 32 ? bytes.sublist(0, 32) : bytes;
}

List<int> _padPw(String pw) {
  final b = _pwBytes(pw);
  return [...b, ..._pwPadding.take(32 - b.length)];
}

class _StandardEncryption extends pdf.PdfEncryption {
  final List<int> _fileKey;
  _StandardEncryption(pdf.PdfDocument doc, String userPw, String ownerPw)
    : _fileKey = _derive(doc, userPw, ownerPw),
      super(doc) {
    final o = _ownerValue(userPw, ownerPw);
    final u = _userValue(_fileKey, doc.documentID);
    params['/Filter'] = const pdf.PdfName('/Standard');
    params['/V'] = const pdfnum.PdfNum(2);
    params['/R'] = const pdfnum.PdfNum(3);
    params['/Length'] = const pdfnum.PdfNum(128);
    params['/P'] = const pdfnum.PdfNum(-4);
    params['/O'] = pdfstr.PdfString(
      Uint8List.fromList(o),
      format: pdfstr.PdfStringFormat.binary,
      encrypted: false,
    );
    params['/U'] = pdfstr.PdfString(
      Uint8List.fromList(u),
      format: pdfstr.PdfStringFormat.binary,
      encrypted: false,
    );
  }

  static List<int> _ownerValue(String userPw, String ownerPw) {
    var digest = crypto.md5.convert(_padPw(ownerPw)).bytes;
    for (var i = 0; i < 50; i++) {
      digest = crypto.md5.convert(digest).bytes;
    }
    var data = _padPw(userPw);
    for (var i = 0; i < 20; i++) {
      final key = [for (final b in digest) b ^ i];
      data = _rc4(key, data);
    }
    return data;
  }

  static List<int> _derive(pdf.PdfDocument doc, String userPw, String ownerPw) {
    final o = _ownerValue(userPw, ownerPw);
    const p = -4; // allow print/copy once opened
    final input = <int>[
      ..._padPw(userPw),
      ...o,
      p & 0xFF,
      (p >> 8) & 0xFF,
      (p >> 16) & 0xFF,
      (p >> 24) & 0xFF,
      ...doc.documentID,
    ];
    var digest = crypto.md5.convert(input).bytes;
    for (var i = 0; i < 50; i++) {
      digest = crypto.md5.convert(digest.sublist(0, 16)).bytes;
    }
    return digest.sublist(0, 16);
  }

  static List<int> _userValue(List<int> fileKey, List<int> docId) {
    var data = crypto.md5.convert([..._pwPadding, ...docId]).bytes;
    for (var i = 0; i < 20; i++) {
      final key = [for (final b in fileKey) b ^ i];
      data = _rc4(key, data);
    }
    return [...data, ...List.filled(16, 0)];
  }

  @override
  Uint8List encrypt(Uint8List input, Object object) {
    // PdfObjectBase is not exported by the pdf package; read via dynamic.
    final dynamic o = object;
    final int n = o.objser as int, g = o.objgen as int;
    final keyInput = [
      ..._fileKey,
      n & 0xFF,
      (n >> 8) & 0xFF,
      (n >> 16) & 0xFF,
      g & 0xFF,
      (g >> 8) & 0xFF,
    ];
    final digest = crypto.md5.convert(keyInput).bytes;
    return Uint8List.fromList(_rc4(digest.sublist(0, 16), input));
  }
}

// ---------------------------------------------------------------------------
// PDF tools (45)
// ---------------------------------------------------------------------------

Map<String, ToolHandler> _pdfHandlers() => {
  'merge_pdf': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick at least two PDFs to merge.');
    }
    final docs = <px.PdfDocument>[];
    try {
      final parts = <(px.PdfDocument, List<px.PdfPage>)>[];
      for (var n = 0; n < i.files.length; n++) {
        final d = await _openPdf(i.files[n]);
        docs.add(d);
        parts.add((d, d.pages));
        prog((n + 1) / i.files.length * 0.8);
      }
      if (parts.fold(0, (a, p) => a + p.$2.length) > 2000) {
        throw const ToolError('The merged PDF would have over 2000 pages.');
      }
      final bytes = await _assemblePdf(parts);
      prog(1);
      return await _outFile(
        i,
        'merged.pdf',
        bytes,
        note:
            'Merged ${i.files.length} PDFs, '
            '${parts.fold(0, (a, p) => a + p.$2.length)} pages. '
            'Text and quality are unchanged.',
      );
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  },
  'split_pdf': (i, prog) async {
    final every = math.max(1, _intField(i, 'every', 1));
    final doc = await _openPdf(i.file);
    try {
      final total = doc.pages.length;
      final groups = <List<int>>[];
      for (var s = 0; s < total; s += every) {
        groups.add([for (var n = s; n < math.min(s + every, total); n++) n]);
      }
      if (groups.length > 1000) {
        throw const ToolError(
          'That would make over 1000 files. Split into bigger chunks.',
        );
      }
      final files = <File>[];
      for (var g = 0; g < groups.length; g++) {
        final copy = await _openPdf(i.file);
        try {
          final bytes = await _assemblePdf([
            (copy, [for (final n in groups[g]) copy.pages[n]]),
          ]);
          files.add(
            await writeOut(
              i.outDir,
              '${stemOf(i.file.path)}-part${g + 1}.pdf',
              bytes,
            ),
          );
        } finally {
          await copy.dispose();
        }
        prog((g + 1) / groups.length);
      }
      return ToolResult(
        files: files,
        file: files.first,
        note: 'Split into ${files.length} files of $every page(s).',
      );
    } finally {
      await doc.dispose();
    }
  },
  'extract_pdf_pages': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final pages = _parsePages(i.field('pages'), doc.pages.length);
      final bytes = await _assemblePdf([
        (doc, [for (final n in pages) doc.pages[n]]),
      ]);
      prog(1);
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-pages.pdf',
        bytes,
        note: 'Kept ${pages.length} page(s). Text is unchanged.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'delete_pdf_pages': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final drop = _parsePages(i.field('pages'), doc.pages.length).toSet();
      final keep = [
        for (var n = 0; n < doc.pages.length; n++)
          if (!drop.contains(n)) doc.pages[n],
      ];
      if (keep.isEmpty) {
        throw const ToolError('That would delete every page.');
      }
      final bytes = await _assemblePdf([(doc, keep)]);
      prog(1);
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-trimmed.pdf',
        bytes,
        note: 'Deleted ${drop.length} page(s), ${keep.length} left.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'reorder_pdf_pages': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final order = _parsePages(i.field('order'), doc.pages.length);
      if (order.toSet().length != order.length) {
        throw const ToolError(
          'That order lists a page more than once, which would drop another page. List each page once.',
        );
      }
      final bytes = await _assemblePdf([
        (doc, [for (final n in order) doc.pages[n]]),
      ]);
      prog(1);
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-reordered.pdf',
        bytes,
        note: order.length == doc.pages.length
            ? 'Pages reordered.'
            : 'Only the listed ${order.length} pages were kept, in that order.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'rotate_pdf_pages': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final targets = _parsePages(
        i.field('pages'),
        doc.pages.length,
        allowAll: true,
      ).toSet();
      final deg = _intField(i, 'degrees', 90);
      final steps = ((deg % 360) + 360) % 360 ~/ 90;
      final delta = px.PdfPageRotation.values[steps];
      final pages = [
        for (var n = 0; n < doc.pages.length; n++)
          targets.contains(n) ? doc.pages[n].rotatedBy(delta) : doc.pages[n],
      ];
      final bytes = await _assemblePdf([(doc, pages)]);
      prog(1);
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-rotated.pdf',
        bytes,
        note: deg % 90 == 0
            ? 'Rotated ${targets.length} page(s) by $deg degrees.'
            : 'PDF pages can only rotate in 90-degree steps, so $deg degrees was rounded to ${steps * 90} degrees on ${targets.length} page(s).',
      );
    } finally {
      await doc.dispose();
    }
  },
  'compress_pdf': (i, prog) async {
    final origSize = await i.file.length();
    final dpi = 72 + i.slider * 130; // 72..202
    final quality = (35 + i.slider * 55).round();
    final doc = await _openPdf(
      i.file,
      password: i.field('password').isEmpty ? null : i.field('password'),
    );
    try {
      final bytes = await _rebuildPdf(doc, prog, dpi: dpi, quality: quality);
      final smaller = bytes.length < origSize;
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-compressed.pdf',
        smaller ? bytes : await i.file.readAsBytes(),
        bigNumber: fmtBytes(smaller ? bytes.length : origSize),
        bigLabel: 'was ${fmtBytes(origSize)}',
        note: smaller
            ? 'Pages were rebuilt as images at ${dpi.round()} DPI, so text is no longer selectable.'
            : 'This PDF is already smaller than a rebuilt copy, so the original was kept.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'pdf_to_jpg': (i, prog) => _pdfToImages(i, prog, 'jpg'),
  'pdf_to_png': (i, prog) => _pdfToImages(i, prog, 'png'),
  'pdf_to_webp': (i, prog) => _pdfToImages(i, prog, 'webp'),
  'jpg_to_pdf': (i, prog) => _imagesToPdf(i, prog),
  'png_to_pdf': (i, prog) => _imagesToPdf(i, prog),
  'images_to_pdf': (i, prog) => _imagesToPdf(i, prog),
  'pdf_to_text': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final texts = await _pdfTexts(doc, prog);
      final joined = [
        for (var n = 0; n < texts.length; n++)
          '--- Page ${n + 1} ---\n${texts[n]}',
      ].join('\n\n');
      if (joined.trim().length < 20) {
        return ToolResult(
          text: joined,
          note: 'Almost no text found. This looks like a scanned PDF; try PDF OCR.',
        );
      }
      final f = await writeOut(
        i.outDir,
        '${stemOf(i.file.path)}.txt',
        utf8.encode(joined),
      );
      return ToolResult(text: joined, file: f);
    } finally {
      await doc.dispose();
    }
  },
  'text_to_pdf': (i, prog) async {
    var text = i.text;
    if (text.trim().isEmpty && i.files.isNotEmpty) {
      text = await _readTextFile(i.file);
    }
    if (text.trim().isEmpty) throw const ToolError('Type some text first.');
    prog(0.5);
    final bytes = await _textPdf(text);
    prog(1);
    return await _outFile(
      i,
      'document.pdf',
      bytes,
      note: _hasNonLatin1(text) ? _pdfTextNote('Saved as PDF.', text) : null,
    );
  },
  'html_to_pdf': (i, prog) async {
    var html = i.text;
    if (html.trim().isEmpty && i.files.isNotEmpty) {
      html = await _readTextFile(i.file);
    }
    if (html.trim().isEmpty) {
      throw const ToolError('Paste HTML or pick an HTML file first.');
    }
    final text = _htmlToText(html);
    final bytes = await _textPdf(text);
    prog(1);
    return await _outFile(
      i,
      'document.pdf',
      bytes,
      note: _pdfTextNote(
        'Layout is approximate: text, headings and lists are kept, '
        'styling and images are not.',
        text,
      ),
    );
  },
  'markdown_to_pdf': (i, prog) async {
    var md = i.text;
    if (md.trim().isEmpty && i.files.isNotEmpty) {
      md = await _readTextFile(i.file);
    }
    if (md.trim().isEmpty) {
      throw const ToolError('Paste Markdown or pick a .md file first.');
    }
    final cleaned = md
        .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'`(.+?)`'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'\[(.+?)\]\(.+?\)'), (m) => m.group(1)!);
    final bytes = await _textPdf(cleaned);
    prog(1);
    return await _outFile(
      i,
      'document.pdf',
      bytes,
      note: _hasNonLatin1(cleaned)
          ? _pdfTextNote('Saved as PDF.', cleaned)
          : null,
    );
  },
  'view_pdf_metadata': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final doc = await _openPdf(i.file);
    try {
      final info = _infoDict(bytes);
      final b = StringBuffer()
        ..writeln('File: ${baseName(i.file.path)}')
        ..writeln('Size: ${fmtBytes(bytes.length)}')
        ..writeln('Pages: ${doc.pages.length}')
        ..writeln(
          'Page size: ${doc.pages.first.width.round()} x ${doc.pages.first.height.round()} pt',
        )
        ..writeln('Encrypted: ${doc.isEncrypted ? 'yes' : 'no'}');
      for (final k in [
        'Title',
        'Author',
        'Subject',
        'Keywords',
        'Creator',
        'Producer',
        'CreationDate',
        'ModDate',
      ]) {
        final v = info == null ? null : _pdfStringValue(info, k);
        if (v != null && v.isNotEmpty) b.writeln('$k: $v');
      }
      if (latin1.decode(bytes, allowInvalid: true).contains('/Metadata')) {
        b.writeln('XMP metadata: present');
      }
      prog(1);
      return ToolResult(text: b.toString().trim());
    } finally {
      await doc.dispose();
    }
  },
  'edit_pdf_metadata': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final trailer = _parseTrailer(bytes);
    if (trailer == null) {
      throw const ToolError('This PDF structure is not supported for editing.');
    }
    final infoNum = trailer.infoNum ?? trailer.size;
    final raw = <String, String>{
      'Title': i.field('title'),
      'Author': i.field('author'),
      'Subject': i.field('subject'),
      'Keywords': i.field('keywords'),
    };
    if (raw.values.every((v) => v.isEmpty)) {
      throw const ToolError(
        'Fill in at least one field to change (blank keeps the old value, - clears it).',
      );
    }
    // Blank keeps the existing value; '-' clears the field.
    final fields = <String, String>{};
    final old = _infoDict(bytes);
    for (final e in raw.entries) {
      if (e.value == '-') continue;
      if (e.value.isNotEmpty) {
        fields[e.key] = e.value;
      } else if (old != null) {
        final v = _pdfStringValue(old, e.key);
        if (v != null && v.isNotEmpty) fields[e.key] = v;
      }
    }
    if (old != null) {
      final creator = _pdfStringValue(old, 'Creator');
      if (creator != null && creator.isNotEmpty) fields['Creator'] = creator;
    }
    final dict =
        '<< ${fields.entries.map((e) => '/${e.key} ${_pdfLiteral(e.value)}').join(' ')} '
        '/ModDate ${_pdfLiteral(_pdfDate(DateTime.now()))} >>';
    final updated = _incrementalUpdate(bytes, {
      infoNum: latin1.encode(dict),
    }, trailerExtra: '/Info $infoNum 0 R');
    if (!await _pdfOpens(updated)) {
      throw const ToolError(
        'Could not safely edit this PDF. It may use a compressed structure.',
      );
    }
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-metadata.pdf',
      updated,
      note: 'Metadata updated. Page content is untouched. Honest limit: this is an incremental edit, so the old values still exist inside the file bytes and an XMP stream (if present) may still show them in some readers. Use Compress PDF to rebuild the file if the old values must be unrecoverable.',
    );
  },
  'remove_pdf_metadata': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final trailer = _parseTrailer(bytes);
    if (trailer == null) {
      throw const ToolError('This PDF structure is not supported for editing.');
    }
    final infoNum = trailer.infoNum ?? trailer.size;
    final updates = <int, List<int>>{infoNum: latin1.encode('<< >>')};
    // Also remove the XMP /Metadata reference from the catalog when the
    // catalog is a plain object, so readers stop showing XMP values.
    final catalog = _parsePdfObjects(bytes)
        .where((o) => o.num == trailer.rootNum)
        .lastOrNull;
    if (catalog != null && catalog.stream == null) {
      final cleaned = catalog.dict.replaceAll(
        RegExp(r'/Metadata\s+\d+\s+\d+\s+R'),
        '',
      );
      if (cleaned != catalog.dict) {
        updates[trailer.rootNum] = latin1.encode(cleaned.trim());
      }
    }
    final updated = _incrementalUpdate(
      bytes,
      updates,
      trailerExtra: '/Info $infoNum 0 R',
    );
    if (!await _pdfOpens(updated)) {
      throw const ToolError(
        'Could not safely edit this PDF. It may use a compressed structure.',
      );
    }
    final hasXmp = latin1
        .decode(bytes, allowInvalid: true)
        .contains('/Metadata');
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-clean.pdf',
      updated,
      note:
          'Document info cleared${hasXmp ? ' and the XMP reference removed' : ''}. '
          'Honest limit: this is an incremental edit, so the original metadata bytes are still inside the file and could be recovered with forensic tools. '
          'To make removal unrecoverable, rebuild the file with Compress PDF (pages become images) or Flatten PDF.',
    );
  },
  'add_pdf_page_numbers': (i, prog) async {
    final start = _intField(i, 'start', 1);
    return await _rasterTool(
      i,
      prog,
      'numbered',
      overlay: (page, w, h) => [
        pw.Positioned(
          bottom: 18,
          left: 0,
          right: 0,
          child: pw.Center(
            child: pw.Text(
              '${start + page}',
              style: const pw.TextStyle(fontSize: 11),
            ),
          ),
        ),
      ],
    );
  },
  'pdf_text_watermark': (i, prog) async {
    final text = i.field('watermark').isEmpty
        ? 'CONFIDENTIAL'
        : i.field('watermark');
    return await _rasterTool(
      i,
      prog,
      'watermarked',
      overlay: (page, w, h) => [
        pw.Positioned.fill(
          child: pw.Center(
            child: pw.Transform.rotate(
              angle: -0.6,
              child: pw.Opacity(
                opacity: 0.18,
                child: pw.Text(
                  _sanitizePdfText(text),
                  style: pw.TextStyle(
                    fontSize: w / 9,
                    fontWeight: pw.FontWeight.bold,
                    color: pdf.PdfColors.grey700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  },
  'pdf_image_watermark': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick the PDF first, then the watermark image.');
    }
    final wm = await _loadImage(i.files[1]);
    final wmPng = _png(wm);
    final doc = await _openPdf(
      i.files[0],
      password: i.field('password').isEmpty ? null : i.field('password'),
    );
    try {
      final bytes = await _rebuildPdf(
        doc,
        prog,
        overlay: (page, w, h) => [
          pw.Positioned.fill(
            child: pw.Center(
              child: pw.Opacity(
                opacity: 0.25,
                child: pw.SizedBox(
                  width: w * 0.6,
                  child: pw.Image(
                    pw.MemoryImage(wmPng),
                    fit: pw.BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
      return await _outFile(
        i,
        '${stemOf(i.files[0].path)}-watermarked.pdf',
        bytes,
        note: 'Pages were rebuilt as images with the watermark on top.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'protect_pdf_with_password': (i, prog) async {
    final password = i.field('password');
    if (password.isEmpty) {
      throw const ToolError('Type the password to set first.');
    }
    final doc = await _openPdf(i.file);
    try {
      final bytes = await _rebuildPdf(
        doc,
        prog,
        setup: (out) {
          out.document.encryption = _StandardEncryption(
            out.document,
            password,
            password,
          );
        },
      );
      // Verify: it must not open without the password, and must with it.
      final opensBare = await _pdfOpens(bytes);
      var opensWith = false;
      try {
        final check = await px.PdfDocument.openData(
          bytes,
          sourceName: 'protect-check-${DateTime.now().microsecondsSinceEpoch}',
          passwordProvider: px.createSimplePasswordProvider(password),
          firstAttemptByEmptyPassword: false,
        );
        opensWith = check.pages.isNotEmpty;
        await check.dispose();
      } catch (_) {}
      if (!opensWith || opensBare) {
        throw const ToolError(
          'Password protection could not be verified, so nothing was saved.',
        );
      }
      final warnings = <String>[
        if (_pwBytes(password).length < utf8.encode(password).length &&
                password.runes.any((r) => r > 0xFF) ||
            (password.runes.every((r) => r <= 0xFF) && password.length > 32))
          'Only the first 32 bytes of the password are used by the PDF standard; type the full password to open it.',
        if (password.runes.any((r) => r > 0xFF)) 'Non-Latin passwords are encoded as UTF-8; a few older PDF readers may not accept them.',
      ];
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-protected.pdf',
        bytes,
        note:
            'Protected with your password (RC4-128 standard security). Pages were rebuilt as images, so text is no longer selectable. Keep the password safe; it cannot be recovered.${warnings.isEmpty ? '' : ' ${warnings.join(' ')}'}',
      );
    } finally {
      await doc.dispose();
    }
  },
  'unlock_pdf_known_password_only': (i, prog) async {
    final password = i.field('password');
    final doc = await _openPdf(
      i.file,
      password: password.isEmpty ? null : password,
    );
    try {
      final wasEncrypted = doc.isEncrypted;
      final bytes = await doc.encodePdf(removeSecurity: true);
      prog(1);
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-unlocked.pdf',
        bytes,
        note: wasEncrypted
            ? 'Password removed. Content and text are unchanged.'
            : 'This PDF was not password protected; a clean copy was saved.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'flatten_pdf': (i, prog) => _rasterTool(
    i,
    prog,
    'flattened',
    note: 'Annotations and form fields are now part of the page image.',
  ),
  'repair_pdf': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final bytes = await _assemblePdf([(doc, doc.pages)]);
      prog(1);
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-repaired.pdf',
        bytes,
        note:
            'Rebuilt the file structure with ${doc.pages.length} page(s). If pages were already missing, they cannot be brought back.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'change_pdf_page_size': (i, prog) async {
    final name = i.field('size', 'A4').toLowerCase();
    final format = switch (name) {
      'a4' => pdf.PdfPageFormat.a4,
      'a5' => pdf.PdfPageFormat.a5,
      'a3' => pdf.PdfPageFormat.a3,
      'letter' => pdf.PdfPageFormat.letter,
      'legal' => pdf.PdfPageFormat.legal,
      _ => throw ToolError(
        'Unknown page size "$name". Use A4, A5, A3, Letter or Legal.',
      ),
    };
    return await _rasterTool(
      i,
      prog,
      'resized',
      formatFor: (w, h) => pdf.PdfPageFormat(
        w >= h ? format.height : format.width,
        w >= h ? format.width : format.height,
      ),
      fitContain: true,
      note:
          'Pages fitted onto ${name.toUpperCase()} without stretching (white margins where the shape differs) and rebuilt as images.',
    );
  },
  'crop_pdf_pages': (i, prog) async {
    final l = _num(i, 'left'), t = _num(i, 'top');
    final r = _num(i, 'right'), b = _num(i, 'bottom');
    if ([l, t, r, b].any((v) => v < 0 || v > 90)) {
      throw const ToolError('Crop values must be between 0 and 90 percent.');
    }
    if (l + r >= 95 || t + b >= 95) {
      throw const ToolError('That crop would leave almost nothing.');
    }
    return await _rasterTool(
      i,
      prog,
      'cropped',
      transform: (image, page) => img.copyCrop(
        image,
        x: (image.width * l / 100).round(),
        y: (image.height * t / 100).round(),
        width: (image.width * (100 - l - r) / 100).round(),
        height: (image.height * (100 - t - b) / 100).round(),
      ),
      formatFor: (w, h) =>
          pdf.PdfPageFormat(w * (100 - l - r) / 100, h * (100 - t - b) / 100),
    );
  },
  'resize_pdf_pages': (i, prog) async {
    final scale = (_num(i, 'scale', 70)).clamp(10, 400) / 100;
    return await _rasterTool(
      i,
      prog,
      'resized',
      formatFor: (w, h) => pdf.PdfPageFormat(w * scale, h * scale),
      note:
          'Page size scaled to ${(scale * 100).round()}%. Pages were rebuilt as images.',
    );
  },
  'extract_images_from_pdf': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final objs = _parsePdfObjects(bytes);
    final files = <File>[];
    var skipped = 0;
    for (final o in objs) {
      if (!o.dict.contains('/Subtype') || !o.dict.contains('/Image')) {
        continue;
      }
      final w =
          int.tryParse(
            RegExp(r'/Width\s+(\d+)').firstMatch(o.dict)?.group(1) ?? '',
          ) ??
          0;
      final h =
          int.tryParse(
            RegExp(r'/Height\s+(\d+)').firstMatch(o.dict)?.group(1) ?? '',
          ) ??
          0;
      if (w < 8 || h < 8) continue;
      if (w * h > _maxPixels || files.length >= 500) {
        skipped++;
        continue;
      }
      if (o.dict.contains('DCTDecode') && o.stream != null) {
        files.add(
          await writeOut(
            i.outDir,
            '${stemOf(i.file.path)}-image${files.length + 1}.jpg',
            _stripEncodedMeta(o.stream!, 'jpg'),
          ),
        );
      } else if (o.dict.contains('FlateDecode')) {
        final raw = _decodePdfStream(o);
        if (raw == null) {
          skipped++;
          continue;
        }
        final gray = o.dict.contains('DeviceGray');
        final channels = gray ? 1 : 3;
        final data = _unpredict(raw, w, channels, o.dict);
        if (data == null || data.length < w * h * channels) {
          skipped++;
          continue;
        }
        final image = img.Image.fromBytes(
          width: w,
          height: h,
          bytes: data.buffer,
          numChannels: channels,
        );
        files.add(
          await writeOut(
            i.outDir,
            '${stemOf(i.file.path)}-image${files.length + 1}.png',
            _png(image),
          ),
        );
      } else {
        skipped++; // JPXDecode / CCITTFax etc.
      }
      prog(files.length / math.max(1, objs.length));
    }
    if (files.isEmpty) {
      throw const ToolError(
        'No extractable images found. They may be in a format this tool cannot pull out (like JPEG 2000); try PDF to JPG instead.',
      );
    }
    prog(1);
    return ToolResult(
      files: files,
      file: files.first,
      note:
          'Extracted ${files.length} image(s) at original quality, with EXIF/GPS metadata stripped.${skipped > 0 ? ' $skipped image(s) were skipped (unsupported format or too large).' : ''}',
    );
  },
  'extract_pdf_attachments': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final objs = _parsePdfObjects(bytes);
    final byNum = {for (final o in objs) o.num: o};
    final files = <File>[];
    final usedNames = <String>{};
    var totalBytes = 0;
    for (final o in objs) {
      if (!o.dict.contains('/Filespec')) continue;
      final name =
          _pdfStringValue(o.dict, 'UF') ??
          _pdfStringValue(o.dict, 'F') ??
          'attachment-${files.length + 1}';
      final ef = RegExp(r'/EF\s*<<[^>]*?/F\s+(\d+)\s+\d+\s+R')
          .firstMatch(o.dict);
      if (ef == null) continue;
      final target = byNum[int.parse(ef.group(1)!)];
      if (target == null) continue;
      final data = _decodePdfStream(target);
      if (data == null) continue;
      totalBytes += data.length;
      if (totalBytes > _maxArchiveBytes || files.length >= 1000) {
        throw const ToolError(
          'These attachments are too large to extract safely.',
        );
      }
      files.add(
        await writeOut(
          i.outDir,
          _uniqueName(
            _capName(baseName(name.replaceAll('\\', '/'))),
            usedNames,
          ),
          data,
        ),
      );
    }
    prog(1);
    if (files.isEmpty) {
      throw const ToolError('This PDF has no attachments.');
    }
    return ToolResult(
      files: files,
      file: files.first,
      note: 'Extracted ${files.length} attachment(s).',
    );
  },
  'add_attachment_to_pdf': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick the PDF first, then the file to attach.');
    }
    final bytes = await i.files[0].readAsBytes();
    final trailer = _parseTrailer(bytes);
    if (trailer == null) {
      throw const ToolError('This PDF structure is not supported for editing.');
    }
    final objs = _parsePdfObjects(bytes);
    final catalog = objs.where((o) => o.num == trailer.rootNum).firstOrNull;
    if (catalog == null || catalog.stream != null) {
      throw const ToolError(
        'This PDF uses a compressed structure, so attachments cannot be added safely.',
      );
    }
    if (catalog.dict.contains('/Names')) {
      throw const ToolError(
        'This PDF already has attachments or named destinations; adding more is not supported yet.',
      );
    }
    final attachBytes = await i.files[1].readAsBytes();
    final name = baseName(i.files[1].path);
    final efNum = trailer.size;
    final fsNum = trailer.size + 1;
    final compressed = ZLibEncoder().convert(attachBytes);
    final efBody = BytesBuilder()
      ..add(
        latin1.encode(
          '<< /Type /EmbeddedFile /Filter /FlateDecode /Length ${compressed.length} '
          '/Params << /Size ${attachBytes.length} >> >>\nstream\n',
        ),
      )
      ..add(compressed)
      ..add(latin1.encode('\nendstream'));
    final fsBody =
        '<< /Type /Filespec /F ${_pdfLiteral(name)} /UF ${_pdfLiteral(name)} '
        '/EF << /F $efNum 0 R /UF $efNum 0 R >> >>';
    // Rewrite catalog with a Names dict pointing at the filespec.
    var cat = catalog.dict.trim();
    final closeAt = cat.lastIndexOf('>>');
    if (closeAt < 0) {
      throw const ToolError('Could not read this PDF catalog.');
    }
    cat =
        '${cat.substring(0, closeAt)} '
        '/Names << /EmbeddedFiles << /Names [${_pdfLiteral(name)} $fsNum 0 R] >> >> '
        '${cat.substring(closeAt)}';
    final updated = _incrementalUpdate(
      bytes,
      {
        efNum: efBody.toBytes(),
        fsNum: latin1.encode(fsBody),
        trailer.rootNum: latin1.encode(cat),
      },
      trailerExtra: trailer.infoNum == null
          ? ''
          : '/Info ${trailer.infoNum} 0 R',
    );
    if (!await _pdfOpens(updated)) {
      throw const ToolError(
        'Adding the attachment could not be verified, so nothing was saved.',
      );
    }
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.files[0].path)}-with-attachment.pdf',
      updated,
      note: 'Attached "$name" (${fmtBytes(attachBytes.length)}).',
    );
  },
  'grayscale_pdf': (i, prog) => _rasterTool(
    i,
    prog,
    'grayscale',
    transform: (image, page) => img.grayscale(image),
  ),
  'pdf_contact_sheet': (i, prog) async {
    final cols = _intField(i, 'cols', 3).clamp(1, 12);
    final doc = await _openPdf(
      i.file,
      password: i.field('password').isEmpty ? null : i.field('password'),
    );
    try {
      if (doc.pages.length > 200) {
        throw const ToolError(
          'Contact sheets are limited to 200 pages. Split the PDF first.',
        );
      }
      const thumbW = 320;
      final thumbs = <img.Image>[];
      for (var n = 0; n < doc.pages.length; n++) {
        final page = doc.pages[n];
        final rendered = await _renderPage(page, 72 * thumbW / page.width);
        thumbs.add(rendered);
        prog((n + 1) / doc.pages.length * 0.8);
      }
      final rows = (thumbs.length / cols).ceil();
      final thumbH = thumbs.map((t) => t.height).fold(0, math.max);
      const gap = 12;
      final sheet = img.Image(
        width: cols * thumbW + (cols + 1) * gap,
        height: rows * thumbH + (rows + 1) * gap,
        numChannels: 3,
      );
      img.fill(sheet, color: img.ColorRgb8(240, 240, 240));
      for (var n = 0; n < thumbs.length; n++) {
        img.compositeImage(
          sheet,
          thumbs[n],
          dstX: gap + (n % cols) * (thumbW + gap),
          dstY: gap + (n ~/ cols) * (thumbH + gap),
        );
      }
      final png = _png(sheet);
      final pdfBytes = await _imagesPdf([sheet], (_) {});
      prog(1);
      final f = await writeOut(
        i.outDir,
        '${stemOf(i.file.path)}-contact-sheet.pdf',
        pdfBytes,
      );
      return ToolResult(
        file: f,
        imageBytes: png,
        note: '${thumbs.length} pages on one sheet, $cols across.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'compare_pdfs_text_diff': (i, prog) async {
    if (i.files.length < 2) throw const ToolError('Pick two PDFs.');
    final a = await _openPdf(i.files[0]);
    final b = await _openPdf(i.files[1]);
    try {
      final ta = (await _pdfTexts(a, (_) {})).join('\n');
      final tb = (await _pdfTexts(b, prog)).join('\n');
      return ToolResult(
        text: _lineDiff(ta, tb),
        note: 'Compared extracted text only, not layout or images.',
      );
    } finally {
      await a.dispose();
      await b.dispose();
    }
  },
  'pdf_word_count': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final texts = await _pdfTexts(doc, prog);
      final all = texts.join(' ');
      final words = all.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
      return ToolResult(
        text:
            'Pages: ${texts.length}\nWords: $words\nCharacters: ${all.length}\n'
            'Reading time: about ${math.max(1, (words / 200).ceil())} min',
        bigNumber: '$words',
        bigLabel: 'words',
      );
    } finally {
      await doc.dispose();
    }
  },
  'find_text_in_pdf': (i, prog) async {
    final query = i.field('query').isEmpty ? i.text.trim() : i.field('query');
    if (query.isEmpty) throw const ToolError('Type the text to find.');
    final doc = await _openPdf(i.file);
    try {
      final texts = await _pdfTexts(doc, prog);
      final hits = <String>[];
      var total = 0;
      for (var n = 0; n < texts.length; n++) {
        final lower = texts[n].toLowerCase();
        var at = 0, count = 0;
        while (true) {
          final found = lower.indexOf(query.toLowerCase(), at);
          if (found < 0) break;
          count++;
          at = found + query.length;
          if (count <= 3) {
            final from = math.max(0, found - 40);
            final to = math.min(texts[n].length, found + query.length + 40);
            hits.add(
              'Page ${n + 1}: ...${texts[n].substring(from, to).replaceAll('\n', ' ')}...',
            );
          }
        }
        total += count;
      }
      return ToolResult(
        text: total == 0
            ? 'Not found: "$query"'
            : 'Found $total time(s).\n\n${hits.join('\n')}',
        bigNumber: '$total',
        bigLabel: 'matches',
      );
    } finally {
      await doc.dispose();
    }
  },
  'fill_pdf_form': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final objs = _parsePdfObjects(bytes);
    final fields = <(int, String, String)>[]; // obj, name, dict
    for (final o in objs) {
      final name = _pdfStringValue(o.dict, 'T');
      if (name != null &&
          (o.dict.contains('/FT') || o.dict.contains('/Widget'))) {
        fields.add((o.num, name, o.dict));
      }
    }
    if (fields.isEmpty) {
      throw const ToolError(
        'No fillable form fields found. The form may be flattened or use a compressed structure.',
      );
    }
    final valuesText = i.field('values').isEmpty ? i.text : i.field('values');
    if (valuesText.trim().isEmpty) {
      return ToolResult(
        text:
            'Form fields in this PDF:\n'
            '${fields.map((f) => '- ${f.$2}').join('\n')}\n\n'
            'Fill the values box like:\n${fields.first.$2}=your text',
      );
    }
    final values = <String, String>{};
    for (final line in valuesText.split('\n')) {
      final eq = line.indexOf('=');
      if (eq > 0) {
        values[line.substring(0, eq).trim()] = line.substring(eq + 1).trim();
      }
    }
    final updates = <int, List<int>>{};
    var filled = 0;
    for (final (num, name, dict) in fields) {
      final v = values[name];
      if (v == null) continue;
      var d = dict.trim();
      d = d.replaceAll(RegExp(r'/V\s*(<[^>]*>|\((?:\\.|[^\\()])*\))'), '');
      final closeAt = d.lastIndexOf('>>');
      if (closeAt < 0) continue;
      d = '${d.substring(0, closeAt)} /V ${_pdfLiteral(v)} ${d.substring(closeAt)}';
      updates[num] = latin1.encode(d);
      filled++;
    }
    if (filled == 0) {
      throw ToolError(
        'None of those names match the form fields: ${fields.map((f) => f.$2).join(', ')}',
      );
    }
    final trailer = _parseTrailer(bytes);
    final updated = _incrementalUpdate(
      bytes,
      updates,
      trailerExtra: trailer?.infoNum == null
          ? ''
          : '/Info ${trailer!.infoNum} 0 R',
    );
    if (!await _pdfOpens(updated)) {
      throw const ToolError('Filling this form could not be verified.');
    }
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-filled.pdf',
      updated,
      note:
          'Filled $filled field(s). Values show when the PDF is opened in a reader; use Flatten PDF form fields to bake them in.',
    );
  },
  'flatten_pdf_form_fields': (i, prog) => _rasterTool(
    i,
    prog,
    'flattened-form',
    note: 'Form values are now part of the page image and cannot be edited.',
  ),
  'sign_pdf_signature_stamp': (i, prog) async {
    final name = i.field('name').isEmpty ? 'Signed' : i.field('name');
    final date = DateTime.now();
    final stamp = '$name\n${date.day}/${date.month}/${date.year}';
    return await _rasterTool(
      i,
      prog,
      'signed',
      overlay: (page, w, h) => [
        pw.Positioned(
          right: 36,
          bottom: 36,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                _sanitizePdfText(name),
                style: pw.TextStyle(
                  fontSize: 20,
                  fontStyle: pw.FontStyle.italic,
                ),
              ),
              pw.Container(width: 180, height: 1, color: pdf.PdfColors.black),
              pw.Text(
                'Signed ${date.day}/${date.month}/${date.year}',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
        ),
      ],
      note:
          'Signature stamp "$stamp" added at the bottom of each page. This is a visual stamp, not a cryptographic signature.',
    );
  },
  'add_pdf_stamp_annotation': (i, prog) async {
    final stamp = i.field('stamp').isEmpty ? 'APPROVED' : i.field('stamp');
    return await _rasterTool(
      i,
      prog,
      'stamped',
      overlay: (page, w, h) => [
        pw.Positioned(
          right: 30,
          top: 30,
          child: pw.Transform.rotate(
            angle: -0.18,
            child: pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: pdf.PdfColors.red700, width: 2.5),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                _sanitizePdfText(stamp.toUpperCase()),
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: pdf.PdfColors.red700,
                ),
              ),
            ),
          ),
        ),
      ],
      note: 'Stamp baked into the page image.',
    );
  },
  'redact_pdf_true_redaction': (i, prog) async {
    final words = i
        .field('words')
        .split(',')
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toList();
    final boxes = <(int, double, double, double, double)>[];
    for (final part in i.field('boxes').split(';')) {
      if (part.trim().isEmpty) continue;
      final m = RegExp(
        r'^\s*(\d+)\s*:\s*(-?[\d.]+),(-?[\d.]+),(-?[\d.]+),(-?[\d.]+)\s*$',
      ).firstMatch(part);
      if (m == null) {
        throw ToolError(
          'Box "$part" is not in page:x,y,w,h % form, like 1:10,20,30,5.',
        );
      }
      final vals = [for (var k = 2; k <= 5; k++) double.parse(m.group(k)!)];
      if (vals.any((v) => !v.isFinite) ||
          vals[0] < 0 ||
          vals[1] < 0 ||
          vals[2] <= 0 ||
          vals[3] <= 0 ||
          vals[0] + vals[2] > 100 ||
          vals[1] + vals[3] > 100) {
        throw ToolError(
          'Box "$part" must fit inside the page: x,y from 0, w,h above 0, all within 100%.',
        );
      }
      boxes.add((
        int.parse(m.group(1)!) - 1,
        vals[0],
        vals[1],
        vals[2],
        vals[3],
      ));
    }
    if (words.isEmpty && boxes.isEmpty) {
      throw const ToolError(
        'Type words to black out, or boxes like 1:10,20,30,5 (page:x,y,w,h in %).',
      );
    }
    final doc = await _openPdf(
      i.file,
      password: i.field('password').isEmpty ? null : i.field('password'),
    );
    try {
      for (final b in boxes) {
        if (b.$1 < 0 || b.$1 >= doc.pages.length) {
          throw ToolError(
            'Box page ${b.$1 + 1} is not in this PDF (it has ${doc.pages.length} pages).',
          );
        }
      }
      // Find word rectangles from the text layer before rasterizing.
      final wordBoxes = <int, List<(double, double, double, double)>>{};
      var found = 0;
      final foundWords = <String>{};
      for (var n = 0; n < doc.pages.length; n++) {
        final page = doc.pages[n];
        final raw = await page.loadText();
        if (raw == null) continue;
        final lower = raw.fullText.toLowerCase();
        for (final word in words) {
          var at = 0;
          while (true) {
            final hit = lower.indexOf(word.toLowerCase(), at);
            if (hit < 0) break;
            at = hit + word.length;
            // Union of character rects (PDF points, origin bottom-left).
            double? x0, y0, x1, y1;
            for (
              var c = hit;
              c < hit + word.length && c < raw.charRects.length;
              c++
            ) {
              final r = raw.charRects[c];
              x0 = x0 == null ? r.left : math.min(x0, r.left);
              x1 = x1 == null ? r.right : math.max(x1, r.right);
              y0 = y0 == null ? r.bottom : math.min(y0, r.bottom);
              y1 = y1 == null ? r.top : math.max(y1, r.top);
            }
            if (x0 != null) {
              found++;
              foundWords.add(word);
              wordBoxes.putIfAbsent(n, () => []).add((
                x0 / page.width * 100,
                (page.height - y1!) / page.height * 100,
                (x1! - x0) / page.width * 100,
                (y1 - y0!) / page.height * 100,
              ));
            }
          }
        }
      }
      if (words.isNotEmpty && found == 0 && boxes.isEmpty) {
        throw ToolError(
          'None of those words were found in the PDF text layer, so nothing was redacted or saved. '
          'The PDF may be scanned (no text layer); use boxes like 1:10,20,30,5 instead.',
        );
      }
      final missing = words.where((w) => !foundWords.contains(w)).toList();
      final bytes = await _rebuildPdf(
        doc,
        prog,
        dpi: 200,
        transform: (image, page) {
          void black(double x, double y, double w, double h) {
            img.fillRect(
              image,
              x1: (image.width * x / 100).round() - 2,
              y1: (image.height * y / 100).round() - 2,
              x2: (image.width * (x + w) / 100).round() + 2,
              y2: (image.height * (y + h) / 100).round() + 2,
              color: img.ColorRgb8(0, 0, 0),
            );
          }

          for (final b in boxes.where((b) => b.$1 == page)) {
            black(b.$2, b.$3, b.$4, b.$5);
          }
          for (final b in wordBoxes[page] ?? const []) {
            black(b.$1, b.$2, b.$3, b.$4);
          }
          return image;
        },
      );
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-redacted.pdf',
        bytes,
        note:
            'True redaction: pages were rebuilt as images with black boxes, so the covered text no longer exists in the file. Blacked out $found word match(es) and ${boxes.length} box(es).${missing.isEmpty ? '' : ' WARNING: not found in the text layer and NOT redacted: ${missing.join(', ')}.'}',
      );
    } finally {
      await doc.dispose();
    }
  },
  'scan_to_pdf': (i, prog) async {
    if (i.files.isEmpty) {
      throw const ToolError('Pick one or more photos of pages.');
    }
    if (i.files.length > 200) {
      throw const ToolError('Pick 200 pages or fewer.');
    }
    final images = <img.Image>[];
    for (var n = 0; n < i.files.length; n++) {
      var image = await _loadImage(i.files[n]);
      image = _scanEnhance(image);
      images.add(image);
      prog((n + 1) / i.files.length * 0.7);
    }
    final bytes = await _imagesPdf(images, prog);
    return await _outFile(
      i,
      'scan.pdf',
      bytes,
      note: 'Pages cleaned up (contrast and sharpening) and saved as PDF.',
    );
  },
  'make_searchable_pdf_ocr': (i, prog) async {
    final doc = await _openPdf(i.file);
    if (doc.pages.length > 200) {
      await doc.dispose();
      throw const ToolError(
        'Searchable OCR is limited to 200 pages. Split the PDF first.',
      );
    }
    final recognizer = TextRecognizer();
    try {
      final out = pw.Document();
      for (var n = 0; n < doc.pages.length; n++) {
        final page = doc.pages[n];
        final image = await _renderPage(page, 200);
        final tmp = await writeOut(
          i.outDir,
          '.ocr-page-$n.jpg',
          _jpg(image, quality: 85),
        );
        String text = '';
        try {
          final result = await recognizer.processImage(
            InputImage.fromFilePath(tmp.path),
          );
          text = result.text;
        } catch (_) {
          throw const ToolError(
            'Text recognition is not available on this device.',
          );
        } finally {
          await tmp.delete().catchError((_) => tmp);
        }
        out.addPage(
          pw.Page(
            pageFormat: pdf.PdfPageFormat(page.width, page.height),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Stack(
              children: [
                pw.Positioned.fill(
                  child: pw.Image(
                    pw.MemoryImage(_jpg(image, quality: 82)),
                    fit: pw.BoxFit.fill,
                  ),
                ),
                pw.Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  child: pw.Opacity(
                    opacity: 0,
                    child: pw.Text(
                      _sanitizePdfText(text),
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        prog((n + 1) / doc.pages.length);
      }
      final bytes = await out.save();
      return await _outFile(
        i,
        '${stemOf(i.file.path)}-searchable.pdf',
        bytes,
        note: 'OCR text layer added (invisible). Search works; exact word positions are approximate.',
      );
    } finally {
      await recognizer.close().catchError((_) {});
      await doc.dispose();
    }
  },
};

String? _infoDict(Uint8List bytes) {
  final trailer = _parseTrailer(bytes);
  final objs = _parsePdfObjects(bytes);
  if (trailer?.infoNum != null) {
    final o = objs.where((o) => o.num == trailer!.infoNum).lastOrNull;
    if (o != null) return o.dict;
  }
  // Fallback: any dict with /Title or /Producer.
  for (final o in objs.reversed) {
    if (o.dict.contains('/Producer') || o.dict.contains('/Title')) {
      return o.dict;
    }
  }
  return null;
}

String _pdfDate(DateTime d) {
  String p(int v) => v.toString().padLeft(2, '0');
  return "D:${d.year}${p(d.month)}${p(d.day)}${p(d.hour)}${p(d.minute)}${p(d.second)}";
}

/// Undo PNG-style predictors used by FlateDecode image streams.
Uint8List? _unpredict(Uint8List raw, int width, int channels, String dict) {
  final predictor =
      int.tryParse(
        RegExp(r'/Predictor\s+(\d+)').firstMatch(dict)?.group(1) ?? '',
      ) ??
      1;
  final rowBytes = width * channels;
  if (predictor < 10) {
    return raw.length >= rowBytes ? raw : null;
  }
  final rows = raw.length ~/ (rowBytes + 1);
  final out = Uint8List(rows * rowBytes);
  for (var y = 0; y < rows; y++) {
    final filter = raw[y * (rowBytes + 1)];
    final src = y * (rowBytes + 1) + 1;
    final dst = y * rowBytes;
    for (var x = 0; x < rowBytes; x++) {
      final left = x >= channels ? out[dst + x - channels] : 0;
      final up = y > 0 ? out[dst - rowBytes + x] : 0;
      final upLeft = (y > 0 && x >= channels)
          ? out[dst - rowBytes + x - channels]
          : 0;
      final v = raw[src + x];
      out[dst + x] = switch (filter) {
        0 => v,
        1 => (v + left) & 0xFF,
        2 => (v + up) & 0xFF,
        3 => (v + ((left + up) >> 1)) & 0xFF,
        4 => (v + _paeth(left, up, upLeft)) & 0xFF,
        _ => v,
      };
    }
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Future<ToolResult> _pdfToImages(
  ToolInput i,
  void Function(double) prog,
  String format,
) async {
  final dpi = (_num(i, 'dpi', 150)).clamp(36, 400).toDouble();
  final doc = await _openPdf(
    i.file,
    password: i.field('password').isEmpty ? null : i.field('password'),
  );
  if (doc.pages.length > 500) {
    await doc.dispose();
    throw const ToolError('This PDF has over 500 pages. Split it first.');
  }
  try {
    final files = <File>[];
    Uint8List? first;
    for (var n = 0; n < doc.pages.length; n++) {
      final image = await _renderPage(doc.pages[n], dpi);
      final bytes = _encodeImage(image, format, quality: 90);
      first ??= bytes;
      files.add(
        await writeOut(
          i.outDir,
          '${stemOf(i.file.path)}-page${n + 1}.$format',
          bytes,
        ),
      );
      prog((n + 1) / doc.pages.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      imageBytes: first,
      note:
          '${files.length} page(s) at ${dpi.round()} DPI${format == 'webp' ? ' (lossless WebP)' : ''}.',
    );
  } finally {
    await doc.dispose();
  }
}

Future<ToolResult> _imagesToPdf(ToolInput i, void Function(double) prog) async {
  if (i.files.isEmpty) throw const ToolError('Pick at least one image.');
  if (i.files.length > 200) {
    throw const ToolError('Pick 200 images or fewer.');
  }
  final images = <img.Image>[];
  for (var n = 0; n < i.files.length; n++) {
    images.add(await _loadImage(i.files[n]));
    prog((n + 1) / i.files.length * 0.6);
  }
  final bytes = await _imagesPdf(images, prog);
  return await _outFile(
    i,
    '${stemOf(i.files.first.path)}.pdf',
    bytes,
    note: '${images.length} image(s), one per page.',
  );
}

String _htmlToText(String html) {
  var s = html
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '');
  s = s.replaceAllMapped(
    RegExp(r'<h([1-6])[^>]*>([\s\S]*?)</h\1>', caseSensitive: false),
    (m) => '\n${int.parse(m.group(1)!) <= 2 ? '# ' : '## '}${m.group(2)}\n',
  );
  s = s.replaceAllMapped(
    RegExp(r'<li[^>]*>([\s\S]*?)</li>', caseSensitive: false),
    (m) => '\n- ${m.group(1)}',
  );
  s = s.replaceAll(
    RegExp(r'</(p|div|tr|section|article)>|<br\s*/?>', caseSensitive: false),
    '\n',
  );
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  return s
      .split('\n')
      .map((l) => l.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
}

String _lineDiff(String a, String b) {
  final la = a
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  final lb = b
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  final setA = la.toSet(), setB = lb.toSet();
  final onlyA = la.where((l) => !setB.contains(l)).toList();
  final onlyB = lb.where((l) => !setA.contains(l)).toList();
  if (onlyA.isEmpty && onlyB.isEmpty) {
    return 'The text of both PDFs is identical.';
  }
  final buf = StringBuffer()
    ..writeln('Only in first PDF (${onlyA.length} lines):')
    ..writeln(onlyA.take(60).map((l) => '- $l').join('\n'))
    ..writeln()
    ..writeln('Only in second PDF (${onlyB.length} lines):')
    ..writeln(onlyB.take(60).map((l) => '+ $l').join('\n'));
  if (onlyA.length > 60 || onlyB.length > 60) {
    buf.writeln('\n(Showing first 60 lines of each.)');
  }
  return buf.toString().trim();
}

img.Image _scanEnhance(img.Image image) {
  var out = img.grayscale(image.clone());
  out = img.adjustColor(out, contrast: 1.35, brightness: 1.05);
  out = img.convolution(out, filter: [0, -1, 0, -1, 5, -1, 0, -1, 0], div: 1);
  return out;
}

// ---------------------------------------------------------------------------
// Image tools (54)
// ---------------------------------------------------------------------------

typedef _ImgOp = Future<img.Image> Function(img.Image image, ToolInput i);

ToolHandler _imageTool(
  String suffix,
  String format,
  _ImgOp op, {
  String? note,
}) {
  return (i, prog) async {
    final files = <File>[];
    Uint8List? first;
    final inputs = i.files.isEmpty ? [i.file] : i.files;
    final usedNames = <String>{};
    for (var n = 0; n < inputs.length; n++) {
      final image = await op(await _loadImage(inputs[n]), i);
      final bytes = _encodeImage(
        image,
        format,
        quality: (55 + i.slider * 45).round(),
      );
      first ??= bytes;
      files.add(
        await writeOut(
          i.outDir,
          _uniqueName('${stemOf(inputs[n].path)}-$suffix.$format', usedNames),
          bytes,
        ),
      );
      prog((n + 1) / inputs.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      imageBytes: first,
      note: note,
    );
  };
}

ToolHandler _convertTool(
  String format, {
  Set<String>? from,
}) => (i, prog) async {
  final files = <File>[];
  Uint8List? first;
  final usedNames = <String>{};
  var animatedNote = false;
  for (var n = 0; n < i.files.length; n++) {
    final f = i.files[n];
    if (from != null && !from.contains(_ext(f.path))) {
      throw ToolError(
        '"${baseName(f.path)}" is not a ${from.join('/').toUpperCase()} file, so this converter cannot use it. Pick the converter that matches the file.',
      );
    }
    final img.Image image;
    if (_ext(f.path) == 'svg') {
      image = await _rasterizeSvg(
        await _readTextFile(f),
        width: _intField(i, 'width', 1024),
      );
    } else {
      image = await _loadImage(f);
      if (image.numFrames > 1) animatedNote = true;
      if (_ext(f.path) == 'png') {
        final raw = await f.readAsBytes();
        // APNG animation control chunk.
        for (var k = 0; k + 4 < raw.length; k++) {
          if (raw[k] == 0x61 &&
              raw[k + 1] == 0x63 &&
              raw[k + 2] == 0x54 &&
              raw[k + 3] == 0x4C) {
            animatedNote = true;
            break;
          }
        }
      }
    }
    final bytes = _encodeImage(image, format, quality: 92);
    first ??= bytes;
    files.add(
      await writeOut(
        i.outDir,
        _uniqueName('${stemOf(f.path)}.$format', usedNames),
        bytes,
      ),
    );
    prog((n + 1) / i.files.length);
  }
  if (files.isEmpty) throw const ToolError('Pick an image first.');
  final notes = <String>[
    if (format == 'webp')
      'Lossless WebP. It can be larger than a lossy WebP from other apps.',
    if (animatedNote) 'Animated input: only the first frame was converted; the animation is not kept.',
    'EXIF/GPS and other metadata were stripped from the output.',
  ];
  return ToolResult(
    files: files,
    file: files.first,
    imageBytes: first,
    note: notes.join(' '),
  );
};

Future<img.Image> _rasterizeSvg(String svgText, {int width = 1024}) async {
  if (width < 16 || width > 8000) {
    throw const ToolError('SVG width must be between 16 and 8000 px.');
  }
  final fsvg.PictureInfo info;
  try {
    info = await fsvg.vg.loadPicture(fsvg.SvgStringLoader(svgText), null);
  } catch (_) {
    throw const ToolError(
      'Could not read this SVG. It may be damaged or use unsupported features.',
    );
  }
  try {
    final size = info.size;
    if (size.width <= 0 ||
        size.height <= 0 ||
        !size.width.isFinite ||
        !size.height.isFinite) {
      throw const ToolError('This SVG has no usable size.');
    }
    final scale = width / size.width;
    final w = width;
    final h = math.max(1, (size.height * scale).round());
    if (h > 8000) {
      throw const ToolError(
        'This SVG is too tall at that width (over 8000 px). Use a smaller width.',
      );
    }
    _checkPixels(w, h, 'SVG output');
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(scale);
    canvas.drawPicture(info.picture);
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    if (data == null) throw const ToolError('Could not draw this SVG.');
    final decoded = img.decodePng(data.buffer.asUint8List());
    if (decoded == null) throw const ToolError('Could not draw this SVG.');
    return decoded;
  } finally {
    info.picture.dispose();
  }
}

/// Draw text over an image using the platform text engine (crisp at any
/// size). [draw] receives canvas + size.
Future<img.Image> _canvasEdit(
  img.Image src,
  void Function(ui.Canvas, ui.Size) draw,
) async {
  final png = _png(src);
  final codec = await ui.instantiateImageCodec(png);
  final frame = await codec.getNextFrame();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawImage(frame.image, ui.Offset.zero, ui.Paint());
  draw(canvas, ui.Size(src.width.toDouble(), src.height.toDouble()));
  final picture = recorder.endRecording();
  final out = await picture.toImage(src.width, src.height);
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  frame.image.dispose();
  codec.dispose();
  out.dispose();
  picture.dispose();
  if (data == null) throw const ToolError('Could not edit this image.');
  final decoded = img.decodePng(data.buffer.asUint8List());
  if (decoded == null) throw const ToolError('Could not edit this image.');
  return decoded;
}

void _drawCenteredText(
  ui.Canvas canvas,
  String text,
  ui.Offset center,
  double fontSize,
  ui.Color color, {
  bool outline = false,
  double opacity = 1,
}) {
  final offsets = outline
      ? const [
          ui.Offset(-2, 0),
          ui.Offset(2, 0),
          ui.Offset(0, -2),
          ui.Offset(0, 2),
          ui.Offset(0, 0),
        ]
      : const [ui.Offset(0, 0)];
  for (var pass = 0; pass < offsets.length; pass++) {
    final isOutlinePass = outline && pass < offsets.length - 1;
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: ui.TextAlign.center,
              fontSize: fontSize,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              fontSize: fontSize,
              fontWeight: ui.FontWeight.w800,
              color: isOutlinePass
                  ? ui.Color.fromARGB((255 * opacity).round(), 0, 0, 0)
                  : color.withValues(alpha: opacity),
            ),
          )
          ..addText(text);
    final paragraph = builder.build()
      ..layout(ui.ParagraphConstraints(width: center.dx * 2));
    canvas.drawParagraph(
      paragraph,
      ui.Offset(
        center.dx - paragraph.width / 2 + offsets[pass].dx,
        center.dy - paragraph.height / 2 + offsets[pass].dy,
      ),
    );
  }
}

(int, int, int) _parseHexColor(String s, (int, int, int) fallback) {
  final m = RegExp(r'#?([0-9A-Fa-f]{6})').firstMatch(s);
  if (m == null) return fallback;
  final v = int.parse(m.group(1)!, radix: 16);
  return ((v >> 16) & 255, (v >> 8) & 255, v & 255);
}

Map<String, ToolHandler> _imageHandlers() => {
  'jpg_to_png': _convertTool('png', from: {'jpg', 'jpeg'}),
  'png_to_jpg': _convertTool('jpg', from: {'png'}),
  'jpg_to_webp': _convertTool('webp', from: {'jpg', 'jpeg'}),
  'png_to_webp': _convertTool('webp', from: {'png'}),
  'webp_to_jpg': _convertTool('jpg', from: {'webp'}),
  'webp_to_png': _convertTool('png', from: {'webp'}),
  'heic_to_jpg': _convertTool('jpg', from: {'heic', 'heif'}),
  'heic_to_png': _convertTool('png', from: {'heic', 'heif'}),
  'avif_to_jpg': _convertTool('jpg', from: {'avif'}),
  'bmp_to_jpg': _convertTool('jpg', from: {'bmp'}),
  'gif_to_png': _convertTool('png', from: {'gif'}),
  'tiff_to_jpg': _convertTool('jpg', from: {'tif', 'tiff'}),
  'svg_to_png': _convertTool('png', from: {'svg'}),
  'svg_to_jpg': _convertTool('jpg', from: {'svg'}),
  'ico_generator': (i, prog) async {
    final src = await _loadImage(i.file);
    final base = img.copyResizeCropSquare(src, size: 256);
    for (final size in [128, 64, 48, 32, 16]) {
      base.addFrame(img.copyResizeCropSquare(src, size: size));
    }
    final bytes = img.encodeIco(_stripMeta(base));
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.ico',
      bytes,
      imageBytes: _png(base),
      note: 'ICO with 256, 128, 64, 48, 32 and 16 px sizes.',
    );
  },
  'compress_image': (i, prog) async {
    final files = <File>[];
    Uint8List? first;
    var savedNote = '';
    final usedNames = <String>{};
    var keptOriginal = false;
    var animated = false;
    for (var n = 0; n < i.files.length; n++) {
      final f = i.files[n];
      final orig = await f.length();
      var image = await _loadImage(f);
      if (image.numFrames > 1) animated = true;
      final maxDim = (600 + i.slider * 2200).round();
      if (math.max(image.width, image.height) > maxDim) {
        image = img.copyResize(
          image,
          width: image.width >= image.height ? maxDim : null,
          height: image.height > image.width ? maxDim : null,
          interpolation: img.Interpolation.average,
        );
      }
      final quality = (35 + i.slider * 55).round();
      final jpg = _jpg(image, quality: quality);
      final png = _png(image);
      final usePng = image.hasAlpha && png.length < jpg.length;
      var bytes = usePng ? png : jpg;
      var outExt = usePng ? 'png' : 'jpg';
      if (bytes.length >= orig) {
        // Already optimized: keep the original (metadata stripped) rather
        // than handing back a bigger file.
        final raw = await f.readAsBytes();
        bytes = Uint8List.fromList(_stripEncodedMeta(raw, _ext(f.path)));
        outExt = _ext(f.path).isEmpty ? outExt : _ext(f.path);
        keptOriginal = true;
      }
      first ??= bytes;
      files.add(
        await writeOut(
          i.outDir,
          _uniqueName('${stemOf(f.path)}-compressed.$outExt', usedNames),
          bytes,
        ),
      );
      savedNote = '${fmtBytes(orig)} -> ${fmtBytes(bytes.length)}';
      prog((n + 1) / i.files.length);
    }
    if (files.isEmpty) throw const ToolError('Pick an image first.');
    return ToolResult(
      files: files,
      file: files.first,
      imageBytes: first,
      bigNumber: savedNote.split(' -> ').last,
      bigLabel: 'was ${savedNote.split(' -> ').first}',
      note:
          'Move the slider for smaller file or better quality.'
          '${keptOriginal ? ' At least one image was already smaller than a re-encode, so the original was kept (metadata stripped).' : ''}'
          '${animated ? ' Animated input: only the first frame is kept.' : ''}',
    );
  },
  'resize_image': _imageTool('resized', 'png', (image, i) async {
    final percent = _num(i, 'percent');
    final int outW, outH;
    if (percent > 0) {
      if (percent > 400) {
        throw const ToolError('Scale % must be 400 or less.');
      }
      outW = math.max(1, (image.width * percent / 100).round());
      outH = math.max(1, (image.height * percent / 100).round());
    } else {
      final w = _intField(i, 'width', 0);
      final h = _intField(i, 'height', 0);
      if (w <= 0 && h <= 0) {
        throw const ToolError('Type a width, height or scale %.');
      }
      if (w > 12000 || h > 12000) {
        throw const ToolError('Width and height must be 12000 px or less.');
      }
      outW = w > 0 ? w : (image.width * h / image.height).round();
      outH = h > 0 ? h : (image.height * w / image.width).round();
    }
    _checkPixels(outW, outH, 'resized image');
    final downscale = outW < image.width || outH < image.height;
    return img.copyResize(
      image,
      width: outW,
      height: outH,
      interpolation: downscale
          ? img.Interpolation.average
          : img.Interpolation.linear,
    );
  }),
  'crop_image': _imageTool('cropped', 'png', (image, i) async {
    final x = _num(i, 'x'), y = _num(i, 'y');
    final w = _num(i, 'w', 100 - x), h = _num(i, 'h', 100 - y);
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > 100.5 || y + h > 100.5) {
      throw const ToolError(
        'Crop values are percentages and must fit inside the image.',
      );
    }
    return img.copyCrop(
      image,
      x: (image.width * x / 100).round(),
      y: (image.height * y / 100).round(),
      width: math.max(1, (image.width * w / 100).round()),
      height: math.max(1, (image.height * h / 100).round()),
    );
  }),
  'rotate_image': _imageTool('rotated', 'png', (image, i) async {
    final deg = _num(i, 'degrees', 90);
    return img.copyRotate(image, angle: deg);
  }),
  'flip_image': _imageTool('flipped', 'png', (image, i) async {
    final dir = (i.field('direction').isEmpty ? i.choice : i.field('direction'))
        .toLowerCase();
    return switch (dir) {
      'vertical' => img.flipVertical(image.clone()),
      'both' => img.flipHorizontalVertical(image.clone()),
      'horizontal' || '' => img.flipHorizontal(image.clone()),
      _ => throw const ToolError(
        'Direction must be horizontal, vertical or both.',
      ),
    };
  }),
  'straighten_image': _imageTool('straightened', 'jpg', (image, i) async {
    final deg = _num(i, 'degrees');
    if (deg == 0) {
      throw const ToolError('Type the angle to straighten by, like -2.5.');
    }
    if (deg.abs() > 45) {
      throw const ToolError(
        'Straighten is for small angles (45 degrees or less). Use Rotate image for big turns.',
      );
    }
    final rotated = img.copyRotate(image, angle: deg);
    // Largest centered rectangle with the original aspect that fits inside
    // the rotated frame: a*cos+b*sin<=w and a*sin+b*cos<=h with a/b=w/h.
    final rad = deg.abs() * math.pi / 180;
    final c = math.cos(rad), sn = math.sin(rad);
    final w = image.width.toDouble(), h = image.height.toDouble();
    final k = math.min(w / (w * c + h * sn), h / (w * sn + h * c));
    final cropW = math.max(1, (w * k).floor());
    final cropH = math.max(1, (h * k).floor());
    return img.copyCrop(
      rotated,
      x: (rotated.width - cropW) ~/ 2,
      y: (rotated.height - cropH) ~/ 2,
      width: cropW,
      height: cropH,
    );
  }),
  'perspective_correction': _imageTool(
    'corrected',
    'jpg',
    (image, i) async {
      final spec = i.field('corners');
      final pts = <img.Point>[];
      for (final part in spec.split(';')) {
        final xy = part.split(',');
        if (xy.length == 2) {
          pts.add(
            img.Point(
              ((double.tryParse(xy[0].trim()) ?? double.nan)) /
                  100 *
                  image.width,
              ((double.tryParse(xy[1].trim()) ?? double.nan)) /
                  100 *
                  image.height,
            ),
          );
        }
      }
      if (spec.trim().isNotEmpty && pts.length != 4) {
        throw const ToolError(
          'Corners must be 4 points like 8,5;92,5;98,95;2,95 (percent, TL TR BR BL), or left blank for a guessed correction.',
        );
      }
      if (pts.any(
        (pt) =>
            !pt.x.isFinite ||
            !pt.y.isFinite ||
            pt.x < 0 ||
            pt.y < 0 ||
            pt.x > image.width ||
            pt.y > image.height,
      )) {
        throw const ToolError('Corner percentages must be between 0 and 100.');
      }
      if (pts.length != 4) {
        // Sensible default: pull the top corners in, like a photographed page.
        pts
          ..clear()
          ..addAll([
            img.Point(image.width * 0.08, image.height * 0.05),
            img.Point(image.width * 0.92, image.height * 0.05),
            img.Point(image.width * 0.98, image.height * 0.95),
            img.Point(image.width * 0.02, image.height * 0.95),
          ]);
      }
      return img.copyRectify(
        image,
        topLeft: pts[0],
        topRight: pts[1],
        bottomRight: pts[2],
        bottomLeft: pts[3],
        interpolation: img.Interpolation.linear,
      );
    },
    note: 'Corners are percentages: top-left, top-right, bottom-right, bottom-left. If left blank, a guessed page correction is applied, which may not match your photo.',
  ),
  'view_exif_data': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final tags = await exifpkg.readExifFromBytes(bytes);
    prog(1);
    if (tags.isEmpty) {
      final ext = _ext(i.file.path);
      final text = latin1.decode(bytes, allowInvalid: true);
      final hasChunks =
          text.contains('tEXt') ||
          text.contains('iTXt') ||
          text.contains('eXIf') ||
          text.contains('Exif');
      if (hasChunks || {'heic', 'heif', 'png', 'webp', 'avif'}.contains(ext)) {
        return const ToolResult(
          text:
              'No EXIF tags could be read from this image. '
              'This format can store metadata this reader cannot see, so this is not proof that none exists. '
              'Use Remove EXIF data to re-save it clean.',
        );
      }
      return const ToolResult(
        text:
            'No EXIF data in this image. '
            'Camera, location and date tags are not present.',
      );
    }
    final lines =
        tags.entries.map((e) => '${e.key}: ${e.value.printable}').toList()
          ..sort();
    return ToolResult(text: lines.join('\n'));
  },
  'remove_exif_data': (i, prog) async {
    final image = await _loadImage(i.file);
    final format = _ext(i.file.path) == 'png' ? 'png' : 'jpg';
    final bytes = _encodeImage(image, format, quality: 95);
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-no-exif.$format',
      bytes,
      imageBytes: bytes,
      note: 'Re-saved without EXIF. Camera, GPS and date tags are gone.',
    );
  },
  'image_watermark': (i, prog) async {
    final text = i.field('watermark').isEmpty
        ? '© Watermark'
        : i.field('watermark');
    final src = await _loadImage(i.file);
    final out = await _canvasEdit(src, (canvas, size) {
      final fontSize = math.min(
        size.width / 14,
        size.width * 1.6 / math.max(8, text.length),
      );
      for (var row = 0; row < 3; row++) {
        _drawCenteredText(
          canvas,
          text,
          ui.Offset(size.width / 2, size.height * (0.25 + row * 0.25)),
          fontSize,
          const ui.Color(0xFFFFFFFF),
          outline: true,
          opacity: 0.35,
        );
      }
    });
    final bytes = _jpg(out, quality: 92);
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-watermarked.jpg',
      bytes,
      imageBytes: bytes,
    );
  },
  'blur_image_region': _imageTool('blurred', 'jpg', (image, i) async {
    final x = _num(i, 'x', 25), y = _num(i, 'y', 25);
    final w = _num(i, 'w', 50), h = _num(i, 'h', 50);
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > 100.5 || y + h > 100.5) {
      throw const ToolError(
        'Blur region percentages must fit inside the image.',
      );
    }
    final region = img.copyCrop(
      image,
      x: (image.width * x / 100).round(),
      y: (image.height * y / 100).round(),
      width: math.max(1, (image.width * w / 100).round()),
      height: math.max(1, (image.height * h / 100).round()),
    );
    final blurred = img.gaussianBlur(
      region,
      radius: (4 + i.slider * 24).round(),
    );
    final out = image.clone();
    img.compositeImage(
      out,
      blurred,
      dstX: (image.width * x / 100).round(),
      dstY: (image.height * y / 100).round(),
    );
    return out;
  }),
  'pixelate_image': _imageTool('pixelated', 'png', (image, i) async {
    final block = _intField(i, 'block', 16).clamp(2, 512);
    return img.pixelate(image.clone(), size: block);
  }),
  'add_image_border_frame': _imageTool('framed', 'png', (image, i) async {
    final width = _intField(i, 'width', 24);
    if (width < 1 || width > 2000) {
      throw const ToolError('Border width must be between 1 and 2000 px.');
    }
    _checkPixels(
      image.width + width * 2,
      image.height + width * 2,
      'framed image',
    );
    final (r, g, b) = _parseHexColor(i.field('color'), (17, 17, 17));
    final out = img.Image(
      width: image.width + width * 2,
      height: image.height + width * 2,
      numChannels: 4,
    );
    img.fill(out, color: img.ColorRgba8(r, g, b, 255));
    img.compositeImage(out, image, dstX: width, dstY: width);
    return out;
  }),
  'rounded_image_corners': _imageTool('rounded', 'png', (image, i) async {
    final radiusPct = _num(i, 'radius', 12).clamp(0, 50).toDouble();
    final radius = (math.min(image.width, image.height) * radiusPct / 100)
        .round();
    final out = image.convert(numChannels: 4);
    for (var y = 0; y < out.height; y++) {
      for (var x = 0; x < out.width; x++) {
        final cx = x < radius
            ? radius
            : (x >= out.width - radius ? out.width - radius - 1 : x);
        final cy = y < radius
            ? radius
            : (y >= out.height - radius ? out.height - radius - 1 : y);
        final dx = x - cx, dy = y - cy;
        if ((x < radius || x >= out.width - radius) &&
            (y < radius || y >= out.height - radius) &&
            dx * dx + dy * dy > radius * radius) {
          out.setPixelRgba(x, y, 0, 0, 0, 0);
        }
      }
    }
    return out;
  }),
  'remove_image_background_ai_pack': (i, prog) async {
    final image = await _loadImage(i.file);
    final result = await AiEngine().removeBackground(image, onProgress: prog);
    final out = await _outFile(
      i,
      '${stemOf(i.file.path)}-no-background.png',
      result.pngBytes,
      imageBytes: result.pngBytes,
      note: result.note,
    );
    prog(1);
    return out;
  },
  'upscale_image_ai_pack': (i, prog) async {
    final image = await _loadImage(i.file);
    final result = await AiEngine().upscale(image, onProgress: prog);
    final out = await _outFile(
      i,
      '${stemOf(i.file.path)}-upscaled-4x.png',
      result.pngBytes,
      imageBytes: result.pngBytes,
      note: result.note,
    );
    prog(1);
    return out;
  },
  'denoise_image': _imageTool('denoised', 'jpg', (image, i) async {
    var out = img.gaussianBlur(
      image.clone(),
      radius: (1 + i.slider * 2).round(),
    );
    out = img.adjustColor(out, contrast: 1.05);
    return out;
  }, note: 'Light smoothing. Heavy noise needs the AI pack.'),
  'sharpen_image': _imageTool('sharpened', 'jpg', (image, i) async {
    final amount = 1 + i.slider * 4;
    return img.convolution(
      image.clone(),
      filter: [0, -1, 0, -1, 4 + amount, -1, 0, -1, 0],
      div: amount,
    );
  }),
  'brightness_contrast': _imageTool('adjusted', 'jpg', (image, i) async {
    return img.adjustColor(
      image.clone(),
      brightness: 1 + _num(i, 'brightness').clamp(-100, 100) / 100,
      contrast: 1 + _num(i, 'contrast').clamp(-100, 100) / 100,
    );
  }),
  'saturation_hue': _imageTool('adjusted', 'jpg', (image, i) async {
    return img.adjustColor(
      image.clone(),
      saturation: math.max(0, 1 + _num(i, 'saturation').clamp(-100, 300) / 100),
      hue: _num(i, 'hue').clamp(-360, 360).toDouble(),
    );
  }),
  'grayscale_image': _imageTool(
    'grayscale',
    'jpg',
    (image, i) async => img.grayscale(image.clone()),
  ),
  'sepia_image': _imageTool(
    'sepia',
    'jpg',
    (image, i) async => img.sepia(image.clone()),
  ),
  'invert_image_colors': _imageTool(
    'inverted',
    'png',
    (image, i) async => img.invert(image.clone()),
  ),
  'photo_filters': _imageTool('filtered', 'jpg', (image, i) async {
    final name = (i.field('filter').isEmpty ? i.choice : i.field('filter'))
        .toLowerCase();
    if (!{'', 'vivid', 'mono', 'warm', 'cool', 'fade', 'noir'}.contains(name)) {
      throw const ToolError(
        'Filter must be vivid, mono, warm, cool, fade or noir.',
      );
    }
    final src = image.clone();
    return switch (name) {
      'mono' => img.adjustColor(img.grayscale(src), contrast: 1.25),
      'warm' => img.adjustColor(
        src,
        saturation: 1.15,
        brightness: 1.03,
        hue: -8,
      ),
      'cool' => img.adjustColor(
        src,
        saturation: 1.05,
        brightness: 1.02,
        hue: 10,
      ),
      'fade' => img.adjustColor(
        src,
        saturation: 0.7,
        contrast: 0.85,
        brightness: 1.08,
      ),
      'noir' => img.adjustColor(
        img.grayscale(src),
        contrast: 1.45,
        brightness: 0.95,
      ),
      _ => img.adjustColor(
        src,
        saturation: 1.4,
        contrast: 1.15,
        brightness: 1.02,
      ),
    };
  }, note: 'Filters: vivid, mono, warm, cool, fade, noir.'),
  'photo_collage_maker': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick at least two photos.');
    }
    if (i.files.length > 100) {
      throw const ToolError('Pick 100 photos or fewer for one collage.');
    }
    final cols = _intField(i, 'cols', 2).clamp(1, 10);
    const cell = 600, gap = 10;
    final rows = (i.files.length / cols).ceil();
    final sheet = img.Image(
      width: cols * cell + (cols + 1) * gap,
      height: rows * cell + (rows + 1) * gap,
      numChannels: 3,
    );
    img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
    for (var n = 0; n < i.files.length; n++) {
      final image = await _loadImage(i.files[n]);
      final thumb = img.copyResizeCropSquare(image, size: cell);
      img.compositeImage(
        sheet,
        thumb,
        dstX: gap + (n % cols) * (cell + gap),
        dstY: gap + (n ~/ cols) * (cell + gap),
      );
      prog((n + 1) / i.files.length);
    }
    final bytes = _jpg(sheet, quality: 90);
    return await _outFile(
      i,
      'collage.jpg',
      bytes,
      imageBytes: bytes,
      note: 'Photos are center-cropped to squares so the grid lines up.',
    );
  },
  'meme_generator': (i, prog) async {
    final src = await _loadImage(i.file);
    final top = i.field('top'), bottom = i.field('bottom');
    if (top.isEmpty && bottom.isEmpty) {
      throw const ToolError('Type the top or bottom text.');
    }
    final out = await _canvasEdit(src, (canvas, size) {
      final longest = math.max(top.length, bottom.length);
      final fontSize = math.min(
        size.width / 11,
        size.width * 1.7 / math.max(8, longest),
      );
      if (top.isNotEmpty) {
        _drawCenteredText(
          canvas,
          top.toUpperCase(),
          ui.Offset(size.width / 2, fontSize),
          fontSize,
          const ui.Color(0xFFFFFFFF),
          outline: true,
        );
      }
      if (bottom.isNotEmpty) {
        _drawCenteredText(
          canvas,
          bottom.toUpperCase(),
          ui.Offset(size.width / 2, size.height - fontSize),
          fontSize,
          const ui.Color(0xFFFFFFFF),
          outline: true,
        );
      }
    });
    final bytes = _jpg(out, quality: 92);
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-meme.jpg',
      bytes,
      imageBytes: bytes,
    );
  },
  'split_image_into_grid': (i, prog) async {
    final image = await _loadImage(i.file);
    final rows = _intField(i, 'rows', 2);
    final cols = _intField(i, 'cols', 2);
    if (rows < 1 || cols < 1 || rows > 20 || cols > 20) {
      throw const ToolError('Rows and columns must be between 1 and 20.');
    }
    if (cols > image.width || rows > image.height) {
      throw const ToolError(
        'That grid has more tiles than the image has pixels.',
      );
    }
    final files = <File>[];
    final tileW = image.width ~/ cols, tileH = image.height ~/ rows;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final tile = img.copyCrop(
          image,
          x: c * tileW,
          y: r * tileH,
          width: c == cols - 1 ? image.width - c * tileW : tileW,
          height: r == rows - 1 ? image.height - r * tileH : tileH,
        );
        files.add(
          await writeOut(
            i.outDir,
            '${stemOf(i.file.path)}-r${r + 1}c${c + 1}.png',
            _png(tile),
          ),
        );
        prog(files.length / (rows * cols));
      }
    }
    return ToolResult(
      files: files,
      file: files.first,
      note: 'Split into ${rows * cols} tiles.',
    );
  },
  'join_images_horizontally': (i, prog) => _joinImages(i, prog, true),
  'join_images_vertically': (i, prog) => _joinImages(i, prog, false),
  'gif_maker_from_images': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick at least two images.');
    }
    if (i.files.length > 200) {
      throw const ToolError('Pick 200 frames or fewer.');
    }
    final delay = _intField(i, 'delay', 300).clamp(20, 10000);
    img.Image? base;
    for (var n = 0; n < i.files.length; n++) {
      var image = await _loadImage(i.files[n]);
      if (base == null) {
        final scale = math.min(1.0, 800 / math.max(image.width, image.height));
        if (scale < 1) {
          image = img.copyResize(
            image,
            width: (image.width * scale).round(),
            height: (image.height * scale).round(),
          );
        }
        base = image;
        base.frameDuration = delay;
      } else {
        // Fit inside the first frame's size without stretching; pad the rest.
        final scale = math.min(
          base.width / image.width,
          base.height / image.height,
        );
        final fitted = img.copyResize(
          image,
          width: math.max(1, (image.width * scale).round()),
          height: math.max(1, (image.height * scale).round()),
          interpolation: img.Interpolation.average,
        );
        final frame = img.Image(
          width: base.width,
          height: base.height,
          numChannels: 4,
        );
        img.compositeImage(
          frame,
          fitted,
          dstX: (base.width - fitted.width) ~/ 2,
          dstY: (base.height - fitted.height) ~/ 2,
        );
        frame.frameDuration = delay;
        base.addFrame(frame);
      }
      prog((n + 1) / i.files.length);
    }
    final bytes = img.encodeGif(_stripMeta(base!));
    return await _outFile(
      i,
      'animation.gif',
      bytes,
      imageBytes: bytes,
      note:
          '${i.files.length} frames, ${delay}ms each. Frames are fitted to the first image size without stretching.',
    );
  },
  'gif_to_frames': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final decoded = img.decodeGif(bytes);
    if (decoded == null) throw const ToolError('Could not read this GIF.');
    if (decoded.numFrames > 500) {
      throw const ToolError(
        'This GIF has over 500 frames, too many to extract safely.',
      );
    }
    _checkPixels(decoded.width, decoded.height, 'GIF');
    final files = <File>[];
    for (var n = 0; n < decoded.numFrames; n++) {
      files.add(
        await writeOut(
          i.outDir,
          '${stemOf(i.file.path)}-frame${n + 1}.png',
          _png(decoded.frames[n]),
        ),
      );
      prog((n + 1) / decoded.numFrames);
    }
    return ToolResult(
      files: files,
      file: files.first,
      note: '${files.length} frame(s) extracted.',
    );
  },
  'favicon_generator': (i, prog) async {
    final src = await _loadImage(i.file);
    final files = <File>[];
    final ico = img.copyResizeCropSquare(src, size: 64);
    for (final size in [48, 32, 16]) {
      ico.addFrame(img.copyResizeCropSquare(src, size: size));
    }
    files.add(
      await writeOut(i.outDir, 'favicon.ico', img.encodeIco(_stripMeta(ico))),
    );
    for (final size in [16, 32, 48, 180, 192, 512]) {
      files.add(
        await writeOut(
          i.outDir,
          'favicon-$size.png',
          _png(img.copyResizeCropSquare(src, size: size)),
        ),
      );
      prog(files.length / 7);
    }
    return ToolResult(
      files: files,
      file: files.first,
      note: 'favicon.ico plus PNG sizes for web and phones.',
    );
  },
  'app_icon_generator': (i, prog) async {
    final src = await _loadImage(i.file);
    final files = <File>[];
    const sizes = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
      'play-store': 512,
      'ios': 1024,
    };
    for (final e in sizes.entries) {
      files.add(
        await writeOut(
          i.outDir,
          'icon-${e.key}-${e.value}.png',
          _png(img.copyResizeCropSquare(src, size: e.value)),
        ),
      );
      prog(files.length / sizes.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      note: 'Android densities, Play Store 512 and iOS 1024 icons.',
    );
  },
  'color_palette_from_image': (i, prog) async {
    final colors = await _topColors(i.file, 8);
    prog(1);
    final swatch = img.Image(width: 800, height: 200, numChannels: 3);
    for (var n = 0; n < colors.length; n++) {
      final (r, g, b, _) = colors[n];
      img.fillRect(
        swatch,
        x1: n * 100,
        y1: 0,
        x2: n * 100 + 99,
        y2: 199,
        color: img.ColorRgb8(r, g, b),
      );
    }
    return ToolResult(
      text: colors
          .map(
            (c) =>
                '${'#${c.$1.toRadixString(16).padLeft(2, '0')}${c.$2.toRadixString(16).padLeft(2, '0')}${c.$3.toRadixString(16).padLeft(2, '0')}'.toUpperCase()}'
                '  rgb(${c.$1}, ${c.$2}, ${c.$3})  ${c.$4.toStringAsFixed(1)}%',
          )
          .join('\n'),
      imageBytes: _png(swatch),
    );
  },
  'dominant_color_finder': (i, prog) async {
    final colors = await _topColors(i.file, 1);
    final (r, g, b, pct) = colors.first;
    final hex =
        '#${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}'
            .toUpperCase();
    final swatch = img.Image(width: 400, height: 200, numChannels: 3);
    img.fill(swatch, color: img.ColorRgb8(r, g, b));
    prog(1);
    return ToolResult(
      text:
          '$hex\nrgb($r, $g, $b)\nCovers about ${pct.toStringAsFixed(1)}% of the image',
      bigNumber: hex,
      bigLabel: 'dominant color',
      imageBytes: _png(swatch),
    );
  },
  'image_info_histogram': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final image = await _decodeImageBytes(bytes, baseName(i.file.path));
    final hist = List.filled(256, 0);
    var total = 0;
    for (final p in image) {
      final lum = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round();
      hist[lum.clamp(0, 255)]++;
      total++;
    }
    final maxCount = hist.fold(0, math.max);
    final chart = img.Image(width: 512, height: 200, numChannels: 3);
    img.fill(chart, color: img.ColorRgb8(255, 255, 255));
    for (var x = 0; x < 256; x++) {
      final h = maxCount == 0 ? 0 : (hist[x] / maxCount * 190).round();
      img.fillRect(
        chart,
        x1: x * 2,
        y1: 200 - h,
        x2: x * 2 + 1,
        y2: 199,
        color: img.ColorRgb8(40, 40, 40),
      );
    }
    final mean =
        hist.asMap().entries.fold(0.0, (a, e) => a + e.key * e.value) /
        math.max(1, total);
    prog(1);
    return ToolResult(
      text:
          'Size: ${image.width} x ${image.height} px\n'
          'File: ${fmtBytes(bytes.length)} (${_ext(i.file.path).toUpperCase()})\n'
          'Channels: ${image.numChannels}${image.hasAlpha ? ' (with transparency)' : ''}\n'
          'Frames: ${image.numFrames}\n'
          'Average brightness: ${mean.round()}/255',
      imageBytes: _png(chart),
      note: 'Chart shows brightness from black (left) to white (right).',
    );
  },
  'find_duplicate_images': (i, prog) => _findDuplicates(i, prog),
  'color_to_transparent': _imageTool('transparent', 'png', (image, i) async {
    final (tr, tg, tb) = _parseHexColor(i.field('color'), (255, 255, 255));
    final tol = (10 + i.slider * 120).round();
    final out = image.convert(numChannels: 4);
    for (final p in out) {
      if ((p.r - tr).abs() <= tol &&
          (p.g - tg).abs() <= tol &&
          (p.b - tb).abs() <= tol) {
        p.a = 0;
      }
    }
    return out;
  }, note: 'Move the slider to remove more shades of that color.'),
  'image_to_ascii_art': (i, prog) async {
    final image = await _loadImage(i.file);
    final width = _intField(i, 'width', 100).clamp(10, 300);
    final height = math.max(
      1,
      (width * image.height / image.width * 0.5).round(),
    );
    final small = img.copyResize(
      img.grayscale(image),
      width: width,
      height: height,
    );
    const chars = ' .:-=+*#%@';
    final buf = StringBuffer();
    for (var y = 0; y < small.height; y++) {
      for (var x = 0; x < small.width; x++) {
        final lum = small.getPixel(x, y).r.toInt();
        buf.write(chars[(255 - lum) * (chars.length - 1) ~/ 255]);
      }
      buf.writeln();
    }
    prog(1);
    final text = buf.toString();
    final f = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-ascii.txt',
      utf8.encode(text),
    );
    return ToolResult(text: text, file: f);
  },
};

Future<ToolResult> _joinImages(
  ToolInput i,
  void Function(double) prog,
  bool horizontal,
) async {
  if (i.files.length < 2) throw const ToolError('Pick at least two images.');
  if (i.files.length > 50) {
    throw const ToolError('Pick 50 images or fewer to join.');
  }
  final images = <img.Image>[];
  for (final f in i.files) {
    images.add(await _loadImage(f));
  }
  late final img.Image out;
  if (horizontal) {
    final h = images.map((e) => e.height).reduce(math.min);
    final resized = [
      for (final e in images)
        img.copyResize(e, height: h, width: (e.width * h / e.height).round()),
    ];
    _checkPixels(resized.fold(0, (a, e) => a + e.width), h, 'joined image');
    out = img.Image(
      width: resized.fold(0, (a, e) => a + e.width),
      height: h,
      numChannels: 4,
    );
    var x = 0;
    for (final e in resized) {
      img.compositeImage(out, e, dstX: x);
      x += e.width;
      prog(x / out.width);
    }
  } else {
    final w = images.map((e) => e.width).reduce(math.min);
    final resized = [
      for (final e in images)
        img.copyResize(e, width: w, height: (e.height * w / e.width).round()),
    ];
    _checkPixels(w, resized.fold(0, (a, e) => a + e.height), 'joined image');
    out = img.Image(
      width: w,
      height: resized.fold(0, (a, e) => a + e.height),
      numChannels: 4,
    );
    var y = 0;
    for (final e in resized) {
      img.compositeImage(out, e, dstY: y);
      y += e.height;
      prog(y / out.height);
    }
  }
  _checkPixels(out.width, out.height, 'joined image');
  final bytes = _png(out);
  return await _outFile(
    i,
    'joined.png',
    bytes,
    imageBytes: bytes,
    note: horizontal
        ? 'Images scaled to the same height, then joined side by side.'
        : 'Images scaled to the same width, then stacked.',
  );
}

Future<List<(int, int, int, double)>> _topColors(File f, int count) async {
  // (throws below when the image is fully transparent)
  var image = await _loadImage(f);
  if (math.max(image.width, image.height) > 400) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? 400 : null,
      height: image.height > image.width ? 400 : null,
    );
  }
  final buckets = <int, (int, int, int, int)>{}; // key -> r,g,b,count sums
  var total = 0;
  for (final p in image) {
    if (p.a < 128) continue;
    final key =
        ((p.r.toInt() >> 4) << 8) |
        ((p.g.toInt() >> 4) << 4) |
        (p.b.toInt() >> 4);
    final cur = buckets[key] ?? (0, 0, 0, 0);
    buckets[key] = (
      cur.$1 + p.r.toInt(),
      cur.$2 + p.g.toInt(),
      cur.$3 + p.b.toInt(),
      cur.$4 + 1,
    );
    total++;
  }
  if (total == 0 || buckets.isEmpty) {
    throw const ToolError(
      'This image is fully transparent, so it has no visible colors.',
    );
  }
  final sorted = buckets.values.toList()..sort((a, b) => b.$4.compareTo(a.$4));
  return [
    for (final c in sorted.take(count))
      (
        c.$1 ~/ c.$4,
        c.$2 ~/ c.$4,
        c.$3 ~/ c.$4,
        total == 0 ? 0.0 : c.$4 / total * 100,
      ),
  ];
}

Future<ToolResult> _findDuplicates(
  ToolInput i,
  void Function(double) prog,
) async {
  if (i.files.length < 2) throw const ToolError('Pick at least two files.');
  final byHash = <String, List<String>>{};
  final bySize = <int, List<File>>{};
  for (final f in i.files) {
    bySize.putIfAbsent(await f.length(), () => []).add(f);
  }
  var done = 0;
  for (final group in bySize.values) {
    if (group.length < 2) {
      done += group.length;
      continue;
    }
    for (final f in group) {
      final hash = crypto.sha256.convert(await f.readAsBytes()).toString();
      byHash.putIfAbsent(hash, () => []).add(baseName(f.path));
      prog(++done / i.files.length);
    }
  }
  final dupes = byHash.values.where((g) => g.length > 1).toList();
  prog(1);
  if (dupes.isEmpty) {
    return ToolResult(
      text: 'No exact duplicates among ${i.files.length} files.',
      bigNumber: '0',
      bigLabel: 'duplicate groups',
    );
  }
  return ToolResult(
    text: dupes
        .map(
          (g) =>
              'Same file (${g.length} copies):\n${g.map((n) => '  $n').join('\n')}',
        )
        .join('\n\n'),
    bigNumber: '${dupes.length}',
    bigLabel: 'duplicate groups',
    note: 'Exact copies only (same bytes). Similar photos are not flagged.',
  );
}

// ---------------------------------------------------------------------------
// Archive & files tools (25)
// ---------------------------------------------------------------------------

Future<arc.Archive> _archiveOf(List<File> files) async {
  if (files.length > _maxArchiveEntries) {
    throw const ToolError('Pick 5000 files or fewer.');
  }
  final archive = arc.Archive();
  final used = <String>{};
  for (final f in files) {
    var name = baseName(f.path);
    var n = 2;
    while (used.contains(name)) {
      name = '${stemOf(f.path)}-${n++}.${_ext(f.path)}';
    }
    used.add(name);
    final bytes = await f.readAsBytes();
    if (bytes.length > _maxArchiveBytes) {
      throw ToolError('"${baseName(f.path)}" is over 250 MB, too large here.');
    }
    archive.addFile(arc.ArchiveFile(name, bytes.length, bytes));
  }
  return archive;
}

void _checkArchiveCaps(arc.Archive archive, {int? compressedSize}) {
  final entries = archive.files.where((f) => f.isFile).toList();
  if (entries.length > _maxArchiveEntries) {
    throw ToolError(
      'This archive has ${entries.length} files, over the safe limit of $_maxArchiveEntries.',
    );
  }
  var total = 0;
  for (final e in entries) {
    total += e.size;
    if (e.size > _maxArchiveBytes || total > _maxArchiveBytes) {
      throw const ToolError(
        'This archive expands to over 250 MB, too large to extract safely here.',
      );
    }
  }
  if (compressedSize != null &&
      compressedSize > 0 &&
      total > 10 * 1024 * 1024 &&
      total / compressedSize > 100) {
    throw const ToolError(
      'This archive expands to over 100x its compressed size, which looks like a zip bomb. Nothing was extracted.',
    );
  }
}

Future<ToolResult> _extractArchive(
  ToolInput i,
  void Function(double) prog,
  arc.Archive archive, {
  int? compressedSize,
}) async {
  _checkArchiveCaps(archive, compressedSize: compressedSize);
  final files = <File>[];
  final entries = archive.files.where((f) => f.isFile).toList();
  if (entries.isEmpty) {
    throw const ToolError('This archive is empty: it contains no files.');
  }
  final usedNames = <String>{};
  final failures = <String>[];
  var skippedLinks = 0;
  for (var n = 0; n < entries.length; n++) {
    final entry = entries[n];
    if (entry.isSymbolicLink || entry.isHardLink) {
      skippedLinks++;
      continue;
    }
    // Guard against path traversal in crafted archives.
    var safe = entry.name
        .replaceAll('\\', '/')
        .split('/')
        .where((p) => p.isNotEmpty && p != '..' && p != '.')
        .join('_');
    if (safe.isEmpty) continue;
    safe = _uniqueName(_capName(safe), usedNames);
    try {
      final content = entry.content as List<int>;
      if (entry.size > 0 && content.length != entry.size) {
        failures.add(entry.name);
        continue;
      }
      if (entry.crc32 != null && _crc32(content) != entry.crc32) {
        failures.add(entry.name);
        continue;
      }
      files.add(await writeOut(i.outDir, safe, content));
    } catch (_) {
      failures.add(entry.name);
    }
    prog((n + 1) / entries.length);
  }
  if (failures.isNotEmpty) {
    throw ToolError(
      'This archive is damaged: ${failures.length} file(s) failed their integrity check (${failures.take(5).join(', ')}). '
      '${files.length} good file(s) were extracted; do not trust the rest.',
    );
  }
  if (files.isEmpty) {
    throw const ToolError('This archive contains no extractable files.');
  }
  return ToolResult(
    files: files,
    file: files.first,
    note:
        'Extracted ${files.length} file(s).'
        '${skippedLinks > 0 ? ' $skippedLinks link(s) were skipped for safety.' : ''}',
  );
}

String _magicType(List<int> b) {
  bool starts(List<int> sig, [int at = 0]) =>
      b.length >= at + sig.length &&
      List.generate(sig.length, (k) => b[at + k] == sig[k]).every((e) => e);
  if (starts([0xFF, 0xD8, 0xFF])) return 'JPEG image';
  if (starts([0x89, 0x50, 0x4E, 0x47])) return 'PNG image';
  if (starts('GIF8'.codeUnits)) return 'GIF image';
  if (starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8)) {
    return 'WebP image';
  }
  if (starts('RIFF'.codeUnits) && starts('WAVE'.codeUnits, 8)) {
    return 'WAV audio';
  }
  if (starts('%PDF'.codeUnits)) return 'PDF document';
  if (starts([0x50, 0x4B, 0x03, 0x04])) {
    return 'ZIP archive (or DOCX/XLSX/PPTX/EPUB/APK)';
  }
  if (starts([0x1F, 0x8B])) return 'GZIP archive';
  if (starts([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])) return '7z archive';
  if (starts('Rar!'.codeUnits)) return 'RAR archive';
  if (starts([0x42, 0x5A, 0x68])) return 'BZIP2 archive';
  if (starts([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00])) return 'XZ archive';
  if (starts('ID3'.codeUnits) || starts([0xFF, 0xFB])) return 'MP3 audio';
  if (starts('OggS'.codeUnits)) return 'OGG media';
  if (starts('fLaC'.codeUnits)) return 'FLAC audio';
  if (b.length > 12 && starts('ftyp'.codeUnits, 4)) {
    final brand = latin1.decode(b.sublist(8, 12));
    if (brand.contains('heic') || brand.contains('heix')) return 'HEIC image';
    if (brand.contains('avif')) return 'AVIF image';
    if (brand.contains('M4A')) return 'M4A audio';
    return 'MP4/MOV video';
  }
  if (starts([0x42, 0x4D])) return 'BMP image';
  if (starts([0x49, 0x49, 0x2A, 0x00]) || starts([0x4D, 0x4D, 0x00, 0x2A])) {
    return 'TIFF image';
  }
  if (starts([0x00, 0x00, 0x01, 0x00])) return 'ICO icon';
  if (starts([0x7F, 0x45, 0x4C, 0x46])) return 'Linux program (ELF)';
  if (starts([0x4D, 0x5A])) return 'Windows program (EXE/DLL)';
  if (b.length > 262 && starts('ustar'.codeUnits, 257)) return 'TAR archive';
  final text = latin1.decode(b.take(512).toList(), allowInvalid: true);
  if (text.trimLeft().startsWith('<svg') ||
      (text.trimLeft().startsWith('<?xml') && text.contains('<svg'))) {
    return 'SVG image';
  }
  if (b.take(512).every((c) => c == 9 || c == 10 || c == 13 || c >= 32)) {
    return 'Plain text';
  }
  return 'Unknown binary data';
}

Map<String, ToolHandler> _archiveHandlers() => {
  'create_zip': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick files to zip.');
    final bytes = arc.ZipEncoder().encode(await _archiveOf(i.files));
    prog(1);
    return await _outFile(
      i,
      'archive.zip',
      bytes,
      note: '${i.files.length} file(s), ${fmtBytes(bytes.length)}.',
    );
  },
  'extract_zip': (i, prog) async {
    try {
      final raw = await i.file.readAsBytes();
      final archive = arc.ZipDecoder().decodeBytes(
        raw,
        verify: true,
        password: i.field('password').isEmpty ? null : i.field('password'),
      );
      return await _extractArchive(
        i,
        prog,
        archive,
        compressedSize: raw.length,
      );
    } on ToolError {
      rethrow;
    } catch (_) {
      throw const ToolError(
        'Could not open this ZIP. It may be damaged, fail its integrity check, or need a password.',
      );
    }
  },
  'create_tar': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick files first.');
    final bytes = arc.TarEncoder().encode(await _archiveOf(i.files));
    prog(1);
    return await _outFile(
      i,
      'archive.tar',
      bytes,
      note: 'TAR stores files without compression.',
    );
  },
  'extract_tar': (i, prog) async {
    try {
      final raw = await i.file.readAsBytes();
      return await _extractArchive(
        i,
        prog,
        arc.TarDecoder().decodeBytes(raw, verify: true),
        compressedSize: raw.length,
      );
    } on ToolError {
      rethrow;
    } catch (_) {
      throw const ToolError(
        'Could not open this TAR file. It may not be a TAR at all, or it is damaged.',
      );
    }
  },
  'create_tar_gz': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick files first.');
    final tar = arc.TarEncoder().encode(await _archiveOf(i.files));
    final bytes = arc.GZipEncoder().encode(tar);
    prog(1);
    return await _outFile(
      i,
      'archive.tar.gz',
      bytes,
      note: '${i.files.length} file(s), ${fmtBytes(bytes.length)}.',
    );
  },
  'extract_tar_gz': (i, prog) async {
    try {
      final raw = await i.file.readAsBytes();
      final tar = arc.GZipDecoder().decodeBytes(
        raw,
        verify: true,
        maxOutputSize: _maxArchiveBytes,
      );
      return await _extractArchive(
        i,
        prog,
        arc.TarDecoder().decodeBytes(tar, verify: true),
        compressedSize: raw.length,
      );
    } on ToolError {
      rethrow;
    } catch (_) {
      throw const ToolError(
        'Could not open this TAR.GZ file. It may be damaged or expand to over 250 MB.',
      );
    }
  },
  'gzip_compress_file': (i, prog) async {
    final bytes = arc.GZipEncoder().encode(await i.file.readAsBytes());
    prog(1);
    return await _outFile(
      i,
      '${baseName(i.file.path)}.gz',
      bytes,
      bigNumber: fmtBytes(bytes.length),
      bigLabel: 'was ${fmtBytes(await i.file.length())}',
    );
  },
  'gzip_decompress_file': (i, prog) async {
    try {
      final bytes = arc.GZipDecoder().decodeBytes(
        await i.file.readAsBytes(),
        verify: true,
        maxOutputSize: _maxArchiveBytes,
      );
      prog(1);
      var name = baseName(i.file.path);
      if (name.toLowerCase().endsWith('.gz')) {
        name = name.substring(0, name.length - 3);
      }
      return await _outFile(i, name.isEmpty ? 'decompressed' : name, bytes);
    } catch (_) {
      throw const ToolError(
        'This is not a valid GZIP file, or it expands to over 250 MB.',
      );
    }
  },
  'extract_7z': (i, prog) async {
    // Pure-Dart 7z (sevenz.dart): Copy/LZMA/LZMA2, CRC-checked, same
    // caps and flattening as ZIP/TAR extraction. Encrypted or
    // BCJ/Delta/PPMd archives get a plain-language ToolError there.
    final raw = await i.file.readAsBytes();
    final archive = SevenZArchive.parse(
      raw,
      maxEntries: _maxArchiveEntries,
      maxTotalBytes: _maxArchiveBytes,
    );
    final entries = archive.entries
        .where((e) => !e.isDirectory && !e.isAnti)
        .toList();
    if (entries.isEmpty) {
      throw const ToolError('This archive is empty: it contains no files.');
    }
    final files = <File>[];
    final lines = <String>[];
    final usedNames = <String>{};
    final failures = <String>[];
    var skippedLinks = 0;
    for (var n = 0; n < entries.length; n++) {
      final entry = entries[n];
      if (entry.isSymlink) {
        skippedLinks++;
      } else {
        // Guard against path traversal in crafted archives (flatten,
        // exactly like _extractArchive).
        var safe = entry.name
            .replaceAll('\\', '/')
            .split('/')
            .where((part) => part.isNotEmpty && part != '..' && part != '.')
            .join('_');
        if (safe.isNotEmpty) {
          safe = _uniqueName(_capName(safe), usedNames);
          try {
            final content = archive.extract(entry);
            files.add(await writeOut(i.outDir, safe, content));
            lines.add('$safe \u2014 ${fmtBytes(content.length)}');
          } on ToolError {
            failures.add(entry.name);
          }
        }
      }
      prog((n + 1) / entries.length);
    }
    if (failures.isNotEmpty) {
      throw ToolError(
        'This archive is damaged: ${failures.length} file(s) failed their integrity check (${failures.take(5).join(', ')}). '
        '${files.length} good file(s) were extracted; do not trust the rest.',
      );
    }
    if (files.isEmpty) {
      throw const ToolError('This archive contains no extractable files.');
    }
    return ToolResult(
      files: files,
      file: files.first,
      text: lines.join('\n'),
      note:
          'Extracted ${files.length} file(s).'
          '${skippedLinks > 0 ? ' $skippedLinks link(s) were skipped for safety.' : ''}',
    );
  },
  'password_protected_zip': (i, prog) async {
    final password = i.field('password');
    if (password.isEmpty) {
      throw const ToolError('Type the password to set first.');
    }
    if (i.files.isEmpty) throw const ToolError('Pick files to zip.');
    final bytes = arc.ZipEncoder(password: password)
        .encode(await _archiveOf(i.files));
    prog(1);
    return await _outFile(
      i,
      'protected.zip',
      bytes,
      note: 'AES-encrypted ZIP. Some older unzip apps cannot open AES ZIPs; this app can.',
    );
  },
  'split_file': (i, prog) async {
    final sizeMb = _num(i, 'size', 10);
    if (sizeMb <= 0) {
      throw const ToolError('Chunk size must be above 0 MB.');
    }
    final chunk = math.max(1024, (sizeMb * 1024 * 1024).round());
    final bytes = await i.file.readAsBytes();
    if (bytes.length <= chunk) {
      throw const ToolError(
        'This file is already smaller than one chunk. Pick a smaller chunk size.',
      );
    }
    final partCount = (bytes.length / chunk).ceil();
    if (partCount > 10000) {
      throw ToolError(
        'That chunk size would make $partCount parts. Pick a bigger chunk size (10000 parts max).',
      );
    }
    final pad = math.max(3, '$partCount'.length);
    final files = <File>[];
    var part = 1;
    for (var at = 0; at < bytes.length; at += chunk) {
      final end = math.min(bytes.length, at + chunk);
      files.add(
        await writeOut(
          i.outDir,
          '${baseName(i.file.path)}.${part.toString().padLeft(pad, '0')}',
          bytes.sublist(at, end),
        ),
      );
      part++;
      prog(end / bytes.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      note:
          'Split into ${files.length} parts. Join them back with Join files, in order.',
    );
  },
  'join_files': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick the parts in order.');
    }
    int naturalCompare(String a, String b) {
      final ra = RegExp(r'\d+|\D+')
          .allMatches(a)
          .map((m) => m.group(0)!)
          .toList();
      final rb = RegExp(r'\d+|\D+')
          .allMatches(b)
          .map((m) => m.group(0)!)
          .toList();
      for (var k = 0; k < math.min(ra.length, rb.length); k++) {
        final na = int.tryParse(ra[k]), nb = int.tryParse(rb[k]);
        final c = (na != null && nb != null)
            ? na.compareTo(nb)
            : ra[k].toLowerCase().compareTo(rb[k].toLowerCase());
        if (c != 0) return c;
      }
      return ra.length.compareTo(rb.length);
    }

    final sorted = [...i.files]
      ..sort((a, b) => naturalCompare(baseName(a.path), baseName(b.path)));
    // If every part ends in a number, the sequence must be complete.
    final numbers = <int>[];
    for (final f in sorted) {
      final m = RegExp(r'(\d+)(?:\.[^.]+)?$').firstMatch(baseName(f.path));
      if (m != null) numbers.add(int.parse(m.group(1)!));
    }
    if (numbers.length == sorted.length && numbers.isNotEmpty) {
      final present = numbers.toSet();
      if (present.length != numbers.length) {
        throw const ToolError(
          'Two parts have the same part number. Remove the duplicate before joining.',
        );
      }
      final lo = present.reduce(math.min), hi = present.reduce(math.max);
      final missing = [
        for (var n = lo; n <= hi; n++)
          if (!present.contains(n)) n,
      ];
      if (missing.isNotEmpty) {
        throw ToolError(
          'Part(s) ${missing.join(', ')} are missing, so the joined file would be corrupt. Nothing was joined.',
        );
      }
    }
    final builder = BytesBuilder();
    for (var n = 0; n < sorted.length; n++) {
      builder.add(await sorted[n].readAsBytes());
      prog((n + 1) / sorted.length);
    }
    var name = baseName(sorted.first.path);
    name = name.replaceAll(RegExp(r'\.\d+$'), '');
    return await _outFile(
      i,
      name.isEmpty ? 'joined' : name,
      builder.toBytes(),
      note:
          'Joined ${sorted.length} parts in numeric name order (part2 before part10).',
    );
  },
  'file_hash_calculator': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    prog(1);
    return ToolResult(
      text:
          'File: ${baseName(i.file.path)} (${fmtBytes(bytes.length)})\n'
          'MD5: ${crypto.md5.convert(bytes)}\n'
          'SHA-1: ${crypto.sha1.convert(bytes)}\n'
          'SHA-256: ${crypto.sha256.convert(bytes)}\n'
          'SHA-512: ${crypto.sha512.convert(bytes)}',
    );
  },
  'verify_file_checksum': (i, prog) async {
    final expected = i
        .field('expected')
        .replaceAll(RegExp(r'\s'), '')
        .toLowerCase();
    if (expected.isEmpty) {
      throw const ToolError('Paste the expected hash first.');
    }
    final bytes = await i.file.readAsBytes();
    final actual = switch (expected.length) {
      32 => crypto.md5.convert(bytes).toString(),
      40 => crypto.sha1.convert(bytes).toString(),
      64 => crypto.sha256.convert(bytes).toString(),
      128 => crypto.sha512.convert(bytes).toString(),
      _ => throw const ToolError(
        'That hash length is not MD5, SHA-1, SHA-256 or SHA-512.',
      ),
    };
    prog(1);
    final match = actual == expected;
    return ToolResult(
      text: match
          ? 'Match. The file is exactly as expected.\n$actual'
          : 'No match. The file is different or damaged.\n'
                'Expected: $expected\nActual:   $actual',
      bigNumber: match ? 'Match' : 'No match',
      bigLabel: 'checksum',
    );
  },
  'compare_two_files': (i, prog) async {
    if (i.files.length < 2) throw const ToolError('Pick two files.');
    final a = await i.files[0].readAsBytes();
    final b = await i.files[1].readAsBytes();
    prog(1);
    if (a.length == b.length &&
        crypto.sha256.convert(a) == crypto.sha256.convert(b)) {
      return const ToolResult(
        text: 'The two files are identical, byte for byte.',
        bigNumber: 'Identical',
        bigLabel: 'comparison',
      );
    }
    var firstDiff = -1;
    final limit = math.min(a.length, b.length);
    for (var n = 0; n < limit; n++) {
      if (a[n] != b[n]) {
        firstDiff = n;
        break;
      }
    }
    return ToolResult(
      text:
          'The files are different.\n'
          '${baseName(i.files[0].path)}: ${fmtBytes(a.length)}\n'
          '${baseName(i.files[1].path)}: ${fmtBytes(b.length)}\n'
          '${firstDiff >= 0 ? 'First difference at byte $firstDiff.' : 'One file is the start of the other; sizes differ.'}',
      bigNumber: 'Different',
      bigLabel: 'comparison',
    );
  },
  'find_duplicate_files': (i, prog) => _findDuplicates(i, prog),
  'batch_rename_files': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick files first.');
    final pattern = i.field('pattern').isEmpty
        ? '{name}-{n}'
        : i.field('pattern');
    final files = <File>[];
    final usedNames = <String>{};
    for (var n = 0; n < i.files.length; n++) {
      final f = i.files[n];
      final ext = _ext(f.path);
      var name = pattern
          .replaceAll('{name}', stemOf(f.path))
          .replaceAll('{n}', '${n + 1}');
      if (ext.isNotEmpty && !name.toLowerCase().endsWith('.$ext')) {
        name = '$name.$ext';
      }
      name = name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
      if (name.isEmpty || name.startsWith('.')) name = 'file-$name';
      name = _uniqueName(_capName(name), usedNames);
      files.add(await writeOut(i.outDir, name, await f.readAsBytes()));
      prog((n + 1) / i.files.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      text: files.map((f) => baseName(f.path)).join('\n'),
      note: 'Renamed copies saved; originals are untouched.',
    );
  },
  'file_type_detector': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final type = _magicType(bytes);
    prog(1);
    return ToolResult(
      text:
          '${baseName(i.file.path)}\n'
          'Real type: $type\n'
          'Extension says: .${_ext(i.file.path)}\n'
          'Size: ${fmtBytes(bytes.length)}',
      bigNumber: type,
      bigLabel: 'detected from file contents',
    );
  },
  'change_file_extension_rename_only': (i, prog) async {
    var ext = i.field('ext').replaceAll('.', '').trim();
    ext = ext.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    if (ext.isEmpty) throw const ToolError('Type the new extension.');
    final bytes = await i.file.readAsBytes();
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.$ext',
      bytes,
      note: 'Renamed only. The contents are unchanged, so this does not convert the file.',
    );
  },
  'text_encoding_converter': (i, prog) async {
    String text;
    if (i.files.isNotEmpty) {
      text = _decodeText(
        await i.file.readAsBytes(),
        i.field('from', 'utf8').toLowerCase(),
      );
    } else {
      text = i.text;
    }
    if (text.isEmpty) {
      throw const ToolError('Pick a text file or type text first.');
    }
    const supported = {
      'utf8',
      'utf-8',
      'latin1',
      'iso-8859-1',
      'ascii',
      'utf16le',
      'utf-16le',
      'utf16be',
      'utf-16be',
    };
    final from = i.field('from', 'utf8').toLowerCase();
    final to = i.field('to', 'utf8').toLowerCase();
    if (!supported.contains(from) || !supported.contains(to)) {
      throw const ToolError(
        'Supported encodings: utf8, latin1, ascii, utf16le, utf16be.',
      );
    }
    final bytes = _encodeText(text, to);
    final lossy =
        (to == 'latin1' || to == 'iso-8859-1') && _hasNonLatin1(text) ||
        to == 'ascii' && text.runes.any((r) => r >= 128);
    prog(1);
    return await _outFile(
      i,
      'converted.txt',
      bytes,
      text: text,
      note:
          'Saved as ${to.toUpperCase()}.'
          '${lossy ? ' Characters that ${to.toUpperCase()} cannot hold were replaced with ?.' : ''}'
          '${from.startsWith('utf8') || from == 'utf-8' ? ' If the source was not really UTF-8, some characters may already be wrong.' : ''}',
    );
  },
  'line_ending_converter': (i, prog) async {
    var text = i.files.isNotEmpty
        ? utf8.decode(await i.file.readAsBytes(), allowMalformed: true)
        : i.text;
    if (text.isEmpty) {
      throw const ToolError('Pick a text file or type text first.');
    }
    final style = (i.field('style').isEmpty ? i.choice : i.field('style'))
        .toUpperCase();
    final eol = switch (style) {
      'CRLF' => '\r\n',
      'CR' => '\r',
      'LF' || '' => '\n',
      _ => throw const ToolError('Line ending style must be LF, CRLF or CR.'),
    };
    text = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\n', eol);
    prog(1);
    return await _outFile(
      i,
      'converted.txt',
      utf8.encode(text),
      note: 'Line endings are now ${style.isEmpty ? 'LF' : style}.',
    );
  },
  'hex_viewer': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final shown = math.min(bytes.length, 64 * 1024);
    final buf = StringBuffer();
    for (var at = 0; at < shown; at += 16) {
      final row = bytes.sublist(at, math.min(shown, at + 16));
      buf.writeln(
        '${at.toRadixString(16).padLeft(8, '0')}  '
        '${row.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ').padRight(47)}  '
        '${row.map((b) => b >= 32 && b < 127 ? String.fromCharCode(b) : '.').join()}',
      );
    }
    prog(1);
    return ToolResult(
      text: buf.toString().trimRight(),
      note: bytes.length > shown
          ? 'Showing the first 64 KB of ${fmtBytes(bytes.length)}.'
          : '${fmtBytes(bytes.length)} total.',
    );
  },
  'file_metadata_viewer': (i, prog) async {
    final stat = await i.file.stat();
    final bytes = await i.file.readAsBytes();
    prog(1);
    return ToolResult(
      text:
          'Name: ${baseName(i.file.path)}\n'
          'Type: ${_magicType(bytes)}\n'
          'Size: ${fmtBytes(stat.size)} (${stat.size} bytes)\n'
          'Modified: ${stat.modified}\n'
          'SHA-256: ${crypto.sha256.convert(bytes)}',
    );
  },
  'secure_delete_app_files': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick files to delete.');
    var deleted = 0;
    final failures = <String>[];
    for (var n = 0; n < i.files.length; n++) {
      final f = i.files[n];
      RandomAccessFile? raf;
      try {
        final type = await FileSystemEntity.type(f.path, followLinks: false);
        if (type == FileSystemEntityType.link) {
          failures.add('${baseName(f.path)} (link, not followed)');
          continue;
        }
        if (type != FileSystemEntityType.file) {
          failures.add('${baseName(f.path)} (not a file)');
          continue;
        }
        final length = await f.length();
        raf = await f.open(mode: FileMode.write);
        final zeros = Uint8List(64 * 1024);
        var written = 0;
        while (written < length) {
          final take = math.min(zeros.length, length - written);
          await raf.writeFrom(zeros, 0, take);
          written += take;
        }
        await raf.flush();
        await raf.close();
        raf = null;
        await f.delete();
        deleted++;
      } catch (_) {
        failures.add(baseName(f.path));
      } finally {
        try {
          await raf?.close();
        } catch (_) {}
      }
      prog((n + 1) / i.files.length);
    }
    if (deleted == 0) {
      throw ToolError(
        'Nothing was deleted. Failed: ${failures.join(', ')}. Files may be outside the app folder or in use.',
      );
    }
    return ToolResult(
      text:
          'Overwritten with zeros and deleted $deleted file(s).'
          '${failures.isEmpty ? '' : '\nCould not delete: ${failures.join(', ')}'}',
      bigNumber: '$deleted',
      bigLabel: 'files deleted',
      note: 'On flash storage, overwriting cannot guarantee every old copy is gone, but the file is deleted and its contents were zeroed first.',
    );
  },
  'folder_size_analyzer': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick files first.');
    final rows = <(String, int)>[];
    var total = 0;
    for (var n = 0; n < i.files.length; n++) {
      final size = await i.files[n].length();
      rows.add((baseName(i.files[n].path), size));
      total += size;
      prog((n + 1) / i.files.length);
    }
    rows.sort((a, b) => b.$2.compareTo(a.$2));
    final byExt = <String, int>{};
    for (final (name, size) in rows) {
      byExt.update(
        _ext(name).isEmpty ? '(none)' : _ext(name),
        (v) => v + size,
        ifAbsent: () => size,
      );
    }
    final extRows = byExt.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ToolResult(
      text:
          'Total: ${fmtBytes(total)} in ${rows.length} file(s)\n\n'
          'Largest files:\n'
          '${rows.take(20).map((r) => '${fmtBytes(r.$2)}  ${r.$1}').join('\n')}\n\n'
          'By type:\n'
          '${extRows.map((e) => '.${e.key}: ${fmtBytes(e.value)}').join('\n')}',
      bigNumber: fmtBytes(total),
      bigLabel: 'total size',
    );
  },
};

String _decodeText(Uint8List bytes, String from) {
  final decoded = _decodeTextInner(bytes, from);
  return decoded.startsWith('\uFEFF') ? decoded.substring(1) : decoded;
}

String _decodeTextInner(Uint8List bytes, String from) {
  switch (from) {
    case 'latin1':
    case 'iso-8859-1':
      return latin1.decode(bytes);
    case 'ascii':
      return ascii.decode(bytes, allowInvalid: true);
    case 'utf16le':
    case 'utf-16le':
      return _utf16(bytes, littleEndian: true);
    case 'utf16be':
    case 'utf-16be':
      return _utf16(bytes, littleEndian: false);
    default:
      if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return _utf16(bytes.sublist(2), littleEndian: true);
      }
      if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return _utf16(bytes.sublist(2), littleEndian: false);
      }
      return utf8.decode(bytes, allowMalformed: true);
  }
}

String _utf16(Uint8List bytes, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(
      littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1],
    );
  }
  return String.fromCharCodes(units);
}

Uint8List _encodeText(String rawText, String to) {
  final text = rawText.startsWith('\uFEFF') ? rawText.substring(1) : rawText;
  switch (to) {
    case 'latin1':
    case 'iso-8859-1':
      return Uint8List.fromList(
        text.runes.map((r) => r <= 0xFF ? r : 0x3F).toList(),
      );
    case 'ascii':
      return Uint8List.fromList(
        text.runes.map((r) => r < 128 ? r : 0x3F).toList(),
      );
    case 'utf16le':
    case 'utf-16le':
      final out = BytesBuilder()..add([0xFF, 0xFE]);
      for (final u in text.codeUnits) {
        out.add([u & 0xFF, u >> 8]);
      }
      return out.toBytes();
    case 'utf16be':
    case 'utf-16be':
      final out = BytesBuilder()..add([0xFE, 0xFF]);
      for (final u in text.codeUnits) {
        out.add([u >> 8, u & 0xFF]);
      }
      return out.toBytes();
    default:
      return Uint8List.fromList(utf8.encode(text));
  }
}

// ---------------------------------------------------------------------------
// OCR & scanning tools (14)
// ---------------------------------------------------------------------------

Future<RecognizedText> _ocrFile(File f) async {
  final recognizer = TextRecognizer();
  try {
    return await recognizer.processImage(InputImage.fromFilePath(f.path));
  } catch (_) {
    throw const ToolError(
      'Text recognition is not available on this device, or the image could not be read.',
    );
  } finally {
    await recognizer.close().catchError((_) {});
  }
}

ToolHandler _ocrTool(String? note, {String Function(String text)? summarize}) {
  return (i, prog) async {
    final result = await _ocrFile(i.file);
    prog(1);
    if (result.text.trim().isEmpty) {
      return const ToolResult(
        text: '',
        note: 'No text found. Try a sharper, straighter photo with good light.',
      );
    }
    final summary = summarize?.call(result.text);
    final f = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-text.txt',
      utf8.encode(result.text),
    );
    return ToolResult(
      text: summary == null ? result.text : '$summary\n\n---\n${result.text}',
      file: f,
      note: note,
    );
  };
}

Map<String, ToolHandler> _ocrHandlers() => {
  'image_to_text_ocr': _ocrTool(null),
  'pdf_ocr': (i, prog) async {
    final doc = await _openPdf(i.file);
    if (doc.pages.length > 200) {
      await doc.dispose();
      throw const ToolError(
        'PDF OCR is limited to 200 pages. Split the PDF first.',
      );
    }
    final recognizer = TextRecognizer();
    try {
      final pages = <String>[];
      for (var n = 0; n < doc.pages.length; n++) {
        final image = await _renderPage(doc.pages[n], 200);
        final tmp = await writeOut(
          i.outDir,
          '.ocr-$n.jpg',
          _jpg(image, quality: 88),
        );
        try {
          final r = await recognizer.processImage(
            InputImage.fromFilePath(tmp.path),
          );
          pages.add('--- Page ${n + 1} ---\n${r.text}');
        } catch (_) {
          throw const ToolError(
            'Text recognition is not available on this device.',
          );
        } finally {
          await tmp.delete().catchError((_) => tmp);
        }
        prog((n + 1) / doc.pages.length);
      }
      final text = pages.join('\n\n');
      final f = await writeOut(
        i.outDir,
        '${stemOf(i.file.path)}-ocr.txt',
        utf8.encode(text),
      );
      return ToolResult(text: text, file: f);
    } finally {
      await recognizer.close().catchError((_) {});
      await doc.dispose();
    }
  },
  'document_scanner': (i, prog) async {
    var image = await _loadImage(i.file);
    image = _scanEnhance(image);
    final cleaned = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-scan.jpg',
      _jpg(image, quality: 90),
    );
    prog(0.5);
    final result = await _ocrFile(cleaned);
    final pdfBytes = await _imagesPdf([image], prog);
    final pdfFile = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-scan.pdf',
      pdfBytes,
    );
    return ToolResult(
      text: result.text,
      file: pdfFile,
      files: [pdfFile, cleaned],
      imageBytes: _jpg(image, quality: 85),
      note: 'Cleaned scan saved as PDF and JPG, with the text read from it. Pick a photo taken straight-on for best results.',
    );
  },
  'receipt_scanner': _ocrTool(
    'Check the total against the photo.',
    summarize: (text) {
      final lines = text.split('\n');
      final interesting = lines.where(
        (l) => RegExp(
          r'total|amount|balance|due|tax|vat|date',
          caseSensitive: false,
        ).hasMatch(l),
      );
      final amounts = RegExp(r'[$€£₹]?\s?\d+[.,]\d{2}')
          .allMatches(text)
          .map((m) => m.group(0)!);
      return 'Receipt summary:\n'
          '${interesting.isEmpty ? '(no total line found)' : interesting.join('\n')}\n'
          'Amounts seen: ${amounts.join(', ')}';
    },
  ),
  'business_card_scanner': _ocrTool(
    null,
    summarize: (text) {
      final email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+')
          .firstMatch(text)
          ?.group(0);
      final phone = RegExp(r'\+?[\d][\d\s\-()]{6,}\d')
          .firstMatch(text)
          ?.group(0);
      final website = RegExp(r'(www\.[\w.-]+|[\w-]+\.(com|net|org|io|co))')
          .firstMatch(text)
          ?.group(0);
      final name = text
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
      return 'Contact:\nName: $name\n'
          'Email: ${email ?? 'not found'}\n'
          'Phone: ${phone ?? 'not found'}\n'
          'Website: ${website ?? 'not found'}';
    },
  ),
  'table_image_to_csv_ocr': (i, prog) async {
    final result = await _ocrFile(i.file);
    // Group elements into rows by vertical overlap, columns by x gaps.
    final elements = <TextElement>[
      for (final b in result.blocks)
        for (final l in b.lines) ...l.elements,
    ]..sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));
    if (elements.isEmpty) {
      throw const ToolError('No table text found in this image.');
    }
    final rows = <List<TextElement>>[];
    for (final e in elements) {
      final row = rows.lastOrNull;
      if (row != null &&
          (e.boundingBox.top - row.first.boundingBox.top).abs() <
              row.first.boundingBox.height * 0.6) {
        row.add(e);
      } else {
        rows.add([e]);
      }
    }
    final csvRows = <List<String>>[];
    for (final row in rows) {
      row.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
      // Merge elements that are close together into one cell.
      final cells = <String>[];
      TextElement? prev;
      for (final e in row) {
        if (prev != null &&
            e.boundingBox.left - prev.boundingBox.right <
                prev.boundingBox.height * 1.2) {
          cells[cells.length - 1] = '${cells.last} ${e.text}';
        } else {
          cells.add(e.text);
        }
        prev = e;
      }
      csvRows.add(cells);
    }
    final csvText = csvpkg.Csv().encode(_csvSafeRows(csvRows));
    prog(1);
    final f = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}-table.csv',
      utf8.encode(csvText),
    );
    return ToolResult(
      text: csvText,
      file: f,
      note: 'Rows and columns guessed from text positions. Check merged or split cells.',
    );
  },
  'batch_ocr': (i, prog) async {
    if (i.files.isEmpty) throw const ToolError('Pick images first.');
    final recognizer = TextRecognizer();
    try {
      final parts = <String>[];
      final files = <File>[];
      final usedNames = <String>{};
      var failed = 0;
      for (var n = 0; n < i.files.length; n++) {
        try {
          final r = await recognizer.processImage(
            InputImage.fromFilePath(i.files[n].path),
          );
          parts.add('--- ${baseName(i.files[n].path)} ---\n${r.text}');
          files.add(
            await writeOut(
              i.outDir,
              _uniqueName('${stemOf(i.files[n].path)}-text.txt', usedNames),
              utf8.encode(r.text),
            ),
          );
        } catch (_) {
          failed++;
          parts.add('--- ${baseName(i.files[n].path)} ---\n(could not read)');
        }
        prog((n + 1) / i.files.length);
      }
      if (files.isEmpty) {
        throw const ToolError(
          'Text recognition failed on every image. It may not be available on this device.',
        );
      }
      return ToolResult(
        text: parts.join('\n\n'),
        files: files,
        file: files.firstOrNull,
        note: failed > 0
            ? '$failed of ${i.files.length} image(s) could not be read.'
            : null,
      );
    } finally {
      await recognizer.close().catchError((_) {});
    }
  },
  'scan_enhance_deskew': (i, prog) async {
    var image = await _loadImage(i.file);
    final deg = _num(i, 'degrees');
    if (deg != 0) image = img.copyRotate(image, angle: deg);
    image = _scanEnhance(image);
    final bytes = _jpg(image, quality: 92);
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}-enhanced.jpg',
      bytes,
      imageBytes: bytes,
      note:
          'Grayscale, contrast and sharpening applied${deg != 0 ? ', rotated $deg degrees' : ''}.',
    );
  },
  'whiteboard_scanner': _ocrTool(
    'Whiteboard handwriting and diagrams may not read perfectly.',
  ),
  'book_page_scanner': _ocrTool(null),
  'handwriting_ocr': _ocrTool(
    'Handwriting is read best when it is neat and print-like. Cursive may come out wrong.',
  ),
  'translate_scanned_text_language_pack': (i, prog) async {
    final result = await _ocrFile(i.file);
    prog(1);
    final lang = i.field('language').isEmpty
        ? 'your language'
        : i.field('language');
    return ToolResult(
      text: result.text,
      note:
          'Text read from the image. Offline translation to $lang needs the language pack, which is not in this build yet, so the text above is untranslated.',
    );
  },
  'ocr_language_manager': (i, prog) async {
    prog(1);
    return const ToolResult(
      text:
          'Installed: Latin script (English and most European languages)\n\n'
          'Available in the language pack: Chinese, Devanagari, Japanese, Korean.\n'
          'The pack is not in this build yet; Latin OCR works fully offline now.',
    );
  },
  'extract_text_from_screenshot': _ocrTool(null),
};

// ---------------------------------------------------------------------------
// Office & documents tools (20) — DOCX/XLSX/PPTX/ODT/EPUB are zip + XML
// ---------------------------------------------------------------------------

arc.Archive _unzip(Uint8List bytes, String what) {
  final arc.Archive archive;
  try {
    archive = arc.ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (_) {
    throw ToolError('Could not open this $what file. It may be damaged.');
  }
  _checkArchiveCaps(archive, compressedSize: bytes.length);
  return archive;
}

xmlpkg.XmlDocument _parseXml(String text, String what) {
  try {
    return xmlpkg.XmlDocument.parse(text);
  } catch (_) {
    throw ToolError('This $what file is damaged (its XML cannot be read).');
  }
}

String? _zipText(arc.Archive archive, String name) {
  final f = archive.findFile(name);
  if (f == null) return null;
  return utf8.decode(f.content as List<int>, allowMalformed: true);
}

/// Neutralise spreadsheet formula injection in exported CSV cells.
List<List<String>> _csvSafeRows(List<List<String>> rows) => [
  for (final row in rows)
    [
      for (final cell in row)
        RegExp(r'^[=+\-@\t\r]').hasMatch(cell) ? "'$cell" : cell,
    ],
];

String _xmlEscape(String s) =>
    String.fromCharCodes(
          s.runes.where(
            (r) =>
                r == 9 ||
                r == 10 ||
                r == 13 ||
                (r >= 32 && r != 0xFFFE && r != 0xFFFF),
          ),
        )
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');

/// Paragraphs of a DOCX: (style, text) where style is heading level or ''.
List<(String, String)> _docxParagraphs(Uint8List bytes) {
  final archive = _unzip(bytes, 'Word');
  final docXml = _zipText(archive, 'word/document.xml');
  if (docXml == null) {
    throw const ToolError('This is not a Word (.docx) file.');
  }
  final doc = _parseXml(docXml, 'Word');
  final out = <(String, String)>[];
  for (final p in doc.findAllElements('w:p')) {
    var inTable = false;
    xmlpkg.XmlNode? node = p.parent;
    while (node != null) {
      if (node is xmlpkg.XmlElement && node.name.local == 'tbl') {
        inTable = true;
        break;
      }
      node = node.parent;
    }
    if (inTable) continue; // table rows are appended once, below
    final style = p
        .findAllElements('w:pStyle')
        .firstOrNull
        ?.getAttribute('w:val');
    final text = p.findAllElements('w:t').map((t) => t.innerText).join();
    final tabs = p.findAllElements('w:tab').length;
    out.add((style ?? '', '${'\t' * tabs}$text'));
  }
  // Tables: append rows as tab-separated lines.
  for (final tbl in doc.findAllElements('w:tbl')) {
    for (final tr in tbl.findElements('w:tr')) {
      final cells = tr
          .findElements('w:tc')
          .map(
            (tc) => tc.findAllElements('w:t').map((t) => t.innerText).join(' '),
          )
          .join('\t');
      out.add(('', cells));
    }
  }
  return out;
}

String _docxToPlainText(Uint8List bytes) =>
    _docxParagraphs(bytes).map((p) => p.$2).join('\n');

String _paragraphsToMarkdown(List<(String, String)> paras) {
  return paras
      .map((p) {
        final style = p.$1.toLowerCase();
        if (style.contains('heading1') || style == 'title') return '# ${p.$2}';
        if (style.contains('heading2')) return '## ${p.$2}';
        if (style.contains('heading')) return '### ${p.$2}';
        if (style.contains('list')) return '- ${p.$2}';
        return p.$2;
      })
      .join('\n\n');
}

Uint8List _makeDocx(String markdownOrText, {bool markdown = false}) {
  final paras = StringBuffer();
  for (final raw in markdownOrText.split('\n')) {
    final line = raw.trimRight();
    var style = '';
    var text = line;
    if (markdown) {
      if (line.startsWith('## ')) {
        style = 'Heading2';
        text = line.substring(3);
      } else if (line.startsWith('# ')) {
        style = 'Heading1';
        text = line.substring(2);
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        style = 'ListParagraph';
        text = line.substring(2);
      }
      text = text
          .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m.group(1)!)
          .replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => m.group(1)!)
          .replaceAllMapped(RegExp(r'`(.+?)`'), (m) => m.group(1)!);
    }
    paras.write('<w:p>');
    if (style.isNotEmpty) {
      paras.write('<w:pPr><w:pStyle w:val="$style"/></w:pPr>');
    }
    if (text.isNotEmpty) {
      paras.write(
        '<w:r><w:t xml:space="preserve">${_xmlEscape(text)}</w:t></w:r>',
      );
    }
    paras.write('</w:p>');
  }
  return _docxPackage(paras.toString());
}

Uint8List _docxPackage(String bodyXml) {
  final archive = arc.Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(arc.ArchiveFile(name, bytes.length, bytes));
  }

  add(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
        '</Types>',
  );
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
  );
  add(
    'word/document.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$bodyXml'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>'
        '</w:body></w:document>',
  );
  add(
    'word/styles.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
        '<w:pPr><w:spacing w:before="480" w:after="240"/></w:pPr>'
        '<w:rPr><w:b/><w:sz w:val="40"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/>'
        '<w:pPr><w:spacing w:before="360" w:after="180"/></w:pPr>'
        '<w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/>'
        '<w:pPr><w:ind w:left="720"/></w:pPr></w:style>'
        '</w:styles>',
  );
  return Uint8List.fromList(arc.ZipEncoder().encode(archive));
}

/// Hand-written XLSX reader/writer (zip + XML), replacing the `excel`
/// package, which pinned archive ^3 and blocked pdfrx 3. Reads shared
/// strings, inline strings, numbers, booleans, cached formula results and
/// date/time-styled numbers; writes a minimal valid workbook with inline
/// strings and real numbers.

String? _xmlAttr(xmlpkg.XmlElement e, String local) {
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

Iterable<xmlpkg.XmlElement> _xmlLocal(xmlpkg.XmlNode node, String local) => node
    .descendants
    .whereType<xmlpkg.XmlElement>()
    .where((e) => e.name.local == local);

/// Text of an si/is rich-text element: join its t runs, skipping
/// phonetic (rPh) annotations.
String _richText(xmlpkg.XmlElement e) {
  final buf = StringBuffer();
  for (final t in _xmlLocal(e, 't')) {
    var inPhonetic = false;
    xmlpkg.XmlNode? node = t.parent;
    while (node != null && node != e) {
      if (node is xmlpkg.XmlElement && node.name.local == 'rPh') {
        inPhonetic = true;
        break;
      }
      node = node.parent;
    }
    if (!inPhonetic) buf.write(t.innerText);
  }
  return buf.toString();
}

xmlpkg.XmlDocument _parseXmlPart(String text) {
  try {
    return xmlpkg.XmlDocument.parse(text);
  } catch (_) {
    throw const ToolError('This is not an Excel (.xlsx) file.');
  }
}

/// All sheets of an XLSX file, in workbook order: (sheet name, rows).
/// Rows are padded with '' to a common width; trailing empty rows drop.
List<(String, List<List<String>>)> _xlsxSheets(Uint8List bytes) {
  final archive = _unzip(bytes, 'Excel');
  final workbookXml = _zipText(archive, 'xl/workbook.xml');
  if (workbookXml == null) {
    throw const ToolError('This is not an Excel (.xlsx) file.');
  }
  final workbook = _parseXmlPart(workbookXml);

  // Relationship id -> part path, from xl/_rels/workbook.xml.rels.
  final relTargets = <String, String>{};
  final relsXml = _zipText(archive, 'xl/_rels/workbook.xml.rels');
  if (relsXml != null) {
    for (final rel in _xmlLocal(_parseXmlPart(relsXml), 'Relationship')) {
      final id = _xmlAttr(rel, 'Id');
      final target = _xmlAttr(rel, 'Target');
      if (id == null || target == null) continue;
      var path = target.replaceAll('\\', '/');
      if (path.startsWith('/')) path = path.substring(1);
      if (!path.startsWith('xl/')) path = 'xl/$path';
      // Resolve any ../ segments.
      final parts = <String>[];
      for (final seg in path.split('/')) {
        if (seg == '..') {
          if (parts.isNotEmpty) parts.removeLast();
        } else if (seg.isNotEmpty && seg != '.') {
          parts.add(seg);
        }
      }
      relTargets[id] = parts.join('/');
    }
  }

  // Shared strings table (t="s" cells index into it).
  final sharedStrings = <String>[];
  final sharedXml = _zipText(archive, 'xl/sharedStrings.xml');
  if (sharedXml != null) {
    for (final si in _xmlLocal(_parseXmlPart(sharedXml), 'si')) {
      sharedStrings.add(_richText(si));
    }
  }

  // Number-format id per cell style, so date/time cells read as dates
  // instead of raw Excel serial numbers.
  final styleNumFmtIds = <int>[];
  final customNumFmts = <int, String>{};
  final stylesXml = _zipText(archive, 'xl/styles.xml');
  if (stylesXml != null) {
    final styles = _parseXmlPart(stylesXml);
    for (final fmt in _xmlLocal(styles, 'numFmt')) {
      final id = int.tryParse(_xmlAttr(fmt, 'numFmtId') ?? '');
      final code = _xmlAttr(fmt, 'formatCode');
      if (id != null && code != null) customNumFmts[id] = code;
    }
    for (final xfs in _xmlLocal(styles, 'cellXfs')) {
      for (final xf in xfs.children.whereType<xmlpkg.XmlElement>()) {
        styleNumFmtIds.add(int.tryParse(_xmlAttr(xf, 'numFmtId') ?? '') ?? 0);
      }
    }
  }

  final sheetEls = _xmlLocal(workbook, 'sheet').toList();
  if (sheetEls.isEmpty) {
    throw const ToolError('This spreadsheet has no sheets.');
  }
  final out = <(String, List<List<String>>)>[];
  for (var n = 0; n < sheetEls.length; n++) {
    final name = _xmlAttr(sheetEls[n], 'name') ?? 'Sheet${n + 1}';
    final relId = _xmlAttr(sheetEls[n], 'id');
    var path = relId == null ? null : relTargets[relId];
    path ??= 'xl/worksheets/sheet${n + 1}.xml';
    var sheetXml = _zipText(archive, path);
    if (sheetXml == null && sheetEls.length == 1) {
      // Last resort: the only worksheet part in the package.
      final candidates = archive.files
          .map((f) => f.name)
          .where((f) => f.startsWith('xl/worksheets/') && f.endsWith('.xml'))
          .toList();
      if (candidates.length == 1) {
        sheetXml = _zipText(archive, candidates.single);
      }
    }
    if (sheetXml == null) {
      throw const ToolError('This is not an Excel (.xlsx) file.');
    }
    out.add((
      name,
      _xlsxSheetRows(sheetXml, sharedStrings, styleNumFmtIds, customNumFmts),
    ));
  }
  return out;
}

List<List<String>> _xlsxSheetRows(
  String sheetXml,
  List<String> sharedStrings,
  List<int> styleNumFmtIds,
  Map<int, String> customNumFmts,
) {
  final doc = _parseXmlPart(sheetXml);
  final cells = <(int, int), String>{};
  var maxRow = -1;
  var maxCol = -1;
  var nextRow = 0;
  for (final rowEl in _xmlLocal(doc, 'row')) {
    final rowIndex =
        (int.tryParse(_xmlAttr(rowEl, 'r') ?? '') ?? (nextRow + 1)) - 1;
    nextRow = rowIndex + 1;
    if (rowIndex < 0) continue;
    if (rowIndex > 200000) {
      throw const ToolError('This spreadsheet is too large to read safely.');
    }
    var nextCol = 0;
    for (final cell in rowEl.children.whereType<xmlpkg.XmlElement>().where(
      (e) => e.name.local == 'c',
    )) {
      final ref = _xmlAttr(cell, 'r') ?? '';
      final letters = RegExp(r'^[A-Za-z]+').firstMatch(ref)?.group(0);
      var col = nextCol;
      if (letters != null) {
        col = 0;
        for (final unit in letters.toUpperCase().codeUnits) {
          col = col * 26 + (unit - 64);
        }
        col -= 1;
      }
      nextCol = col + 1;
      if (col < 0) continue;
      if (col > 1000 || cells.length > 2000000) {
        throw const ToolError('This spreadsheet is too large to read safely.');
      }
      final value = _xlsxCellValue(
        cell,
        sharedStrings,
        styleNumFmtIds,
        customNumFmts,
      );
      cells[(rowIndex, col)] = value;
      if (rowIndex > maxRow) maxRow = rowIndex;
      if (col > maxCol) maxCol = col;
    }
  }
  if (maxRow < 0 || maxCol < 0) return [];
  if ((maxRow + 1) * (maxCol + 1) > 5000000) {
    throw const ToolError(
      'This spreadsheet spans too many cells to read safely (sparse sheet).',
    );
  }
  final rows = [
    for (var r = 0; r <= maxRow; r++)
      [for (var c = 0; c <= maxCol; c++) cells[(r, c)] ?? ''],
  ];
  while (rows.isNotEmpty && rows.last.every((v) => v.isEmpty)) {
    rows.removeLast();
  }
  return rows;
}

String _xlsxCellValue(
  xmlpkg.XmlElement cell,
  List<String> sharedStrings,
  List<int> styleNumFmtIds,
  Map<int, String> customNumFmts,
) {
  final type = _xmlAttr(cell, 't');
  String? vText;
  String? inlineText;
  String? formulaText;
  for (final child in cell.children.whereType<xmlpkg.XmlElement>()) {
    switch (child.name.local) {
      case 'v':
        vText = child.innerText;
      case 'is':
        inlineText = _richText(child);
      case 'f':
        formulaText = child.innerText;
    }
  }
  switch (type) {
    case 's':
      final index = int.tryParse((vText ?? '').trim());
      if (index == null || index < 0 || index >= sharedStrings.length) {
        return '';
      }
      return sharedStrings[index];
    case 'inlineStr':
      return inlineText ?? '';
    case 'str': // cached formula string result
    case 'e': // error code such as #DIV/0!
      return vText ?? formulaText ?? '';
    case 'b':
      final v = (vText ?? '').trim().toLowerCase();
      return (v == '1' || v == 'true') ? 'true' : 'false';
    default:
      if (vText == null || vText.trim().isEmpty) {
        // Formula with no cached result: show the formula, as before.
        return formulaText ?? inlineText ?? '';
      }
      final raw = vText.trim();
      final number = num.tryParse(raw);
      if (number == null) return raw;
      final styled = _xlsxDateValue(
        cell,
        number.toDouble(),
        styleNumFmtIds,
        customNumFmts,
      );
      if (styled != null) return styled;
      if (number is double &&
          number.isFinite &&
          number == number.roundToDouble() &&
          number.abs() < 1e15) {
        return '${number.toInt()}';
      }
      return raw;
  }
}

/// If the cell's style is a date/time number format, format the Excel
/// serial value as a date (or time); otherwise null.
String? _xlsxDateValue(
  xmlpkg.XmlElement cell,
  double serial,
  List<int> styleNumFmtIds,
  Map<int, String> customNumFmts,
) {
  final styleIndex = int.tryParse(_xmlAttr(cell, 's') ?? '');
  if (styleIndex == null ||
      styleIndex < 0 ||
      styleIndex >= styleNumFmtIds.length) {
    return null;
  }
  final fmtId = styleNumFmtIds[styleIndex];
  const dateIds = {
    14,
    15,
    16,
    17,
    22,
    27,
    28,
    29,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    50,
    57,
  };
  const timeIds = {18, 19, 20, 21, 45, 46, 47};
  var isDate = dateIds.contains(fmtId);
  var isTime = timeIds.contains(fmtId);
  if (!isDate && !isTime) {
    final code = customNumFmts[fmtId];
    if (code == null) return null;
    // Strip quoted literals and [bracketed] sections before sniffing.
    final cleaned = code
        .replaceAll(RegExp(r'"[^"]*"'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .toLowerCase();
    isDate = cleaned.contains('yy') || cleaned.contains('dd');
    isTime =
        cleaned.contains('h:') ||
        cleaned.contains(':mm') ||
        cleaned.contains(':ss');
    if (!isDate && !isTime) return null;
  }
  // Excel serial day 1 is 1900-01-01, with a fictitious 1900-02-29;
  // the 1899-12-30 base absorbs that for dates after February 1900.
  final moment = DateTime.utc(
    1899,
    12,
    30,
  ).add(Duration(microseconds: (serial * 86400 * 1000000).round()));
  if (isTime && !isDate) return '${moment.hour}:${moment.minute}';
  return '${moment.year}-${moment.month}-${moment.day}';
}

String _xlsxColumnName(int col) {
  var name = '';
  var n = col + 1;
  while (n > 0) {
    final rem = (n - 1) % 26;
    name = String.fromCharCode(65 + rem) + name;
    n = (n - 1) ~/ 26;
  }
  return name;
}

/// Minimal valid XLSX: one sheet ("Sheet1"), numbers stored as numbers,
/// everything else as inline strings.
Uint8List _makeXlsx(
  List<List<String>> rows, {
  void Function(double)? onProgress,
}) {
  if (rows.length > 200000 || rows.fold(0, (a, r) => a + r.length) > 2000000) {
    throw const ToolError('This spreadsheet is too large to write safely.');
  }
  final sheet = StringBuffer()
    ..write(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheetData>',
    );
  for (var r = 0; r < rows.length; r++) {
    sheet.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final raw = rows[r][c];
      if (raw.isEmpty) continue;
      final ref = '${_xlsxColumnName(c)}${r + 1}';
      final number = num.tryParse(raw);
      if (number != null && number.isFinite) {
        sheet.write('<c r="$ref"><v>$number</v></c>');
      } else {
        // Drop characters XML 1.0 cannot hold, so the file stays valid.
        final clean = String.fromCharCodes(
          raw.runes.where(
            (unit) =>
                unit == 9 ||
                unit == 10 ||
                unit == 13 ||
                (unit >= 32 && unit != 0xFFFE && unit != 0xFFFF),
          ),
        );
        sheet.write(
          '<c r="$ref" t="inlineStr"><is>'
          '<t xml:space="preserve">${_xmlEscape(clean)}</t></is></c>',
        );
      }
    }
    sheet.write('</row>');
    if (rows.isNotEmpty) onProgress?.call((r + 1) / rows.length);
  }
  sheet.write('</sheetData></worksheet>');

  final archive = arc.Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(arc.ArchiveFile(name, bytes.length, bytes));
  }

  add(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>',
  );
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
  );
  add(
    'xl/styles.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border/></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>',
  );
  add('xl/worksheets/sheet1.xml', sheet.toString());
  return Uint8List.fromList(arc.ZipEncoder().encode(archive));
}

String _rowsToTextTable(List<List<String>> rows) {
  if (rows.isEmpty) return '(empty sheet)';
  final cols = rows.map((r) => r.length).fold(0, math.max);
  final widths = List.generate(cols, (c) {
    var w = 3;
    for (final r in rows) {
      if (c < r.length) w = math.max(w, math.min(30, r[c].length));
    }
    return w;
  });
  return rows
      .map((r) {
        return [
          for (var c = 0; c < cols; c++)
            (c < r.length ? r[c] : '')
                .padRight(widths[c])
                .substring(0, widths[c]),
        ].join(' | ');
      })
      .join('\n');
}

Map<String, ToolHandler> _officeHandlers() => {
  'word_docx_to_pdf': (i, prog) async {
    final paras = _docxParagraphs(await i.file.readAsBytes());
    final md = _paragraphsToMarkdown(paras);
    final bytes = await _textPdf(md, title: stemOf(i.file.path));
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.pdf',
      bytes,
      note: _pdfTextNote(
        'Layout is approximate: text, headings and tables are kept; exact fonts, images and spacing are not.',
        md,
      ),
    );
  },
  'pdf_to_word_docx': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final texts = await _pdfTexts(doc, prog);
      final joined = texts.join('\n\n');
      if (joined.trim().isEmpty) {
        throw const ToolError(
          'No text in this PDF. It looks scanned; try PDF OCR first.',
        );
      }
      return await _outFile(
        i,
        '${stemOf(i.file.path)}.docx',
        _makeDocx(joined),
        note: 'Text only; layout and images are not carried over.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'excel_xlsx_to_csv': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final sheets = _xlsxSheets(bytes);
    final files = <File>[];
    final usedNames = <String>{};
    String? firstText;
    for (final (name, rows) in sheets) {
      final csvText = csvpkg.Csv().encode(_csvSafeRows(rows));
      firstText ??= csvText;
      files.add(
        await writeOut(
          i.outDir,
          _uniqueName(
            _capName(
              '${stemOf(i.file.path)}-${name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')}.csv',
            ),
            usedNames,
          ),
          utf8.encode(csvText),
        ),
      );
      prog(files.length / sheets.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      text: firstText,
      note: '${files.length} sheet(s) converted.',
    );
  },
  'csv_to_excel_xlsx': (i, prog) async {
    final text = i.files.isNotEmpty
        ? utf8.decode(await i.file.readAsBytes(), allowMalformed: true)
        : i.text;
    if (text.trim().isEmpty) {
      throw const ToolError('Pick a CSV file or paste CSV text.');
    }
    final rows = csvpkg.Csv()
        .decode(text)
        .map((r) => r.map((c) => '$c').toList())
        .toList();
    final bytes = _makeXlsx(rows, onProgress: prog);
    return await _outFile(
      i,
      '${i.files.isNotEmpty ? stemOf(i.file.path) : 'spreadsheet'}.xlsx',
      bytes,
      note: '${rows.length} row(s). Numbers are stored as numbers.',
    );
  },
  'excel_xlsx_to_pdf': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    final text = [
      for (final (name, rows) in _xlsxSheets(bytes))
        '# $name\n${_rowsToTextTable(rows)}',
    ].join('\n\n');
    final pdfBytes = await _textPdf(text);
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.pdf',
      pdfBytes,
      note: _pdfTextNote(
        'Values as a simple table; formatting is approximate.',
        text,
      ),
    );
  },
  'powerpoint_pptx_to_pdf': (i, prog) async {
    final archive = _unzip(await i.file.readAsBytes(), 'PowerPoint');
    var slideNames = _pptxSlideOrder(archive);
    if (slideNames.isEmpty) {
      slideNames =
          archive.files
              .map((f) => f.name)
              .where((n) => RegExp(r'ppt/slides/slide\d+\.xml$').hasMatch(n))
              .toList()
            ..sort((a, b) {
              int num(String s) =>
                  int.parse(RegExp(r'slide(\d+)').firstMatch(s)!.group(1)!);
              return num(a).compareTo(num(b));
            });
    }
    if (slideNames.isEmpty) {
      throw const ToolError('This is not a PowerPoint (.pptx) file.');
    }
    final pages = <String>[];
    for (var n = 0; n < slideNames.length; n++) {
      final xmlText = _zipText(archive, slideNames[n])!;
      final doc = _parseXml(xmlText, 'PowerPoint');
      final lines = doc
          .findAllElements('a:p')
          .map((p) => p.findAllElements('a:t').map((t) => t.innerText).join())
          .where((l) => l.trim().isNotEmpty)
          .toList();
      pages.add('# Slide ${n + 1}\n${lines.join('\n')}');
      prog((n + 1) / slideNames.length);
    }
    final bytes = await _textPdf(pages.join('\n\n'));
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.pdf',
      bytes,
      note: _pdfTextNote(
        'Slide text only; design, images and animations are not carried over.',
        pages.join('\n'),
      ),
    );
  },
  'pdf_to_powerpoint_pptx': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final slides = <List<String>>[];
      final texts = await _pdfTexts(doc, prog);
      for (final t in texts) {
        final lines = t
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        if (lines.isEmpty) {
          slides.add(['(no text on this page)']);
        } else {
          for (var at = 0; at < lines.length; at += 40) {
            slides.add(lines.sublist(at, math.min(at + 40, lines.length)));
          }
        }
      }
      return await _outFile(
        i,
        '${stemOf(i.file.path)}.pptx',
        _makePptx(slides),
        note: 'Slides with each page\'s text (long pages continue on extra slides). Layout and images are not carried over.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'docx_to_text': (i, prog) async {
    final text = _docxToPlainText(await i.file.readAsBytes());
    prog(1);
    final f = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}.txt',
      utf8.encode(text),
    );
    return ToolResult(text: text, file: f);
  },
  'text_to_docx': (i, prog) async {
    var text = i.text;
    if (text.trim().isEmpty && i.files.isNotEmpty) {
      text = await _readTextFile(i.file);
    }
    if (text.trim().isEmpty) throw const ToolError('Type some text first.');
    prog(1);
    return await _outFile(i, 'document.docx', _makeDocx(text));
  },
  'markdown_to_docx': (i, prog) async {
    var text = i.text;
    if (text.trim().isEmpty && i.files.isNotEmpty) {
      text = await _readTextFile(i.file);
    }
    if (text.trim().isEmpty) {
      throw const ToolError('Paste Markdown or pick a .md file.');
    }
    prog(1);
    return await _outFile(
      i,
      'document.docx',
      _makeDocx(text, markdown: true),
      note: 'Headings and lists become Word styles.',
    );
  },
  'docx_to_markdown': (i, prog) async {
    final md = _paragraphsToMarkdown(
      _docxParagraphs(await i.file.readAsBytes()),
    );
    prog(1);
    final f = await writeOut(
      i.outDir,
      '${stemOf(i.file.path)}.md',
      utf8.encode(md),
    );
    return ToolResult(text: md, file: f);
  },
  'epub_to_pdf': (i, prog) async {
    final archive = _unzip(await i.file.readAsBytes(), 'EPUB');
    var chapters = _epubSpineOrder(archive);
    if (chapters.isEmpty) {
      chapters =
          archive.files
              .map((f) => f.name)
              .where(
                (n) =>
                    n.toLowerCase().endsWith('.xhtml') ||
                    n.toLowerCase().endsWith('.html') ||
                    n.toLowerCase().endsWith('.htm'),
              )
              .toList()
            ..sort();
    }
    if (chapters.isEmpty) {
      throw const ToolError('This is not an EPUB book.');
    }
    final parts = <String>[];
    for (var n = 0; n < chapters.length; n++) {
      parts.add(_htmlToText(_zipText(archive, chapters[n]) ?? ''));
      prog((n + 1) / chapters.length);
    }
    final bytes = await _textPdf(
      parts.join('\n\n'),
      title: stemOf(i.file.path),
    );
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.pdf',
      bytes,
      note: _pdfTextNote(
        'Book text reflowed; cover and images are not included.',
        parts.join('\n'),
      ),
    );
  },
  'pdf_to_epub': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final texts = await _pdfTexts(doc, prog);
      if (texts.join().trim().isEmpty) {
        throw const ToolError(
          'No text in this PDF, so there is nothing to put in an EPUB. It looks scanned; try PDF OCR first.',
        );
      }
      final title = stemOf(i.file.path);
      final archive = arc.Archive();
      void add(String name, List<int> bytes, {bool store = false}) {
        final f = arc.ArchiveFile(name, bytes.length, bytes);
        if (store) f.compression = arc.CompressionType.none;
        archive.addFile(f);
      }

      add('mimetype', utf8.encode('application/epub+zip'), store: true);
      add(
        'META-INF/container.xml',
        utf8.encode(
          '<?xml version="1.0"?>'
          '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
          '<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
        ),
      );
      final manifest = StringBuffer();
      final spine = StringBuffer();
      for (var n = 0; n < texts.length; n++) {
        manifest.write(
          '<item id="page${n + 1}" href="page${n + 1}.xhtml" media-type="application/xhtml+xml"/>',
        );
        spine.write('<itemref idref="page${n + 1}"/>');
        final paras = texts[n]
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .map((l) => '<p>${_xmlEscape(l.trim())}</p>')
            .join();
        add(
          'OEBPS/page${n + 1}.xhtml',
          utf8.encode(
            '<?xml version="1.0" encoding="utf-8"?>'
            '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Page ${n + 1}</title></head>'
            '<body>$paras</body></html>',
          ),
        );
      }
      add(
        'OEBPS/content.opf',
        utf8.encode(
          '<?xml version="1.0" encoding="utf-8"?>'
          '<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="3.0">'
          '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
          '<dc:identifier id="bookid">urn:uuid:${DateTime.now().microsecondsSinceEpoch}</dc:identifier>'
          '<dc:title>${_xmlEscape(title)}</dc:title><dc:language>en</dc:language>'
          '<meta property="dcterms:modified">${DateTime.now().toUtc().toIso8601String().split('.').first}Z</meta>'
          '</metadata><manifest>$manifest</manifest><spine>$spine</spine></package>',
        ),
      );
      final bytes = arc.ZipEncoder().encode(archive);
      return await _outFile(
        i,
        '$title.epub',
        bytes,
        note: 'Text reflows in e-readers; images are not included.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'pdf_to_html': (i, prog) async {
    final doc = await _openPdf(i.file);
    try {
      final texts = await _pdfTexts(doc, prog);
      final body = [
        for (var n = 0; n < texts.length; n++)
          '<section><h2>Page ${n + 1}</h2>${texts[n].split('\n').where((l) => l.trim().isNotEmpty).map((l) => '<p>${_xmlEscape(l.trim())}</p>').join()}</section>',
      ].join('\n');
      final html =
          '<!DOCTYPE html>\n<html><head><meta charset="utf-8">'
          '<title>${_xmlEscape(stemOf(i.file.path))}</title></head>'
          '<body>$body</body></html>';
      final f = await writeOut(
        i.outDir,
        '${stemOf(i.file.path)}.html',
        utf8.encode(html),
      );
      return ToolResult(
        text: html,
        file: f,
        note: 'Text as simple HTML; layout and images are not kept.',
      );
    } finally {
      await doc.dispose();
    }
  },
  'rtf_to_pdf': (i, prog) async {
    final rtf = latin1.decode(await i.file.readAsBytes(), allowInvalid: true);
    if (!rtf.trimLeft().startsWith('{\\rtf')) {
      throw const ToolError('This is not an RTF file.');
    }
    final text = _rtfToText(rtf);
    final bytes = await _textPdf(text);
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.pdf',
      bytes,
      note: _pdfTextNote('Text kept; exact formatting is approximate.', text),
    );
  },
  'odt_to_pdf': (i, prog) async {
    final archive = _unzip(await i.file.readAsBytes(), 'ODT');
    final content = _zipText(archive, 'content.xml');
    if (content == null) {
      throw const ToolError('This is not an OpenDocument (.odt) file.');
    }
    final doc = _parseXml(content, 'OpenDocument');
    final lines = <String>[];
    for (final e in doc.descendants.whereType<xmlpkg.XmlElement>()) {
      if (e.name.local == 'h') {
        lines.add('# ${e.innerText}');
      } else if (e.name.local == 'p' && e.parentElement?.name.local != 'h') {
        lines.add(e.innerText);
      }
    }
    final bytes = await _textPdf(lines.join('\n'));
    prog(1);
    return await _outFile(
      i,
      '${stemOf(i.file.path)}.pdf',
      bytes,
      note: _pdfTextNote(
        'Layout is approximate; text and headings are kept.',
        lines.join('\n'),
      ),
    );
  },
  'spreadsheet_viewer': (i, prog) async {
    final bytes = await i.file.readAsBytes();
    if (_ext(i.file.path) == 'csv' || _ext(i.file.path) == 'tsv') {
      final rows =
          csvpkg.Csv(fieldDelimiter: _ext(i.file.path) == 'tsv' ? '\t' : ',')
              .decode(utf8.decode(bytes, allowMalformed: true))
              .map((r) => r.map((c) => '$c').toList())
              .toList();
      prog(1);
      return ToolResult(text: _rowsToTextTable(rows));
    }
    final text = [
      for (final (name, rows) in _xlsxSheets(bytes))
        'Sheet: $name\n${_rowsToTextTable(rows)}',
    ].join('\n\n');
    prog(1);
    return ToolResult(text: text);
  },
  'docx_word_counter': (i, prog) async {
    final text = _docxToPlainText(await i.file.readAsBytes());
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    prog(1);
    return ToolResult(
      text:
          'Words: $words\nCharacters: ${text.length}\n'
          'Paragraphs: ${text.split('\n').where((l) => l.trim().isNotEmpty).length}\n'
          'Reading time: about ${math.max(1, (words / 200).ceil())} min',
      bigNumber: '$words',
      bigLabel: 'words',
    );
  },
  'merge_docx_files': (i, prog) async {
    if (i.files.length < 2) {
      throw const ToolError('Pick at least two Word files.');
    }
    final bodies = <String>[];
    for (var n = 0; n < i.files.length; n++) {
      final archive = _unzip(await i.files[n].readAsBytes(), 'Word');
      final docXml = _zipText(archive, 'word/document.xml');
      if (docXml == null) {
        throw ToolError(
          '"${baseName(i.files[n].path)}" is not a Word (.docx) file.',
        );
      }
      final body = RegExp(r'<w:body>([\s\S]*)</w:body>')
          .firstMatch(docXml)
          ?.group(1);
      if (body == null) {
        throw const ToolError('Could not read one of the documents.');
      }
      bodies.add(
        body
            .replaceAll(RegExp(r'<w:sectPr>[\s\S]*?</w:sectPr>'), '')
            // Embedded images/objects reference parts that are not copied
            // into the merged package; drop them instead of leaving
            // dangling relationships that can make Word reject the file.
            .replaceAll(RegExp(r'<w:drawing>[\s\S]*?</w:drawing>'), '')
            .replaceAll(RegExp(r'<w:pict>[\s\S]*?</w:pict>'), '')
            .replaceAll(RegExp(r'<w:object>[\s\S]*?</w:object>'), '')
            .replaceAll(RegExp(r'\s+r:(?:id|embed|link)="[^"]*"'), ''),
      );
      prog((n + 1) / i.files.length);
    }
    final merged = bodies.join('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
    return await _outFile(
      i,
      'merged.docx',
      _docxPackage(merged),
      note: 'Documents joined with page breaks. Embedded images and objects are removed so the merged file stays valid in Word.',
    );
  },
  'extract_images_from_docx': (i, prog) async {
    final archive = _unzip(await i.file.readAsBytes(), 'Word');
    final media = archive.files
        .where((f) => f.isFile && f.name.startsWith('word/media/'))
        .toList();
    if (media.isEmpty) {
      throw const ToolError('This document has no images.');
    }
    final files = <File>[];
    final usedNames = <String>{};
    for (var n = 0; n < media.length; n++) {
      files.add(
        await writeOut(
          i.outDir,
          _uniqueName(_capName(baseName(media[n].name)), usedNames),
          _stripEncodedMeta(media[n].content as List<int>, _ext(media[n].name)),
        ),
      );
      prog((n + 1) / media.length);
    }
    return ToolResult(
      files: files,
      file: files.first,
      note:
          'Extracted ${files.length} image(s) at original quality, with EXIF/GPS metadata stripped.',
    );
  },
};

String _resolveZipPath(String baseDir, String target) {
  var path = target.replaceAll('\\', '/');
  try {
    path = Uri.decodeComponent(path);
  } catch (_) {}
  if (path.startsWith('/')) return path.substring(1);
  final parts = <String>[];
  for (final seg in '$baseDir$path'.split('/')) {
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (seg.isNotEmpty && seg != '.') {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

/// Chapter files in EPUB spine (reading) order, or [] if not parseable.
List<String> _epubSpineOrder(arc.Archive archive) {
  try {
    final container = _zipText(archive, 'META-INF/container.xml');
    if (container == null) return [];
    final rootfile = RegExp(r'full-path="([^"]+)"')
        .firstMatch(container)
        ?.group(1);
    if (rootfile == null) return [];
    final opf = _zipText(archive, rootfile);
    if (opf == null) return [];
    final baseDir = rootfile.contains('/')
        ? rootfile.substring(0, rootfile.lastIndexOf('/') + 1)
        : '';
    final manifest = <String, String>{};
    for (final m in RegExp(r'<item\b[^>]*>').allMatches(opf)) {
      final tag = m.group(0)!;
      final id = RegExp(r'\bid="([^"]+)"').firstMatch(tag)?.group(1);
      final href = RegExp(r'\bhref="([^"]+)"').firstMatch(tag)?.group(1);
      if (id != null && href != null) {
        manifest[id] = _resolveZipPath(baseDir, href.split('#').first);
      }
    }
    final spine = RegExp(r'<spine\b[^>]*>([\s\S]*?)</spine>')
        .firstMatch(opf)
        ?.group(1);
    if (spine == null) return [];
    final out = <String>[];
    for (final m in RegExp(r'<itemref\b[^>]*>').allMatches(spine)) {
      final idref = RegExp(r'\bidref="([^"]+)"')
          .firstMatch(m.group(0)!)
          ?.group(1);
      final path = idref == null ? null : manifest[idref];
      if (path != null && archive.findFile(path) != null) out.add(path);
    }
    return out;
  } catch (_) {
    return [];
  }
}

/// Slide files in PPTX presentation order, or [] if not parseable.
List<String> _pptxSlideOrder(arc.Archive archive) {
  try {
    final pres = _zipText(archive, 'ppt/presentation.xml');
    final rels = _zipText(archive, 'ppt/_rels/presentation.xml.rels');
    if (pres == null || rels == null) return [];
    final targets = <String, String>{};
    for (final m in RegExp(r'<Relationship\b[^>]*>').allMatches(rels)) {
      final tag = m.group(0)!;
      final id = RegExp(r'\bId="([^"]+)"').firstMatch(tag)?.group(1);
      final target = RegExp(r'\bTarget="([^"]+)"').firstMatch(tag)?.group(1);
      if (id != null && target != null) {
        targets[id] = _resolveZipPath('ppt/', target);
      }
    }
    final out = <String>[];
    for (final m in RegExp(r'<p:sldId\b[^>]*>').allMatches(pres)) {
      final rid = RegExp(r'r:id="([^"]+)"').firstMatch(m.group(0)!)?.group(1);
      final path = rid == null ? null : targets[rid];
      if (path != null && archive.findFile(path) != null) out.add(path);
    }
    return out;
  } catch (_) {
    return [];
  }
}

String _rtfToText(String rtf) {
  var s = rtf;
  // Drop font/color/info tables and destinations.
  s = s.replaceAll(
    RegExp(r'\{\\(fonttbl|colortbl|stylesheet|info|pict|object)[\s\S]*?\}\}'),
    '',
  );
  s = s.replaceAllMapped(
    RegExp(r"\\'([0-9a-fA-F]{2})"),
    (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
  );
  s = s.replaceAllMapped(RegExp(r'\\u(-?\d+)\??'), (m) {
    var code = int.parse(m.group(1)!);
    if (code < 0) code += 65536;
    return String.fromCharCode(code);
  });
  s = s
      .replaceAll(r'\par', '\n')
      .replaceAll(r'\line', '\n')
      .replaceAll(r'\tab', '\t')
      .replaceAll(RegExp(r'\\[a-zA-Z]+-?\d* ?'), '')
      .replaceAll(RegExp(r'[{}]'), '')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

/// Minimal valid PPTX: one text slide per entry.
Uint8List _makePptx(List<List<String>> slides) {
  final archive = arc.Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(arc.ArchiveFile(name, bytes.length, bytes));
  }

  const ns =
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
  final overrides = StringBuffer()
    ..write(
      '<Override PartName="/ppt/presentation.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>',
    )
    ..write(
      '<Override PartName="/ppt/slideMasters/slideMaster1.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>',
    )
    ..write(
      '<Override PartName="/ppt/slideLayouts/slideLayout1.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>',
    )
    ..write(
      '<Override PartName="/ppt/theme/theme1.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>',
    );
  for (var n = 0; n < slides.length; n++) {
    overrides.write(
      '<Override PartName="/ppt/slides/slide${n + 1}.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>',
    );
  }
  add(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>$overrides</Types>',
  );
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/></Relationships>',
  );
  final slideIds = StringBuffer();
  final presRels = StringBuffer()
    ..write(
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" '
      'Target="slideMasters/slideMaster1.xml"/>',
    )
    ..write(
      '<Relationship Id="rId2" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" '
      'Target="theme/theme1.xml"/>',
    );
  for (var n = 0; n < slides.length; n++) {
    slideIds.write('<p:sldId id="${256 + n}" r:id="rId${n + 3}"/>');
    presRels.write(
      '<Relationship Id="rId${n + 3}" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" '
      'Target="slides/slide${n + 1}.xml"/>',
    );
  }
  add(
    'ppt/presentation.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:presentation $ns><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>'
        '<p:sldIdLst>$slideIds</p:sldIdLst>'
        '<p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
  );
  add(
    'ppt/_rels/presentation.xml.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$presRels</Relationships>',
  );
  add(
    'ppt/slideMasters/slideMaster1.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:sldMaster $ns><p:cSld><p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
        '</p:spTree></p:cSld>'
        '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
        '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>'
        '<p:txStyles><p:titleStyle/><p:bodyStyle/><p:otherStyle/></p:txStyles></p:sldMaster>',
  );
  add(
    'ppt/slideMasters/_rels/slideMaster1.xml.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/></Relationships>',
  );
  add(
    'ppt/slideLayouts/slideLayout1.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:sldLayout $ns type="blank"><p:cSld name="Blank"><p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
        '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>',
  );
  add(
    'ppt/slideLayouts/_rels/slideLayout1.xml.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/></Relationships>',
  );
  add('ppt/theme/theme1.xml', _pptxTheme);
  for (var n = 0; n < slides.length; n++) {
    final paras = slides[n]
        .take(40)
        .map(
          (line) =>
              '<a:p><a:r><a:rPr lang="en-US"/><a:t>${_xmlEscape(line)}</a:t></a:r></a:p>',
        )
        .join();
    add(
      'ppt/slides/slide${n + 1}.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:sld $ns><p:cSld><p:spTree>'
          '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
          '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
          '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
          '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Text"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr/></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="457200" y="274320"/><a:ext cx="11277600" cy="6400800"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>'
          '<p:txBody><a:bodyPr wrap="square"><a:normAutofit/></a:bodyPr><a:lstStyle/>$paras</p:txBody></p:sp>'
          '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>',
    );
    add(
      'ppt/slides/_rels/slide${n + 1}.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/></Relationships>',
    );
  }
  return Uint8List.fromList(arc.ZipEncoder().encode(archive));
}

const _pptxTheme =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Office Theme">'
    '<a:themeElements>'
    '<a:clrScheme name="Office"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1>'
    '<a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>'
    '<a:dk2><a:srgbClr val="44546A"/></a:dk2><a:lt2><a:srgbClr val="E7E6E6"/></a:lt2>'
    '<a:accent1><a:srgbClr val="4472C4"/></a:accent1><a:accent2><a:srgbClr val="ED7D31"/></a:accent2>'
    '<a:accent3><a:srgbClr val="A5A5A5"/></a:accent3><a:accent4><a:srgbClr val="FFC000"/></a:accent4>'
    '<a:accent5><a:srgbClr val="5B9BD5"/></a:accent5><a:accent6><a:srgbClr val="70AD47"/></a:accent6>'
    '<a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme>'
    '<a:fontScheme name="Office"><a:majorFont><a:latin typeface="Calibri Light"/></a:majorFont>'
    '<a:minorFont><a:latin typeface="Calibri"/></a:minorFont></a:fontScheme>'
    '<a:fmtScheme name="Office">'
    '<a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    '<a:gradFill rotWithShape="1"><a:gsLst><a:gs pos="0"><a:schemeClr val="phClr"/></a:gs>'
    '<a:gs pos="100000"><a:schemeClr val="phClr"/></a:gs></a:gsLst><a:lin ang="5400000" scaled="0"/></a:gradFill>'
    '<a:gradFill rotWithShape="1"><a:gsLst><a:gs pos="0"><a:schemeClr val="phClr"/></a:gs>'
    '<a:gs pos="100000"><a:schemeClr val="phClr"/></a:gs></a:gsLst><a:lin ang="5400000" scaled="0"/></a:gradFill></a:fillStyleLst>'
    '<a:lnStyleLst>'
    '<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
    '<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
    '<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>'
    '<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle>'
    '<a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>'
    '<a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst>'
    '</a:fmtScheme></a:themeElements></a:theme>';

// ---------------------------------------------------------------------------
// Registry
// ---------------------------------------------------------------------------

/// All 158 file-tool handlers, keyed by exact tool id.
Map<String, ToolHandler> fileHandlers() => {
  ..._pdfHandlers(),
  ..._imageHandlers(),
  ..._archiveHandlers(),
  ..._ocrHandlers(),
  ..._officeHandlers(),
};
