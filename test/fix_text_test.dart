// Regression tests for the engines_text audit fixes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vorinkit/core/types.dart';
import 'package:vorinkit/engines/engines_text.dart';

final _handlers = textDevHandlers();

Future<ToolResult> run(String id,
        {String text = '',
        Map<String, String> fields = const {},
        String choice = ''}) =>
    _handlers[id]!(
        ToolInput(
            text: text,
            fields: fields,
            choice: choice,
            outDir: Directory.systemTemp),
        (_) {});

Future<void> expectToolError(String id,
    {String text = '',
    Map<String, String> fields = const {},
    String choice = ''}) async {
  await expectLater(
      run(id, text: text, fields: fields, choice: choice),
      throwsA(isA<ToolError>()));
}

void main() {
  test('(1) hex decoder validates odd length and non-hex', () async {
    await expectToolError('hex_encoder_decoder',
        text: 'abc', choice: 'Decode');
    await expectToolError('hex_encoder_decoder',
        text: 'zz', choice: 'Decode');
    final ok = await run('hex_encoder_decoder',
        text: '0x4869', choice: 'Decode');
    expect(ok.text, 'Hi');
  });

  test('(2) age and date difference at month ends, both directions',
      () async {
    final age = await run('age_calculator',
        fields: {'date': '2024-01-31', 'to': '2024-03-01'});
    expect(age.text, contains('0 years, 1 months, 1 days'));
    final fwd = await run('date_difference_calculator',
        fields: {'date': '2024-01-31', 'to': '2024-03-01'});
    final rev = await run('date_difference_calculator',
        fields: {'date': '2024-03-01', 'to': '2024-01-31'});
    expect(fwd.text, contains('Calendar: 0 years, 1 months, 1 days'));
    expect(rev.text, contains('Calendar: 0 years, 1 months, 1 days'));
    expect(rev.bigNumber, fwd.bigNumber);
  });

  test('(3) find & replace literal plain modes, safe regex groups', () async {
    final plain = await run('find_and_replace_text',
        text: 'aA',
        fields: {'find': 'a', 'replace': r'$1'},
        choice: 'Plain');
    expect(plain.text, r'$1$1');
    final cased = await run('find_and_replace_text',
        text: 'aA',
        fields: {'find': 'a', 'replace': r'$1'},
        choice: 'Match case');
    expect(cased.text, r'$1A');
    final regex = await run('find_and_replace_text',
        text: 'abc123',
        fields: {'find': r'([a-z]+)(\d+)', 'replace': r'$2-$1-$9-$$'},
        choice: 'Regex');
    expect(regex.text, r'123-abc-$9-$');
  });

  test('(4) CSV to JSON keeps IDs, non-finite, dup headers, extra columns',
      () async {
    final r = await run('csv_to_json',
        text: 'id,name,name\n007,NaN,Infinity,zzz\n');
    final rows = jsonDecode(r.text!) as List;
    expect(rows.single, {
      'id': '007',
      'name': 'NaN',
      'name_2': 'Infinity',
      'column_4': 'zzz',
    });
    expect(r.note, contains('extra column'));
    expect(r.note, contains('duplicate header'));
  });

  test('(5) INI parser does not crash', () async {
    await expectToolError('ini_to_json', text: 'a=1\n[a]\nb=2');
    await expectToolError('ini_to_json', text: '[]\nb=2');
    final quote = await run('ini_to_json', text: 'x="');
    expect(quote.text, contains(r'"\""'));
    final nan = await run('ini_to_json', text: 'x=NaN');
    expect(nan.text, contains('"NaN"'));
  });

  test('(6) HTML entities with huge codepoints do not crash', () async {
    final r = await run('html_to_text',
        text: '&#999999999; &#xD800; &#65;');
    expect(r.text, contains('�'));
    expect(r.text, contains('A'));
  });

  test('(7) CSS minifier keeps calc, media queries, selectors, urls',
      () async {
    final r = await run('css_minifier',
        text: '@media screen and (min-width: 600px) { '
            'a :hover { width: calc(100% - 10px); '
            'background: url(http://x.test/a.png); } }');
    expect(r.text, contains('and (min-width:600px)'));
    expect(r.text, contains('a :hover'));
    expect(r.text, contains('calc(100% - 10px)'));
    expect(r.text, contains('url(http://x.test/a.png)'));
  });

  test('(7) JS minifier keeps regex literals and ASI newlines', () async {
    final r = await run('javascript_minifier',
        text: 'const r = /https?:\\/\\//; // comment\n'
            'function f() { return\n42; }\n'
            'a()\n'
            'b()\n'
            'let x = a / b / c;');
    expect(r.text, contains(r'/https?:\/\//'));
    expect(r.text, contains('return\n42'));
    expect(r.text, contains('a()\nb()'));
    expect(r.text, contains('a/b/c'));
    expect(r.text, isNot(contains('comment')));
  });

  test('(7) SQL formatter never splits inside string literals', () async {
    final r = await run('sql_formatter',
        text: "select name, 'a  FROM  b' as x from t "
            "where note = 'x AND y'");
    expect(r.text, contains("'a  FROM  b'"));
    expect(r.text, contains("'x AND y'"));
    expect(r.text, contains('\nFROM t'));
  });

  test('(8) loan and compound validate inputs', () async {
    await expectToolError('loan_emi_calculator',
        fields: {'amount': '1000', 'rate': '-5', 'years': '2'});
    await expectToolError('loan_emi_calculator',
        fields: {'amount': '1000', 'rate': '5', 'years': '0.01'});
    await expectToolError('compound_interest_calculator', fields: {
      'amount': '1000',
      'rate': '5',
      'years': '2',
      'monthly': '-10'
    });
    await expectToolError('compound_interest_calculator',
        fields: {'amount': '1000', 'rate': '10000', 'years': '200'});
  });

  test('(9) prime, GCD/LCM and random ranges are safe', () async {
    await expectToolError('prime_number_checker',
        text: '99999999999999999999');
    await expectToolError('prime_number_checker', text: '7.9');
    final prime = await run('prime_number_checker', text: '97');
    expect(prime.bigNumber, 'Prime');
    await expectToolError('gcd_lcm_calculator', text: '24.5 36');
    final big = await run('gcd_lcm_calculator',
        text: '1180591620717411303424 36893488147419103232');
    expect(big.bigNumber, '36893488147419103232');
    final random = await run('random_number_generator',
        fields: {'min': '1', 'max': '10000000000', 'count': '5'});
    for (final line in random.text!.split('\n')) {
      final v = int.parse(line);
      expect(v, inInclusiveRange(1, 10000000000));
    }
    final dice = await run('dice_roller', fields: {'sides': '5000000000'});
    expect(int.parse(dice.bigNumber!),
        inInclusiveRange(1, 5000000000));
  });

  test('(10) markdown to HTML escapes code, urls and alt text', () async {
    final r = await run('markdown_to_html',
        text: '`a < b` [x](https://e.test/"onclick="evil) '
            '![a"b](javascript:alert(1))');
    expect(r.text, contains('<code>a &lt; b</code>'));
    expect(r.text, isNot(contains('"onclick="')));
    expect(r.text, contains('alt="a&quot;b"'));
    expect(r.text, contains('src="#"'));
  });

  test('(11) pair converters expose and honour reverse choices', () async {
    for (final id in [
      'meter_to_feet', 'km_to_miles', 'kg_to_pounds', 'grams_to_ounces',
      'liters_to_gallons', 'ml_to_fluid_ounces', 'celsius_to_fahrenheit',
      'celsius_to_kelvin', 'hectares_to_acres', 'sq_meters_to_sq_feet',
      'km_h_to_mph', 'knots_to_km_h', 'mb_to_gb', 'mbps_to_mb_s',
      'inch_to_mm', 'yards_to_meters', 'stone_to_kg', 'tons_to_kg',
      'cups_to_ml', 'tablespoons_to_ml', 'teaspoons_to_ml', 'psi_to_bar',
      'hp_to_kw', 'btu_to_kwh', 'radians_to_degrees', 'hz_to_rpm',
      'mpg_to_l_100km', 'eu_to_us_shoe_size', 'shoe_size_converter',
    ]) {
      expect(textDevChoices[id], isNotNull, reason: id);
      expect(textDevChoices[id]!.length, greaterThanOrEqualTo(2),
          reason: id);
    }
    expect(textDevFields['timer'], isNotNull);
    expect(textDevFields['gcd_lcm_calculator'], isNotNull);
    final km = await run('km_to_miles',
        fields: {'value': '1'}, choice: 'miles → km');
    expect(km.bigNumber, contains('1.609344 km'));
    final shoe = await run('eu_to_us_shoe_size',
        fields: {'value': '8.5'}, choice: 'US men → EU');
    expect(shoe.bigNumber, contains('EU 42'));
    final shoe2 = await run('shoe_size_converter',
        fields: {'value': '8.5'}, choice: 'US men → EU');
    expect(shoe2.bigNumber, contains('EU 42'));
  });

  test('(12) invalid calendar dates are rejected', () async {
    await expectToolError('age_calculator',
        fields: {'date': '2026-02-31', 'to': '2027-01-01'});
    await expectToolError('date_difference_calculator',
        fields: {'date': '2026-04-31', 'to': '2026-05-01'});
  });

  test('(13) XPath positional predicate is per parent, no duplicates',
      () async {
    final r = await run('xpath_tester',
        text: '<root><shelf><book>A</book><book>B</book></shelf>'
            '<shelf><book>C</book><book>D</book></shelf></root>',
        fields: {'pattern': '//book[1]'});
    expect(r.bigNumber, '2');
    expect(r.text, contains('A'));
    expect(r.text, contains('C'));
    expect(r.text, isNot(contains('>B<')));
    final dup = await run('xpath_tester',
        text: '<root><a><a><book>X</book></a></a></root>',
        fields: {'pattern': '//a//book'});
    expect(dup.bigNumber, '1');
  });

  test('(14) certificate CA, IPv6 SAN and EC key size', () async {
    final r = await run('certificate_decoder', text: _testCertPem());
    expect(r.text, contains('CA: no'));
    expect(r.text, contains('2001:db8::1'));
    expect(r.text, contains('EC 256 bits (P-256)'));
  });

  test('(15) word counting supports Arabic, Urdu and CJK', () async {
    expect((await run('word_counter', text: 'مرحبا بالعالم')).bigNumber,
        '2');
    expect((await run('word_counter', text: 'یہ ایک ٹیسٹ ہے')).bigNumber,
        '4');
    expect((await run('word_counter', text: '你好世界')).bigNumber, '4');
    final chars = await run('character_counter', text: 'مرحبا 123');
    expect(chars.text, contains('Letters: 5'));
  });

  test('(16) cooking converter rejects unknown ingredients', () async {
    await expectToolError('cooking_converter', fields: {
      'value': '1',
      'from': 'cup',
      'to': 'g',
      'ingredient': 'unobtainium'
    });
    final flour = await run('cooking_converter', fields: {
      'value': '1',
      'from': 'cup',
      'to': 'g',
      'ingredient': 'flour'
    });
    expect(flour.bigNumber, contains('125'));
  });

  test('(17) fraction parser sign and non-finite values', () async {
    final r = await run('fraction_calculator', fields: {'a': '-0 1/2'});
    expect(r.bigNumber, '-1/2');
    await expectToolError('fraction_calculator',
        fields: {'a': 'Infinity'});
    await expectToolError('fraction_calculator', fields: {'a': 'NaN'});
  });

  test('(18) color parser keeps alpha and rejects malformed hsl', () async {
    final hex8 = await run('hex_to_rgb', text: '#FF000080');
    expect(hex8.text, contains('#FF000080'));
    expect(hex8.text, contains('Alpha: 50%'));
    final hex4 = await run('hex_to_rgb', text: '#F008');
    expect(hex4.text, contains('#FF000088'));
    final hsla = await run('hex_to_rgb', text: 'hsla(120, 100%, 25%, 0.5)');
    expect(hsla.text, contains('Alpha: 50%'));
    await expectToolError('hex_to_rgb', text: 'hsl(1.2.3, 50%, 50%)');
  });

  test('(19) JSON to YAML quoting and JSON to XML names/empty lists',
      () async {
    final yaml = await run('json_to_yaml',
        text: '{"a: b":"yes","n":"0123","d":"2026-01-01","e":""}');
    expect(yaml.text, contains('"a: b": "yes"'));
    expect(yaml.text, contains('"0123"'));
    expect(yaml.text, contains('"2026-01-01"'));
    final xml = await run('json_to_xml',
        text: '{"123abc":1,"items":[],"xmlThing":"x"}');
    expect(xml.text, contains('<_123abc>1</_123abc>'));
    expect(xml.text, contains('<items></items>'));
    expect(xml.text, contains('<_xmlThing>x</_xmlThing>'));
  });

  test('(20) Base32 invalid lengths and padding are rejected', () async {
    expect(
        (await run('base32_converter', text: 'MY======', choice: 'Decode'))
            .text,
        'f');
    await expectToolError('base32_converter',
        text: 'MZX', choice: 'Decode');
    await expectToolError('base32_converter',
        text: 'MY=====', choice: 'Decode');
    await expectToolError('base32_converter',
        text: 'MZ======', choice: 'Decode');
  });

  test('low items: reading time, aspect, roman, words, calculator',
      () async {
    final reading = await run('reading_time_calculator',
        text: List.filled(199, 'word').join(' '),
        fields: {'wpm': '200'});
    expect(reading.bigNumber, '1 min 0 sec');
    final aspect = await run('aspect_ratio_calculator',
        fields: {'width': '1.5', 'height': '1'});
    expect(aspect.bigNumber, '3:2');
    await expectToolError('roman_numeral_converter', text: 'MMMM');
    final words = await run('number_to_words_converter', text: '-0.5');
    expect(words.text, 'Minus zero point five');
    final calc = await run('scientific_calculator', text: '-2^2');
    expect(calc.bigNumber, '-4');
    final tabs = await run('scientific_calculator', text: '2\t+\t3');
    expect(tabs.bigNumber, '5');
    await expectToolError('scientific_calculator', text: 'asin(2)');
  });

  test('low items: timezone, cron, env, braille, morse', () async {
    final tz = await run('timezone_converter', fields: {
      'date': '2026-01-01 10:00:30',
      'from': 'Asia/Dubai',
      'to': 'Asia/Kathmandu'
    });
    expect(tz.text, contains('1h 45m'));
    expect(tz.text, contains(':30'));
    final cron = await run('cron_expression_parser', text: '0 9 */1 * 1');
    expect(cron.text, contains('on Monday'));
    expect(cron.text, isNot(contains('day-of-month')));
    final env = await run('env_file_editor',
        text: 'A="x # y"\nB=plain # comment\nC="a\\"b"');
    expect(env.text, contains('A="x # y"'));
    expect(env.text, contains('B=plain'));
    expect(env.text, contains(r'C="a\"b"'));
    final braille = await run('braille_converter', text: '1a');
    expect(braille.text, '⠼⠁⠰⠁');
    final back = await run('braille_converter',
        text: braille.text!, choice: 'Decode');
    expect(back.text, '1a');
    final morse = await run('morse_code_converter', text: 'sos~');
    expect(morse.note, contains('dropped'));
  });
}

