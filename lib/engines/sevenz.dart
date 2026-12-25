// Pure-Dart 7z extraction for Vorinkit (no native code, no extra deps).
//
// Supported, honestly:
//  * 7z container: plain and encoded (compressed) headers, solid and
//    non-solid folders, multiple folders, empty files/directories,
//    UTF-16 names, anti-items and symlinks reported (never created).
//  * Coders: Copy (stored), LZMA1, LZMA2 (incl. uncompressed chunks,
//    state/props/dictionary resets). One coder per folder.
//  * CRC32 verification: signature header, next header, packed streams,
//    folders and individual files, wherever the archive stores them.
//
// Not supported (clear ToolError, never a fake result): AES-256
// password encryption, BCJ/BCJ2/ARM/IA64/PPC/SPARC branch filters,
// Delta, PPMd, BZip2, Deflate, Zstandard, Brotli, multi-coder filter
// chains, external (AdditionalStreams) file names/attributes.
//
// Safety: entry-count / total-size / single-size / expansion-ratio caps
// are checked from the header before anything is decoded, every read is
// bounds-checked, and corrupt or truncated input is a ToolError, not a
// crash. Path handling (flattening) lives in the caller, matching the
// ZIP/TAR extractors; this file never touches the filesystem.
import 'dart:typed_data';

import '../core/types.dart';

/// One entry in a 7z archive.
class SevenZEntry {
  final String name;
  final bool isDirectory;

  /// Anti-item: marks a file for deletion in update archives. Never
  /// extracted.
  final bool isAnti;

  /// Unix symlink (from the high half of the Windows attributes).
  final bool isSymlink;

  /// Unpacked size in bytes (0 for directories/empty files).
  final int size;

  /// Stored CRC32 of the unpacked data, when the archive has one.
  final int? crc32;

  final int _folder; // -1 when the entry has no packed stream
  final int _offsetInFolder;

  const SevenZEntry._(
    this.name,
    this.isDirectory,
    this.isAnti,
    this.isSymlink,
    this.size,
    this.crc32,
    this._folder,
    this._offsetInFolder,
  );

  bool get hasStream => _folder >= 0;
}

/// A parsed 7z archive ready to extract entry by entry.
class SevenZArchive {
  final Uint8List _bytes;
  final List<SevenZEntry> entries;
  final List<_Folder> _folders;
  final int _maxTotalBytes;

  int _cachedFolder = -1;
  Uint8List? _cachedData;

  SevenZArchive._(
    this._bytes,
    this.entries,
    this._folders,
    this._maxTotalBytes,
  );

  /// Parse [bytes] as a 7z archive and check the safety caps from the
  /// header. Throws [ToolError] for anything unsupported, damaged or
  /// over a cap; nothing is decoded yet at this point (except a
  /// compressed header, which is size-capped separately).
  factory SevenZArchive.parse(
    Uint8List bytes, {
    int maxEntries = 5000,
    int maxTotalBytes = 250 * 1024 * 1024,
  }) {
    final archive = _Parser(bytes, maxEntries, maxTotalBytes).parse();
    // Bomb caps, same shape as the ZIP/TAR extractors: entry count,
    // total expanded size (single file is bounded by the total), and
    // >100x expansion once the output is over 10 MB.
    final files = archive.entries.where((e) => !e.isDirectory).toList();
    if (files.length > maxEntries) {
      throw ToolError(
        'This archive has ${files.length} files, over the safe limit of $maxEntries.',
      );
    }
    var total = 0;
    for (final e in files) {
      total += e.size;
      if (e.size > maxTotalBytes || total > maxTotalBytes) {
        throw const ToolError(
          'This archive expands to over 250 MB, too large to extract safely here.',
        );
      }
    }
    if (bytes.isNotEmpty &&
        total > 10 * 1024 * 1024 &&
        total / bytes.length > 100) {
      throw const ToolError(
        'This archive expands to over 100x its compressed size, which looks like an archive bomb. Nothing was extracted.',
      );
    }
    return archive;
  }

  /// Extract one entry, verifying its CRC32 when stored.
  /// Throws [ToolError] if the data is damaged.
  Uint8List extract(SevenZEntry entry) {
    if (!entry.hasStream) {
      if (entry.size != 0) {
        throw ToolError(
          'This 7z file is damaged: "${entry.name}" has no data stream.',
        );
      }
      return Uint8List(0);
    }
    final folderData = _decodeFolder(entry._folder);
    final start = entry._offsetInFolder;
    final end = start + entry.size;
    if (start < 0 || end > folderData.length) {
      throw ToolError(
        'This 7z file is damaged: "${entry.name}" points outside its folder.',
      );
    }
    final data = Uint8List.sublistView(folderData, start, end);
    final expected = entry.crc32;
    if (expected != null && sevenZCrc32(data) != expected) {
      throw ToolError(
        'This 7z file is damaged: "${entry.name}" failed its CRC check.',
      );
    }
    // Copy so callers cannot mutate the cached folder buffer.
    return Uint8List.fromList(data);
  }

  Uint8List _decodeFolder(int index) {
    if (_cachedFolder == index && _cachedData != null) return _cachedData!;
    final folder = _folders[index];
    final data = folder.decode(_bytes, _maxTotalBytes);
    _cachedFolder = index;
    _cachedData = data;
    return data;
  }
}

// ---------------------------------------------------------------------------
// CRC32 (IEEE, table driven)
// ---------------------------------------------------------------------------

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();

