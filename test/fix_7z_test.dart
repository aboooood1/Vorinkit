// 7z extraction tests. Fixtures in test/fixtures/ are REAL 7z files
// generated with py7zr 1.1.5 (Copy/LZMA/LZMA2/BCJ/Delta/PPMd/BZip2/
// Deflate/AES), not hand-made bytes, except the explicitly "crafted"
// archives built by _craft7z below (plain header + Copy coder) for
// traversal/symlink/bomb cases py7zr rightly refuses to create.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/engines_files.dart';
import 'package:vorinkit/engines/sevenz.dart';

Future<Directory> _tmp() => Directory.systemTemp.createTemp('vk_fix_7z');

Uint8List _fixture(String name) =>
    File('test/fixtures/$name.7z').readAsBytesSync();

const _hello = 'Hello from Vorinkit 7z!\nSecond line.\n';

Future<ToolResult> _extract(
  Directory dir,
  List<int> bytes, {
  void Function(double)? prog,
}) async {
  final f = File('${dir.path}/in.7z')..writeAsBytesSync(bytes);
  final out = Directory('${dir.path}/out');
  return fileHandlers()['extract_7z']!(
    ToolInput(files: [f], outDir: out),
    prog ?? (_) {},
  );
}

Future<Map<String, List<int>>> _contents(ToolResult r) async => {
  for (final f in r.files)
    f.path.split(Platform.pathSeparator).last: await f.readAsBytes(),
};

