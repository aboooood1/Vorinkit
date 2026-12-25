import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/engines_media.dart';

ToolHandler handler(String id) => mediaHandlers()[id]!;

Future<Directory> tempDir() => Directory.systemTemp.createTemp('vk_fix');

Uint8List box(String type, List<int> payload) {
  final out = ByteData(8 + payload.length);
  out.setUint32(0, 8 + payload.length);
  for (var n = 0; n < 4; n++) {
    out.setUint8(4 + n, type.codeUnitAt(n));
  }
  out.buffer.asUint8List().setAll(8, payload);
  return out.buffer.asUint8List();
}

Uint8List u32s(List<int> values) {
  final out = ByteData(values.length * 4);
  for (var n = 0; n < values.length; n++) {
    out.setUint32(n * 4, values[n]);
  }
  return out.buffer.asUint8List();
}

/// Minimal MP4: ftyp, mdat('VIDEODATA' + 'AUDIODATA'), moov with a
/// video trak and an audio trak whose sample tables point into mdat.
Uint8List syntheticMp4() {
  final ftyp = box('ftyp', [...ascii.encode('isom'), ...u32s([512])]);
  const videoSample = 'VIDEODATA';
  const audioSample = 'AUDIODATA';
  final mdat = box('mdat', ascii.encode('$videoSample$audioSample'));
  final mdatContent = ftyp.length + 8;

  Uint8List trak(String handlerType, int sampleOffset, int sampleSize) {
    final hdlr = box('hdlr', [
      ...u32s([0, 0]),
      ...ascii.encode(handlerType),
      ...u32s([0, 0, 0]),
    ]);
    final stsz = box('stsz', u32s([0, 0, 1, sampleSize]));
    final stsc = box('stsc', u32s([0, 1, 1, 1, 1]));
    final stco = box('stco', u32s([0, 1, sampleOffset]));
    final stbl = box('stbl', [...stsz, ...stsc, ...stco]);
    final minf = box('minf', stbl);
    final mdia = box('mdia', [...hdlr, ...minf]);
    return box('trak', mdia);
  }

  final moov = box('moov', [
    ...trak('vide', mdatContent, videoSample.length),
    ...trak('soun', mdatContent + videoSample.length, audioSample.length),
  ]);
  return Uint8List.fromList([...ftyp, ...mdat, ...moov]);
}