int sevenZCrc32(List<int> data, [int start = 0, int? end]) {
  var crc = 0xFFFFFFFF;
  final stop = end ?? data.length;
  for (var i = start; i < stop; i++) {
    crc = _crcTable[(crc ^ data[i]) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

// ---------------------------------------------------------------------------
// Bounds-checked reader over the header bytes
// ---------------------------------------------------------------------------

ToolError _damaged([String detail = '']) => ToolError(
  'This 7z file is damaged or truncated${detail.isEmpty ? '' : ' ($detail)'}. Nothing was extracted.',
);

class _Reader {
  final Uint8List data;
  int pos = 0;
  _Reader(this.data);

  int get remaining => data.length - pos;
  bool get atEnd => pos >= data.length;

  int byte() {
    if (pos >= data.length) throw _damaged('unexpected end of header');
    return data[pos++];
  }

  int peek() {
    if (pos >= data.length) throw _damaged('unexpected end of header');
    return data[pos];
  }

  Uint8List bytes(int n) {
    if (n < 0 || n > remaining) throw _damaged('unexpected end of header');
    final out = Uint8List.sublistView(data, pos, pos + n);
    pos += n;
    return out;
  }

  void skip(int n) {
    if (n < 0 || n > remaining) throw _damaged('unexpected end of header');
    pos += n;
  }

  int uint32le() {
    final b = bytes(4);
    return b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24);
  }

  /// 7z variable-length UINT64: leading bits of the first byte say how
  /// many extra little-endian bytes follow; the remaining bits of the
  /// first byte are the high bits of the value.
  int uint64() {
    final first = byte();
    if (first < 0x80) return first;
    var mask = 0x80;
    var extra = 0;
    while (extra < 8 && (first & mask) != 0) {
      mask >>= 1;
      extra++;
    }
    var value = 0;
    for (var i = 0; i < extra; i++) {
      final b = byte();
      if (i == 7 && b > 0x3F) {
        // Would overflow a signed 64-bit int; no real archive is this big.
        throw _damaged('number in header is impossibly large');
      }
      value |= b << (8 * i);
    }
    if (extra < 8) {
      value |= (first & (mask - 1)) << (8 * extra);
    }
    return value;
  }

  /// Bit vector, most-significant bit first. When [allDefinedFlag] is
  /// set, a leading byte of 1 means "all true" with no vector stored.
  List<bool> boolVector(int count, {bool allDefinedFlag = false}) {
    if (count < 0 || count > remaining * 8 + 8) {
      throw _damaged('implausible count in header');
    }
    if (allDefinedFlag && byte() != 0) {
      return List<bool>.filled(count, true);
    }
    final out = List<bool>.filled(count, false);
    var mask = 0;
    var current = 0;
    for (var i = 0; i < count; i++) {
      if (mask == 0) {
        current = byte();
        mask = 0x80;
      }
      out[i] = (current & mask) != 0;
      mask >>= 1;
    }
    return out;
  }

  /// CRC list for the entries flagged in [defined].
  List<int?> crcList(List<bool> defined) {
    final out = List<int?>.filled(defined.length, null);
    for (var i = 0; i < defined.length; i++) {
      if (defined[i]) out[i] = uint32le();
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// Container structures
// ---------------------------------------------------------------------------

class _Coder {
  final List<int> id;
  final Uint8List? props;
  final int numIn;
  final int numOut;
  const _Coder(this.id, this.props, this.numIn, this.numOut);

  bool get isCopy => id.length == 1 && id[0] == 0x00;
  bool get isLzma =>
      id.length == 3 && id[0] == 0x03 && id[1] == 0x01 && id[2] == 0x01;
  bool get isLzma2 => id.length == 1 && id[0] == 0x21;
  bool get isAes =>
      id.length == 4 &&
      id[0] == 0x06 &&
      id[1] == 0xF1 &&
      id[2] == 0x07 &&
      id[3] == 0x01;
  bool get supported => isCopy || isLzma || isLzma2;

  String get displayName {
    String hex() =>
        id.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    if (isCopy) return 'Copy (stored)';
    if (isLzma) return 'LZMA';
    if (isLzma2) return 'LZMA2';
    if (isAes) return 'AES-256 encryption';
    final key = hex();
    const names = <String, String>{
      '03': 'Delta',
      '04': 'BCJ (x86)',
      '05': 'BCJ (PowerPC)',
      '06': 'BCJ (IA64)',
      '07': 'BCJ (ARM)',
      '08': 'BCJ (ARM Thumb)',
      '09': 'BCJ (SPARC)',
      '03 03 01 03': 'BCJ (x86)',
      '03 03 01 1b': 'BCJ2 (x86)',
      '03 03 02 05': 'BCJ (PowerPC)',
      '03 03 04 01': 'BCJ (IA64)',
      '03 03 05 01': 'BCJ (ARM)',
      '03 03 07 01': 'BCJ (ARM Thumb)',
      '03 03 08 05': 'BCJ (SPARC)',
      '03 04 01': 'PPMd',
      '04 02 02': 'BZip2',
      '04 01 08': 'Deflate',
      '04 01 09': 'Deflate64',
      '04 f7 11 01': 'Zstandard',
      '04 f7 11 02': 'Brotli',
      '04 f7 11 04': 'LZ4',
      '06 f1 01 01': 'ZipCrypto encryption',
      '06 f1 03 03': 'RAR AES encryption',
    };
    return names[key] ?? 'an unknown coder ($key)';
  }
}

class _Folder {
  final List<_Coder> coders;
  final int unpackSize;
  final int? crc32;
  int packedOffset = -1; // absolute offset in the archive file
  int packedSize = 0;
  int? packedCrc32;

  _Folder(this.coders, this.unpackSize, this.crc32);

  /// Reject unsupported/encrypted folders up front, before extraction.
  void checkSupported() {
    for (final coder in coders) {
      if (coder.isAes) {
        throw const ToolError(
          'This 7z file is password-protected (AES-256 encryption). Vorinkit cannot open encrypted 7z files yet.',
        );
      }
      if (!coder.supported) {
        throw ToolError(
          'This 7z file uses ${coder.displayName} compression, which Vorinkit cannot extract yet. '
          'Repack it with LZMA, LZMA2 or stored (Copy) compression and try again.',
        );
      }
    }
    if (coders.length != 1) {
      throw ToolError(
        'This 7z file uses a filter chain (${coders.map((c) => c.displayName).join(' + ')}), which Vorinkit cannot extract yet. '
        'Repack it with plain LZMA or LZMA2 and try again.',
      );
    }
  }

  Uint8List decode(Uint8List archive, int maxTotalBytes) {
    checkSupported();
    if (unpackSize < 0 || unpackSize > maxTotalBytes) {
      throw const ToolError(
        'This archive expands to over 250 MB, too large to extract safely here.',
      );
    }
    if (packedOffset < 0 ||
        packedSize < 0 ||
        packedOffset + packedSize > archive.length) {
      throw _damaged('packed data runs past the end of the file');
    }
    final packed = Uint8List.sublistView(
      archive,
      packedOffset,
      packedOffset + packedSize,
    );
    if (packedCrc32 != null && sevenZCrc32(packed) != packedCrc32) {
      throw _damaged('packed data failed its CRC check');
    }
    final coder = coders.single;
    final Uint8List out;
    if (coder.isCopy) {
      if (packedSize != unpackSize) {
        throw _damaged('stored folder size mismatch');
      }
      out = Uint8List.fromList(packed);
    } else if (coder.isLzma) {
      out = _decodeLzmaFolder(coder.props, packed, unpackSize);
    } else {
      out = _decodeLzma2Folder(coder.props, packed, unpackSize);
    }
    if (out.length != unpackSize) throw _damaged('folder size mismatch');
    if (crc32 != null && sevenZCrc32(out) != crc32) {
      throw _damaged('folder failed its CRC check');
    }
    return out;
  }
}

class _StreamsInfo {
  int packPos = 0;
  List<int> packSizes = const [];
  List<int?> packCrcs = const [];
  List<_Folder> folders = const [];
  // Per folder: substream sizes and CRCs (solid splitting).
  List<List<int>> subSizes = const [];
  List<List<int?>> subCrcs = const [];
}

class _Parser {
  final Uint8List bytes;
  final int maxEntries;
  final int maxTotalBytes;
  _Parser(this.bytes, this.maxEntries, this.maxTotalBytes);

  static const _signature = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C];

  SevenZArchive parse() {
    if (bytes.length < 32) {
      throw const ToolError(
        'This is not a 7z file (too small), or it is truncated.',
      );
    }
    for (var i = 0; i < 6; i++) {
      if (bytes[i] != _signature[i]) {
        throw const ToolError(
          'This is not a 7z file. Pick a .7z archive, or use the matching extractor for ZIP/TAR/GZIP.',
        );
      }
    }
    if (bytes[6] != 0) {
      throw ToolError(
        'This 7z file uses format version ${bytes[6]}.${bytes[7]}, which Vorinkit cannot read yet.',
      );
    }
    final startHeaderCrc = _u32le(bytes, 8);
    if (sevenZCrc32(bytes, 12, 32) != startHeaderCrc) {
      throw _damaged('signature header CRC mismatch');
    }
    final nextHeaderOffset = _u64le(bytes, 12);
    final nextHeaderSize = _u64le(bytes, 20);
    final nextHeaderCrc = _u32le(bytes, 28);
    if (nextHeaderOffset < 0 ||
        nextHeaderSize < 0 ||
        32 + nextHeaderOffset + nextHeaderSize > bytes.length) {
      throw _damaged('header runs past the end of the file');
    }
    final headerStart = 32 + nextHeaderOffset;
    final headerBytes = Uint8List.sublistView(
      bytes,
      headerStart,
      headerStart + nextHeaderSize,
    );
    if (nextHeaderSize > 0 && sevenZCrc32(headerBytes) != nextHeaderCrc) {
      throw _damaged('header CRC mismatch');
    }
    if (nextHeaderSize == 0) {
      return SevenZArchive._(bytes, const [], const [], maxTotalBytes);
    }
    return _parseHeader(headerBytes, depth: 0);
  }

  static int _u32le(Uint8List b, int at) =>
      b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24);

  static int _u64le(Uint8List b, int at) {
    var v = 0;
    for (var i = 7; i >= 0; i--) {
      v = (v << 8) | b[at + i];
    }
    return v;
  }

  SevenZArchive _parseHeader(Uint8List headerBytes, {required int depth}) {
    final r = _Reader(headerBytes);
    final first = r.byte();
    if (first == 0x17) {
      // kEncodedHeader: the real header is itself a packed folder.
      return _parseEncodedHeader(r, depth);
    }
    if (first != 0x01) throw _damaged('unknown header type');
    _StreamsInfo? mainStreams;
    List<_RawFile>? files;
    while (!r.atEnd) {
      final id = r.byte();
      switch (id) {
        case 0x00: // kEnd
          return _build(mainStreams, files);
        case 0x02: // kArchiveProperties: id/size/data triples, skipped
          while (true) {
            final propId = r.byte();
            if (propId == 0x00) break;
            r.skip(r.uint64());
          }
        case 0x03: // kAdditionalStreamsInfo
          _parseStreamsInfo(r); // parsed to stay in sync; see name check
        case 0x17: // kEncodedHeader after kHeader (some writers)
          return _parseEncodedHeader(r, depth);
        case 0x04: // kMainStreamsInfo
          mainStreams = _parseStreamsInfo(r);
        case 0x05: // kFilesInfo
          files = _parseFilesInfo(r);
        default:
          throw _damaged('unknown header section 0x${id.toRadixString(16)}');
      }
    }
    throw _damaged('header has no end marker');
  }

  SevenZArchive _parseEncodedHeader(_Reader r, int depth) {
    if (depth >= 2) throw _damaged('header encoded too many times');
    final streams = _parseStreamsInfo(r);
    if (streams.folders.isEmpty) throw _damaged('encoded header is empty');
    var total = 0;
    final parts = <Uint8List>[];
    for (final folder in streams.folders) {
      // A real header is small; cap it well below the extraction cap so
      // a crafted archive cannot make us allocate hundreds of MB just
      // to read its file list.
      if (folder.unpackSize > 64 * 1024 * 1024) {
        throw const ToolError(
          'This 7z header expands to over 64 MB, too large to read safely here.',
        );
      }
      total += folder.unpackSize;
      if (total > 64 * 1024 * 1024) {
        throw const ToolError(
          'This 7z header expands to over 64 MB, too large to read safely here.',
        );
      }
      parts.add(folder.decode(bytes, 64 * 1024 * 1024));
    }
    final headerBytes = parts.length == 1
        ? parts.single
        : Uint8List.fromList(parts.expand((p) => p).toList());
    return _parseHeader(headerBytes, depth: depth + 1);
  }

  _StreamsInfo _parseStreamsInfo(_Reader r) {
    final info = _StreamsInfo();
    while (true) {
      final id = r.byte();
      switch (id) {
        case 0x00: // kEnd
          _linkPackedStreams(info);
          return info;
        case 0x06: // kPackInfo
          info.packPos = r.uint64();
          final numStreams = r.uint64();
          if (numStreams < 0 || numStreams > 100000) {
            throw _damaged('implausible packed-stream count');
          }
          while (true) {
            final pid = r.byte();
            if (pid == 0x00) break;
            if (pid == 0x09) {
              // kSize
              info.packSizes = [
                for (var i = 0; i < numStreams; i++) r.uint64(),
              ];
            } else if (pid == 0x0A) {
              // kCRC
              final defined = r.boolVector(numStreams, allDefinedFlag: true);
              info.packCrcs = r.crcList(defined);
            } else {
              throw _damaged('unknown PackInfo section');
            }
          }
        case 0x07: // kUnpackInfo
          info.folders = _parseUnpackInfo(r);
        case 0x08: // kSubStreamsInfo
          _parseSubStreamsInfo(r, info);
        default:
          throw _damaged('unknown streams section 0x${id.toRadixString(16)}');
      }
    }
  }

  void _linkPackedStreams(_StreamsInfo info) {
    if (info.folders.isEmpty) {
      info.subSizes = const [];
      info.subCrcs = const [];
      return;
    }
    // Supported folders have exactly one packed stream each; anything
    // else was already rejected by checkSupported at decode time, but
    // the offsets must still line up for the folders we do read.
    var offset = 32 + info.packPos;
    var streamIndex = 0;
    for (final folder in info.folders) {
      final packedCount =
          folder.coders.fold<int>(0, (s, c) => s + c.numIn) -
          (folder.coders.fold<int>(0, (s, c) => s + c.numOut) - 1);
      if (packedCount < 1) throw _damaged('folder has no packed stream');
      folder.packedOffset = offset;
      var size = 0;
      for (var i = 0; i < packedCount; i++) {
        if (streamIndex >= info.packSizes.length) {
          throw _damaged('missing packed-stream size');
        }
        size += info.packSizes[streamIndex];
        if (packedCount == 1 && streamIndex < info.packCrcs.length) {
          folder.packedCrc32 = info.packCrcs[streamIndex];
        }
        offset += info.packSizes[streamIndex];
        streamIndex++;
      }
      folder.packedSize = size;
      if (folder.packedOffset < 32 ||
          folder.packedOffset + folder.packedSize > bytes.length) {
        throw _damaged('packed data runs past the end of the file');
      }
    }
    // Default substreams (one per folder) when SubStreamsInfo is absent.
    if (info.subSizes.isEmpty) {
      info.subSizes = [
        for (final f in info.folders) [f.unpackSize],
      ];
      info.subCrcs = [
        for (final f in info.folders) [f.crc32],
      ];
    }
  }

  List<_Folder> _parseUnpackInfo(_Reader r) {
    if (r.byte() != 0x0B) throw _damaged('expected folder list'); // kFolder
    final numFolders = r.uint64();
    if (numFolders < 0 || numFolders > 100000) {
      throw _damaged('implausible folder count');
    }
    final external = r.byte();
    if (external != 0) {
      throw const ToolError(
        'This 7z file stores its folder table externally, which Vorinkit cannot read yet.',
      );
    }
    final rawFolders = <({List<_Coder> coders, List<int> bindOut})>[];
    for (var f = 0; f < numFolders; f++) {
      final numCoders = r.uint64();
      if (numCoders < 1 || numCoders > 64) {
        throw _damaged('implausible coder count');
      }
      final coders = <_Coder>[];
      var totalIn = 0;
      var totalOut = 0;
      for (var c = 0; c < numCoders; c++) {
        final main = r.byte();
        final idSize = main & 0x0F;
        final isComplex = (main & 0x10) != 0;
        final hasProps = (main & 0x20) != 0;
        if ((main & 0xC0) != 0) throw _damaged('bad coder flags');
        final id = idSize == 0 ? const [0] : r.bytes(idSize).toList();
        var numIn = 1;
        var numOut = 1;
        if (isComplex) {
          numIn = r.uint64();
          numOut = r.uint64();
          if (numIn < 1 || numOut < 1 || numIn > 64 || numOut > 64) {
            throw _damaged('implausible coder stream count');
          }
        }
        totalIn += numIn;
        totalOut += numOut;
        Uint8List? props;
        if (hasProps) {
          final propSize = r.uint64();
          if (propSize > 4096) throw _damaged('coder properties too large');
          props = Uint8List.fromList(r.bytes(propSize));
        }
        coders.add(_Coder(id, props, numIn, numOut));
      }
      final bindPairs = totalOut - 1;
      if (bindPairs < 0) throw _damaged('folder has no output stream');
      final boundOut = <int>[];
      final boundIn = <int>{};
      for (var b = 0; b < bindPairs; b++) {
        final inIndex = r.uint64();
        final outIndex = r.uint64();
        if (inIndex < 0 ||
            inIndex >= totalIn ||
            outIndex < 0 ||
            outIndex >= totalOut) {
          throw _damaged('folder bind pair out of range');
        }
        boundIn.add(inIndex);
        boundOut.add(outIndex);
      }
      final numPacked = totalIn - bindPairs;
      if (numPacked < 1) throw _damaged('folder has no packed stream');
      if (numPacked > 1) {
        for (var i = 0; i < numPacked; i++) {
          final idx = r.uint64();
          if (idx < 0 || idx >= totalIn || boundIn.contains(idx)) {
            throw _damaged('packed-stream index out of range');
          }
        }
      }
      rawFolders.add((coders: coders, bindOut: boundOut));
    }
    if (r.byte() != 0x0C) throw _damaged('expected coder sizes');
    final unpackSizes = <List<int>>[];
    for (final raw in rawFolders) {
      final totalOut = raw.coders.fold<int>(0, (s, c) => s + c.numOut);
      unpackSizes.add([for (var i = 0; i < totalOut; i++) r.uint64()]);
    }
    var folderCrcs = List<int?>.filled(numFolders, null);
    var id = r.byte();
    if (id == 0x0A) {
      // kCRC
      final defined = r.boolVector(numFolders, allDefinedFlag: true);
      folderCrcs = r.crcList(defined);
      id = r.byte();
    }
    if (id != 0x00) throw _damaged('unknown UnpackInfo section');
    final folders = <_Folder>[];
    for (var f = 0; f < numFolders; f++) {
      final raw = rawFolders[f];
      final sizes = unpackSizes[f];
      // Folder output = the one out-stream not bound to another coder.
      var unpackSize = sizes.isEmpty ? 0 : sizes.last;
      for (var i = sizes.length - 1; i >= 0; i--) {
        if (!raw.bindOut.contains(i)) {
          unpackSize = sizes[i];
          break;
        }
      }
      if (unpackSize < 0) throw _damaged('negative folder size');
      folders.add(_Folder(raw.coders, unpackSize, folderCrcs[f]));
    }
    return folders;
  }

  void _parseSubStreamsInfo(_Reader r, _StreamsInfo info) {
    final numFolders = info.folders.length;
    var numPerFolder = List<int>.filled(numFolders, 1);
    List<List<int>>? sizes;
    List<List<int?>>? crcs;
    while (true) {
      final id = r.byte();
      switch (id) {
        case 0x00: // kEnd
          info.subSizes =
              sizes ??
              [
                for (var f = 0; f < numFolders; f++)
                  _defaultSubSizes(info.folders[f], numPerFolder[f]),
              ];
          info.subCrcs =
              crcs ??
              [
                for (var f = 0; f < numFolders; f++)
                  List<int?>.filled(
                    numPerFolder[f],
                    numPerFolder[f] == 1 ? info.folders[f].crc32 : null,
                  ),
              ];
          return;
        case 0x0D: // kNumUnpackStream
          numPerFolder = [for (var f = 0; f < numFolders; f++) r.uint64()];
          var total = 0;
          for (final n in numPerFolder) {
            if (n < 0 || n > maxEntries + 100000) {
              throw _damaged('implausible substream count');
            }
            total += n;
          }
          if (total > maxEntries + 100000) {
            throw _damaged('implausible substream count');
          }
        case 0x09: // kSize: all but the last substream of each folder
          sizes = [];
          for (var f = 0; f < numFolders; f++) {
            final list = <int>[];
            var sum = 0;
            for (var s = 0; s + 1 < numPerFolder[f]; s++) {
              final size = r.uint64();
              if (size < 0) throw _damaged('negative file size');
              list.add(size);
              sum += size;
            }
            final last = info.folders[f].unpackSize - sum;
            if (last < 0) {
              throw _damaged('file sizes exceed their folder size');
            }
            if (numPerFolder[f] > 0) list.add(last);
            sizes.add(list);
          }
        case 0x0A: // kCRC
          // CRCs are stored only for substreams that need one: folders
          // with several substreams, or single-substream folders with
          // no folder CRC of their own.
          final needed = <bool>[];
          for (var f = 0; f < numFolders; f++) {
            final need = numPerFolder[f] != 1 || info.folders[f].crc32 == null;
            for (var s = 0; s < numPerFolder[f]; s++) {
              needed.add(need);
            }
          }
          final definedFlags = r.boolVector(
            needed.where((n) => n).length,
            allDefinedFlag: true,
          );
          var flagIndex = 0;
          crcs = [];
          for (var f = 0; f < numFolders; f++) {
            final list = <int?>[];
            for (var s = 0; s < numPerFolder[f]; s++) {
              final need =
                  numPerFolder[f] != 1 || info.folders[f].crc32 == null;
              if (!need) {
                list.add(info.folders[f].crc32);
              } else if (definedFlags[flagIndex++]) {
                list.add(r.uint32le());
              } else {
                list.add(null);
              }
            }
            crcs.add(list);
          }
        default:
          throw _damaged('unknown SubStreamsInfo section');
      }
    }
  }

  List<int> _defaultSubSizes(_Folder folder, int count) {
    if (count == 0) return const [];
    if (count == 1) return [folder.unpackSize];
    throw _damaged('solid folder is missing its file sizes');
  }

  List<_RawFile> _parseFilesInfo(_Reader r) {
    final numFiles = r.uint64();
    if (numFiles < 0 || numFiles > maxEntries + 100000) {
      // Directories/anti-items ride along with files; allow headroom
      // here, the file-count cap is enforced after parsing.
      throw ToolError(
        'This archive lists $numFiles entries, over the safe limit. Nothing was extracted.',
      );
    }
    final files = [for (var i = 0; i < numFiles; i++) _RawFile()];
    var numEmptyStreams = 0;
    while (true) {
      final prop = r.byte();
      if (prop == 0x00) break; // kEnd
      final size = r.uint64();
      if (size < 0 || size > r.remaining) throw _damaged('bad property size');
      final sub = _Reader(Uint8List.sublistView(r.data, r.pos, r.pos + size));
      r.skip(size);
      switch (prop) {
        case 0x19: // kDummy padding
          break;
        case 0x0E: // kEmptyStream
          final empty = sub.boolVector(numFiles);
          numEmptyStreams = 0;
          for (var i = 0; i < numFiles; i++) {
            files[i].emptyStream = empty[i];
            if (empty[i]) numEmptyStreams++;
          }
        case 0x0F: // kEmptyFile (among empty streams: file vs directory)
          final emptyFiles = sub.boolVector(numEmptyStreams);
          var idx = 0;
          for (final f in files) {
            if (f.emptyStream) f.emptyFile = emptyFiles[idx++];
          }
        case 0x10: // kAnti
          final anti = sub.boolVector(numEmptyStreams);
          var idx = 0;
          for (final f in files) {
            if (f.emptyStream) f.anti = anti[idx++];
          }
        case 0x11: // kName
          final external = sub.byte();
          if (external != 0) {
            throw const ToolError(
              'This 7z file stores its file names externally, which Vorinkit cannot read yet.',
            );
          }
          for (final f in files) {
            f.name = _readUtf16Name(sub);
          }
        case 0x12: // kCTime
        case 0x13: // kATime
        case 0x14: // kMTime
        case 0x18: // kStartPos
          _skipDefinedValues(sub, numFiles, 8);
        case 0x15: // kWinAttrib
          final defined = sub.boolVector(numFiles, allDefinedFlag: true);
          final external = sub.byte();
          if (external != 0) {
            throw const ToolError(
              'This 7z file stores file attributes externally, which Vorinkit cannot read yet.',
            );
          }
          for (var i = 0; i < numFiles; i++) {
            if (defined[i]) files[i].attrib = sub.uint32le();
          }
        case 0x16: // kComment: ignored
          break;
        default:
          throw _damaged('unknown file property 0x${prop.toRadixString(16)}');
      }
    }
    return files;
  }

  void _skipDefinedValues(_Reader sub, int count, int valueBytes) {
    final defined = sub.boolVector(count, allDefinedFlag: true);
    final external = sub.byte();
    if (external != 0) {
      throw const ToolError(
        'This 7z file stores file metadata externally, which Vorinkit cannot read yet.',
      );
    }
    for (var i = 0; i < count; i++) {
      if (defined[i]) sub.skip(valueBytes);
    }
  }

  String _readUtf16Name(_Reader r) {
    final units = <int>[];
    while (true) {
      if (r.remaining < 2) throw _damaged('file name is not terminated');
      final unit = r.byte() | (r.byte() << 8);
      if (unit == 0) break;
      units.add(unit);
      if (units.length > 8192) throw _damaged('file name is implausibly long');
    }
    return String.fromCharCodes(units);
  }

  SevenZArchive _build(_StreamsInfo? streams, List<_RawFile>? rawFiles) {
    final folders = streams?.folders ?? const <_Folder>[];
    // Reject encrypted/unsupported folders before returning, so the
    // caller never extracts half an archive then hits a wall.
    for (final folder in folders) {
      folder.checkSupported();
    }
    final entries = <SevenZEntry>[];
    if (rawFiles == null) {
      if (folders.isNotEmpty) throw _damaged('archive has data but no files');
      return SevenZArchive._(bytes, entries, folders, maxTotalBytes);
    }
    var folderIndex = 0;
    var subIndex = 0;
    var offsetInFolder = 0;
    for (final raw in rawFiles) {
      final name = raw.name ?? '';
      final attrib = raw.attrib ?? 0;
      final unixMode = (attrib >> 16) & 0xFFFF;
      final isSymlink = (unixMode & 0xF000) == 0xA000;
      final looksLikeDir =
          name.endsWith('/') || name.endsWith('\\') || (attrib & 0x10) != 0;
      if (raw.emptyStream) {
        final isDir = !raw.emptyFile || looksLikeDir;
        entries.add(
          SevenZEntry._(
            name,
            raw.anti ? false : isDir,
            raw.anti,
            isSymlink,
            0,
            raw.anti || isDir ? null : 0,
            -1,
            0,
          ),
        );
        continue;
      }
      // Advance to the next folder with a remaining substream.
      while (folderIndex < folders.length &&
          subIndex >= (streams!.subSizes[folderIndex].length)) {
        folderIndex++;
        subIndex = 0;
        offsetInFolder = 0;
      }
      if (streams == null || folderIndex >= folders.length) {
        throw _damaged('file has no folder to hold its data');
      }
      final size = streams.subSizes[folderIndex][subIndex];
      final crc = streams.subCrcs[folderIndex][subIndex];
      entries.add(
        SevenZEntry._(
          name,
          looksLikeDir && size == 0,
          false,
          isSymlink,
          size,
          crc,
          folderIndex,
          offsetInFolder,
        ),
      );
      offsetInFolder += size;
      subIndex++;
    }
    return SevenZArchive._(bytes, entries, folders, maxTotalBytes);
  }
}

class _RawFile {
  String? name;
  bool emptyStream = false;
  bool emptyFile = false;
  bool anti = false;
  int? attrib;
}

// ---------------------------------------------------------------------------
// LZMA1 decoder (range coder + literal/match/rep state machine)
// ---------------------------------------------------------------------------

class _RangeDecoder {
  final Uint8List data;
  int pos;
  final int end;
  int range = 0xFFFFFFFF;
  int code = 0;

  _RangeDecoder(this.data, this.pos, this.end) {
    if (end - pos < 5) throw _damaged('compressed stream is too short');
    if (data[pos] != 0) throw _damaged('compressed stream has a bad start');
    code =
        (data[pos + 1] << 24) |
        (data[pos + 2] << 16) |
        (data[pos + 3] << 8) |
        data[pos + 4];
    pos += 5;
  }

  void _normalize() {
    if (range < 0x01000000) {
      if (pos >= end) throw _damaged('compressed stream ends early');
      range = (range << 8) & 0xFFFFFFFF;
      code = ((code << 8) | data[pos++]) & 0xFFFFFFFF;
    }
  }

  /// Decode one bit against an 11-bit probability in [probs] at [index].
  int bit(Uint16List probs, int index) {
    final prob = probs[index];
    final bound = (range >> 11) * prob;
    final int result;
    if (code < bound) {
      range = bound;
      probs[index] = prob + ((2048 - prob) >> 5);
      result = 0;
    } else {
      code -= bound;
      range -= bound;
      probs[index] = prob - (prob >> 5);
      result = 1;
    }
    _normalize();
    return result;
  }

  int directBits(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      range >>= 1;
      value <<= 1;
      if (code >= range) {
        code -= range;
        value |= 1;
      }
      _normalize();
    }
    return value;
  }

  /// Plain bit tree, most-significant bit first.
  int bitTree(Uint16List probs, int offset, int bits) {
    var m = 1;
    for (var i = 0; i < bits; i++) {
      m = (m << 1) | bit(probs, offset + m);
    }
    return m - (1 << bits);
  }

  /// Reverse bit tree: first decoded bit is the least significant.
  int reverseBitTree(Uint16List probs, int offset, int bits) {
    var m = 1;
    var value = 0;
    for (var i = 0; i < bits; i++) {
      final b = bit(probs, offset + m);
      m = (m << 1) | b;
      value |= b << i;
    }
    return value;
  }
}

class _LenCoder {
  // Probabilities live in one-element lists so the range decoder can
  // update them in place; low/mid are per position-state (16 max).
  final Uint16List _choice = Uint16List(1);
  final Uint16List _choice2 = Uint16List(1);
  final Uint16List low = Uint16List(16 * 8);
  final Uint16List mid = Uint16List(16 * 8);
  final Uint16List high = Uint16List(256);

  _LenCoder() {
    reset();
  }

  void reset() {
    _choice[0] = 1024;
    _choice2[0] = 1024;
    low.fillRange(0, low.length, 1024);
    mid.fillRange(0, mid.length, 1024);
    high.fillRange(0, high.length, 1024);
  }

  int decode(_RangeDecoder rc, int posState) {
    if (rc.bit(_choice, 0) == 0) {
      return rc.bitTree(low, posState * 8, 3);
    }
    if (rc.bit(_choice2, 0) == 0) {
      return 8 + rc.bitTree(mid, posState * 8, 3);
    }
    return 16 + rc.bitTree(high, 0, 8);
  }
}

/// Stateful LZMA1 decoder. One instance decodes a whole folder; LZMA2
/// reuses it across chunks, resetting state/props/dictionary as the
/// chunk headers demand.
class _LzmaDecoder {
  int lc = 3;
  int lp = 0;
  int pb = 2;

  int _state = 0;
  final List<int> _reps = [0, 0, 0, 0];

  // Probability models (11-bit, init 1024).
  late Uint16List _literal;
  final Uint16List _isMatch = Uint16List(12 * 16);
  final Uint16List _isRep = Uint16List(12);
  final Uint16List _isRepG0 = Uint16List(12);
  final Uint16List _isRepG1 = Uint16List(12);
  final Uint16List _isRepG2 = Uint16List(12);
  final Uint16List _isRepLong = Uint16List(12 * 16);
  final Uint16List _posSlot = Uint16List(4 * 64);
  final Uint16List _specPos = Uint16List(114);
  final Uint16List _align = Uint16List(16);
  final _LenCoder _lenCoder = _LenCoder();
  final _LenCoder _repLenCoder = _LenCoder();

  _LzmaDecoder() {
    _allocLiteral();
    resetState();
  }

  void _allocLiteral() {
    _literal = Uint16List(0x300 << (lc + lp));
  }

  void setProps(int propsByte) {
    if (propsByte >= 225) throw _damaged('bad LZMA properties');
    lc = propsByte % 9;
    final rest = propsByte ~/ 9;
    lp = rest % 5;
    pb = rest ~/ 5;
    if (lc + lp > 4) throw _damaged('bad LZMA properties');
    _allocLiteral();
  }

  void resetState() {
    _state = 0;
    _reps[0] = _reps[1] = _reps[2] = _reps[3] = 0;
    _literal.fillRange(0, _literal.length, 1024);
    for (final probs in [
      _isMatch,
      _isRep,
      _isRepG0,
      _isRepG1,
      _isRepG2,
      _isRepLong,
      _posSlot,
      _specPos,
      _align,
    ]) {
      probs.fillRange(0, probs.length, 1024);
    }
    _lenCoder.reset();
    _repLenCoder.reset();
  }

  /// Decode exactly [length] bytes from the range-coded stream at
  /// [input]..[inputEnd] into [out] starting at [outPos]. [dictStart]
  /// is the first output index a match may refer back to (moves on
  /// LZMA2 dictionary resets). Returns the new output position.
  int decode(
    Uint8List input,
    int inputPos,
    int inputEnd,
    Uint8List out,
    int outPos,
    int length,
    int dictStart,
  ) {
    final rc = _RangeDecoder(input, inputPos, inputEnd);
    final posStateMask = (1 << pb) - 1;
    final literalPosMask = (1 << lp) - 1;
    final outEnd = outPos + length;
    var pos = outPos;

    while (pos < outEnd) {
      final posState = pos & posStateMask;
      if (rc.bit(_isMatch, (_state << 4) + posState) == 0) {
        // Literal.
        final prevByte = pos > dictStart ? out[pos - 1] : 0;
        final litIndex =
            (((pos & literalPosMask) << lc) + (prevByte >> (8 - lc))) * 0x300;
        var symbol = 1;
        if (_state >= 7) {
          // Matched literal: bits are predicted by the match byte.
          final rep0 = _reps[0];
          if (rep0 >= pos - dictStart) {
            throw _damaged('match distance runs before the dictionary');
          }
          var matchByte = out[pos - rep0 - 1];
          while (true) {
            final matchBit = (matchByte >> 7) & 1;
            matchByte = (matchByte << 1) & 0xFF;
            final b = rc.bit(
              _literal,
              litIndex + 0x100 + (matchBit << 8) + symbol,
            );
            symbol = (symbol << 1) | b;
            if (matchBit != b || symbol >= 0x100) break;
          }
        }
        while (symbol < 0x100) {
          symbol = (symbol << 1) | rc.bit(_literal, litIndex + symbol);
        }
        out[pos++] = symbol & 0xFF;
        _state = _state < 4 ? 0 : (_state < 10 ? _state - 3 : _state - 6);
        continue;
      }

      // Match (new or repeated distance).
      int len;
      if (rc.bit(_isRep, _state) == 1) {
        if (pos == dictStart) {
          throw _damaged('repeat match with an empty dictionary');
        }
        if (rc.bit(_isRepG0, _state) == 0) {
          if (rc.bit(_isRepLong, (_state << 4) + posState) == 0) {
            // Short rep: one byte at the previous distance.
            _state = _state < 7 ? 9 : 11;
            len = 1;
            _copyMatch(out, pos, _reps[0], len, dictStart, outEnd);
            pos += len;
            continue;
          }
          // Long rep at rep0; distance unchanged.
        } else {
          var dist = _reps[1];
          if (rc.bit(_isRepG1, _state) == 1) {
            dist = _reps[2];
            if (rc.bit(_isRepG2, _state) == 1) {
              dist = _reps[3];
              _reps[3] = _reps[2];
            }
            _reps[2] = _reps[1];
          }
          _reps[1] = _reps[0];
          _reps[0] = dist;
        }
        len = _repLenCoder.decode(rc, posState) + 2;
        _state = _state < 7 ? 8 : 11;
      } else {
        len = _lenCoder.decode(rc, posState) + 2;
        _state = _state < 7 ? 7 : 10;
        final lenSlot = len - 2 < 3 ? len - 2 : 3;
        final posSlot = rc.bitTree(_posSlot, lenSlot * 64, 6);
        final int dist;
        if (posSlot < 4) {
          dist = posSlot;
        } else {
          final numDirectBits = (posSlot >> 1) - 1;
          var base = (2 | (posSlot & 1)) << numDirectBits;
          if (posSlot < 14) {
            base += rc.reverseBitTree(
              _specPos,
              base - posSlot - 1,
              numDirectBits,
            );
          } else {
            base += rc.directBits(numDirectBits - 4) << 4;
            base += rc.reverseBitTree(_align, 0, 4);
          }
          dist = base;
        }
        if (dist == 0xFFFFFFFF) {
          // End marker before the declared size: truncated data.
          throw _damaged('compressed stream ends before its declared size');
        }
        _reps[3] = _reps[2];
        _reps[2] = _reps[1];
        _reps[1] = _reps[0];
        _reps[0] = dist;
      }
      if (len > outEnd - pos) {
        throw _damaged('match runs past the declared folder size');
      }
      _copyMatch(out, pos, _reps[0], len, dictStart, outEnd);
      pos += len;
    }
    return pos;
  }

  void _copyMatch(
    Uint8List out,
    int pos,
    int dist,
    int len,
    int dictStart,
    int outEnd,
  ) {
    if (dist >= pos - dictStart) {
      throw _damaged('match distance runs before the dictionary');
    }
    var src = pos - dist - 1;
    for (var i = 0; i < len; i++) {
      out[pos + i] = out[src + i];
    }
  }
}

Uint8List _decodeLzmaFolder(
  Uint8List? props,
  Uint8List packed,
  int unpackSize,
) {
  if (props == null || props.length != 5) {
    throw _damaged('LZMA folder is missing its properties');
  }
  final out = Uint8List(unpackSize);
  if (unpackSize == 0) return out;
  final decoder = _LzmaDecoder()..setProps(props[0]);
  decoder.resetState();
  decoder.decode(packed, 0, packed.length, out, 0, unpackSize, 0);
  return out;
}

Uint8List _decodeLzma2Folder(
  Uint8List? props,
  Uint8List packed,
  int unpackSize,
) {
  if (props == null || props.length != 1) {
    throw _damaged('LZMA2 folder is missing its properties');
  }
  if (props[0] > 40) throw _damaged('bad LZMA2 dictionary size');
  final out = Uint8List(unpackSize);
  final decoder = _LzmaDecoder();
  var inPos = 0;
  var outPos = 0;
  var dictStart = 0;
  var haveDict = false;
  var haveProps = false;

  while (true) {
    if (inPos >= packed.length) {
      throw _damaged('LZMA2 stream ends without its end marker');
    }
    final control = packed[inPos++];
    if (control == 0x00) break; // end of LZMA2 stream
    if (control == 0x01 || control == 0x02) {
      // Uncompressed chunk; 0x01 also resets the dictionary.
      if (inPos + 2 > packed.length) throw _damaged('truncated LZMA2 chunk');
      final size = ((packed[inPos] << 8) | packed[inPos + 1]) + 1;
      inPos += 2;
      if (control == 0x01) {
        dictStart = outPos;
        haveDict = true;
      } else if (!haveDict) {
        throw _damaged('LZMA2 stream does not reset its dictionary first');
      }
      if (size > unpackSize - outPos || size > packed.length - inPos) {
        throw _damaged('LZMA2 chunk runs past its folder size');
      }
      out.setRange(outPos, outPos + size, packed, inPos);
      inPos += size;
      outPos += size;
      continue;
    }
    if (control < 0x80) throw _damaged('bad LZMA2 chunk type');
    // LZMA chunk.
    if (inPos + 4 > packed.length) throw _damaged('truncated LZMA2 chunk');
    final chunkUnpack =
        (((control & 0x1F) << 16) | (packed[inPos] << 8) | packed[inPos + 1]) +
        1;
    final chunkPack = ((packed[inPos + 2] << 8) | packed[inPos + 3]) + 1;
    inPos += 4;
    final reset = (control >> 5) & 0x03;
    if (reset == 3) {
      dictStart = outPos;
      haveDict = true;
    }
    if (!haveDict) {
      throw _damaged('LZMA2 stream does not reset its dictionary first');
    }
    if (reset >= 1) decoder.resetState();
    if (reset >= 2) {
      if (inPos >= packed.length) throw _damaged('truncated LZMA2 chunk');
      decoder.setProps(packed[inPos++]);
      decoder.resetState();
      haveProps = true;
    }
    if (!haveProps) throw _damaged('LZMA2 chunk has no properties');
    if (chunkUnpack > unpackSize - outPos ||
        chunkPack > packed.length - inPos) {
      throw _damaged('LZMA2 chunk runs past its folder size');
    }
    decoder.decode(
      packed,
      inPos,
      inPos + chunkPack,
      out,
      outPos,
      chunkUnpack,
      dictStart,
    );
    inPos += chunkPack;
    outPos += chunkUnpack;
  }
  if (outPos != unpackSize) {
    throw _damaged('LZMA2 stream size does not match its folder');
  }
  return out;
}