// Minimal X.509-shaped DER: EC P-256 key, IPv6 SAN, basicConstraints
// with only a pathLen of 1 (which must NOT read as CA: yes).
String _testCertPem() {
  List<int> tlv(int tag, List<int> content) {
    final len = content.length;
    final header = len < 128
        ? [tag, len]
        : [tag, 0x81, len];
    return [...header, ...content];
  }

  List<int> oid(List<int> parts) {
    final body = <int>[parts[0] * 40 + parts[1]];
    for (final part in parts.skip(2)) {
      final stack = <int>[part & 0x7F];
      var v = part >> 7;
      while (v > 0) {
        stack.insert(0, 0x80 | (v & 0x7F));
        v >>= 7;
      }
      body.addAll(stack);
    }
    return tlv(0x06, body);
  }

  List<int> seq(List<List<int>> children) =>
      tlv(0x30, children.expand((c) => c).toList());
  List<int> name(String cn) => seq([
        tlv(0x31, seq([oid([2, 5, 4, 3]), tlv(0x0C, utf8.encode(cn))]))
      ]);
  final sigAlg = seq([oid([1, 2, 840, 10045, 4, 3, 2])]);
  final spki = seq([
    seq([oid([1, 2, 840, 10045, 2, 1]), oid([1, 2, 840, 10045, 3, 1, 7])]),
    tlv(0x03, [0, 4, ...List.filled(64, 7)]),
  ]);
  final san = seq([
    oid([2, 5, 29, 17]),
    tlv(
        0x04,
        seq([
          tlv(0x87, [
            0x20, 0x01, 0x0D, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1
          ])
        ])),
  ]);
  final basic = seq([
    oid([2, 5, 29, 19]),
    tlv(0x04, seq([tlv(0x02, [1])])),
  ]);
  final tbs = seq([
    tlv(0xA0, tlv(0x02, [2])),
    tlv(0x02, [1]),
    sigAlg,
    name('Issuer'),
    seq([
      tlv(0x17, ascii.encode('250101000000Z')),
      tlv(0x17, ascii.encode('350101000000Z')),
    ]),
    name('Subject'),
    spki,
    tlv(0xA3, seq([san, basic])),
  ]);
  final cert = seq([tbs, sigAlg, tlv(0x03, [0, 1])]);
  final b64 = base64Encode(cert);
  final lines = [
    for (var k = 0; k < b64.length; k += 64)
      b64.substring(k, k + 64 > b64.length ? b64.length : k + 64)
  ];
  return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}'
      '\n-----END CERTIFICATE-----';
}
