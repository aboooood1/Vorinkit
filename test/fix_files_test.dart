import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' as arc;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/engines_files.dart';

Future<Directory> _tmp() => Directory.systemTemp.createTemp('vk_fix_files');

img.Image _solid(int r, int g, int b, {int size = 24}) {
  final image = img.Image(width: size, height: size, numChannels: 3);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return image;
}

void main() {
  test('remove_exif_data strips GPS EXIF segment from JPEG', () async {
    final dir = await _tmp();
    final jpeg = img.encodeJpg(_solid(120, 80, 40));
    // Insert an APP1 EXIF segment with a GPS marker right after SOI.
    final payload = <int>[
      ...'Exif'.codeUnits,
      0,
      0,
      ...'GPSLatitude secret-location'.codeUnits,
    ];
    final len = payload.length + 2;
    final crafted = Uint8List.fromList([
      jpeg[0],
      jpeg[1],
      0xFF,
      0xE1,
      (len >> 8) & 0xFF,
      len & 0xFF,
      ...payload,
      ...jpeg.sublist(2),
    ]);
    final f = File('${dir.path}/photo.jpg')..writeAsBytesSync(crafted);
    final r = await fileHandlers()['remove_exif_data']!(
      ToolInput(files: [f], outDir: dir),
      (_) {},
    );
    final out = await r.file!.readAsBytes();
    final text = latin1.decode(out, allowInvalid: true);
    expect(text.contains('Exif'), isFalse);
    expect(text.contains('secret-location'), isFalse);
    expect(img.decodeJpg(out), isNotNull);
  });

  test('remove_exif_data strips PNG text chunks', () async {
    final dir = await _tmp();
    final image = _solid(10, 20, 30)..textData = {'GPS': 'secret-location'};
    final f = File('${dir.path}/photo.png')
      ..writeAsBytesSync(img.encodePng(image));
    expect(
      latin1.decode(await f.readAsBytes(), allowInvalid: true),
      contains('secret-location'),
    );
    final r = await fileHandlers()['remove_exif_data']!(
      ToolInput(files: [f], outDir: dir),
      (_) {},
    );
    final text = latin1.decode(
      await r.file!.readAsBytes(),
      allowInvalid: true,
    );
    expect(text.contains('secret-location'), isFalse);
    expect(text.contains('tEXt'), isFalse);
  });

  test('brightness_contrast at 0/0 is neutral, not black/grey', () async {
    final dir = await _tmp();
    final f = File('${dir.path}/in.png')
      ..writeAsBytesSync(img.encodePng(_solid(100, 150, 200)));
    final r = await fileHandlers()['brightness_contrast']!(
      ToolInput(
        files: [f],
        outDir: dir,
        fields: {'brightness': '0', 'contrast': '0'},
      ),
      (_) {},
    );
    final out = img.decodeJpg(await r.file!.readAsBytes())!;
    final p = out.getPixel(12, 12);
    expect(p.r.toInt(), closeTo(100, 8));
    expect(p.g.toInt(), closeTo(150, 8));
    expect(p.b.toInt(), closeTo(200, 8));
  });

  test('photo_filters vivid does not destroy the image', () async {
    final dir = await _tmp();
    final f = File('${dir.path}/in.png')
      ..writeAsBytesSync(img.encodePng(_solid(100, 150, 200)));
    final r = await fileHandlers()['photo_filters']!(
      ToolInput(files: [f], outDir: dir, fields: {'filter': 'vivid'}),
      (_) {},
    );
    final out = img.decodeJpg(await r.file!.readAsBytes())!;
    final p = out.getPixel(12, 12);
    // Vivid boosts saturation/contrast a little; it must stay recognizably
    // the same blue, not collapse toward black or grey.
    expect(p.b.toInt(), greaterThan(170));
    expect(p.r.toInt(), lessThan(130));
  });

  test('extract_zip keeps a/b.txt and a_b.txt as separate files', () async {
    final dir = await _tmp();
    final archive = arc.Archive()
      ..addFile(arc.ArchiveFile('a/b.txt', 5, utf8.encode('first')))
      ..addFile(arc.ArchiveFile('a_b.txt', 6, utf8.encode('second')));
    final zip = File('${dir.path}/in.zip')
      ..writeAsBytesSync(arc.ZipEncoder().encode(archive));
    final r = await fileHandlers()['extract_zip']!(
      ToolInput(files: [zip], outDir: dir),
      (_) {},
    );
    expect(r.files.length, 2);
    final contents = <String>{
      for (final f in r.files) await f.readAsString(),
    };
    expect(contents, {'first', 'second'});
  });

  test('extract_zip rejects an archive over the entry cap', () async {
    final dir = await _tmp();
    final archive = arc.Archive();
    for (var n = 0; n < 5001; n++) {
      archive.addFile(arc.ArchiveFile('f$n.txt', 1, [65]));
    }
    final zip = File('${dir.path}/many.zip')
      ..writeAsBytesSync(arc.ZipEncoder().encode(archive));
    expect(
      () => fileHandlers()['extract_zip']!(
        ToolInput(files: [zip], outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });

  test('garbage TAR is an error, not an empty archive', () async {
    final dir = await _tmp();
    final f = File('${dir.path}/junk.tar')
      ..writeAsBytesSync(List.filled(2048, 0x41));
    expect(
      () => fileHandlers()['extract_tar']!(
        ToolInput(files: [f], outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });

  test('join_files uses numeric order: part2 before part10', () async {
    final dir = await _tmp();
    File part(String name, String content) =>
        File('${dir.path}/$name')..writeAsStringSync(content);
    final files = [
      part('data.part10', 'C'),
      part('data.part2', 'B'),
      part('data.part1', 'A'),
    ];
    // Note: parts 3-9 would be a gap, so use a complete 1..10 set instead.
    final complete = [
      for (var n = 1; n <= 10; n++)
        part('full.$n', String.fromCharCode(64 + n)),
    ];
    final r = await fileHandlers()['join_files']!(
      ToolInput(files: complete.reversed.toList(), outDir: dir),
      (_) {},
    );
    expect(await r.file!.readAsString(), 'ABCDEFGHIJ');
    expect(files.length, 3); // (gap case covered below)
  });

  test('join_files refuses a missing part', () async {
    final dir = await _tmp();
    File part(String name, String content) =>
        File('${dir.path}/$name')..writeAsStringSync(content);
    final files = [part('data.001', 'A'), part('data.003', 'C')];
    expect(
      () => fileHandlers()['join_files']!(
        ToolInput(files: files, outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });

  test('batch_rename without {n} does not overwrite duplicates', () async {
    final dir = await _tmp();
    final a = File('${dir.path}/a.txt')..writeAsStringSync('one');
    final sub = await Directory('${dir.path}/sub').create();
    final b = File('${sub.path}/a.txt')..writeAsStringSync('two');
    final r = await fileHandlers()['batch_rename_files']!(
      ToolInput(files: [a, b], outDir: dir, fields: {'pattern': 'same'}),
      (_) {},
    );
    expect(r.files.length, 2);
    final contents = <String>{
      for (final f in r.files) await f.readAsString(),
    };
    expect(contents, {'one', 'two'});
  });

  test('dominant color of a fully transparent image is a plain error',
      () async {
    final dir = await _tmp();
    final image = img.Image(width: 16, height: 16, numChannels: 4);
    img.fill(image, color: img.ColorRgba8(255, 0, 0, 0));
    final f = File('${dir.path}/clear.png')
      ..writeAsBytesSync(img.encodePng(image));
    expect(
      () => fileHandlers()['dominant_color_finder']!(
        ToolInput(files: [f], outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });

  test('converter rejects a mismatched source format', () async {
    final dir = await _tmp();
    final f = File('${dir.path}/in.png')
      ..writeAsBytesSync(img.encodePng(_solid(1, 2, 3)));
    expect(
      () => fileHandlers()['jpg_to_png']!(
        ToolInput(files: [f], outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });
}