void main() {
  test('extract_7z is no longer a pack tool', () {
    expect(filePackTools.contains('extract_7z'), isFalse);
    expect(fileHandlers().containsKey('extract_7z'), isTrue);
  });

  test('stored (Copy) archive extracts exact contents', () async {
    final dir = await _tmp();
    var progress = 0.0;
    final r = await _extract(dir, _fixture('copy'), prog: (p) => progress = p);
    expect(progress, 1.0);
    expect(r.note, contains('Extracted 1 file(s)'));
    expect(r.text, contains('hello.txt'));
    final contents = await _contents(r);
    expect(utf8.decode(contents['hello.txt']!), _hello);
  });

  test('LZMA and LZMA2 archives extract exact contents', () async {
    for (final name in ['lzma', 'lzma2']) {
      final dir = await _tmp();
      final r = await _extract(dir, _fixture(name));
      final contents = await _contents(r);
      expect(utf8.decode(contents['hello.txt']!), _hello * 40, reason: name);
    }
  });

  test('solid multi-file archive splits substreams correctly', () async {
    final dir = await _tmp();
    final r = await _extract(dir, _fixture('multi'));
    final contents = await _contents(r);
    expect(utf8.decode(contents['a.txt']!), 'alpha\n' * 30);
    expect(utf8.decode(contents['b.txt']!), 'beta beta beta\n' * 30);
    expect(contents['c.bin'], [
      for (var i = 0; i < 4; i++) ...List.generate(256, (j) => j),
    ]);
  });

  test('multi-folder archive extracts every file', () async {
    final dir = await _tmp();
    final r = await _extract(dir, _fixture('multifolder'));
    final contents = await _contents(r);
    expect(contents.length, 6);
    for (var i = 0; i < 6; i++) {
      expect(
        utf8.decode(contents['f$i.txt']!),
        'file number $i with some repeated content $i\n' * 20,
      );
    }
  });

  test('nested paths are flattened like ZIP extraction', () async {
    final dir = await _tmp();
    final r = await _extract(dir, _fixture('nested'));
    final contents = await _contents(r);
    expect(contents.keys.toSet(), {
      'docs_readme.txt',
      'docs_deep_inner.txt',
      'top.txt',
    });
    expect(utf8.decode(contents['docs_readme.txt']!), 'nested readme\n' * 20);
    expect(utf8.decode(contents['docs_deep_inner.txt']!), 'deep inner\n' * 20);
    expect(utf8.decode(contents['top.txt']!), 'top level\n');
  });

  test('directories are skipped, the file inside is extracted', () async {
    final dir = await _tmp();
    final r = await _extract(dir, _fixture('dirs'));
    final contents = await _contents(r);
    expect(contents.keys.toSet(), {'root_sub_f.txt'});
    expect(utf8.decode(contents['root_sub_f.txt']!), 'in sub\n' * 10);
  });

  test('empty files extract as empty files', () async {
    final dir = await _tmp();
    final r = await _extract(dir, _fixture('empty_file'));
    final contents = await _contents(r);
    expect(contents['empty.txt'], isEmpty);
    expect(utf8.decode(contents['notempty.txt']!), 'x\n');

    final dir2 = await _tmp();
    final r2 = await _extract(dir2, _fixture('only_empty'));
    expect(r2.files.length, 1);
    expect(await r2.files.single.length(), 0);
  });

  test('unicode file name and content survive', () async {
    final dir = await _tmp();
    final r = await _extract(dir, _fixture('unicode'));
    final contents = await _contents(r);
    expect(contents.keys.single, 'héllo wörld.txt');
    expect(utf8.decode(contents.values.single), 'unicode content ✓\n' * 10);
  });

  test('~230 KB text extracts byte-exact (LZMA and LZMA2)', () async {
    final expected = StringBuffer();
    for (var i = 0; i < 4000; i++) {
      expected.write(
        'line ${i.toString().padLeft(5, '0')}: the quick brown fox jumps '
        'over the lazy dog ${i % 97}\n',
      );
    }
    for (final name in ['big_text', 'big_text_lzma2']) {
      final archive = SevenZArchive.parse(_fixture(name));
      final entry = archive.entries.single;
      expect(entry.size, 235580, reason: name);
      final data = archive.extract(entry);
      expect(sevenZCrc32(data), entry.crc32, reason: name);
      expect(utf8.decode(data), expected.toString(), reason: name);
    }
  });

  test('incompressible binary extracts byte-exact (LZMA and LZMA2)', () {
    // Same LCG the fixture was generated with.
    var x = 0x12345678;
    final expected = Uint8List(20000);
    for (var i = 0; i < expected.length; i++) {
      x = (x * 1103515245 + 12345) & 0x7fffffff;
      expected[i] = (x >> 16) & 0xff;
    }
    for (final name in ['binary_lzma', 'binary_lzma2']) {
      final archive = SevenZArchive.parse(_fixture(name));
      expect(archive.extract(archive.entries.single), expected, reason: name);
    }
  });

  test('non-default lc/lp/pb properties decode correctly', () {
    for (final name in ['lc0', 'lc4', 'lp4']) {
      final archive = SevenZArchive.parse(_fixture(name));
      final data = archive.extract(archive.entries.single);
      expect(
        utf8.decode(data),
        'The rain in Spain stays mainly in the plain. ' * 500,
        reason: name,
      );
    }
  });

  test('empty archive is a plain-language error, not fake success', () async {
    final dir = await _tmp();
    expect(
      () => _extract(dir, _fixture('empty_archive')),
      throwsA(
        isA<ToolError>().having((e) => e.message, 'message', contains('empty')),
      ),
    );
  });

  test('AES-encrypted archives get an honest password error', () async {
    for (final name in ['aes', 'aes_header']) {
      final dir = await _tmp();
      expect(
        () => _extract(dir, _fixture(name)),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            contains('password-protected'),
          ),
        ),
        reason: name,
      );
    }
  });

  test('unsupported coders are named, never faked', () {
    const cases = {
      'bcj': 'BCJ',
      'delta': 'Delta',
      'ppmd': 'PPMd',
      'bzip2': 'BZip2',
      'deflate': 'Deflate',
    };
    cases.forEach((fixture, coderName) {
      expect(
        () => SevenZArchive.parse(_fixture(fixture)),
        throwsA(
          isA<ToolError>().having(
            (e) => e.message,
            'message',
            contains(coderName),
          ),
        ),
        reason: fixture,
      );
    });
  });

  test('corrupt packed data, corrupt header, truncation, garbage', () async {
    final good = _fixture('lzma');

    final corruptData = Uint8List.fromList(good);
    corruptData[40] ^= 0xFF; // inside the packed LZMA stream
    expect(
      () async => _extract(await _tmp(), corruptData),
      throwsA(isA<ToolError>()),
    );

    final corruptHeader = Uint8List.fromList(good);
    corruptHeader[corruptHeader.length - 1] ^= 0xFF;
    expect(
      () => SevenZArchive.parse(corruptHeader),
      throwsA(
        isA<ToolError>().having((e) => e.message, 'message', contains('CRC')),
      ),
    );

    expect(
      () =>
          SevenZArchive.parse(Uint8List.sublistView(good, 0, good.length ~/ 2)),
      throwsA(isA<ToolError>()),
    );
    expect(
      () => SevenZArchive.parse(Uint8List.fromList(List.filled(2048, 0x41))),
      throwsA(
        isA<ToolError>().having(
          (e) => e.message,
          'message',
          contains('not a 7z'),
        ),
      ),
    );
    expect(() => SevenZArchive.parse(Uint8List(0)), throwsA(isA<ToolError>()));
  });

  test('entry-count and total-size caps are enforced from the header', () {
    expect(
      () => SevenZArchive.parse(_fixture('multi'), maxEntries: 2),
      throwsA(
        isA<ToolError>().having(
          (e) => e.message,
          'message',
          contains('safe limit'),
        ),
      ),
    );
    expect(
      () => SevenZArchive.parse(_fixture('big_text'), maxTotalBytes: 1000),
      throwsA(isA<ToolError>()),
    );
  });

  test('crafted traversal names cannot escape the output folder', () async {
    final dir = await _tmp();
    final crafted = _craft7z([
      _CraftEntry('../../evil.txt', utf8.encode('evil\n')),
      _CraftEntry('/abs/path.txt', utf8.encode('abs\n')),
      _CraftEntry(r'C:\win\evil2.txt', utf8.encode('win\n')),
      _CraftEntry('a/../../b.txt', utf8.encode('b\n')),
    ]);
    final r = await _extract(dir, crafted);
    final outDir = Directory('${dir.path}/out');
    for (final f in r.files) {
      expect(f.path.startsWith('${outDir.path}/'), isTrue, reason: f.path);
    }
    final contents = await _contents(r);
    expect(contents.keys.toSet(), {
      'evil.txt',
      'abs_path.txt',
      'C__win_evil2.txt',
      'a_b.txt',
    });
    expect(utf8.decode(contents['evil.txt']!), 'evil\n');
    // Nothing was written outside out/.
    expect(File('${dir.path}/evil.txt').existsSync(), isFalse);
  });

  test('crafted wrong file CRC is an integrity failure', () async {
    final dir = await _tmp();
    final crafted = _craft7z([
      _CraftEntry('a.txt', utf8.encode('alpha\n')),
      _CraftEntry('b.txt', utf8.encode('beta\n'), crcOverride: 0xDEADBEEF),
    ]);
    expect(
      () => _extract(dir, crafted),
      throwsA(
        isA<ToolError>().having(
          (e) => e.message,
          'message',
          contains('integrity check'),
        ),
      ),
    );
  });

  test('crafted symlink is skipped, real file still extracts', () async {
    final dir = await _tmp();
    final crafted = _craft7z([
      _CraftEntry(
        'link.txt',
        utf8.encode('/etc/passwd'),
        attrib: (0xA1FF << 16), // unix symlink
      ),
      _CraftEntry('real.txt', utf8.encode('real\n')),
    ]);
    final r = await _extract(dir, crafted);
    expect(r.note, contains('1 link(s) were skipped'));
    final contents = await _contents(r);
    expect(contents.keys.toSet(), {'real.txt'});
  });

  test('crafted bomb headers are rejected before decoding', () {
    // Declares 300 MB unpacked from a few packed bytes.
    final huge = _craft7z([
      _CraftEntry('huge.bin', [1, 2, 3], declaredSize: 300 * 1024 * 1024),
    ]);
    expect(
      () => SevenZArchive.parse(huge),
      throwsA(
        isA<ToolError>().having(
          (e) => e.message,
          'message',
          contains('250 MB'),
        ),
      ),
    );
    // Declares 20 MB from a tiny archive: >100x expansion.
    final ratio = _craft7z([
      _CraftEntry('ratio.bin', [1, 2, 3], declaredSize: 20 * 1024 * 1024),
    ]);
    expect(
      () => SevenZArchive.parse(ratio),
      throwsA(
        isA<ToolError>().having((e) => e.message, 'message', contains('100x')),
      ),
    );
  });

  test('crafted LZMA2 uncompressed chunks with dictionary reset', () async {
    // LZMA2 stream: dict-reset uncompressed chunk, plain uncompressed
    // chunk, end marker. Folder coder id 0x21, props = dict size 40.
    final part1 = utf8.encode('first chunk\n');
    final part2 = utf8.encode('second chunk\n');
    final packed = <int>[
      0x01,
      0x00,
      part1.length - 1,
      ...part1,
      0x02,
      0x00,
      part2.length - 1,
      ...part2,
      0x00,
    ];
    final crafted = _craft7z(
      [
        _CraftEntry('chunks.txt', [...part1, ...part2]),
      ],
      coderId: const [0x21],
      coderProps: const [40],
      packedOverride: packed,
    );
    final dir = await _tmp();
    final r = await _extract(dir, crafted);
    final contents = await _contents(r);
    expect(utf8.decode(contents['chunks.txt']!), 'first chunk\nsecond chunk\n');
  });
}