/// Minimal 16-bit mono WAV, [seconds] of silence at 8000 Hz.
Uint8List syntheticWav({double seconds = 2, int rate = 8000}) {
  final frames = (seconds * rate).round();
  final dataLen = frames * 2;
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
  out.setUint16(22, 1, Endian.little);
  out.setUint32(24, rate, Endian.little);
  out.setUint32(28, rate * 2, Endian.little);
  out.setUint16(32, 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  out.setUint32(40, dataLen, Endian.little);
  return out.buffer.asUint8List();
}

void main() {
  test('truncated MP4 gives ToolError, not a RangeError crash', () async {
    final dir = await tempDir();
    // ftyp then a moov header claiming far more bytes than the file has.
    final bytes = Uint8List.fromList([
      ...box('ftyp', [...ascii.encode('isom'), ...u32s([512])]),
      ...u32s([100000]),
      ...ascii.encode('moov'),
      1,
      2,
      3,
    ]);
    final f = File('${dir.path}/bad.mp4')..writeAsBytesSync(bytes);
    expect(
      () => handler('remove_video_metadata')(
        ToolInput(files: [f], outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
    expect(
      () => handler('video_info_viewer')(
        ToolInput(files: [f], outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });

  test('remove audio compacts mdat: audio bytes gone, video kept', () async {
    final dir = await tempDir();
    final f = File('${dir.path}/clip.mp4')
      ..writeAsBytesSync(syntheticMp4());
    final r = await handler('remove_video_audio')(
      ToolInput(files: [f], outDir: dir),
      (_) {},
    );
    final out = await r.file!.readAsBytes();
    final asText = latin1.decode(out);
    expect(asText, contains('VIDEODATA'));
    expect(asText, isNot(contains('AUDIODATA')));
    expect(out.length, lessThan(syntheticMp4().length));
  });

  test('split audio with tiny interval errors instead of looping', () async {
    final dir = await tempDir();
    final f = File('${dir.path}/tone.wav')
      ..writeAsBytesSync(syntheticWav());
    expect(
      () => handler('split_audio')(
        ToolInput(files: [f], fields: {'every': '0.00001'}, outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
    expect(
      () => handler('split_audio')(
        ToolInput(files: [f], fields: {'every': 'NaN'}, outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
    final ok = await handler('split_audio')(
      ToolInput(files: [f], fields: {'every': '1'}, outDir: dir),
      (_) {},
    );
    expect(ok.files.length, 2);
  });

  test('scan history CSV neutralises formula injection', () async {
    final dir = await tempDir();
    final r = await handler('scan_history_export')(
      ToolInput(text: '=2+5\n@SUM(A1:A9)\nplain', outDir: dir),
      (_) {},
    );
    expect(r.text, contains("\"'=2+5\""));
    expect(r.text, contains("\"'@SUM(A1:A9)\""));
    expect(r.text, contains('"plain"'));
  });

  test('WiFi QR: WPA with empty password is rejected, nopass works',
      () async {
    final dir = await tempDir();
    expect(
      () => handler('wifi_qr_code_generator')(
        ToolInput(
          fields: {'ssid': 'Home', 'security': 'WPA', 'password': ''},
          outDir: dir,
        ),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
    final open = await handler('wifi_qr_code_generator')(
      ToolInput(
        fields: {'ssid': 'Cafe', 'security': 'nopass'},
        outDir: dir,
      ),
      (_) {},
    );
    expect(open.text, contains('T:nopass'));
    expect(open.text, isNot(contains('P:')));
  });

  test('passphrase default has honest ~60-bit entropy', () async {
    final dir = await tempDir();
    final r = await handler('passphrase_generator')(
      ToolInput(outDir: dir),
      (_) {},
    );
    final parts = r.text!.trim().split('-');
    // 7 words + 3-digit suffix.
    expect(parts.length, 8);
    expect(parts.last.length, 3);
    final bits = int.parse(
      RegExp(r'(\d+) bits').firstMatch(r.note!)!.group(1)!,
    );
    expect(bits, greaterThanOrEqualTo(55));
  });

  test('password strength does not overrate Password1!', () async {
    final dir = await tempDir();
    final r = await handler('password_strength_checker')(
      ToolInput(text: 'Password1!', outDir: dir),
      (_) {},
    );
    final bits = int.parse(r.bigNumber!.split(' ').first);
    expect(bits, lessThan(35));
  });

  test('renamed non-MP3 does not get ID3 tags written into it', () async {
    final dir = await tempDir();
    final f = File('${dir.path}/song.mp3')
      ..writeAsBytesSync(syntheticWav());
    expect(
      () => handler('edit_audio_tags')(
        ToolInput(files: [f], fields: {'title': 'Hi'}, outDir: dir),
        (_) {},
      ),
      throwsA(isA<ToolError>()),
    );
  });

  test('vCard fields escape newlines instead of injecting fields', () async {
    final dir = await tempDir();
    final r = await handler('contact_vcard_qr_generator')(
      ToolInput(
        fields: {'name': 'Eve\nTEL:123', 'org': 'A;B,C'},
        outDir: dir,
      ),
      (_) {},
    );
    expect(r.text, contains(r'FN:Eve\nTEL:123'));
    expect(r.text, contains(r'ORG:A\;B\,C'));
    expect(r.text!.split('\r\n').where((l) => l.startsWith('TEL:')), isEmpty);
  });
}
