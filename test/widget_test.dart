import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vorinkit/core/registry_data.dart';
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/engines_files.dart';
import 'package:vorinkit/engines/engines_media.dart';
import 'package:vorinkit/engines/engines_text.dart';

void main() {
  test('registry has 433 unique tools in 14 categories', () {
    expect(kTools.length, 433);
    expect(kTools.map((t) => t.id).toSet().length, 433);
    expect(kCategories.length, 14);
    expect(kCategoryCounts.values.fold<int>(0, (a, b) => a + b), 433);
  });

  test('every tool has a handler; pack list is honest and small', () {
    final all = <String, ToolHandler>{
      ...textDevHandlers(),
      ...fileHandlers(),
      ...mediaHandlers(),
    };
    for (final t in kTools) {
      expect(all.containsKey(t.id), isTrue, reason: 'missing ${t.id}');
    }
    final pack = {...filePackTools, ...mediaPackTools};
    // 39 pack-needed + voice recorder special screen.
    expect(pack.length, lessThanOrEqualTo(45));
  });

  test('word counter counts', () async {
    final r = await textDevHandlers()['word_counter']!(
        ToolInput(text: 'hello brave new world', outDir: Directory.systemTemp), (_) {});
    expect(r.bigNumber, '4');
  });

  test('length converter converts km to miles', () async {
    final r = await textDevHandlers()['length_converter']!(
        ToolInput(fields: {'value': '10', 'from': 'km', 'to': 'mi'}, outDir: Directory.systemTemp),
        (_) {});
    expect(r.text, contains('6.21'));
  });

  test('sha256 of abc', () async {
    final r = await mediaHandlers()['sha_256_hash_generator']!(
        ToolInput(text: 'abc', outDir: Directory.systemTemp), (_) {});
    expect(
        r.text,
        contains(
            'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'));
  });

  test('qr generator makes a PNG', () async {
    final dir = await Directory.systemTemp.createTemp('vk_test');
    final r = await mediaHandlers()['qr_code_generator_text']!(
        ToolInput(text: 'hello vorinkit', outDir: dir), (_) {});
    expect(r.imageBytes, isNotNull);
    expect(r.imageBytes!.sublist(1, 4), [0x50, 0x4E, 0x47]); // PNG
  });

  test('create zip then extract round trip', () async {
    final dir = await Directory.systemTemp.createTemp('vk_zip');
    final f = File('${dir.path}/note.txt')..writeAsStringSync('vorinkit');
    final zipped = await fileHandlers()['create_zip']!(
        ToolInput(files: [f], outDir: dir), (_) {});
    expect(zipped.file, isNotNull);
    expect(await zipped.file!.exists(), isTrue);
    final out = await fileHandlers()['extract_zip']!(
        ToolInput(files: [zipped.file!], outDir: dir), (_) {});
    expect(out.files, isNotEmpty);
  });

  test('corrupt zip gives plain error, not fake success', () async {
    final dir = await Directory.systemTemp.createTemp('vk_bad');
    final f = File('${dir.path}/bad.zip')..writeAsBytesSync(List.filled(64, 7));
    expect(
      () => fileHandlers()['extract_zip']!(
          ToolInput(files: [f], outDir: dir), (_) {}),
      throwsA(isA<ToolError>()),
    );
  });

  test('pack tool throws honest pack error', () async {
    expect(
      () => mediaHandlers()['compress_video']!(ToolInput(outDir: Directory.systemTemp), (_) {}),
      throwsA(isA<ToolError>()),
    );
  });
}