// ---------------------------------------------------------------------------
// Minimal plain-header 7z writer (Copy coder unless overridden), only
// for crafting archives real tools refuse to make.
// ---------------------------------------------------------------------------

class _CraftEntry {
  final String name;
  final List<int> data;
  final int? crcOverride;
  final int? declaredSize;
  final int attrib;
  const _CraftEntry(
    this.name,
    this.data, {
    this.crcOverride,
    this.declaredSize,
    this.attrib = 0,
  });
}

List<int> _u64var(int value) {
  if (value < 0x80) return [value];
  if (value < 0x4000) return [0x80 | (value >> 8), value & 0xFF];
  // 0xFF + 8-byte little-endian form for big values.
  return [0xFF, for (var i = 0; i < 8; i++) (value >> (8 * i)) & 0xFF];
}

List<int> _u32le(int value) => [
  for (var i = 0; i < 4; i++) (value >> (8 * i)) & 0xFF,
];

Uint8List _craft7z(
  List<_CraftEntry> entries, {
  List<int> coderId = const [0x00],
  List<int>? coderProps,
  List<int>? packedOverride,
}) {
  final packed = packedOverride ?? entries.expand((e) => e.data).toList();
  final unpacked = entries.expand((e) => e.data).toList();
  final declaredTotal = entries.fold<int>(
    0,
    (sum, e) => sum + (e.declaredSize ?? e.data.length),
  );

  final header = <int>[
    0x01, // kHeader
    0x04, // kMainStreamsInfo
    0x06, // kPackInfo
    ..._u64var(0), // packPos
    ..._u64var(1), // numPackStreams
    0x09, ..._u64var(packed.length), // kSize
    0x0A, 0x01, ..._u32le(sevenZCrc32(packed)), // kCRC, all defined
    0x00, // end PackInfo
    0x07, // kUnpackInfo
    0x0B, ..._u64var(1), 0x00, // kFolder, 1 folder, not external
    ..._u64var(1), // one coder
    coderId.length | (coderProps != null ? 0x20 : 0x00),
    ...coderId,
    if (coderProps != null) ...[..._u64var(coderProps.length), ...coderProps],
    0x0C, ..._u64var(declaredTotal), // kCodersUnpackSize
    0x0A, 0x01, ..._u32le(sevenZCrc32(unpacked)), // folder CRC
    0x00, // end UnpackInfo
  ];
  if (entries.length > 1) {
    header.addAll([
      0x08, // kSubStreamsInfo
      0x0D, ..._u64var(entries.length), // kNumUnpackStream
      0x09, // kSize (all but last)
      for (var i = 0; i + 1 < entries.length; i++)
        ..._u64var(entries[i].declaredSize ?? entries[i].data.length),
      0x0A, 0x01, // kCRC, all defined
      for (final e in entries) ..._u32le(e.crcOverride ?? sevenZCrc32(e.data)),
      0x00,
    ]);
  }
  header.add(0x00); // end MainStreamsInfo

  // FilesInfo
  final names = <int>[0x00];
  for (final e in entries) {
    for (final unit in e.name.codeUnits) {
      names.addAll([unit & 0xFF, (unit >> 8) & 0xFF]);
    }
    names.addAll([0, 0]);
  }
  header.addAll([
    0x05, // kFilesInfo
    ..._u64var(entries.length),
    0x11, ..._u64var(names.length), ...names, // kName
  ]);
  if (entries.any((e) => e.attrib != 0)) {
    final attribData = <int>[
      0x01, // all defined
      0x00, // not external
      for (final e in entries) ..._u32le(e.attrib),
    ];
    header.addAll([0x15, ..._u64var(attribData.length), ...attribData]);
  }
  header.addAll([0x00, 0x00]); // end FilesInfo, end Header

  final nextHeader = <int>[
    for (var i = 0; i < 8; i++) (packed.length >> (8 * i)) & 0xFF,
    for (var i = 0; i < 8; i++) (header.length >> (8 * i)) & 0xFF,
    ..._u32le(sevenZCrc32(header)),
  ];
  return Uint8List.fromList([
    0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, // signature
    0x00, 0x04, // version
    ..._u32le(sevenZCrc32(nextHeader)),
    ...nextHeader,
    ...packed,
    ...header,
  ]);
}
