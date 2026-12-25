// Vorinkit engines: Text & writing, Developer & data, Units & converters,
// Color & design, Math/date/time (175 tools). Pure Dart, fully offline.
//
// Input conventions:
//  - input.text   : main text (or a number / color / code, per tool).
//  - input.fields : named fields, documented in [textDevFields] below as
//                   'key:Label' entries. The UI should render one input per
//                   entry; tools not listed need only input.text (and maybe
//                   input.choice / input.slider / input.files).
//  - input.choice : segmented choice. Accepted values are noted per tool in
//                   [textDevChoices]; empty choice = sensible default.
//  - input.slider : 0..1 amount where noted (summarizer length, palette
//                   saturation, shadow opacity fallback, ...).
//  - input.files  : image file for color_picker_from_image and
//                   social_media_image_resizer.
//
// SPECIAL_UI tools (need a dedicated screen; handler is a fallback only):
//  - text_to_speech, speech_to_text : throw ToolError pointing at the
//    Speak/Listen button (flutter_tts / speech_to_text live in the UI layer).
//  - stopwatch, timer               : live ticking UI; handler returns a
//    plain description, never a fake elapsed time.
//  - countdown_timer                : live UI, but handler really computes
//    the remaining time to the target date when run.
//  - world_clock                    : handler returns real current times for
//    a zone list; UI may tick it live.
//  - markdown_preview               : handler returns a plain-text rendering
//    summary; rich rendering belongs to the UI layer.

import 'dart:convert';
import 'dart:math' as math;

import 'package:csv/csv.dart';
import 'package:image/image.dart' as img;
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:toml/toml.dart';
import 'package:xml/xml.dart';
import 'package:yaml/yaml.dart';

import '../core/types.dart';

/// Field keys + labels per tool ('key:Label'), for tools needing fields.
const Map<String, List<String>> textDevFields = {
  // Text & writing
  'text_diff_checker': ['b:Second text (or paste after a --- line)'],
  'find_and_replace_text': ['find:Find', 'replace:Replace with'],
  'lorem_ipsum_generator': ['count:How many'],
  'reading_time_calculator': ['wpm:Words per minute (default 200)'],
  'text_repeater': ['count:Repeat count', 'separator:Separator (optional)'],
  'random_word_generator': ['count:How many words'],
  'offline_text_summarizer_extractive': ['count:Sentences to keep (optional)'],
  // Developer & data
  'json_to_xml': ['root:Root element name (optional)'],
  'csv_viewer_editor': [
    'sort_column:Sort by column (name or number, optional)',
    'filter:Keep rows containing (optional)',
  ],
  'regex_tester': ['pattern:Regular expression', 'flags:Flags (i, m, s)'],
  'uuid_generator': ['count:How many'],
  'ulid_generator': ['count:How many'],
  'http_status_codes_reference': ['code:Status code (blank = full list)'],
  'jsonpath_tester': ['pattern:JSONPath (e.g. \$.store.book[*].title)'],
  'xpath_tester': ['pattern:XPath (e.g. //book/title)'],
  'env_file_editor': [
    'set_key:Set variable (optional)',
    'set_value:Value',
    'remove_key:Remove variable (optional)',
  ],
  // Units & converters: generic converters use value/from/to.
  'length_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'weight_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'temperature_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'area_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'volume_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'speed_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'time_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'data_size_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'pressure_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'energy_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'power_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'angle_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'frequency_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'fuel_economy_converter': ['value:Value', 'from:From unit', 'to:To unit'],
  'cooking_converter': [
    'value:Value',
    'from:From unit',
    'to:To unit',
    'ingredient:Ingredient for grams (water/flour/sugar/butter/rice/honey)',
  ],
  'shoe_size_converter': [
    'value:Size',
    'from:System (eu/us_men/us_women/uk/cm)',
    'to:System',
  ],
  'cm_to_inch': ['value:Value'],
  'meter_to_feet': ['value:Value'],
  'km_to_miles': ['value:Value'],
  'kg_to_pounds': ['value:Value'],
  'grams_to_ounces': ['value:Value'],
  'liters_to_gallons': ['value:Value'],
  'ml_to_fluid_ounces': ['value:Value'],
  'celsius_to_fahrenheit': ['value:Value'],
  'celsius_to_kelvin': ['value:Value'],
  'hectares_to_acres': ['value:Value'],
  'sq_meters_to_sq_feet': ['value:Value'],
  'km_h_to_mph': ['value:Value'],
  'knots_to_km_h': ['value:Value'],
  'mb_to_gb': ['value:Value'],
  'mbps_to_mb_s': ['value:Value'],
  'inch_to_mm': ['value:Value'],
  'yards_to_meters': ['value:Value'],
  'stone_to_kg': ['value:Value'],
  'tons_to_kg': ['value:Value'],
  'cups_to_ml': ['value:Value'],
  'tablespoons_to_ml': ['value:Value'],
  'teaspoons_to_ml': ['value:Value'],
  'psi_to_bar': ['value:Value'],
  'hp_to_kw': ['value:Value'],
  'btu_to_kwh': ['value:Value'],
  'radians_to_degrees': ['value:Value'],
  'hz_to_rpm': ['value:Value'],
  'mpg_to_l_100km': ['value:Value'],
  'eu_to_us_shoe_size': ['value:EU size'],
  'ring_size_converter': [
    'value:Size',
    'from:System (us/eu/uk/jp/mm)',
    'to:System',
  ],
  'paper_size_converter': [
    'from:Paper size (A4, Letter, ...)',
    'to:Compare with (optional)',
  ],
  'screen_size_ppi_converter': [
    'diagonal:Diagonal (inches)',
    'width:Width (px)',
    'height:Height (px)',
  ],
  // Color & design (color may also be typed in input.text)
  'hex_to_rgb': ['color:Color'],
  'rgb_to_hex': ['color:Color (r, g, b)'],
  'hex_to_hsl': ['color:Color'],
  'rgb_to_cmyk': ['color:Color'],
  'color_picker_from_image': [
    'x:X position % (0-100)',
    'y:Y position % (0-100)',
  ],
  'color_palette_generator': ['color:Base color'],
  'gradient_generator': [
    'color:Start color',
    'color2:End color',
    'count:Steps',
  ],
  'color_contrast_checker': ['color:Text color', 'color2:Background color'],
  'color_blindness_simulator': ['color:Color'],
  'shades_tints_generator': ['color:Color', 'count:Steps each way'],
  'css_gradient_code_generator': [
    'color:Start color',
    'color2:End color',
    'angle:Angle (deg)',
  ],
  'aspect_ratio_calculator': [
    'width:Width',
    'height:Height',
    'target_width:New width (optional)',
    'target_height:New height (optional)',
  ],
  'ppi_calculator': [
    'diagonal:Diagonal (inches)',
    'width:Width (px)',
    'height:Height (px)',
  ],
  'px_to_rem_converter': ['value:px value', 'base:Root font size (default 16)'],
  'css_shadow_generator': [
    'x:X offset (px)',
    'y:Y offset (px)',
    'blur:Blur (px)',
    'spread:Spread (px)',
    'color:Color',
    'opacity:Opacity 0-1',
  ],
  'border_radius_generator': [
    'value:Radius (px)',
    'top_left:Top-left',
    'top_right:Top-right',
    'bottom_right:Bottom-right',
    'bottom_left:Bottom-left',
  ],
  'placeholder_image_generator': [
    'width:Width (px)',
    'height:Height (px)',
    'color:Background color',
    'label:Text on image (optional)',
  ],
  // Math, date & time
  'scientific_calculator': ['expression:Expression (or type in main text)'],
  'percentage_calculator': ['a:First number', 'b:Second number'],
  'discount_calculator': ['amount:Price', 'rate:Discount %'],
  'tip_calculator': ['amount:Bill amount', 'rate:Tip %', 'count:People'],
  'loan_emi_calculator': [
    'amount:Loan amount',
    'rate:Yearly interest %',
    'years:Years',
  ],
  'compound_interest_calculator': [
    'amount:Starting amount',
    'rate:Yearly interest %',
    'years:Years',
    'monthly:Monthly deposit (optional)',
  ],
  'bmi_calculator': ['weight:Weight (kg)', 'height:Height (cm)'],
  'age_calculator': [
    'date:Date of birth (YYYY-MM-DD)',
    'to:On date (optional)',
  ],
  'date_difference_calculator': ['date:Start date', 'to:End date'],
  'add_subtract_days': ['date:Date', 'count:Days (+/-)'],
  'countdown_timer': ['date:Target date/time', 'label:Event name (optional)'],
  'timezone_converter': [
    'date:Date/time (YYYY-MM-DD HH:MM)',
    'from:From zone (e.g. Asia/Dubai)',
    'to:To zone (e.g. America/New_York)',
  ],
  'fraction_calculator': ['a:First fraction (e.g. 3/4)', 'b:Second fraction'],
  'quadratic_equation_solver': ['a:a (x²)', 'b:b (x)', 'c:c'],
  'triangle_calculator': ['a:Side a', 'b:Side b', 'c:Side c'],
  'geometry_area_calculator': [
    'a:Side / length / base',
    'b:Width / height',
    'c:Trapezoid height',
    'radius:Radius',
  ],
  'geometry_volume_calculator': [
    'a:Side / length',
    'b:Width',
    'c:Height',
    'radius:Radius',
  ],
  'random_number_generator': ['min:Minimum', 'max:Maximum', 'count:How many'],
  'dice_roller': ['sides:Sides per die', 'count:Number of dice'],
  'coin_flip': ['count:Number of flips'],
  'timer': ['count:Minutes'],
  'gcd_lcm_calculator': ['a:First number', 'b:Second number'],
  'prime_number_checker': ['value:Number'],
  'factorial_calculator': ['value:Number'],
};

/// Accepted input.choice values per tool (first = default when empty).
const Map<String, List<String>> textDevChoices = {
  'reverse_text': ['Letters', 'Words'],
  'morse_code_converter': ['Encode', 'Decode'],
  'braille_converter': ['Encode', 'Decode'],
  'sort_lines': [
    'A to Z',
    'Z to A',
    'Shortest first',
    'Longest first',
    'Numeric',
  ],
  'find_and_replace_text': ['Plain', 'Regex', 'Match case'],
  'text_diff_checker': ['Lines', 'Words'],
  'lorem_ipsum_generator': ['Paragraphs', 'Sentences', 'Words'],
  'base32_converter': ['Encode', 'Decode'],
  'hex_encoder_decoder': ['Encode', 'Decode'],
  'binary_encoder_decoder': ['Encode', 'Decode'],
  'gitignore_generator': [
    'Flutter',
    'Node',
    'Python',
    'Android',
    'Rust',
    'macOS',
    'Windows',
    'VS Code',
  ],
  'cm_to_inch': ['cm → inch', 'inch → cm'],
  'meter_to_feet': ['meters → feet', 'feet → meters'],
  'km_to_miles': ['km → miles', 'miles → km'],
  'kg_to_pounds': ['kg → pounds', 'pounds → kg'],
  'grams_to_ounces': ['grams → ounces', 'ounces → grams'],
  'liters_to_gallons': ['liters → US gallons', 'US gallons → liters'],
  'ml_to_fluid_ounces': ['ml → fl oz', 'fl oz → ml'],
  'celsius_to_fahrenheit': ['°C → °F', '°F → °C'],
  'celsius_to_kelvin': ['°C → K', 'K → °C'],
  'hectares_to_acres': ['hectares → acres', 'acres → hectares'],
  'sq_meters_to_sq_feet': ['m² → ft²', 'ft² → m²'],
  'km_h_to_mph': ['km/h → mph', 'mph → km/h'],
  'knots_to_km_h': ['knots → km/h', 'km/h → knots'],
  'mb_to_gb': ['MB → GB', 'GB → MB'],
  'mbps_to_mb_s': ['Mbps → MB/s', 'MB/s → Mbps'],
  'inch_to_mm': ['inches → mm', 'mm → inches'],
  'yards_to_meters': ['yards → meters', 'meters → yards'],
  'stone_to_kg': ['stone → kg', 'kg → stone'],
  'tons_to_kg': ['US tons → kg', 'kg → US tons'],
  'cups_to_ml': ['cups → ml', 'ml → cups'],
  'tablespoons_to_ml': ['tablespoons → ml', 'ml → tablespoons'],
  'teaspoons_to_ml': ['teaspoons → ml', 'ml → teaspoons'],
  'psi_to_bar': ['psi → bar', 'bar → psi'],
  'hp_to_kw': ['hp → kW', 'kW → hp'],
  'btu_to_kwh': ['BTU → kWh', 'kWh → BTU'],
  'radians_to_degrees': ['radians → degrees', 'degrees → radians'],
  'hz_to_rpm': ['Hz → rpm', 'rpm → Hz'],
  'mpg_to_l_100km': ['MPG (US) → L/100km', 'L/100km → MPG (US)'],
  'eu_to_us_shoe_size': ['EU → US men', 'US men → EU'],
  'shoe_size_converter': ['EU → US men', 'US men → EU'],
  'social_media_image_resizer': [
    'Instagram post 1080×1080',
    'Instagram portrait 1080×1350',
    'Instagram story 1080×1920',
    'X post 1600×900',
    'Facebook post 1200×630',
    'YouTube thumbnail 1280×720',
    'LinkedIn post 1200×627',
    'TikTok 1080×1920',
    'Pinterest pin 1000×1500',
  ],
  'color_palette_generator': [
    'Complementary',
    'Analogous',
    'Triadic',
    'Tetradic',
    'Monochrome',
    'Split complementary',
  ],
  'px_to_rem_converter': ['px → rem', 'rem → px'],
  'css_shadow_generator': ['Outer', 'Inset'],
  'css_gradient_code_generator': ['Linear', 'Radial'],
  'percentage_calculator': ['% of', 'What % is', '% change'],
  'compound_interest_calculator': ['Yearly', 'Monthly', 'Daily'],
  'bmi_calculator': ['Metric (kg, cm)', 'Imperial (lb, in)'],
  'fraction_calculator': ['Add', 'Subtract', 'Multiply', 'Divide'],
  'geometry_area_calculator': [
    'Rectangle',
    'Square',
    'Triangle',
    'Circle',
    'Trapezoid',
    'Ellipse',
  ],
  'geometry_volume_calculator': [
    'Box',
    'Cube',
    'Sphere',
    'Cylinder',
    'Cone',
    'Pyramid',
  ],
  'random_number_generator': ['Whole numbers', 'Decimals'],
};
// Pair converters also accept choice containing 'swap'/'reverse' or the
// reversed 'X → Y' label to flip direction.

// ---------------------------------------------------------------- helpers

typedef _Fn = Future<ToolResult> Function(ToolInput i);

ToolHandler _h(_Fn f) => (input, onProgress) async {
  onProgress(0.1);
  final r = await f(input);
  onProgress(1);
  return r;
};

ToolHandler _s(ToolResult Function(ToolInput i) f) => _h((i) async => f(i));

String _req(ToolInput i, [String what = 'some text']) {
  final t = i.text.trim();
  if (t.isEmpty) throw ToolError('Type or paste $what first.');
  return i.text;
}

String _reqTrim(ToolInput i, [String what = 'some text']) =>
    _req(i, what).trim();

/// Number from a field, falling back to input.text when [textOk].
double _num(ToolInput i, String key, {double? def, bool textOk = false}) {
  var raw = i.field(key);
  if (raw.isEmpty && textOk) raw = i.text.trim();
  if (raw.isEmpty) {
    if (def != null) return def;
    throw ToolError('Enter a number for "$key".');
  }
  final v = double.tryParse(raw.replaceAll(',', ''));
  if (v == null || !v.isFinite) {
    throw ToolError('"$raw" is not a valid number.');
  }
  return v;
}

int _int(ToolInput i, String key, {int? def, bool textOk = false}) {
  final v = _num(i, key, def: def?.toDouble(), textOk: textOk);
  return v.round();
}

/// Compact number formatting: up to [dp] decimals, no trailing zeros,
/// thousands separators for the integer part when large.
String _fmt(double v, [int dp = 6]) {
  if (!v.isFinite) return v.toString();
  if (v != 0 && (v.abs() >= 1e15 || v.abs() < 1e-6)) {
    return v.toStringAsExponential(6).replaceAll(RegExp(r'\.?0+e'), 'e');
  }
  var s = v.toStringAsFixed(dp);
  if (s.contains('.'))
    s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  if (s == '-0') s = '0';
  final neg = s.startsWith('-');
  final parts = (neg ? s.substring(1) : s).split('.');
  final ip = parts[0];
  if (ip.length > 4) {
    final buf = StringBuffer();
    for (var k = 0; k < ip.length; k++) {
      if (k > 0 && (ip.length - k) % 3 == 0) buf.write(',');
      buf.write(ip[k]);
    }
    parts[0] = buf.toString();
  }
  return '${neg ? '-' : ''}${parts.join('.')}';
}

String _money(double v) {
  final s = v.abs().toStringAsFixed(2);
  final parts = s.split('.');
  final ip = parts[0];
  final buf = StringBuffer(v < 0 ? '-' : '');
  for (var k = 0; k < ip.length; k++) {
    if (k > 0 && (ip.length - k) % 3 == 0) buf.write(',');
    buf.write(ip[k]);
  }
  return '$buf.${parts[1]}';
}

List<String> _lines(String t) =>
    t.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

List<String> _words(String t) => RegExp(
  r"[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF\u3040-\u30FF]|[\p{L}\p{M}\p{N}]+(?:['’\u200C-][\p{L}\p{M}\p{N}]+)*",
  unicode: true,
).allMatches(t).map((m) => m.group(0)!).toList();

List<String> _sentences(String t) => t
    .replaceAll(RegExp(r'\s+'), ' ')
    .split(
      RegExp(
        r'(?<=[.!?؟۔])\s+(?=[A-Z0-9"“\u0600-\u06FF\u0750-\u077F])|(?<=[。！？])\s*(?=\S)',
      ),
    )
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

final _rng = math.Random.secure();

/// Uniform random BigInt in [0, bound) — Random.nextInt caps at 2^32.
BigInt _randBelow(BigInt bound) {
  if (bound <= BigInt.from(4294967296)) {
    return BigInt.from(_rng.nextInt(bound.toInt()));
  }
  final bits = bound.bitLength;
  while (true) {
    var v = BigInt.zero;
    var remaining = bits;
    while (remaining > 0) {
      final take = remaining >= 8 ? 8 : remaining;
      v = (v << take) | BigInt.from(_rng.nextInt(1 << take));
      remaining -= take;
    }
    if (v < bound) return v;
  }
}

ToolResult _big(String number, String label, [String? text, String? note]) =>
    ToolResult(bigNumber: number, bigLabel: label, text: text, note: note);

DateTime _parseDate(String raw, String what) {
  final s = raw.trim().replaceAll('/', '-');
  // Validate components first: DateTime.parse silently rolls 2026-02-31
  // over to 3 March instead of rejecting it.
  final m = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[T ](\d{1,2}):(\d{2})(?::(\d{2}))?)?',
  ).firstMatch(s);
  if (m != null) {
    final year = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    final day = int.parse(m.group(3)!);
    final hour = m.group(4) == null ? 0 : int.parse(m.group(4)!);
    final minute = m.group(5) == null ? 0 : int.parse(m.group(5)!);
    final second = m.group(6) == null ? 0 : int.parse(m.group(6)!);
    final daysInMonth = (month >= 1 && month <= 12)
        ? DateTime(year, month + 1, 0).day
        : 0;
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > daysInMonth ||
        hour > 23 ||
        minute > 59 ||
        second > 59) {
      throw ToolError(
        '"$raw" is not a real calendar date. Check the day and month.',
      );
    }
  }
  var d = DateTime.tryParse(s.replaceFirst(' ', 'T'));
  d ??= DateTime.tryParse(s);
  if (d == null) {
    throw ToolError(
      'Could not read $what "$raw". Use YYYY-MM-DD (add HH:MM for a time).',
    );
  }
  return d;
}

/// Whole calendar years/months/days from [start] to [end] (start <= end,
/// date parts only). Anchoring on clamped month addition keeps month-end
/// cases right: 31 Jan -> 1 Mar is 1 month + 1 day, never negative days.
(int, int, int) _calendarDiff(DateTime start, DateTime end) {
  final s = DateTime(start.year, start.month, start.day);
  final e = DateTime(end.year, end.month, end.day);
  DateTime addMonths(int months) {
    final total = s.year * 12 + (s.month - 1) + months;
    final y = total ~/ 12;
    final mo = total % 12 + 1;
    final lastDay = DateTime(y, mo + 1, 0).day;
    return DateTime(y, mo, s.day <= lastDay ? s.day : lastDay);
  }

  var months = (e.year - s.year) * 12 + (e.month - s.month);
  if (months < 0) months = 0;
  while (months > 0 && addMonths(months).isAfter(e)) {
    months--;
  }
  while (!addMonths(months + 1).isAfter(e)) {
    months++;
  }
  final anchor = addMonths(months);
  return (months ~/ 12, months % 12, e.difference(anchor).inDays);
}

String _dateStr(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _prettyDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year}';

String _timeStr(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

// ------------------------------------------------------- Text & writing

const _accentMap = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'æ': 'ae',
  'ç': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ß': 'ss',
  'œ': 'oe',
  'š': 's',
  'ž': 'z',
  'č': 'c',
  'ğ': 'g',
  'ı': 'i',
  'ş': 's',
  'ł': 'l',
  'đ': 'd',
  'þ': 'th',
  'ŕ': 'r',
  'ĺ': 'l',
  'ń': 'n',
  'ś': 's',
  'ź': 'z',
  'ż': 'z',
  'ą': 'a',
  'ę': 'e',
  'ő': 'o',
  'ű': 'u',
  'ă': 'a',
  'ș': 's',
  'ț': 't',
  'ĉ': 'c',
  'ĝ': 'g',
  'ĥ': 'h',
  'ĵ': 'j',
  'ŝ': 's',
  'ŭ': 'u',
  'ā': 'a',
  'ē': 'e',
  'ī': 'i',
  'ō': 'o',
  'ū': 'u',
  'ǎ': 'a',
  'ǐ': 'i',
  'ǒ': 'o',
  'ǔ': 'u',
  'ǧ': 'g',
};

String _stripAccents(String t) {
  final b = StringBuffer();
  for (final ch in t.split('')) {
    final lower = ch.toLowerCase();
    final rep = _accentMap[lower];
    if (rep == null) {
      b.write(ch);
    } else {
      b.write(ch == lower ? rep : rep.toUpperCase());
    }
  }
  return b.toString();
}

int _syllables(String word) {
  final w = word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (w.isEmpty) return 0;
  if (w.length <= 3) return 1;
  var count = RegExp(r'[aeiouy]+').allMatches(w).length;
  if (w.endsWith('e') && !w.endsWith('le') && count > 1) count--;
  return math.max(1, count);
}

String _decodeEntities(String s) {
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'copy': '©',
    'reg': '®',
    'trade': '™',
    'hellip': '…',
    'mdash': '—',
    'ndash': '–',
    'lsquo': '‘',
    'rsquo': '’',
    'ldquo': '“',
    'rdquo': '”',
    'laquo': '«',
    'raquo': '»',
    'deg': '°',
    'plusmn': '±',
    'times': '×',
    'divide': '÷',
    'euro': '€',
    'pound': '£',
    'yen': '¥',
    'cent': '¢',
    'sect': '§',
    'para': '¶',
    'middot': '·',
    'bull': '•',
    'larr': '←',
    'rarr': '→',
    'uarr': '↑',
    'darr': '↓',
    'harr': '↔',
    'minus': '−',
    'infin': '∞',
    'ne': '≠',
    'le': '≤',
    'ge': '≥',
    'asymp': '≈',
    'eacute': 'é',
    'egrave': 'è',
    'agrave': 'à',
    'ccedil': 'ç',
    'uuml': 'ü',
    'ouml': 'ö',
    'auml': 'ä',
    'szlig': 'ß',
    'ntilde': 'ñ',
  };
  return s.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (m) {
    final body = m.group(1)!;
    if (body.startsWith('#')) {
      final hex = body.startsWith('#x') || body.startsWith('#X');
      final n = int.tryParse(body.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
      // Huge codepoints and lone surrogates are not valid characters.
      if (n == null || n <= 0 || n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF)) {
        return '�';
      }
      return String.fromCharCode(n);
    }
    return named[body] ?? m.group(0)!;
  });
}

String _htmlToText(String html, {bool simple = false}) {
  var s = html;
  if (!simple) {
    s = s.replaceAll(
      RegExp(
        r'<(script|style|noscript)[^>]*>.*?</\1>',
        caseSensitive: false,
        dotAll: true,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ');
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(
      RegExp(
        r'</(p|div|h[1-6]|li|tr|section|article|header|footer|blockquote)>',
        caseSensitive: false,
      ),
      '\n\n',
    );
    s = s.replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ');
    s = s.replaceAll(RegExp(r'</(td|th)>', caseSensitive: false), '\t');
  }
  s = s.replaceAll(RegExp(r'<[^>]*>'), simple ? '' : ' ');
  s = _decodeEntities(s);
  if (simple) return s.trim();
  return s
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String _mdInline(String s) {
  // Input arrives HTML-escaped; code spans are stashed so emphasis/link
  // rules cannot rewrite inside them, and attribute values get their
  // quotes escaped so a URL cannot break out of href/src/alt.
  final codeSpans = <String>[];
  s = s.replaceAllMapped(RegExp(r'`([^`]+)`'), (m) {
    codeSpans.add('<code>${m.group(1)}</code>');
    return '\u0001${codeSpans.length - 1}\u0002';
  });
  String attr(String v) => v.replaceAll('"', '&quot;').replaceAll("'", '&#39;');
  String safeUrl(String v) {
    final u = v.trim();
    final lower = u.toLowerCase().replaceAll(RegExp(r'[\s\x00-\x1F]'), '');
    if (lower.startsWith('javascript:') ||
        lower.startsWith('vbscript:') ||
        lower.startsWith('data:text/html')) {
      return '#';
    }
    return attr(u);
  }

  s = s.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\(([^)]+)\)'),
    (m) => '<img src="${safeUrl(m.group(2)!)}" alt="${attr(m.group(1)!)}">',
  );
  s = s.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\(([^)]+)\)'),
    (m) => '<a href="${safeUrl(m.group(2)!)}">${m.group(1)}</a>',
  );
  s = s.replaceAllMapped(
    RegExp(r'\*\*([^*]+)\*\*|__([^_]+)__'),
    (m) => '<strong>${m.group(1) ?? m.group(2)}</strong>',
  );
  s = s.replaceAllMapped(
    RegExp(r'\*([^*]+)\*|_([^_]+)_'),
    (m) => '<em>${m.group(1) ?? m.group(2)}</em>',
  );
  s = s.replaceAllMapped(
    RegExp(r'~~([^~]+)~~'),
    (m) => '<del>${m.group(1)}</del>',
  );
  for (var k = 0; k < codeSpans.length; k++) {
    s = s.replaceAll('\u0001$k\u0002', codeSpans[k]);
  }
  return s;
}

String _escHtml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _markdownToHtml(String md) {
  final out = <String>[];
  final lines = _lines(md);
  var inCode = false;
  final code = <String>[];
  var listTag = '';
  void closeList() {
    if (listTag.isNotEmpty) {
      out.add('</$listTag>');
      listTag = '';
    }
  }

  for (var idx = 0; idx < lines.length; idx++) {
    final line = lines[idx];
    final t = line.trim();
    if (t.startsWith('```')) {
      if (inCode) {
        out.add('<pre><code>${_escHtml(code.join('\n'))}</code></pre>');
        code.clear();
        inCode = false;
      } else {
        closeList();
        inCode = true;
      }
      continue;
    }
    if (inCode) {
      code.add(line);
      continue;
    }
    if (t.isEmpty) {
      closeList();
      continue;
    }
    final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t);
    if (h != null) {
      closeList();
      final lvl = h.group(1)!.length;
      out.add('<h$lvl>${_mdInline(_escHtml(h.group(2)!))}</h$lvl>');
      continue;
    }
    if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(t)) {
      closeList();
      out.add('<hr>');
      continue;
    }
    if (t.startsWith('> ')) {
      closeList();
      out.add(
        '<blockquote>${_mdInline(_escHtml(t.substring(2)))}</blockquote>',
      );
      continue;
    }
    final ul = RegExp(r'^[-*+]\s+(.*)$').firstMatch(t);
    final ol = RegExp(r'^\d+[.)]\s+(.*)$').firstMatch(t);
    if (ul != null || ol != null) {
      final tag = ul != null ? 'ul' : 'ol';
      if (listTag != tag) {
        closeList();
        out.add('<$tag>');
        listTag = tag;
      }
      out.add('<li>${_mdInline(_escHtml((ul ?? ol)!.group(1)!))}</li>');
      continue;
    }
    // Simple table: header row followed by --- separator row.
    if (t.contains('|') &&
        idx + 1 < lines.length &&
        RegExp(r'^[\s|:-]+$').hasMatch(lines[idx + 1].trim()) &&
        lines[idx + 1].contains('-')) {
      closeList();
      List<String> cells(String r) => r
          .trim()
          .replaceAll(RegExp(r'^\||\|$'), '')
          .split('|')
          .map((c) => c.trim())
          .toList();
      final head = cells(t);
      out.add('<table>');
      out.add(
        '<thead><tr>${head.map((c) => '<th>${_mdInline(_escHtml(c))}</th>').join()}</tr></thead>',
      );
      out.add('<tbody>');
      idx += 2;
      while (idx < lines.length &&
          lines[idx].contains('|') &&
          lines[idx].trim().isNotEmpty) {
        out.add(
          '<tr>${cells(lines[idx]).map((c) => '<td>${_mdInline(_escHtml(c))}</td>').join()}</tr>',
        );
        idx++;
      }
      idx--;
      out.add('</tbody></table>');
      continue;
    }
    closeList();
    out.add('<p>${_mdInline(_escHtml(t))}</p>');
  }
  if (inCode) out.add('<pre><code>${_escHtml(code.join('\n'))}</code></pre>');
  closeList();
  return out.join('\n');
}

String _markdownPlain(String md) {
  final out = <String>[];
  var inCode = false;
  for (final line in _lines(md)) {
    var t = line.trimRight();
    if (t.trim().startsWith('```')) {
      inCode = !inCode;
      continue;
    }
    if (!inCode) {
      final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t.trim());
      if (h != null) {
        out.add('${'#' * h.group(1)!.length} ${h.group(2)}');
        continue;
      }
      t = t.replaceAll(RegExp(r'^\s*[-*+]\s+'), '• ');
      t = t.replaceAll(RegExp(r'^\s*>\s?'), '│ ');
      t = t.replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\(([^)]+)\)'),
        (m) => '${m.group(1)} (${m.group(2)})',
      );
      t = t.replaceAll(RegExp(r'(\*\*|__|\*|_|~~|`)'), '');
    }
    out.add(t);
  }
  return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

const _morse = {
  'a': '.-',
  'b': '-...',
  'c': '-.-.',
  'd': '-..',
  'e': '.',
  'f': '..-.',
  'g': '--.',
  'h': '....',
  'i': '..',
  'j': '.---',
  'k': '-.-',
  'l': '.-..',
  'm': '--',
  'n': '-.',
  'o': '---',
  'p': '.--.',
  'q': '--.-',
  'r': '.-.',
  's': '...',
  't': '-',
  'u': '..-',
  'v': '...-',
  'w': '.--',
  'x': '-..-',
  'y': '-.--',
  'z': '--..',
  '0': '-----',
  '1': '.----',
  '2': '..---',
  '3': '...--',
  '4': '....-',
  '5': '.....',
  '6': '-....',
  '7': '--...',
  '8': '---..',
  '9': '----.',
  '.': '.-.-.-',
  ',': '--..--',
  '?': '..--..',
  "'": '.----.',
  '!': '-.-.--',
  '/': '-..-.',
  '(': '-.--.',
  ')': '-.--.-',
  '&': '.-...',
  ':': '---...',
  ';': '-.-.-.',
  '=': '-...-',
  '+': '.-.-.',
  '-': '-....-',
  '_': '..--.-',
  '"': '.-..-.',
  '@': '.--.-.',
};

const _braille = {
  'a': '⠁',
  'b': '⠃',
  'c': '⠉',
  'd': '⠙',
  'e': '⠑',
  'f': '⠋',
  'g': '⠛',
  'h': '⠓',
  'i': '⠊',
  'j': '⠚',
  'k': '⠅',
  'l': '⠇',
  'm': '⠍',
  'n': '⠝',
  'o': '⠕',
  'p': '⠏',
  'q': '⠟',
  'r': '⠗',
  's': '⠎',
  't': '⠞',
  'u': '⠥',
  'v': '⠧',
  'w': '⠺',
  'x': '⠭',
  'y': '⠽',
  'z': '⠵',
  '1': '⠁',
  '2': '⠃',
  '3': '⠉',
  '4': '⠙',
  '5': '⠑',
  '6': '⠋',
  '7': '⠛',
  '8': '⠓',
  '9': '⠊',
  '0': '⠚',
  ',': '⠂',
  ';': '⠆',
  ':': '⠒',
  '.': '⠲',
  '!': '⠖',
  '?': '⠦',
  "'": '⠄',
  '-': '⠤',
  '(': '⠐⠣',
  ')': '⠐⠜',
};

const _nato = {
  'a': 'Alfa',
  'b': 'Bravo',
  'c': 'Charlie',
  'd': 'Delta',
  'e': 'Echo',
  'f': 'Foxtrot',
  'g': 'Golf',
  'h': 'Hotel',
  'i': 'India',
  'j': 'Juliett',
  'k': 'Kilo',
  'l': 'Lima',
  'm': 'Mike',
  'n': 'November',
  'o': 'Oscar',
  'p': 'Papa',
  'q': 'Quebec',
  'r': 'Romeo',
  's': 'Sierra',
  't': 'Tango',
  'u': 'Uniform',
  'v': 'Victor',
  'w': 'Whiskey',
  'x': 'Xray',
  'y': 'Yankee',
  'z': 'Zulu',
  '0': 'Zero',
  '1': 'One',
  '2': 'Two',
  '3': 'Three',
  '4': 'Four',
  '5': 'Five',
  '6': 'Six',
  '7': 'Seven',
  '8': 'Eight',
  '9': 'Nine',
  '.': 'Stop',
  ',': 'Comma',
  '-': 'Dash',
  '/': 'Slash',
  '@': 'At',
  ' ': '(space)',
};

const _loremWords = [
  'lorem',
  'ipsum',
  'dolor',
  'sit',
  'amet',
  'consectetur',
  'adipiscing',
  'elit',
  'sed',
  'do',
  'eiusmod',
  'tempor',
  'incididunt',
  'ut',
  'labore',
  'et',
  'dolore',
  'magna',
  'aliqua',
  'enim',
  'ad',
  'minim',
  'veniam',
  'quis',
  'nostrud',
  'exercitation',
  'ullamco',
  'laboris',
  'nisi',
  'aliquip',
  'ex',
  'ea',
  'commodo',
  'consequat',
  'duis',
  'aute',
  'irure',
  'in',
  'reprehenderit',
  'voluptate',
  'velit',
  'esse',
  'cillum',
  'fugiat',
  'nulla',
  'pariatur',
  'excepteur',
  'sint',
  'occaecat',
  'cupidatat',
  'non',
  'proident',
  'sunt',
  'culpa',
  'qui',
  'officia',
  'deserunt',
  'mollit',
  'anim',
  'id',
  'est',
  'laborum',
  'perspiciatis',
  'unde',
  'omnis',
  'iste',
  'natus',
  'error',
  'voluptatem',
  'accusantium',
  'doloremque',
  'laudantium',
  'totam',
  'rem',
  'aperiam',
  'eaque',
  'ab',
  'illo',
  'inventore',
  'veritatis',
  'quasi',
  'architecto',
  'beatae',
  'vitae',
  'dicta',
  'explicabo',
  'nemo',
  'ipsam',
  'quia',
  'voluptas',
  'aspernatur',
  'odit',
  'aut',
  'fugit',
  'consequuntur',
  'magni',
  'dolores',
  'eos',
  'ratione',
  'sequi',
  'nesciunt',
  'neque',
  'porro',
  'quisquam',
  'numquam',
  'eius',
  'modi',
  'tempora',
  'incidunt',
];

const _wordBank = [
  'amber',
  'anchor',
  'apricot',
  'arch',
  'atlas',
  'aurora',
  'bamboo',
  'beacon',
  'birch',
  'breeze',
  'bridge',
  'cactus',
  'candle',
  'canyon',
  'cedar',
  'cherry',
  'cipher',
  'cliff',
  'cloud',
  'cobalt',
  'comet',
  'compass',
  'copper',
  'coral',
  'cosmos',
  'cricket',
  'crystal',
  'cypress',
  'dahlia',
  'delta',
  'desert',
  'diamond',
  'dune',
  'eagle',
  'ember',
  'emerald',
  'falcon',
  'fern',
  'fjord',
  'flame',
  'flint',
  'forest',
  'fossil',
  'frost',
  'garden',
  'garnet',
  'glacier',
  'glow',
  'granite',
  'harbor',
  'hazel',
  'heron',
  'horizon',
  'indigo',
  'iris',
  'island',
  'ivory',
  'jasper',
  'juniper',
  'karma',
  'lagoon',
  'lantern',
  'lapis',
  'laurel',
  'lava',
  'lemon',
  'lilac',
  'linen',
  'lotus',
  'lunar',
  'magnet',
  'mango',
  'maple',
  'marble',
  'meadow',
  'mesa',
  'meteor',
  'mint',
  'mist',
  'mosaic',
  'moss',
  'nebula',
  'nectar',
  'nickel',
  'nomad',
  'oasis',
  'obsidian',
  'ocean',
  'olive',
  'onyx',
  'opal',
  'orbit',
  'orchid',
  'otter',
  'oyster',
  'palm',
  'papaya',
  'pearl',
  'pebble',
  'pepper',
  'petal',
  'pine',
  'pioneer',
  'plum',
  'polar',
  'pond',
  'poppy',
  'prairie',
  'prism',
  'quartz',
  'quill',
  'rain',
  'raven',
  'reef',
  'ridge',
  'river',
  'robin',
  'rocket',
  'rose',
  'ruby',
  'saffron',
  'sage',
  'sail',
  'sand',
  'sapphire',
  'satin',
  'sequoia',
  'shadow',
  'shell',
  'sierra',
  'silk',
  'silver',
  'sky',
  'slate',
  'solar',
  'sparrow',
  'spice',
  'spring',
  'spruce',
  'stone',
  'storm',
  'stream',
  'summit',
  'sunset',
  'tide',
  'tiger',
  'timber',
  'topaz',
  'torch',
  'tulip',
  'tundra',
  'valley',
  'velvet',
  'vine',
  'violet',
  'vista',
  'volcano',
  'walnut',
  'wave',
  'willow',
  'winter',
  'wren',
  'zephyr',
  'zinc',
  'zircon',
];

String _loremSentence() {
  final n = 6 + _rng.nextInt(9);
  final w = List.generate(
    n,
    (_) => _loremWords[_rng.nextInt(_loremWords.length)],
  );
  final s = w.join(' ');
  return '${s[0].toUpperCase()}${s.substring(1)}.';
}

Map<String, ToolHandler> _textHandlers() => {
  'word_counter': _s((i) {
    final t = _req(i);
    final words = _words(t);
    final unique = words.map((w) => w.toLowerCase()).toSet().length;
    final chars = t.runes.length;
    final noSpace = t.replaceAll(RegExp(r'\s'), '').runes.length;
    final sentences = _sentences(t).length;
    final paras = t
        .split(RegExp(r'\n\s*\n'))
        .where((p) => p.trim().isNotEmpty)
        .length;
    final avg = words.isEmpty
        ? 0.0
        : words.fold(0, (a, w) => a + w.length) / words.length;
    return _big(
      '${words.length}',
      'words',
      'Words: ${words.length}\nUnique words: $unique\nCharacters: $chars\nCharacters (no spaces): $noSpace\nSentences: $sentences\nParagraphs: $paras\nLines: ${_lines(t).length}\nAverage word length: ${_fmt(avg, 2)} letters\nReading time: ~${_fmt(words.length / 200, 1)} min at 200 wpm',
    );
  }),
  'character_counter': _s((i) {
    final t = _req(i);
    final letters = RegExp(r'\p{L}', unicode: true).allMatches(t).length;
    final digits = RegExp(r'\p{Nd}', unicode: true).allMatches(t).length;
    final spaces = RegExp(r'\s').allMatches(t).length;
    final bytes = utf8.encode(t).length;
    return _big(
      '${t.runes.length}',
      'characters',
      'Characters: ${t.runes.length}\nWithout spaces: ${t.runes.length - spaces}\nLetters: $letters\nDigits: $digits\nWhitespace: $spaces\nUTF-8 bytes: $bytes\nLines: ${_lines(t).length}',
    );
  }),
  'sentence_counter': _s((i) {
    final t = _req(i);
    final s = _sentences(t);
    final words = _words(t).length;
    final avg = s.isEmpty ? 0.0 : words / s.length;
    return _big(
      '${s.length}',
      'sentences',
      'Sentences: ${s.length}\nWords: $words\nAverage words per sentence: ${_fmt(avg, 1)}\n\n${s.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join('\n')}',
    );
  }),
  'uppercase_converter': _s((i) => ToolResult(text: _req(i).toUpperCase())),
  'lowercase_converter': _s((i) => ToolResult(text: _req(i).toLowerCase())),
  'title_case_converter': _s((i) {
    const small = {
      'a',
      'an',
      'the',
      'and',
      'or',
      'but',
      'of',
      'on',
      'in',
      'to',
      'for',
      'with',
      'at',
      'by',
      'from',
      'as',
      'is',
    };
    final t = _req(i);
    final out = t.replaceAllMapped(
      RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ]+(?:['’-][A-Za-zÀ-ÖØ-öø-ÿ]+)*"),
      (m) {
        final w = m.group(0)!.toLowerCase();
        if (small.contains(w) && m.start > 0) return w;
        return '${w[0].toUpperCase()}${w.substring(1)}';
      },
    );
    return ToolResult(text: out);
  }),
  'sentence_case_converter': _s((i) {
    var t = _req(i).toLowerCase();
    t = t.replaceAllMapped(
      RegExp(r'(^\s*[a-zà-öø-ÿ])|([.!?]\s+[a-zà-öø-ÿ])'),
      (m) => m.group(0)!.toUpperCase(),
    );
    t = t.replaceAllMapped(RegExp(r'\bi\b'), (_) => 'I');
    return ToolResult(text: t);
  }),
  'remove_duplicate_lines': _s((i) {
    final seen = <String>{};
    final out = <String>[];
    var removed = 0;
    for (final l in _lines(_req(i))) {
      if (seen.add(l.trim().toLowerCase())) {
        out.add(l);
      } else {
        removed++;
      }
    }
    return ToolResult(
      text: out.join('\n'),
      note: 'Removed $removed duplicate line(s). Kept ${out.length}.',
    );
  }),
  'sort_lines': _s((i) {
    final lines = _lines(_req(i)).where((l) => l.trim().isNotEmpty).toList();
    switch (i.choice.toLowerCase()) {
      case 'z to a':
        lines.sort((a, b) => b.toLowerCase().compareTo(a.toLowerCase()));
      case 'shortest first':
        lines.sort((a, b) => a.length.compareTo(b.length));
      case 'longest first':
        lines.sort((a, b) => b.length.compareTo(a.length));
      case 'numeric':
        lines.sort(
          (a, b) => (double.tryParse(a.trim()) ?? 0).compareTo(
            double.tryParse(b.trim()) ?? 0,
          ),
        );
      default:
        lines.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return ToolResult(
      text: lines.join('\n'),
      note: '${lines.length} lines sorted.',
    );
  }),
  'reverse_text': _s((i) {
    final t = _req(i);
    final byWord = i.choice.toLowerCase().contains('word');
    final out = byWord
        ? t.split(RegExp(r'\s+')).reversed.join(' ')
        : String.fromCharCodes(t.runes.toList().reversed);
    return ToolResult(text: out);
  }),
  'remove_extra_spaces': _s(
    (i) => ToolResult(
      text: _lines(_req(i))
          .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
          .join('\n')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim(),
    ),
  ),
  'remove_line_breaks': _s(
    (i) => ToolResult(
      text: _req(i)
          .replaceAll(RegExp(r'\s*\n\s*'), ' ')
          .replaceAll(RegExp(r' {2,}'), ' ')
          .trim(),
    ),
  ),
  'add_line_numbers': _s((i) {
    final lines = _lines(_req(i));
    final w = '${lines.length}'.length;
    return ToolResult(
      text: lines
          .asMap()
          .entries
          .map((e) => '${(e.key + 1).toString().padLeft(w)}. ${e.value}')
          .join('\n'),
    );
  }),
  'find_and_replace_text': _s((i) {
    final t = _req(i);
    final find = i.field('find');
    if (find.isEmpty) throw const ToolError('Type what to find.');
    final repl = i.fields['replace'] ?? '';
    final mode = i.choice.toLowerCase();
    int count;
    String out;
    if (mode.contains('regex')) {
      RegExp re;
      try {
        re = RegExp(find);
      } on FormatException catch (e) {
        throw ToolError('That pattern is not valid: ${e.message}');
      }
      count = re.allMatches(t).length;
      out = t.replaceAllMapped(
        re,
        (m) => repl.replaceAllMapped(RegExp(r'\$(\$|&|\d+)'), (g) {
          final ref = g.group(1)!;
          if (ref == r'$') return r'$';
          if (ref == '&') return m.group(0) ?? '';
          final idx = int.parse(ref);
          // Unknown group: keep the reference literally, never crash.
          if (idx > m.groupCount) return g.group(0)!;
          return m.group(idx) ?? '';
        }),
      );
    } else if (mode.contains('case')) {
      count = find.allMatches(t).length;
      out = t.replaceAllMapped(find, (_) => repl);
    } else {
      final re = RegExp(RegExp.escape(find), caseSensitive: false);
      count = re.allMatches(t).length;
      // Plain mode: replacement is literal ($1 stays $1).
      out = t.replaceAllMapped(re, (_) => repl);
    }
    return ToolResult(
      text: out,
      note: count == 0 ? 'No matches found.' : 'Replaced $count match(es).',
    );
  }),
  'text_diff_checker': _s((i) {
    final aText = _req(i, 'the first text');
    final bText = i.field('b').isNotEmpty ? i.fields['b']! : i.field('replace');
    // Second text may also arrive after a line containing only '---'.
    String a = aText, b = bText;
    if (b.isEmpty && aText.contains('\n---\n')) {
      final parts = aText.split('\n---\n');
      a = parts.first;
      b = parts.sublist(1).join('\n---\n');
    }
    if (b.trim().isEmpty) {
      throw const ToolError(
        'Paste the second text after a line with only --- , or in the "b" field.',
      );
    }
    final byWord = i.choice.toLowerCase().contains('word');
    final aParts = byWord ? a.split(RegExp(r'\s+')) : _lines(a);
    final bParts = byWord ? b.split(RegExp(r'\s+')) : _lines(b);
    if (aParts.length * bParts.length > 4000000) {
      throw const ToolError(
        'Those texts are too large to compare here. Try smaller pieces.',
      );
    }
    // LCS dynamic programming diff.
    final n = aParts.length, m = bParts.length;
    final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var x = n - 1; x >= 0; x--) {
      for (var y = m - 1; y >= 0; y--) {
        dp[x][y] = aParts[x] == bParts[y]
            ? dp[x + 1][y + 1] + 1
            : math.max(dp[x + 1][y], dp[x][y + 1]);
      }
    }
    final out = <String>[];
    var x = 0, y = 0, added = 0, removed = 0, same = 0;
    while (x < n && y < m) {
      if (aParts[x] == bParts[y]) {
        out.add('  ${aParts[x]}');
        x++;
        y++;
        same++;
      } else if (dp[x + 1][y] >= dp[x][y + 1]) {
        out.add('- ${aParts[x]}');
        x++;
        removed++;
      } else {
        out.add('+ ${bParts[y]}');
        y++;
        added++;
      }
    }
    while (x < n) {
      out.add('- ${aParts[x]}');
      x++;
      removed++;
    }
    while (y < m) {
      out.add('+ ${bParts[y]}');
      y++;
      added++;
    }
    final joiner = byWord ? ' ' : '\n';
    return ToolResult(
      text: out.join(joiner),
      note:
          '$added added, $removed removed, $same unchanged (${byWord ? 'words' : 'lines'}).',
    );
  }),
  'lorem_ipsum_generator': _s((i) {
    final count = _int(i, 'count', def: 3).clamp(1, 200);
    final mode = i.choice.toLowerCase();
    String out;
    if (mode.contains('word')) {
      final w = List.generate(
        count,
        (_) => _loremWords[_rng.nextInt(_loremWords.length)],
      );
      out = '${w.join(' ')}.';
      out = '${out[0].toUpperCase()}${out.substring(1)}';
    } else if (mode.contains('sentence')) {
      out = List.generate(count, (_) => _loremSentence()).join(' ');
    } else {
      out = List.generate(
        count,
        (_) => List.generate(
          4 + _rng.nextInt(4),
          (_) => _loremSentence(),
        ).join(' '),
      ).join('\n\n');
      out =
          'Lorem ipsum dolor sit amet, consectetur adipiscing elit. ${out.substring(out.indexOf(' ') + 1)}';
    }
    return ToolResult(text: out);
  }),
  'slug_generator': _s((i) {
    final t = _stripAccents(_reqTrim(i)).toLowerCase();
    final slug = t
        .replaceAll(RegExp(r"['’]"), '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty)
      throw const ToolError('Nothing usable for a slug in that text.');
    return ToolResult(text: slug);
  }),
  'remove_accents_from_text': _s(
    (i) => ToolResult(text: _stripAccents(_req(i))),
  ),
  'extract_emails_from_text': _s((i) {
    final found =
        RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}')
            .allMatches(_req(i))
            .map((m) => m.group(0)!.toLowerCase())
            .toSet()
            .toList()
          ..sort();
    if (found.isEmpty)
      throw const ToolError('No email addresses found in that text.');
    return _big('${found.length}', 'emails found', found.join('\n'));
  }),
  'extract_urls_from_text': _s((i) {
    final found =
        RegExp(r'(https?://|www\.)[^\s<>"\)\]]+')
            .allMatches(_req(i))
            .map((m) => m.group(0)!.replaceAll(RegExp(r'[.,;:!?]+$'), ''))
            .toSet()
            .toList()
          ..sort();
    if (found.isEmpty)
      throw const ToolError('No web links found in that text.');
    return _big('${found.length}', 'links found', found.join('\n'));
  }),
  'extract_numbers_from_text': _s((i) {
    final found = RegExp(r'-?\d{1,3}(?:,\d{3})+(?:\.\d+)?|-?\d+(?:\.\d+)?')
        .allMatches(_req(i))
        .map((m) => m.group(0)!)
        .toList();
    if (found.isEmpty) throw const ToolError('No numbers found in that text.');
    final vals = found.map((s) => double.parse(s.replaceAll(',', ''))).toList();
    final sum = vals.fold(0.0, (a, b) => a + b);
    return _big(
      '${found.length}',
      'numbers found',
      '${found.join('\n')}\n\nSum: ${_fmt(sum)}\nAverage: ${_fmt(sum / vals.length)}\nSmallest: ${_fmt(vals.reduce(math.min))}\nLargest: ${_fmt(vals.reduce(math.max))}',
    );
  }),
  'reading_time_calculator': _s((i) {
    final words = _words(_req(i)).length;
    final wpm = _num(i, 'wpm', def: 200);
    if (wpm <= 0) throw const ToolError('Words per minute must be above zero.');
    final mins = words / wpm;
    final speak = words / 150;
    String dur(double m) {
      final totalSec = (m * 60).round();
      if (totalSec < 60) return '$totalSec seconds';
      return '${totalSec ~/ 60} min ${totalSec % 60} sec';
    }

    return _big(
      dur(mins),
      'reading time',
      'Words: $words\nReading at ${_fmt(wpm, 0)} wpm: ${dur(mins)}\nSlow reading (150 wpm): ${dur(words / 150)}\nFast reading (300 wpm): ${dur(words / 300)}\nSpeaking aloud (~150 wpm): ${dur(speak)}',
    );
  }),
  'readability_score': _s((i) {
    final t = _req(i);
    final words = _words(t);
    final sentences = math.max(1, _sentences(t).length);
    if (words.length < 10)
      throw const ToolError('Paste at least a few sentences for a fair score.');
    final syll = words.fold(0, (a, w) => a + _syllables(w));
    final complex = words.where((w) => _syllables(w) >= 3).length;
    final asl = words.length / sentences;
    final asw = syll / words.length;
    final flesch = 206.835 - 1.015 * asl - 84.6 * asw;
    final grade = 0.39 * asl + 11.8 * asw - 15.59;
    final fog = 0.4 * (asl + 100 * complex / words.length);
    final level = flesch >= 90
        ? 'Very easy (age ~11)'
        : flesch >= 80
        ? 'Easy (age ~12)'
        : flesch >= 70
        ? 'Fairly easy (age ~13)'
        : flesch >= 60
        ? 'Plain English (age ~14)'
        : flesch >= 50
        ? 'Fairly hard (age ~16)'
        : flesch >= 30
        ? 'Hard (college level)'
        : 'Very hard (graduate level)';
    return _big(
      _fmt(flesch, 0),
      'Flesch reading ease',
      'Flesch reading ease: ${_fmt(flesch, 1)} — $level\nFlesch-Kincaid grade: ${_fmt(grade, 1)}\nGunning Fog index: ${_fmt(fog, 1)}\nWords: ${words.length}, sentences: $sentences\nAverage sentence: ${_fmt(asl, 1)} words\nAverage syllables per word: ${_fmt(asw, 2)}',
      'Scores are estimates from sentence and syllable counts.',
    );
  }),
  // SPECIAL_UI: handled by flutter_tts / speech_to_text in the UI layer.
  'text_to_speech': _s(
    (i) => throw const ToolError('Use the Speak button on this screen.'),
  ),
  'speech_to_text': _s(
    (i) => throw const ToolError('Use the Listen button on this screen.'),
  ),
  'markdown_preview': _s(
    (i) => ToolResult(
      text: _markdownPlain(_req(i, 'some Markdown')),
      note: 'Plain-text rendering. The preview screen shows the rich version.',
    ),
  ),
  'markdown_to_html': _s(
    (i) => ToolResult(text: _markdownToHtml(_req(i, 'some Markdown'))),
  ),
  'html_to_text': _s((i) {
    final out = _htmlToText(_req(i, 'some HTML'));
    if (out.isEmpty) throw const ToolError('No readable text in that HTML.');
    return ToolResult(text: out);
  }),
  'strip_html_tags': _s(
    (i) => ToolResult(text: _htmlToText(_req(i, 'some HTML'), simple: true)),
  ),
  'text_repeater': _s((i) {
    final t = _req(i);
    final count = _int(i, 'count', def: 5);
    if (count < 1 || count > 10000)
      throw const ToolError('Repeat count must be between 1 and 10,000.');
    final sep = i.fields['separator'] ?? '\n';
    if (t.length * count > 2000000)
      throw const ToolError(
        'That would make over 2 million characters. Lower the count.',
      );
    return ToolResult(text: List.filled(count, t).join(sep));
  }),
  'upside_down_text': _s((i) {
    const map = {
      'a': 'ɐ',
      'b': 'q',
      'c': 'ɔ',
      'd': 'p',
      'e': 'ǝ',
      'f': 'ɟ',
      'g': 'ƃ',
      'h': 'ɥ',
      'i': 'ᴉ',
      'j': 'ɾ',
      'k': 'ʞ',
      'l': 'l',
      'm': 'ɯ',
      'n': 'u',
      'o': 'o',
      'p': 'd',
      'q': 'b',
      'r': 'ɹ',
      's': 's',
      't': 'ʇ',
      'u': 'n',
      'v': 'ʌ',
      'w': 'ʍ',
      'x': 'x',
      'y': 'ʎ',
      'z': 'z',
      'A': '∀',
      'B': 'ᗺ',
      'C': 'Ɔ',
      'D': 'ᗡ',
      'E': 'Ǝ',
      'F': 'Ⅎ',
      'G': 'Ɔ',
      'H': 'H',
      'I': 'I',
      'J': 'ſ',
      'K': 'ʞ',
      'L': '˥',
      'M': 'W',
      'N': 'N',
      'O': 'O',
      'P': 'Ԁ',
      'Q': 'Ό',
      'R': 'ᴚ',
      'S': 'S',
      'T': '⊥',
      'U': '∩',
      'V': 'Λ',
      'W': 'M',
      'X': 'X',
      'Y': '⅄',
      'Z': 'Z',
      '0': '0',
      '1': 'Ɩ',
      '2': 'ᄅ',
      '3': 'Ɛ',
      '4': 'ㄣ',
      '5': 'Ƽ',
      '6': '9',
      '7': 'ㄥ',
      '8': '8',
      '9': '6',
      '.': '˙',
      ',': "'",
      "'": ',',
      '?': '¿',
      '!': '¡',
      '(': ')',
      ')': '(',
      '[': ']',
      ']': '[',
      '{': '}',
      '}': '{',
      '<': '>',
      '>': '<',
      '&': '⅋',
      '_': '‾',
      ';': '؛',
      ':': ':',
      '"': '„',
      '-': '-',
      '/': '/',
      '\\': '\\',
    };
    final t = _req(i);
    return ToolResult(
      text: t.split('').reversed.map((c) => map[c] ?? c).join(),
    );
  }),
  'morse_code_converter': _s((i) {
    final t = _reqTrim(i);
    final isMorse =
        RegExp(r'^[\.\-\s/]+$').hasMatch(t) && t.contains(RegExp(r'[\.\-]'));
    final decode =
        i.choice.toLowerCase().contains('decode') ||
        (i.choice.isEmpty && isMorse);
    if (decode) {
      final rev = {for (final e in _morse.entries) e.value: e.key};
      final words = t.split(RegExp(r'\s*/\s*|\s{3,}'));
      final out = words
          .map(
            (w) => w.trim().split(RegExp(r'\s+')).map((code) {
              if (code.isEmpty) return '';
              final ch = rev[code];
              if (ch == null)
                throw ToolError('"$code" is not a Morse code letter.');
              return ch;
            }).join(),
          )
          .join(' ');
      return ToolResult(text: out);
    }
    final dropped = <String>{};
    final out = t
        .toLowerCase()
        .split('')
        .map((c) {
          if (c == ' ') return '/';
          final code = _morse[c];
          if (code == null) dropped.add(c);
          return code ?? '';
        })
        .where((s) => s.isNotEmpty)
        .join(' ');
    if (out.isEmpty)
      throw const ToolError(
        'Nothing in that text can be written in Morse code.',
      );
    return ToolResult(
      text: out,
      note:
          'Letters separated by spaces, words by / .${dropped.isEmpty ? '' : ' No Morse code for: ${dropped.join(' ')} — dropped.'}',
    );
  }),
  'braille_converter': _s((i) {
    final t = _reqTrim(i);
    final isBraille = t.contains(RegExp(r'[⠀-⣿]'));
    if (isBraille || i.choice.toLowerCase().contains('decode')) {
      final rev = <String, String>{};
      _braille.forEach((k, v) {
        if (v.length == 1 && !RegExp(r'[0-9]').hasMatch(k)) rev[v] = k;
      });
      final b = StringBuffer();
      var numberMode = false;
      var capitalNext = false;
      for (final ch in t.split('')) {
        if (ch == ' ') {
          b.write(' ');
          numberMode = false;
          continue;
        }
        if (ch == '⠼') {
          numberMode = true;
          continue;
        }
        if (ch == '⠰') {
          numberMode = false;
          continue;
        } // letter sign
        if (ch == '⠠') {
          capitalNext = true;
          continue;
        }
        var letter = rev[ch];
        if (letter == null) {
          b.write(ch);
          continue;
        }
        if (numberMode && 'abcdefghij'.contains(letter)) {
          letter = '${('abcdefghij'.indexOf(letter) + 1) % 10}';
        } else {
          numberMode = false;
        }
        b.write(capitalNext ? letter.toUpperCase() : letter);
        capitalNext = false;
      }
      return ToolResult(
        text: b.toString(),
        note: 'Grade 1 (uncontracted) Braille.',
      );
    }
    final b = StringBuffer();
    var inNumber = false;
    for (final ch in t.split('')) {
      if (ch == ' ' || ch == '\n') {
        b.write(ch);
        inNumber = false;
        continue;
      }
      final isDigit = RegExp(r'[0-9]').hasMatch(ch);
      if (isDigit && !inNumber) {
        b.write('⠼');
        inNumber = true;
      }
      // A letter a-j straight after a number needs the letter sign,
      // otherwise it reads back as another digit.
      if (!isDigit && inNumber && 'abcdefghij'.contains(ch.toLowerCase())) {
        b.write('⠰');
      }
      if (!isDigit) inNumber = false;
      if (ch == ch.toUpperCase() && RegExp(r'[A-Z]').hasMatch(ch)) b.write('⠠');
      final cell = _braille[ch.toLowerCase()];
      if (cell == null) {
        throw ToolError('The character "$ch" has no simple Braille cell here.');
      }
      b.write(cell);
    }
    return ToolResult(
      text: b.toString(),
      note: 'Grade 1 (uncontracted) Braille.',
    );
  }),
  'nato_phonetic_converter': _s((i) {
    final t = _reqTrim(i);
    final out = <String>[];
    for (final ch in t.toLowerCase().split('')) {
      final w = _nato[ch];
      if (w != null) out.add(w);
    }
    if (out.isEmpty)
      throw const ToolError('Type letters or digits to spell out.');
    return ToolResult(text: out.join(' · '));
  }),
  'random_word_generator': _s((i) {
    final count = _int(i, 'count', def: 10).clamp(1, 500);
    final pool = List.of(_wordBank)..shuffle(_rng);
    final out = List.generate(count, (k) => pool[k % pool.length]);
    return ToolResult(text: out.join('\n'));
  }),
  'offline_text_summarizer_extractive': _s((i) {
    final t = _req(i, 'an article or long text');
    final sentences = _sentences(t);
    if (sentences.length < 3) {
      throw const ToolError(
        'Paste at least 3 sentences so there is something to summarize.',
      );
    }
    var keep = _int(i, 'count', def: 0);
    if (keep <= 0) {
      keep = (sentences.length * (0.1 + i.slider * 0.4)).round();
    }
    keep = keep.clamp(1, sentences.length);
    const stop = {
      'the',
      'a',
      'an',
      'and',
      'or',
      'but',
      'of',
      'to',
      'in',
      'on',
      'for',
      'with',
      'is',
      'are',
      'was',
      'were',
      'be',
      'been',
      'it',
      'its',
      'this',
      'that',
      'as',
      'at',
      'by',
      'from',
      'not',
      'have',
      'has',
      'had',
      'will',
      'would',
      'can',
      'could',
      'they',
      'them',
      'their',
      'we',
      'you',
      'he',
      'she',
      'his',
      'her',
      'than',
      'then',
      'so',
      'such',
      'into',
      'over',
    };
    final freq = <String, int>{};
    for (final w in _words(t.toLowerCase())) {
      if (!stop.contains(w) && w.length > 2) freq[w] = (freq[w] ?? 0) + 1;
    }
    final scored = <(int, double)>[];
    for (var idx = 0; idx < sentences.length; idx++) {
      final ws = _words(sentences[idx].toLowerCase())
          .where((w) => !stop.contains(w) && w.length > 2)
          .toList();
      var score = ws.isEmpty
          ? 0.0
          : ws.fold(0, (a, w) => a + (freq[w] ?? 0)) / math.sqrt(ws.length);
      if (idx == 0) score *= 1.25; // lead sentence usually matters
      if (idx < 3) score *= 1.1;
      scored.add((idx, score));
    }
    final ranked = List.of(scored)..sort((a, b) => b.$2.compareTo(a.$2));
    final chosen = ranked.take(keep).map((e) => e.$1).toList()..sort();
    final summary = chosen.map((idx) => sentences[idx]).join(' ');
    final origWords = _words(t).length;
    final sumWords = _words(summary).length;
    return ToolResult(
      text: summary,
      note:
          'Kept $keep of ${sentences.length} sentences ($sumWords of $origWords words). Extractive: sentences are copied word-for-word, on this device.',
    );
  }),
  'remove_duplicate_words': _s((i) {
    final t = _req(i);
    final seen = <String>{};
    var removed = 0;
    final out = t
        .replaceAllMapped(
          RegExp(
            r"[\p{L}\p{M}\p{N}]+(?:['’\u200C-][\p{L}\p{M}\p{N}]+)*",
            unicode: true,
          ),
          (m) {
            final w = m.group(0)!;
            if (seen.add(w.toLowerCase())) return w;
            removed++;
            return '';
          },
        )
        .replaceAll(RegExp(r' {2,}'), ' ')
        .replaceAllMapped(RegExp(r' ([.,;:!?])'), (m) => m.group(1)!)
        .trim();
    return ToolResult(text: out, note: 'Removed $removed repeated word(s).');
  }),
};

// ----------------------------------------------------- Developer & data

dynamic _parseJson(ToolInput i) {
  final t = _reqTrim(i, 'some JSON');
  try {
    return jsonDecode(t);
  } on FormatException catch (e) {
    throw ToolError('That JSON is not valid: ${e.message}');
  }
}

String _prettyJson(dynamic v) => const JsonEncoder.withIndent('  ').convert(v);

dynamic _yamlToPlain(dynamic v) {
  if (v is YamlMap) {
    return {for (final e in v.entries) '${e.key}': _yamlToPlain(e.value)};
  }
  if (v is YamlList) return v.map(_yamlToPlain).toList();
  if (v is Map)
    return {for (final e in v.entries) '${e.key}': _yamlToPlain(e.value)};
  if (v is List) return v.map(_yamlToPlain).toList();
  return v;
}

String _toYaml(dynamic v, [int indent = 0]) {
  final pad = '  ' * indent;
  String scalar(dynamic x) {
    if (x == null) return 'null';
    if (x is bool || x is num) return '$x';
    final s = '$x';
    if (s.isEmpty) return "''";
    final lower = s.toLowerCase();
    final needsQuote =
        s != s.trim() ||
        // Would be re-read as a number/bool/null/date, not a string.
        num.tryParse(s) != null ||
        RegExp(r'^[-+]?(\d[\d_]*)?(\.\d*)?([eE][-+]?\d+)?$').hasMatch(s) ||
        RegExp(r'^0[xX][0-9a-fA-F]+$').hasMatch(s) ||
        RegExp(r'^\d{4}-\d{2}-\d{2}([Tt ]|$)').hasMatch(s) ||
        const {
          'true',
          'false',
          'null',
          'yes',
          'no',
          'on',
          'off',
          'y',
          'n',
          '~',
          '.inf',
          '-.inf',
          '+.inf',
          '.nan',
          'nan',
          'infinity',
          '-infinity',
        }.contains(lower) ||
        // Structural characters / comment or mapping starts.
        RegExp(r'[:#\[\]{}&*!|>%@`,]').hasMatch(s) ||
        RegExp(r'^[-?:](\s|$)').hasMatch(s) ||
        s.contains(': ') ||
        s.endsWith(':') ||
        s.contains(' #') ||
        s.contains('"') ||
        s.contains(r'\') ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(s);
    return needsQuote ? jsonEncode(s) : s;
  }

  if (v is Map) {
    if (v.isEmpty) return '${pad}{}\n';
    final b = StringBuffer();
    v.forEach((k, val) {
      if (val is Map && val.isNotEmpty) {
        b.writeln('$pad${scalar('$k')}:');
        b.write(_toYaml(val, indent + 1));
      } else if (val is List && val.isNotEmpty) {
        b.writeln('$pad${scalar('$k')}:');
        b.write(_toYaml(val, indent + 1));
      } else if (val is Map) {
        b.writeln('$pad${scalar('$k')}: {}');
      } else if (val is List) {
        b.writeln('$pad${scalar('$k')}: []');
      } else {
        b.writeln('$pad${scalar('$k')}: ${scalar(val)}');
      }
    });
    return b.toString();
  }
  if (v is List) {
    if (v.isEmpty) return '$pad[]\n';
    final b = StringBuffer();
    for (final item in v) {
      if (item is Map && item.isNotEmpty) {
        final inner = _toYaml(item, indent + 1);
        b.write('$pad- ${inner.trimLeft()}');
      } else if (item is List && item.isNotEmpty) {
        b.writeln('$pad-');
        b.write(_toYaml(item, indent + 1));
      } else {
        b.writeln('$pad- ${scalar(item)}');
      }
    }
    return b.toString();
  }
  return '$pad${scalar(v)}\n';
}

List<List<dynamic>> _parseCsv(String t, [String delim = ',']) {
  try {
    final rows = Csv(
      fieldDelimiter: delim,
      autoDetect: false,
      lineDelimiter: '\n',
    ).decode(t.replaceAll('\r\n', '\n'));
    if (rows.isEmpty)
      throw const ToolError('No rows found. Paste CSV with at least one row.');
    return rows;
  } on ToolError {
    rethrow;
  } catch (e) {
    throw ToolError('Could not read that CSV: $e');
  }
}

String _encodeCsv(List<List<dynamic>> rows, [String delim = ',']) => Csv(
  fieldDelimiter: delim,
  autoDetect: false,
  lineDelimiter: '\n',
).encode(rows);

dynamic _xmlToPlain(XmlNode node) {
  if (node is XmlDocument) return _xmlToPlain(node.rootElement);
  if (node is XmlElement) {
    final children = node.children.whereType<XmlElement>().toList();
    final attrs = {
      for (final a in node.attributes) '@${a.name.local}': a.value,
    };
    if (children.isEmpty) {
      final text = node.innerText.trim();
      if (attrs.isEmpty) return text;
      return {...attrs, if (text.isNotEmpty) '#text': text};
    }
    final map = <String, dynamic>{...attrs};
    for (final c in children) {
      final v = _xmlToPlain(c);
      final key = c.name.local;
      if (map.containsKey(key)) {
        final prev = map[key];
        if (prev is List) {
          prev.add(v);
        } else {
          map[key] = [prev, v];
        }
      } else {
        map[key] = v;
      }
    }
    final ownText = node.children
        .whereType<XmlText>()
        .map((t) => t.value.trim())
        .where((s) => s.isNotEmpty)
        .join(' ');
    if (ownText.isNotEmpty) map['#text'] = ownText;
    return map;
  }
  return node.value?.trim() ?? '';
}

String _jsonToXml(dynamic v, String name, int depth) {
  final pad = '  ' * depth;
  var safe = name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
  if (safe.isEmpty) safe = 'item';
  // Element names cannot start with a digit, '-' or '.', and names
  // starting with "xml" are reserved.
  if (RegExp(r'^[0-9.-]').hasMatch(safe) ||
      safe.toLowerCase().startsWith('xml')) {
    safe = '_$safe';
  }
  if (v is Map) {
    if (v.isEmpty) return '$pad<$safe/>';
    final b = StringBuffer('$pad<$safe>\n');
    v.forEach((k, val) {
      if (val is List) {
        if (val.isEmpty) {
          // Keep the key instead of silently dropping it.
          b.writeln(_jsonToXml(null, '$k', depth + 1));
        }
        for (final item in val) {
          b.writeln(_jsonToXml(item, '$k', depth + 1));
        }
      } else {
        b.writeln(_jsonToXml(val, '$k', depth + 1));
      }
    });
    b.write('$pad</$safe>');
    return b.toString();
  }
  if (v is List) {
    if (v.isEmpty) return '$pad<$safe/>';
    return v.map((item) => _jsonToXml(item, safe, depth)).join('\n');
  }
  final text = (v == null ? '' : '$v').replaceAll(
    RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
    '',
  );
  return '$pad<$safe>${_escHtml(text)}</$safe>';
}

Map<String, dynamic> _parseIni(String t) {
  final root = <String, dynamic>{};
  var section = root;
  for (final raw in _lines(t)) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) continue;
    final sec = RegExp(r'^\[(.*)\]$').firstMatch(line);
    if (sec != null) {
      final name = sec.group(1)!.trim();
      if (name.isEmpty) {
        throw const ToolError('A section header [] needs a name inside.');
      }
      final existing = root[name];
      if (existing != null && existing is! Map<String, dynamic>) {
        throw ToolError(
          '"$name" is already a setting, so it cannot also be a [section].',
        );
      }
      section = (existing as Map<String, dynamic>?) ?? <String, dynamic>{};
      root[name] = section;
      continue;
    }
    final eq = line.indexOf('=');
    final colon = line.indexOf(':');
    final cut = eq >= 0 ? eq : colon;
    if (cut < 0)
      throw ToolError('Could not read this line: "$line". Expected key=value.');
    final key = line.substring(0, cut).trim();
    if (key.isEmpty) {
      throw ToolError('Could not read this line: "$line". Expected key=value.');
    }
    var val = line.substring(cut + 1).trim();
    if (val.length >= 2 &&
        ((val.startsWith('"') && val.endsWith('"')) ||
            (val.startsWith("'") && val.endsWith("'")))) {
      val = val.substring(1, val.length - 1);
    }
    final asNum = num.tryParse(val);
    section[key] = (asNum != null && asNum.isFinite)
        ? asNum
        : (val.toLowerCase() == 'true'
              ? true
              : val.toLowerCase() == 'false'
              ? false
              : val);
  }
  if (root.isEmpty)
    throw const ToolError('No settings found in that INI text.');
  return root;
}

/// Strip comments while preserving string/template/regex literals.
String _stripCodeComments(
  String code, {
  bool hashComments = false,
  bool lineComments = true,
}) {
  final b = StringBuffer();
  var idx = 0;
  final n = code.length;
  // Last significant token, to tell a regex literal from division.
  var lastWord = '';
  var lastChar = '';
  var prevChar = '';
  void note(String token) {
    if (token.trim().isEmpty) return;
    prevChar = lastChar;
    lastChar = token[token.length - 1];
    final w = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*$').firstMatch(token.trim());
    lastWord = w?.group(0) ?? '';
  }

  bool regexAllowed() {
    if (lastChar.isEmpty) return true;
    if (const {
      'return',
      'typeof',
      'case',
      'in',
      'of',
      'new',
      'delete',
      'void',
      'instanceof',
      'yield',
      'await',
      'else',
      'do',
    }.contains(lastWord)) {
      return true;
    }
    if (RegExp(r'[A-Za-z0-9_$]').hasMatch(lastChar)) return false;
    if ((lastChar == '+' && prevChar == '+') ||
        (lastChar == '-' && prevChar == '-')) {
      return false; // postfix ++/-- then division
    }
    return !const {')', ']', '}', '"', "'", '`'}.contains(lastChar);
  }

  while (idx < n) {
    final c = code[idx];
    final next = idx + 1 < n ? code[idx + 1] : '';
    if (lineComments && c == '/' && next == '/') {
      while (idx < n && code[idx] != '\n') idx++;
      b.write(' ');
    } else if (c == '/' && next == '*') {
      final start = idx;
      idx += 2;
      while (idx + 1 < n && !(code[idx] == '*' && code[idx + 1] == '/')) idx++;
      idx = math.min(n, idx + 2);
      // A comment containing a newline is a line terminator for ASI
      // (return /* \n */ x must not become return x).
      b.write(code.substring(start, idx).contains('\n') ? '\n' : ' ');
    } else if (hashComments && c == '#') {
      while (idx < n && code[idx] != '\n') idx++;
      b.write(' ');
    } else if (c == '"' || c == "'") {
      final start = idx;
      idx++;
      while (idx < n && code[idx] != '\n') {
        if (code[idx] == r'\') {
          idx += 2;
          continue;
        }
        if (code[idx] == c) {
          idx++;
          break;
        }
        idx++;
      }
      final tok = code.substring(start, math.min(idx, n));
      b.write(tok);
      note(tok);
    } else if (c == '`') {
      // Template literal, honouring ${ ... } nesting.
      final start = idx;
      idx++;
      var depth = 0;
      while (idx < n) {
        final ch = code[idx];
        if (ch == r'\') {
          idx += 2;
          continue;
        }
        if (depth == 0 && ch == '`') {
          idx++;
          break;
        }
        if (ch == r'$' && idx + 1 < n && code[idx + 1] == '{') {
          depth++;
          idx += 2;
          continue;
        }
        if (depth > 0 && ch == '{') depth++;
        if (depth > 0 && ch == '}') depth--;
        idx++;
      }
      final tok = code.substring(start, math.min(idx, n));
      b.write(tok);
      note(tok);
    } else if (lineComments && c == '/' && regexAllowed()) {
      // Regex literal: copy whole so // inside it is not a comment.
      final start = idx;
      idx++;
      var inClass = false;
      var closed = false;
      while (idx < n && code[idx] != '\n') {
        final ch = code[idx];
        if (ch == r'\') {
          idx += 2;
          continue;
        }
        if (ch == '[') inClass = true;
        if (ch == ']') inClass = false;
        if (ch == '/' && !inClass) {
          idx++;
          closed = true;
          break;
        }
        idx++;
      }
      if (!closed) {
        // Not a regex after all; emit just the slash and re-scan.
        b.write('/');
        note('/');
        idx = start + 1;
        continue;
      }
      while (idx < n && RegExp(r'[a-z]').hasMatch(code[idx])) idx++;
      final tok = code.substring(start, idx);
      b.write(tok);
      note(tok);
    } else {
      b.write(c);
      if (c.trim().isNotEmpty) note(c);
      idx++;
    }
  }
  return b.toString();
}

String _minifyCss(String css) {
  // CSS has no // comments (url(http://...) must survive).
  var s = _stripCodeComments(css, lineComments: false);
  // Preserve strings and unquoted url(...) verbatim via placeholders.
  final strings = <String>[];
  String stash(String v) {
    strings.add(v);
    return '\u0001${strings.length - 1}\u0002';
  }

  s = s.replaceAllMapped(
    RegExp(r'"(?:\\.|[^"\\])*"|' + r"'(?:\\.|[^'\\])*'"),
    (m) => stash(m.group(0)!),
  );
  s = s.replaceAllMapped(
    RegExp(r'url\(\s*[^)]*\)', caseSensitive: false),
    (m) => stash(m.group(0)!),
  );
  s = s.replaceAll(RegExp(r'\s+'), ' ');
  // Conservative spacing: keep the space before ':' and '(' (descendant
  // pseudo-classes like "a :hover" and "@media ... and (...)"), keep
  // spaces around + - > ~ (calc() needs them around + and -), and never
  // rewrite #aabbcc (could be an ID selector) or 0.5 values.
  s = s.replaceAll(RegExp(r' ?([{};,]) ?'), r'$1');
  s = s.replaceAll(RegExp(r': '), ':');
  s = s.replaceAll(RegExp(r'\( '), '(');
  s = s.replaceAll(RegExp(r' \)'), ')');
  s = s.replaceAll(';}', '}');
  s = s.trim();
  for (var k = 0; k < strings.length; k++) {
    s = s.replaceAll('\u0001$k\u0002', strings[k]);
  }
  return s;
}

String _minifyJs(String js) {
  final s = _stripCodeComments(js);
  // Tokenize: strings/templates/regex-ish literals kept whole, identifiers,
  // numbers, punctuation. Re-join with a space only where removing it would
  // merge two word tokens or create ++ / -- / // sequences.
  final tokens = <String>[];
  final newlineBefore = <bool>[];
  var sawNewline = false;
  void addToken(String tok) {
    tokens.add(tok);
    newlineBefore.add(sawNewline);
    sawNewline = false;
  }

  var idx = 0;
  final n = s.length;
  String prevSignificant() => tokens.isEmpty ? '' : tokens.last;
  while (idx < n) {
    final c = s[idx];
    if (RegExp(r'\s').hasMatch(c)) {
      if (c == '\n') sawNewline = true;
      idx++;
      continue;
    }
    if (c == '"' || c == "'" || c == '`') {
      final start = idx;
      idx++;
      var depth = 0;
      while (idx < n) {
        if (s[idx] == '\\') {
          idx += 2;
          continue;
        }
        if (c == '`' && s[idx] == r'$' && idx + 1 < n && s[idx + 1] == '{') {
          depth++;
          idx += 2;
          continue;
        }
        if (c == '`' && depth > 0 && s[idx] == '{') depth++;
        if (c == '`' && depth > 0 && s[idx] == '}') depth--;
        if (s[idx] == c && depth == 0) {
          idx++;
          break;
        }
        idx++;
      }
      addToken(s.substring(start, math.min(idx, n)));
      continue;
    }
    if (c == '/') {
      // Regex literal if previous token cannot end an expression.
      final prev = prevSignificant();
      final regexOk =
          prev.isEmpty ||
          RegExp(r'^[({\[,;:=!&|?+\-*%<>^~]$').hasMatch(prev) ||
          RegExp(r'^(return|typeof|case|in|of|new|delete|void|instanceof)$')
              .hasMatch(prev);
      if (regexOk) {
        final start = idx;
        idx++;
        var inClass = false;
        while (idx < n) {
          if (s[idx] == '\\') {
            idx += 2;
            continue;
          }
          if (s[idx] == '[') inClass = true;
          if (s[idx] == ']') inClass = false;
          if (s[idx] == '/' && !inClass) {
            idx++;
            break;
          }
          if (s[idx] == '\n') break;
          idx++;
        }
        while (idx < n && RegExp(r'[a-z]').hasMatch(s[idx])) idx++;
        addToken(s.substring(start, idx));
        continue;
      }
    }
    final word = RegExp(
      r'[A-Za-z_$][A-Za-z0-9_$]*|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?',
    ).matchAsPrefix(s, idx);
    if (word != null) {
      addToken(word.group(0)!);
      idx = word.end;
      continue;
    }
    // Multi-char operators.
    final rest = s.substring(idx, math.min(n, idx + 3));
    final op = [
      '===',
      '!==',
      '...',
      '**=',
      '<<=',
      '>>=',
      '&&=',
      '||=',
      '??=',
    ].firstWhere((o) => rest.startsWith(o), orElse: () => '');
    if (op.isNotEmpty) {
      addToken(op);
      idx += op.length;
      continue;
    }
    final rest2 = s.substring(idx, math.min(n, idx + 2));
    final op2 = [
      '==',
      '!=',
      '<=',
      '>=',
      '&&',
      '||',
      '??',
      '?.',
      '++',
      '--',
      '+=',
      '-=',
      '*=',
      '/=',
      '%=',
      '**',
      '<<',
      '>>',
      '=>',
      '&=',
      '|=',
      '^=',
    ].firstWhere((o) => rest2.startsWith(o), orElse: () => '');
    if (op2.isNotEmpty) {
      addToken(op2);
      idx += 2;
      continue;
    }
    addToken(c);
    idx++;
  }
  final b = StringBuffer();
  bool wordish(String t) =>
      RegExp(r'[A-Za-z0-9_$]$').hasMatch(t) ||
      t.endsWith('"') ||
      t.endsWith("'") ||
      t.endsWith('`');
  const restricted = {'return', 'throw', 'break', 'continue', 'yield'};
  const cannotEnd = {
    ';',
    ',',
    '(',
    '[',
    '{',
    ':',
    '?',
    '=',
    '==',
    '===',
    '!=',
    '!==',
    '<',
    '>',
    '<=',
    '>=',
    '+',
    '-',
    '*',
    '/',
    '%',
    '**',
    '&&',
    '||',
    '??',
    '&',
    '|',
    '^',
    '!',
    '~',
    '=>',
    '...',
    '?.',
    '.',
    '+=',
    '-=',
    '*=',
    '/=',
    '%=',
    '&=',
    '|=',
    '^=',
    '<<',
    '>>',
    '<<=',
    '>>=',
    '&&=',
    '||=',
    '??=',
    '**=',
  };
  const cannotStart = {
    ';',
    ',',
    ')',
    ']',
    '}',
    ':',
    '?',
    '.',
    '?.',
    '==',
    '===',
    '!=',
    '!==',
    '<=',
    '>=',
    '&&',
    '||',
    '??',
    '*',
    '/',
    '%',
    '**',
    '=>',
    '+=',
    '-=',
    '*=',
    '/=',
    '%=',
    '&=',
    '|=',
    '^=',
    '<<',
    '>>',
    'instanceof',
    'in',
    'else',
    'catch',
    'finally',
    'while',
  };
  for (var k = 0; k < tokens.length; k++) {
    if (k > 0) {
      final prev = tokens[k - 1], cur = tokens[k];
      // ASI: a newline after return/throw/break/continue/yield, before
      // postfix ++/--, or between two statements must stay a newline —
      // joining would change meaning (return\nx) or break syntax
      // (a()\nb()).
      final keepNewline =
          newlineBefore[k] &&
          ((restricted.contains(prev) && cur != ';' && cur != '}') ||
              cur == '++' ||
              cur == '--' ||
              (!cannotEnd.contains(prev) && !cannotStart.contains(cur)));
      final needSpace =
          (wordish(prev) && RegExp(r'^[A-Za-z0-9_$]').hasMatch(cur)) ||
          (prev.endsWith('+') && cur.startsWith('+')) ||
          (prev.endsWith('-') && cur.startsWith('-')) ||
          (prev.endsWith('/') && (cur.startsWith('/') || cur.startsWith('*')));
      if (keepNewline) {
        b.write('\n');
      } else if (needSpace) {
        b.write(' ');
      }
    }
    b.write(tokens[k]);
  }
  return b.toString();
}

String _formatSql(String sql) {
  // Stash string literals, quoted identifiers and comments first so
  // whitespace collapsing and keyword splitting never touch them.
  final literals = <String>[];
  var s = sql.replaceAllMapped(
    RegExp(
      r"'(?:[^']|'')*'|"
      r'"(?:[^"]|"")*"|--[^\n]*|/\*.*?\*/',
      dotAll: true,
    ),
    (m) {
      literals.add(m.group(0)!);
      return '\u0001${literals.length - 1}\u0002';
    },
  );
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  const keywords = [
    'SELECT',
    'FROM',
    'WHERE',
    'GROUP BY',
    'ORDER BY',
    'HAVING',
    'LIMIT',
    'OFFSET',
    'INSERT INTO',
    'VALUES',
    'UPDATE',
    'SET',
    'DELETE FROM',
    'CREATE TABLE',
    'ALTER TABLE',
    'DROP TABLE',
    'LEFT JOIN',
    'RIGHT JOIN',
    'INNER JOIN',
    'OUTER JOIN',
    'FULL JOIN',
    'CROSS JOIN',
    'JOIN',
    'UNION ALL',
    'UNION',
    'CASE',
    'WHEN',
    'THEN',
    'ELSE',
    'END',
    'AND',
    'OR',
  ];
  for (final kw in keywords) {
    s = s.replaceAllMapped(
      RegExp('\\b${kw.replaceAll(' ', r'\s+')}\\b', caseSensitive: false),
      (_) => kw,
    );
  }
  for (final kw in [
    'FROM',
    'WHERE',
    'GROUP BY',
    'ORDER BY',
    'HAVING',
    'LIMIT',
    'OFFSET',
    'VALUES',
    'SET',
    'LEFT JOIN',
    'RIGHT JOIN',
    'INNER JOIN',
    'OUTER JOIN',
    'FULL JOIN',
    'CROSS JOIN',
    'JOIN',
    'UNION ALL',
    'UNION',
  ]) {
    s = s.replaceAll(' $kw ', '\n$kw ');
  }
  s = s.replaceAll(' AND ', '\n  AND ').replaceAll(' OR ', '\n  OR ');
  s = s.replaceAllMapped(RegExp(r'^SELECT (.+?)(?=\n|$)'), (m) {
    // Split the column list on top-level commas only.
    final cols = <String>[];
    var depth = 0;
    var cur = StringBuffer();
    for (final ch in m.group(1)!.split('')) {
      if (ch == '(') depth++;
      if (ch == ')') depth--;
      if (ch == ',' && depth == 0) {
        cols.add(cur.toString().trim());
        cur = StringBuffer();
      } else {
        cur.write(ch);
      }
    }
    cols.add(cur.toString().trim());
    if (cols.length <= 1) return m.group(0)!;
    return 'SELECT\n  ${cols.join(',\n  ')}';
  });
  s = s.trim();
  for (var k = 0; k < literals.length; k++) {
    s = s.replaceAll('\u0001$k\u0002', literals[k]);
  }
  return s;
}

String _formatHtml(String html) {
  const voidTags = {
    'br',
    'hr',
    'img',
    'input',
    'meta',
    'link',
    'area',
    'base',
    'col',
    'embed',
    'source',
    'track',
    'wbr',
  };
  final tokens = RegExp(
    r'<!--.*?-->|<![^>]*>|</?[A-Za-z][^>]*>|[^<]+',
    dotAll: true,
  ).allMatches(html).map((m) => m.group(0)!).toList();
  final out = <String>[];
  var depth = 0;
  for (final tok in tokens) {
    final t = tok.trim();
    if (t.isEmpty) continue;
    if (t.startsWith('</')) {
      depth = math.max(0, depth - 1);
      out.add('${'  ' * depth}$t');
    } else if (t.startsWith('<')) {
      out.add('${'  ' * depth}$t');
      final name =
          RegExp(r'^<([A-Za-z0-9-]+)').firstMatch(t)?.group(1)?.toLowerCase() ??
          '';
      if (!voidTags.contains(name) &&
          !t.endsWith('/>') &&
          !t.startsWith('<!')) {
        depth++;
      }
    } else {
      out.add('${'  ' * depth}${t.replaceAll(RegExp(r'\s+'), ' ')}');
    }
  }
  return out.join('\n');
}

const _b32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

String _base32Encode(List<int> bytes) {
  final b = StringBuffer();
  var buffer = 0, bits = 0;
  for (final byte in bytes) {
    buffer = (buffer << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      b.write(_b32Alphabet[(buffer >> bits) & 31]);
    }
  }
  if (bits > 0) b.write(_b32Alphabet[(buffer << (5 - bits)) & 31]);
  while (b.length % 8 != 0) b.write('=');
  return b.toString();
}

List<int> _base32Decode(String s) {
  final compact = s.toUpperCase().replaceAll(RegExp(r'\s'), '');
  final padAt = compact.indexOf('=');
  final data = padAt < 0 ? compact : compact.substring(0, padAt);
  final padding = padAt < 0 ? '' : compact.substring(padAt);
  if (padding.isNotEmpty && !RegExp(r'^=+$').hasMatch(padding)) {
    throw const ToolError('Base32 padding (=) can only go at the very end.');
  }
  // Valid data lengths mod 8 and their required padding.
  const padFor = {0: 0, 2: 6, 4: 4, 5: 3, 7: 1};
  final rem = data.length % 8;
  if (!padFor.containsKey(rem)) {
    throw ToolError(
      'That is not valid Base32: ${data.length} characters cannot be a whole number of bytes.',
    );
  }
  if (padding.isNotEmpty && padding.length != padFor[rem]) {
    throw const ToolError('That Base32 has the wrong amount of = padding.');
  }
  final clean = data;
  final out = <int>[];
  var buffer = 0, bits = 0;
  for (final ch in clean.split('')) {
    final v = _b32Alphabet.indexOf(ch);
    if (v < 0) throw ToolError('"$ch" is not a Base32 character (A-Z, 2-7).');
    buffer = (buffer << 5) | v;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.add((buffer >> bits) & 0xFF);
    }
  }
  if (bits > 0 && (buffer & ((1 << bits) - 1)) != 0) {
    throw const ToolError(
      'That Base32 has non-zero trailing bits, so it is not valid Base32.',
    );
  }
  return out;
}

String _uuidV4() {
  final b = List.generate(16, (_) => _rng.nextInt(256));
  b[6] = (b[6] & 0x0F) | 0x40;
  b[8] = (b[8] & 0x3F) | 0x80;
  final hex = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String _ulid() {
  const alpha = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  var time = DateTime.now().millisecondsSinceEpoch;
  final timePart = List.filled(10, '0');
  for (var k = 9; k >= 0; k--) {
    timePart[k] = alpha[time % 32];
    time ~/= 32;
  }
  final rand = List.generate(16, (_) => alpha[_rng.nextInt(32)]).join();
  return '${timePart.join()}$rand';
}

// Cron ----------------------------------------------------------------------

class _CronField {
  final Set<int> values;
  final bool restricted;
  const _CronField(this.values, this.restricted);
}

_CronField _parseCronField(
  String expr,
  int min,
  int max,
  Map<String, int> names,
  String label,
) {
  final values = <int>{};
  int parseVal(String s) {
    final named = names[s.toLowerCase()];
    if (named != null) return named;
    final v = int.tryParse(s);
    if (v == null || v < min || v > max) {
      throw ToolError('Cron $label value "$s" is outside $min-$max.');
    }
    return v;
  }

  for (final part in expr.split(',')) {
    var range = part;
    var step = 1;
    if (part.contains('/')) {
      final bits = part.split('/');
      range = bits[0];
      step = int.tryParse(bits[1]) ?? 0;
      if (step <= 0)
        throw ToolError('Cron step in "$part" must be a positive number.');
    }
    int lo, hi;
    if (range == '*') {
      lo = min;
      hi = max;
    } else if (range.contains('-')) {
      final bits = range.split('-');
      lo = parseVal(bits[0]);
      hi = parseVal(bits[1]);
      if (hi < lo) throw ToolError('Cron range "$range" goes backwards.');
    } else {
      lo = hi = parseVal(range);
      if (part.contains('/')) hi = max;
    }
    for (var v = lo; v <= hi; v += step) {
      values.add(v);
    }
  }
  return _CronField(values, values.length < (max - min + 1));
}

ToolResult _cronTool(ToolInput i) {
  final expr = _reqTrim(i, 'a cron expression like "0 9 * * 1-5"');
  final fields = expr.split(RegExp(r'\s+'));
  if (fields.length != 5 && fields.length != 6) {
    throw const ToolError(
      'Cron needs 5 fields: minute hour day-of-month month day-of-week (an optional leading seconds field is allowed).',
    );
  }
  final hasSeconds = fields.length == 6;
  final f = hasSeconds ? fields.sublist(1) : fields;
  const monthNames = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  const dowNames = {
    'sun': 0,
    'mon': 1,
    'tue': 2,
    'wed': 3,
    'thu': 4,
    'fri': 5,
    'sat': 6,
  };
  final minute = _parseCronField(f[0], 0, 59, const {}, 'minute');
  final hour = _parseCronField(f[1], 0, 23, const {}, 'hour');
  final dom = _parseCronField(f[2], 1, 31, const {}, 'day-of-month');
  final month = _parseCronField(f[3], 1, 12, monthNames, 'month');
  final dowRaw = _parseCronField(f[4], 0, 7, dowNames, 'day-of-week');
  final dow = _CronField(
    dowRaw.values.map((v) => v % 7).toSet(),
    dowRaw.restricted,
  );
  final second = hasSeconds
      ? _parseCronField(fields[0], 0, 59, const {}, 'second')
      : const _CronField({0}, false);

  bool matches(DateTime d) {
    if (!minute.values.contains(d.minute) ||
        !hour.values.contains(d.hour) ||
        !month.values.contains(d.month) ||
        !second.values.contains(d.second)) {
      return false;
    }
    final domOk = dom.values.contains(d.day);
    final dowOk = dow.values.contains(d.weekday % 7);
    // Standard cron: if both day fields are restricted, either may match.
    if (dom.restricted && dow.restricted) return domOk || dowOk;
    return domOk && dowOk;
  }

  final next = <DateTime>[];
  var cursor = DateTime.now().add(const Duration(seconds: 1));
  cursor = DateTime(
    cursor.year,
    cursor.month,
    cursor.day,
    cursor.hour,
    cursor.minute,
    hasSeconds ? cursor.second : 0,
  );
  if (!hasSeconds) cursor = cursor.add(const Duration(minutes: 1));
  final limit = cursor.add(const Duration(days: 366 * 5));
  while (next.length < 5 && cursor.isBefore(limit)) {
    if (matches(cursor)) next.add(cursor);
    cursor = cursor.add(
      hasSeconds ? const Duration(seconds: 1) : const Duration(minutes: 1),
    );
    // Fast-forward whole months that cannot match.
    if (!month.values.contains(cursor.month)) {
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
  }
  if (next.isEmpty) {
    throw const ToolError(
      'That schedule never runs in the next 5 years. Check the day and month combination.',
    );
  }
  String describe() {
    final parts = <String>[];
    if (minute.values.length == 60) {
      parts.add('every minute');
    } else if (f[0].startsWith('*/')) {
      parts.add('every ${f[0].substring(2)} minutes');
    } else {
      parts.add('at minute ${(minute.values.toList()..sort()).join(', ')}');
    }
    if (hour.values.length < 24) {
      final hs = hour.values.toList()..sort();
      parts.add('of hour${hs.length > 1 ? 's' : ''} ${hs.join(', ')}');
    }
    if (dom.restricted)
      parts.add('on day-of-month ${(dom.values.toList()..sort()).join(', ')}');
    if (month.restricted) {
      parts.add(
        'in ${(month.values.toList()..sort()).map((m) => _months[m - 1]).join(', ')}',
      );
    }
    if (dow.restricted) {
      const names = [
        'Sunday',
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
      ];
      parts.add(
        'on ${(dow.values.toList()..sort()).map((d) => names[d]).join(', ')}',
      );
    }
    return 'Runs ${parts.join(' ')}.';
  }

  return ToolResult(
    text:
        '${describe()}\n\nNext 5 runs (device time):\n${next.map((d) => '• ${_prettyDate(d)} at ${_timeStr(d)}${hasSeconds ? ':${d.second.toString().padLeft(2, '0')}' : ''}').join('\n')}',
  );
}

// JSONPath / XPath subsets ---------------------------------------------------

List<dynamic> _jsonPath(dynamic root, String path) {
  var p = path.trim();
  if (!p.startsWith(r'$'))
    throw const ToolError('JSONPath must start with \$ .');
  p = p.substring(1);
  var current = <dynamic>[root];
  var idx = 0;
  while (idx < p.length) {
    if (p.startsWith('..', idx)) {
      idx += 2;
      final m = RegExp(r'[A-Za-z0-9_]+').matchAsPrefix(p, idx);
      if (m == null)
        throw const ToolError('Expected a name after .. in the JSONPath.');
      final key = m.group(0)!;
      idx = m.end;
      final found = <dynamic>[];
      void walk(dynamic v) {
        if (v is Map) {
          if (v.containsKey(key)) found.add(v[key]);
          v.values.forEach(walk);
        } else if (v is List) {
          v.forEach(walk);
        }
      }

      current.forEach(walk);
      current = found;
    } else if (p[idx] == '.') {
      idx++;
      if (idx < p.length && p[idx] == '*') {
        idx++;
        current = [
          for (final v in current)
            if (v is Map) ...v.values else if (v is List) ...v,
        ];
        continue;
      }
      final m = RegExp(r'[A-Za-z0-9_]+').matchAsPrefix(p, idx);
      if (m == null)
        throw const ToolError('Expected a name after . in the JSONPath.');
      final key = m.group(0)!;
      idx = m.end;
      current = [
        for (final v in current)
          if (v is Map && v.containsKey(key)) v[key],
      ];
    } else if (p[idx] == '[') {
      final end = p.indexOf(']', idx);
      if (end < 0) throw const ToolError('Missing ] in the JSONPath.');
      final inside = p.substring(idx + 1, end).trim();
      idx = end + 1;
      if (inside == '*') {
        current = [
          for (final v in current)
            if (v is List) ...v else if (v is Map) ...v.values,
        ];
      } else if (inside.startsWith('?(') && inside.endsWith(')')) {
        final cond = inside.substring(2, inside.length - 1).trim();
        final cm = RegExp(r"^@\.([A-Za-z0-9_]+)\s*(==|!=|>=|<=|>|<)\s*(.+)$")
            .firstMatch(cond);
        if (cm == null) {
          throw const ToolError(
            'Only filters like [?(@.price > 10)] are supported.',
          );
        }
        final key = cm.group(1)!, op = cm.group(2)!;
        var rawVal = cm.group(3)!.trim();
        dynamic target;
        if ((rawVal.startsWith("'") && rawVal.endsWith("'")) ||
            (rawVal.startsWith('"') && rawVal.endsWith('"'))) {
          target = rawVal.substring(1, rawVal.length - 1);
        } else {
          target = num.tryParse(rawVal) ?? rawVal;
        }
        bool test(dynamic v) {
          if (v is! Map || !v.containsKey(key)) return false;
          final actual = v[key];
          if (actual is num && target is num) {
            return switch (op) {
              '==' => actual == target,
              '!=' => actual != target,
              '>' => actual > target,
              '<' => actual < target,
              '>=' => actual >= target,
              _ => actual <= target,
            };
          }
          return switch (op) {
            '==' => '$actual' == '$target',
            '!=' => '$actual' != '$target',
            _ => false,
          };
        }

        current = [
          for (final v in current)
            if (v is List) ...v.where(test) else if (test(v)) v,
        ];
      } else if (RegExp(r'^-?\d+$').hasMatch(inside)) {
        var pos = int.parse(inside);
        current = [
          for (final v in current)
            if (v is List &&
                (pos < 0 ? v.length + pos : pos) >= 0 &&
                (pos < 0 ? v.length + pos : pos) < v.length)
              v[pos < 0 ? v.length + pos : pos],
        ];
      } else if ((inside.startsWith("'") && inside.endsWith("'")) ||
          (inside.startsWith('"') && inside.endsWith('"'))) {
        final key = inside.substring(1, inside.length - 1);
        current = [
          for (final v in current)
            if (v is Map && v.containsKey(key)) v[key],
        ];
      } else {
        throw ToolError('Unsupported JSONPath part "[$inside]".');
      }
    } else {
      throw ToolError('Unexpected "${p[idx]}" in the JSONPath.');
    }
  }
  return current;
}

ToolResult _xpathTool(ToolInput i) {
  final pattern = i.field('pattern').isNotEmpty ? i.field('pattern') : '';
  if (pattern.isEmpty)
    throw const ToolError(
      'Type an XPath like //book/title in the pattern field.',
    );
  XmlDocument doc;
  try {
    doc = XmlDocument.parse(_reqTrim(i, 'some XML'));
  } on XmlException catch (e) {
    throw ToolError('That XML is not valid: ${e.message}');
  }
  var p = pattern.trim();
  var attr = '';
  var wantText = false;
  final attrMatch = RegExp(r'/@([A-Za-z0-9_.-]+)$').firstMatch(p);
  if (attrMatch != null) {
    attr = attrMatch.group(1)!;
    p = p.substring(0, attrMatch.start);
  }
  if (p.endsWith('/text()')) {
    wantText = true;
    p = p.substring(0, p.length - 7);
  }
  if (p.isEmpty) p = '/';
  final steps = <(bool, String)>[]; // (descendant, step)
  var idx = 0;
  while (idx < p.length) {
    bool descendant;
    if (p.startsWith('//', idx)) {
      descendant = true;
      idx += 2;
    } else if (p[idx] == '/') {
      descendant = false;
      idx += 1;
    } else {
      throw const ToolError('XPath steps must be separated by / or //.');
    }
    var depth = 0;
    final start = idx;
    while (idx < p.length && (depth > 0 || p[idx] != '/')) {
      if (p[idx] == '[') depth++;
      if (p[idx] == ']') depth--;
      idx++;
    }
    final step = p.substring(start, idx).trim();
    if (step.isNotEmpty) steps.add((descendant, step));
  }
  var current = <XmlNode>[doc];
  for (final (descendant, step) in steps) {
    final m = RegExp(r'^([A-Za-z0-9_*.-]+)(?:\[(.+)\])?$').firstMatch(step);
    if (m == null) throw ToolError('Unsupported XPath step "$step".');
    final name = m.group(1)!;
    final predicate = m.group(2)?.trim();
    var next = <XmlElement>[];
    for (final node in current) {
      final candidates = descendant
          ? node.descendants.whereType<XmlElement>()
          : node.children.whereType<XmlElement>();
      next.addAll(candidates.where((e) => name == '*' || e.name.local == name));
    }
    // Overlapping descendant axes can reach a node twice; XPath node
    // sets contain each node once, in document order.
    final seenNodes = <XmlElement>{};
    next = next.where(seenNodes.add).toList();
    if (predicate != null) {
      final pos = int.tryParse(predicate);
      final attrEq = RegExp(r"""^@([A-Za-z0-9_.-]+)\s*=\s*['"](.*)['"]$""")
          .firstMatch(predicate);
      final attrExists = RegExp(r'^@([A-Za-z0-9_.-]+)$').firstMatch(predicate);
      final childEq = RegExp(r"""^([A-Za-z0-9_.-]+)\s*=\s*['"](.*)['"]$""")
          .firstMatch(predicate);
      if (pos != null || predicate == 'last()') {
        // XPath position is per parent: //book[1] is every book that is
        // the first book child of its own parent, not one global first.
        final byParent = <Object?, List<XmlElement>>{};
        for (final e in next) {
          byParent.putIfAbsent(e.parent, () => []).add(e);
        }
        final picked = <XmlElement>{};
        for (final siblings in byParent.values) {
          if (predicate == 'last()') {
            if (siblings.isNotEmpty) picked.add(siblings.last);
          } else if (pos != null && pos >= 1 && pos <= siblings.length) {
            picked.add(siblings[pos - 1]);
          }
        }
        next = next.where(picked.contains).toList();
      } else if (attrEq != null) {
        next = next
            .where((e) => e.getAttribute(attrEq.group(1)!) == attrEq.group(2))
            .toList();
      } else if (attrExists != null) {
        next = next
            .where((e) => e.getAttribute(attrExists.group(1)!) != null)
            .toList();
      } else if (childEq != null) {
        next = next
            .where(
              (e) => e.children.whereType<XmlElement>().any(
                (c) =>
                    c.name.local == childEq.group(1) &&
                    c.innerText.trim() == childEq.group(2),
              ),
            )
            .toList();
      } else {
        throw ToolError(
          'Unsupported predicate "[$predicate]". Use [n], [last()], [@attr=\'v\'], [@attr] or [child=\'v\'].',
        );
      }
    }
    current = next;
  }
  final results = <String>[];
  for (final node in current) {
    if (attr.isNotEmpty) {
      final v = node is XmlElement ? node.getAttribute(attr) : null;
      if (v != null) results.add(v);
    } else if (wantText) {
      results.add(node.innerText.trim());
    } else {
      results.add(node.toXmlString(pretty: true));
    }
  }
  if (results.isEmpty) throw const ToolError('No matches for that XPath.');
  return _big('${results.length}', 'matches', results.join('\n'));
}

// Certificate (X.509 DER) -----------------------------------------------------

class _Asn1 {
  final int tag;
  final int tagClass;
  final bool constructed;
  final List<int> content;
  final List<_Asn1> children;
  const _Asn1(
    this.tag,
    this.tagClass,
    this.constructed,
    this.content,
    this.children,
  );
}

_Asn1 _parseAsn1(List<int> bytes, int start, int end, List<int> nextOut) {
  var pos = start;
  if (pos >= end) throw const ToolError('Certificate data ended early.');
  final first = bytes[pos++];
  final tagClass = first >> 6;
  final constructed = (first & 0x20) != 0;
  var tag = first & 0x1F;
  if (tag == 0x1F) {
    tag = 0;
    while (pos < end) {
      final b = bytes[pos++];
      tag = (tag << 7) | (b & 0x7F);
      if ((b & 0x80) == 0) break;
    }
  }
  if (pos >= end) throw const ToolError('Certificate data ended early.');
  var lenByte = bytes[pos++];
  int length;
  if (lenByte < 0x80) {
    length = lenByte;
  } else {
    final numBytes = lenByte & 0x7F;
    if (numBytes == 0 || numBytes > 4) {
      throw const ToolError('Unsupported certificate length encoding.');
    }
    length = 0;
    for (var k = 0; k < numBytes; k++) {
      length = (length << 8) | bytes[pos++];
    }
  }
  if (pos + length > end)
    throw const ToolError('Certificate data is truncated.');
  final content = bytes.sublist(pos, pos + length);
  final children = <_Asn1>[];
  if (constructed) {
    var childPos = pos;
    final childEnd = pos + length;
    while (childPos < childEnd) {
      final nxt = <int>[0];
      children.add(_parseAsn1(bytes, childPos, childEnd, nxt));
      childPos = nxt[0];
    }
  }
  nextOut[0] = pos + length;
  return _Asn1(tag, tagClass, constructed, content, children);
}

String _oidString(List<int> content) {
  if (content.isEmpty) return '';
  final parts = <int>[content[0] ~/ 40, content[0] % 40];
  var value = 0;
  for (var k = 1; k < content.length; k++) {
    value = (value << 7) | (content[k] & 0x7F);
    if ((content[k] & 0x80) == 0) {
      parts.add(value);
      value = 0;
    }
  }
  return parts.join('.');
}

const _oidNames = {
  '2.5.4.3': 'CN',
  '2.5.4.6': 'C',
  '2.5.4.7': 'L',
  '2.5.4.8': 'ST',
  '2.5.4.10': 'O',
  '2.5.4.11': 'OU',
  '2.5.4.5': 'serialNumber',
  '1.2.840.113549.1.9.1': 'emailAddress',
  '1.2.840.113549.1.1.11': 'SHA256withRSA',
  '1.2.840.113549.1.1.12': 'SHA384withRSA',
  '1.2.840.113549.1.1.13': 'SHA512withRSA',
  '1.2.840.113549.1.1.5': 'SHA1withRSA',
  '1.2.840.113549.1.1.1': 'RSA',
  '1.2.840.10045.2.1': 'EC',
  '1.2.840.10045.4.3.2': 'ECDSA-with-SHA256',
  '1.2.840.10045.4.3.3': 'ECDSA-with-SHA384',
  '1.3.101.112': 'Ed25519',
  '2.5.29.17': 'subjectAltName',
  '2.5.29.19': 'basicConstraints',
  '2.5.29.15': 'keyUsage',
  '2.5.29.37': 'extKeyUsage',
};

String _asn1String(_Asn1 node) {
  try {
    if (node.tag == 30) {
      // BMPString UTF-16BE
      final units = <int>[];
      for (var k = 0; k + 1 < node.content.length; k += 2) {
        units.add((node.content[k] << 8) | node.content[k + 1]);
      }
      return String.fromCharCodes(units);
    }
    return utf8.decode(node.content, allowMalformed: true);
  } catch (_) {
    return node.content.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

String _rdnString(_Asn1 nameNode) {
  final parts = <String>[];
  for (final rdn in nameNode.children) {
    for (final atv in rdn.children) {
      if (atv.children.length >= 2) {
        final oid = _oidString(atv.children[0].content);
        parts.add('${_oidNames[oid] ?? oid}=${_asn1String(atv.children[1])}');
      }
    }
  }
  return parts.isEmpty ? '(empty)' : parts.join(', ');
}

DateTime? _asn1Time(_Asn1 node) {
  final s = ascii.decode(node.content, allowInvalid: true);
  try {
    if (node.tag == 23) {
      // UTCTime YYMMDDHHMMSSZ
      var year = int.parse(s.substring(0, 2));
      year += year < 50 ? 2000 : 1900;
      return DateTime.utc(
        year,
        int.parse(s.substring(2, 4)),
        int.parse(s.substring(4, 6)),
        int.parse(s.substring(6, 8)),
        int.parse(s.substring(8, 10)),
        int.parse(s.substring(10, 12)),
      );
    }
    if (node.tag == 24) {
      return DateTime.utc(
        int.parse(s.substring(0, 4)),
        int.parse(s.substring(4, 6)),
        int.parse(s.substring(6, 8)),
        int.parse(s.substring(8, 10)),
        int.parse(s.substring(10, 12)),
        int.parse(s.substring(12, 14)),
      );
    }
  } catch (_) {
    return null;
  }
  return null;
}

ToolResult _certTool(ToolInput i) {
  var t = _reqTrim(i, 'a PEM certificate');
  List<int> der;
  if (t.contains('BEGIN CERTIFICATE')) {
    final body = t
        .replaceAll(RegExp(r'-----BEGIN CERTIFICATE-----'), '')
        .replaceAll(RegExp(r'-----END CERTIFICATE-----'), '')
        .replaceAll(RegExp(r'\s'), '');
    try {
      der = base64Decode(body);
    } on FormatException {
      throw const ToolError('The certificate body is not valid Base64.');
    }
  } else {
    // Try raw base64 DER, then hex DER.
    final compact = t.replaceAll(RegExp(r'\s'), '');
    if (RegExp(r'^[0-9a-fA-F]+$').hasMatch(compact) && compact.length.isEven) {
      der = [
        for (var k = 0; k < compact.length; k += 2)
          int.parse(compact.substring(k, k + 2), radix: 16),
      ];
    } else {
      try {
        der = base64Decode(compact);
      } on FormatException {
        throw const ToolError(
          'Paste a PEM certificate (-----BEGIN CERTIFICATE----- ...).',
        );
      }
    }
  }
  _Asn1 root;
  try {
    root = _parseAsn1(der, 0, der.length, [0]);
  } on ToolError {
    rethrow;
  } catch (_) {
    throw const ToolError(
      'Could not parse that certificate. Check it is a complete X.509 certificate.',
    );
  }
  if (root.children.length < 3) {
    throw const ToolError('That does not look like an X.509 certificate.');
  }
  final tbs = root.children[0];
  final sigAlgNode = root.children[1];
  var idx = 0;
  var version = 1;
  if (tbs.children.isNotEmpty &&
      tbs.children[0].tagClass == 2 &&
      tbs.children[0].tag == 0) {
    if (tbs.children[0].children.isNotEmpty) {
      version =
          tbs.children[0].children[0].content.fold(0, (a, b) => (a << 8) | b) +
          1;
    }
    idx = 1;
  }
  String hexOf(List<int> bytes) => bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(':');
  final serial = idx < tbs.children.length
      ? hexOf(tbs.children[idx].content)
      : '?';
  idx++; // serial
  idx++; // tbs signature alg
  final issuer = idx < tbs.children.length
      ? _rdnString(tbs.children[idx])
      : '?';
  idx++;
  DateTime? notBefore, notAfter;
  if (idx < tbs.children.length && tbs.children[idx].children.length >= 2) {
    notBefore = _asn1Time(tbs.children[idx].children[0]);
    notAfter = _asn1Time(tbs.children[idx].children[1]);
  }
  idx++;
  final subject = idx < tbs.children.length
      ? _rdnString(tbs.children[idx])
      : '?';
  idx++;
  var keyAlg = '?';
  var keyBits = '';
  if (idx < tbs.children.length && tbs.children[idx].children.isNotEmpty) {
    final spki = tbs.children[idx];
    if (spki.children[0].children.isNotEmpty) {
      final oid = _oidString(spki.children[0].children[0].content);
      keyAlg = _oidNames[oid] ?? oid;
    }
    if (spki.children.length > 1) {
      final bits = spki.children[1].content;
      var shown = false;
      if (keyAlg == 'RSA' && bits.length > 1) {
        try {
          final inner = _parseAsn1(bits, 1, bits.length, [0]);
          if (inner.children.isNotEmpty) {
            var modulus = inner.children[0].content;
            while (modulus.isNotEmpty && modulus.first == 0) {
              modulus = modulus.sublist(1);
            }
            if (modulus.isNotEmpty) {
              keyBits =
                  '${(modulus.length - 1) * 8 + modulus.first.bitLength} bits';
              shown = true;
            }
          }
        } catch (_) {
          // fall through to approximate size
        }
      }
      if (!shown && keyAlg == 'EC') {
        // Curve OID is the algorithm parameter; point length is a fallback.
        const curves = {
          '1.2.840.10045.3.1.7': '256 bits (P-256)',
          '1.3.132.0.34': '384 bits (P-384)',
          '1.3.132.0.35': '521 bits (P-521)',
          '1.3.132.0.10': '256 bits (secp256k1)',
          '1.3.132.0.33': '224 bits (P-224)',
        };
        final params = spki.children[0].children.length > 1
            ? spki.children[0].children[1]
            : null;
        final curveOid = (params != null && params.tag == 6)
            ? _oidString(params.content)
            : '';
        if (curves.containsKey(curveOid)) {
          keyBits = curves[curveOid]!;
          shown = true;
        } else if (bits.length > 2 && bits[1] == 4) {
          // Uncompressed point: 0x04 || X || Y.
          keyBits = '${((bits.length - 2) ~/ 2) * 8} bits';
          shown = true;
        }
      }
      if (!shown && keyAlg == 'Ed25519') {
        keyBits = '256 bits';
        shown = true;
      }
      if (!shown) keyBits = '${(bits.length - 1) * 8} bits (approx.)';
    }
  }
  idx++;
  // Extensions: [3] explicit containing a SEQUENCE of extensions.
  final sans = <String>[];
  var isCa = '';
  for (var k = idx; k < tbs.children.length; k++) {
    final node = tbs.children[k];
    if (node.tagClass == 2 && node.tag == 3 && node.children.isNotEmpty) {
      for (final ext in node.children[0].children) {
        if (ext.children.length < 2) continue;
        final oid = _oidString(ext.children[0].content);
        final valueNode = ext.children.last;
        if (oid == '2.5.29.17') {
          try {
            final seq = _parseAsn1(
              valueNode.content,
              0,
              valueNode.content.length,
              [0],
            );
            for (final gn in seq.children) {
              if (gn.tagClass == 2 && gn.tag == 2) {
                sans.add(ascii.decode(gn.content, allowInvalid: true));
              } else if (gn.tagClass == 2 && gn.tag == 7) {
                if (gn.content.length == 4) {
                  sans.add(gn.content.join('.'));
                } else if (gn.content.length == 16) {
                  // IPv6: 8 hex groups, longest zero run compressed.
                  final groups = [
                    for (var g = 0; g < 16; g += 2)
                      (gn.content[g] << 8) | gn.content[g + 1],
                  ];
                  var bestStart = -1, bestLen = 0, runStart = -1, runLen = 0;
                  for (var g = 0; g < 8; g++) {
                    if (groups[g] == 0) {
                      if (runStart < 0) runStart = g;
                      runLen++;
                      if (runLen > bestLen) {
                        bestLen = runLen;
                        bestStart = runStart;
                      }
                    } else {
                      runStart = -1;
                      runLen = 0;
                    }
                  }
                  if (bestLen < 2) {
                    sans.add(groups.map((g) => g.toRadixString(16)).join(':'));
                  } else {
                    final left = groups
                        .sublist(0, bestStart)
                        .map((g) => g.toRadixString(16))
                        .join(':');
                    final right = groups
                        .sublist(bestStart + bestLen)
                        .map((g) => g.toRadixString(16))
                        .join(':');
                    sans.add('$left::$right');
                  }
                } else {
                  sans.add(
                    gn.content
                        .map((b) => b.toRadixString(16).padLeft(2, '0'))
                        .join(':'),
                  );
                }
              }
            }
          } catch (_) {
            // SAN present but unreadable; say so below via empty list.
          }
        }
        if (oid == '2.5.29.19') {
          // basicConstraints ::= SEQUENCE { cA BOOLEAN DEFAULT FALSE,
          // pathLenConstraint INTEGER OPTIONAL }. Only an explicit
          // BOOLEAN TRUE means CA — a pathLen of 1 does not.
          try {
            final seq = _parseAsn1(
              valueNode.content,
              0,
              valueNode.content.length,
              [0],
            );
            var ca = false;
            int? pathLen;
            for (final field in seq.children) {
              if (field.tag == 1) {
                ca = field.content.any((b) => b != 0);
              } else if (field.tag == 2) {
                pathLen = field.content.fold<int>(0, (a, b) => (a << 8) | b);
              }
            }
            isCa = ca
                ? 'CA: yes${pathLen != null ? ' (path length $pathLen)' : ''}'
                : 'CA: no';
          } catch (_) {
            isCa = 'CA: unknown (basicConstraints unreadable)';
          }
        }
      }
    }
  }
  final sigOid = sigAlgNode.children.isNotEmpty
      ? _oidString(sigAlgNode.children[0].content)
      : '';
  final now = DateTime.now().toUtc();
  final validity = (notBefore != null && notAfter != null)
      ? (now.isBefore(notBefore)
            ? 'Not yet valid'
            : now.isAfter(notAfter)
            ? 'EXPIRED ${now.difference(notAfter).inDays} days ago'
            : 'Valid, ${notAfter.difference(now).inDays} days left')
      : 'Unknown';
  return ToolResult(
    text:
        'Subject: $subject\nIssuer: $issuer\n'
        '${sans.isNotEmpty ? 'Subject alternative names: ${sans.join(', ')}\n' : ''}'
        'Version: v$version\nSerial: $serial\n'
        'Valid from: ${notBefore?.toIso8601String() ?? '?'}\n'
        'Valid until: ${notAfter?.toIso8601String() ?? '?'}\n'
        'Status: $validity\n'
        'Signature algorithm: ${_oidNames[sigOid] ?? sigOid}\n'
        'Public key: $keyAlg $keyBits\n'
        '${isCa.isNotEmpty ? '$isCa\n' : ''}'
        'DER size: ${der.length} bytes',
    note: 'Parsed on-device. This checks the dates, not whether the certificate is trusted.',
  );
}

const _httpCodes = {
  100: 'Continue',
  101: 'Switching Protocols',
  102: 'Processing',
  103: 'Early Hints',
  200: 'OK',
  201: 'Created',
  202: 'Accepted',
  203: 'Non-Authoritative Information',
  204: 'No Content',
  205: 'Reset Content',
  206: 'Partial Content',
  207: 'Multi-Status',
  208: 'Already Reported',
  226: 'IM Used',
  300: 'Multiple Choices',
  301: 'Moved Permanently',
  302: 'Found',
  303: 'See Other',
  304: 'Not Modified',
  305: 'Use Proxy',
  307: 'Temporary Redirect',
  308: 'Permanent Redirect',
  400: 'Bad Request',
  401: 'Unauthorized',
  402: 'Payment Required',
  403: 'Forbidden',
  404: 'Not Found',
  405: 'Method Not Allowed',
  406: 'Not Acceptable',
  407: 'Proxy Authentication Required',
  408: 'Request Timeout',
  409: 'Conflict',
  410: 'Gone',
  411: 'Length Required',
  412: 'Precondition Failed',
  413: 'Payload Too Large',
  414: 'URI Too Long',
  415: 'Unsupported Media Type',
  416: 'Range Not Satisfiable',
  417: 'Expectation Failed',
  418: "I'm a teapot",
  421: 'Misdirected Request',
  422: 'Unprocessable Content',
  423: 'Locked',
  424: 'Failed Dependency',
  425: 'Too Early',
  426: 'Upgrade Required',
  428: 'Precondition Required',
  429: 'Too Many Requests',
  431: 'Request Header Fields Too Large',
  451: 'Unavailable For Legal Reasons',
  500: 'Internal Server Error',
  501: 'Not Implemented',
  502: 'Bad Gateway',
  503: 'Service Unavailable',
  504: 'Gateway Timeout',
  505: 'HTTP Version Not Supported',
  507: 'Insufficient Storage',
  511: 'Network Authentication Required',
};

const _mimeTypes = {
  'html': 'text/html',
  'htm': 'text/html',
  'css': 'text/css',
  'js': 'text/javascript',
  'mjs': 'text/javascript',
  'json': 'application/json',
  'xml': 'application/xml',
  'txt': 'text/plain',
  'csv': 'text/csv',
  'md': 'text/markdown',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'svg': 'image/svg+xml',
  'avif': 'image/avif',
  'ico': 'image/x-icon',
  'bmp': 'image/bmp',
  'tiff': 'image/tiff',
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'm4a': 'audio/mp4',
  'flac': 'audio/flac',
  'mp4': 'video/mp4',
  'webm': 'video/webm',
  'mov': 'video/quicktime',
  'mkv': 'video/x-matroska',
  'avi': 'video/x-msvideo',
  'pdf': 'application/pdf',
  'zip': 'application/zip',
  'gz': 'application/gzip',
  'tar': 'application/x-tar',
  '7z': 'application/x-7z-compressed',
  'rar': 'application/vnd.rar',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'epub': 'application/epub+zip',
  'apk': 'application/vnd.android.package-archive',
  'wasm': 'application/wasm',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'yaml': 'application/yaml',
  'yml': 'application/yaml',
  'toml': 'application/toml',
  'sh': 'application/x-sh',
  'bin': 'application/octet-stream',
  'exe': 'application/octet-stream',
  'dmg': 'application/octet-stream',
  'iso': 'application/octet-stream',
  'rtf': 'application/rtf',
  'ics': 'text/calendar',
  'vcf': 'text/vcard',
};

const _gitignoreTemplates = {
  'flutter': '''# Flutter / Dart
.dart_tool/
.flutter-plugins
.flutter-plugins-dependencies
.packages
.pub-cache/
.pub/
build/
*.iml
.idea/
*.log
android/local.properties
ios/Pods/
ios/.symlinks/
''',
  'node': '''# Node
node_modules/
npm-debug.log*
yarn-error.log*
dist/
build/
.env
.env.local
coverage/
.cache/
''',
  'python': '''# Python
__pycache__/
*.py[cod]
*.egg-info/
.venv/
venv/
env/
dist/
build/
.pytest_cache/
.mypy_cache/
.env
''',
  'android': '''# Android
*.iml
.gradle/
local.properties
.idea/
build/
captures/
.externalNativeBuild/
.cxx/
*.apk
*.aab
keystore.properties
*.jks
*.keystore
''',
  'rust': '''# Rust
/target/
Cargo.lock
**/*.rs.bk
*.pdb
''',
  'macos': '''# macOS
.DS_Store
.AppleDouble
.LSOverride
._*
.Spotlight-V100
.Trashes
''',
  'windows': '''# Windows
Thumbs.db
ehthumbs.db
Desktop.ini
\$RECYCLE.BIN/
*.lnk
''',
  'vs code': '''# VS Code
.vscode/*
!.vscode/settings.json
!.vscode/tasks.json
!.vscode/launch.json
!.vscode/extensions.json
*.code-workspace
.history/
''',
};

Map<String, ToolHandler> _devHandlers() => {
  'json_formatter': _s((i) => ToolResult(text: _prettyJson(_parseJson(i)))),
  'json_validator': _s((i) {
    final v = _parseJson(i);
    String describe(dynamic x) => switch (x) {
      Map m =>
        'object with ${m.length} keys: ${m.keys.take(12).join(', ')}${m.length > 12 ? ', …' : ''}',
      List l => 'array with ${l.length} items',
      String s => 'string (${s.length} characters)',
      num _ => 'number',
      bool _ => 'boolean',
      _ => 'null',
    };
    return _big(
      'Valid',
      'JSON is valid',
      'Top level: ${describe(v)}\nSize: ${utf8.encode(i.text.trim()).length} bytes',
    );
  }),
  'json_minifier': _s((i) {
    final v = _parseJson(i);
    final out = jsonEncode(v);
    final before = i.text.trim().length;
    return ToolResult(
      text: out,
      note:
          'Shrank from $before to ${out.length} characters (${before == 0 ? 0 : ((1 - out.length / before) * 100).toStringAsFixed(1)}% smaller).',
    );
  }),
  'json_to_csv': _s((i) {
    final v = _parseJson(i);
    final List<dynamic> rows;
    if (v is List) {
      rows = v;
    } else if (v is Map) {
      rows = [v];
    } else {
      throw const ToolError(
        'JSON to CSV needs an array of objects (or one object).',
      );
    }
    if (rows.isEmpty)
      throw const ToolError('That array is empty, nothing to convert.');
    if (rows.every((r) => r is! Map)) {
      return ToolResult(text: _encodeCsv(rows.map((r) => [r]).toList()));
    }
    final headers = <String>[];
    for (final r in rows) {
      if (r is Map) {
        for (final k in r.keys) {
          if (!headers.contains('$k')) headers.add('$k');
        }
      }
    }
    final table = <List<dynamic>>[
      headers,
      for (final r in rows)
        [
          for (final h in headers)
            r is Map
                ? (r[h] is Map || r[h] is List ? jsonEncode(r[h]) : r[h] ?? '')
                : '',
        ],
    ];
    return ToolResult(
      text: _encodeCsv(table),
      note: '${rows.length} rows, ${headers.length} columns.',
    );
  }),
  'csv_to_json': _s((i) {
    final rows = _parseCsv(_reqTrim(i, 'some CSV'));
    if (rows.length < 2)
      throw const ToolError(
        'CSV needs a header row plus at least one data row.',
      );
    final warnings = <String>[];
    final width = rows.map((r) => r.length).reduce(math.max);
    if (width > rows.first.length) {
      warnings.add(
        'some rows had ${width - rows.first.length} extra column(s) with no header — kept as column_N',
      );
    }
    // Disambiguate duplicate/blank headers instead of overwriting data.
    final headers = <String>[];
    final used = <String>{};
    for (var k = 0; k < width; k++) {
      var h = k < rows.first.length ? '${rows.first[k]}'.trim() : '';
      if (h.isEmpty) h = 'column_${k + 1}';
      if (used.contains(h)) {
        var suffix = 2;
        while (used.contains('${h}_$suffix')) {
          suffix++;
        }
        warnings.add('duplicate header "$h" renamed to ${h}_$suffix');
        h = '${h}_$suffix';
      }
      used.add(h);
      headers.add(h);
    }
    dynamic coerce(String s) {
      if (s.isEmpty) return null;
      // IDs like 007 must stay strings, and NaN/Infinity are not JSON
      // numbers (encoding them would crash).
      if (RegExp(r'^-?0\d').hasMatch(s)) return s;
      final n = num.tryParse(s);
      if (n != null && n.isFinite) return n;
      if (s.toLowerCase() == 'true') return true;
      if (s.toLowerCase() == 'false') return false;
      return s;
    }

    final out = [
      for (final row in rows.skip(1))
        {
          for (var k = 0; k < headers.length; k++)
            headers[k]: coerce(k < row.length ? '${row[k]}'.trim() : ''),
        },
    ];
    return ToolResult(
      text: _prettyJson(out),
      note:
          '${out.length} rows converted. Numbers and true/false were typed automatically.${warnings.isEmpty ? '' : ' Note: ${warnings.toSet().join('; ')}.'}',
    );
  }),
  'xml_formatter': _s((i) {
    try {
      final doc = XmlDocument.parse(_reqTrim(i, 'some XML'));
      return ToolResult(text: doc.toXmlString(pretty: true, indent: '  '));
    } on XmlException catch (e) {
      throw ToolError('That XML is not valid: ${e.message}');
    }
  }),
  'xml_to_json': _s((i) {
    try {
      final doc = XmlDocument.parse(_reqTrim(i, 'some XML'));
      return ToolResult(
        text: _prettyJson({doc.rootElement.name.local: _xmlToPlain(doc)}),
      );
    } on XmlException catch (e) {
      throw ToolError('That XML is not valid: ${e.message}');
    }
  }),
  'json_to_xml': _s((i) {
    final v = _parseJson(i);
    final rootName = i.field('root').isEmpty ? 'root' : i.field('root');
    final body = v is Map && v.length == 1
        ? _jsonToXml(v.values.first, '${v.keys.first}', 0)
        : _jsonToXml(v, rootName, 0);
    return ToolResult(text: '<?xml version="1.0" encoding="UTF-8"?>\n$body');
  }),
  'yaml_to_json': _s((i) {
    try {
      final v = loadYaml(_reqTrim(i, 'some YAML'));
      if (v == null) throw const ToolError('That YAML is empty.');
      return ToolResult(text: _prettyJson(_yamlToPlain(v)));
    } on YamlException catch (e) {
      throw ToolError('That YAML is not valid: ${e.message}');
    }
  }),
  'json_to_yaml': _s(
    (i) => ToolResult(text: _toYaml(_parseJson(i)).trimRight()),
  ),
  'toml_to_json': _s((i) {
    try {
      final doc = TomlDocument.parse(_reqTrim(i, 'some TOML'));
      return ToolResult(text: _prettyJson(doc.toMap()));
    } on TomlException catch (e) {
      throw ToolError('That TOML is not valid: ${e.message}');
    }
  }),
  'json_to_toml': _s((i) {
    final v = _parseJson(i);
    if (v is! Map)
      throw const ToolError('TOML needs a JSON object at the top level.');
    try {
      return ToolResult(text: TomlDocument.fromMap(v).toString().trimRight());
    } catch (e) {
      throw ToolError(
        'Could not write that as TOML (null values are not allowed in TOML): $e',
      );
    }
  }),
  'ini_to_json': _s(
    (i) =>
        ToolResult(text: _prettyJson(_parseIni(_reqTrim(i, 'some INI text')))),
  ),
  'csv_viewer_editor': _s((i) {
    var rows = _parseCsv(_reqTrim(i, 'some CSV'));
    final headers = rows.first.map((h) => '$h').toList();
    var data = rows.skip(1).toList();
    final filter = i.field('filter');
    if (filter.isNotEmpty) {
      data = data
          .where(
            (r) =>
                r.any((c) => '$c'.toLowerCase().contains(filter.toLowerCase())),
          )
          .toList();
    }
    final sortCol = i.field('sort_column');
    if (sortCol.isNotEmpty) {
      var col = headers.indexWhere(
        (h) => h.toLowerCase() == sortCol.toLowerCase(),
      );
      if (col < 0) col = (int.tryParse(sortCol) ?? 0) - 1;
      if (col < 0 || col >= headers.length) {
        throw ToolError(
          'No column "$sortCol". Columns are: ${headers.join(', ')}',
        );
      }
      data.sort((a, b) {
        final av = col < a.length ? '${a[col]}' : '';
        final bv = col < b.length ? '${b[col]}' : '';
        final an = num.tryParse(av), bn = num.tryParse(bv);
        if (an != null && bn != null) return an.compareTo(bn);
        return av.toLowerCase().compareTo(bv.toLowerCase());
      });
    }
    final table = [headers, ...data];
    final widths = List.generate(headers.length, (c) {
      var w = headers[c].length;
      for (final r in data) {
        if (c < r.length) w = math.max(w, '${r[c]}'.length);
      }
      return math.min(w, 40);
    });
    String fmtRow(List<dynamic> r) => List.generate(headers.length, (c) {
      var cell = c < r.length ? '${r[c]}' : '';
      if (cell.length > 40) cell = '${cell.substring(0, 39)}…';
      return cell.padRight(widths[c]);
    }).join(' | ');
    final view = StringBuffer()
      ..writeln(fmtRow(headers))
      ..writeln(widths.map((w) => '-' * w).join('-+-'));
    for (final r in data.take(200)) {
      view.writeln(fmtRow(r));
    }
    if (data.length > 200) view.writeln('… and ${data.length - 200} more rows');
    return ToolResult(
      text: '$view\nCSV after edits:\n${_encodeCsv(table)}',
      note:
          '${data.length} rows × ${headers.length} columns.${filter.isNotEmpty ? ' Filtered by "$filter".' : ''}${sortCol.isNotEmpty ? ' Sorted by $sortCol.' : ''}',
    );
  }),
  'tsv_to_csv': _s((i) {
    final rows = _parseCsv(_reqTrim(i, 'some TSV'), '\t');
    return ToolResult(
      text: _encodeCsv(rows),
      note: '${rows.length} rows converted.',
    );
  }),
  'csv_to_tsv': _s((i) {
    final rows = _parseCsv(_reqTrim(i, 'some CSV'));
    return ToolResult(
      text: _encodeCsv(rows, '\t'),
      note: '${rows.length} rows converted.',
    );
  }),
  'sql_formatter': _s(
    (i) => ToolResult(text: _formatSql(_reqTrim(i, 'a SQL query'))),
  ),
  'html_formatter': _s(
    (i) => ToolResult(text: _formatHtml(_reqTrim(i, 'some HTML'))),
  ),
  'css_minifier': _s((i) {
    final t = _reqTrim(i, 'some CSS');
    final out = _minifyCss(t);
    return ToolResult(
      text: out,
      note: 'Shrank from ${t.length} to ${out.length} characters.',
    );
  }),
  'javascript_minifier': _s((i) {
    final t = _reqTrim(i, 'some JavaScript');
    final out = _minifyJs(t);
    return ToolResult(
      text: out,
      note:
          'Shrank from ${t.length} to ${out.length} characters. Comments removed, strings kept. Test before shipping.',
    );
  }),
  'regex_tester': _s((i) {
    final pattern = i.field('pattern').isNotEmpty ? i.field('pattern') : '';
    if (pattern.isEmpty)
      throw const ToolError('Type a regular expression in the pattern field.');
    final subject = i.text;
    if (subject.isEmpty)
      throw const ToolError('Type the text to test against.');
    final flags = i.field('flags').toLowerCase();
    RegExp re;
    try {
      re = RegExp(
        pattern,
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        dotAll: flags.contains('s'),
      );
    } on FormatException catch (e) {
      throw ToolError('That pattern is not valid: ${e.message}');
    }
    final matches = re.allMatches(subject).toList();
    if (matches.isEmpty) {
      return _big(
        '0',
        'matches',
        'No matches in ${subject.length} characters.',
      );
    }
    final lines = <String>[];
    for (var k = 0; k < matches.length && k < 100; k++) {
      final m = matches[k];
      final groups = [
        for (var g = 1; g <= m.groupCount; g++) '\$$g = "${m.group(g) ?? ''}"',
      ];
      lines.add(
        '${k + 1}. "${m.group(0)}" at ${m.start}–${m.end}${groups.isEmpty ? '' : '  (${groups.join(', ')})'}',
      );
    }
    if (matches.length > 100) lines.add('… and ${matches.length - 100} more');
    return _big('${matches.length}', 'matches', lines.join('\n'));
  }),
  'url_encoder': _s((i) => ToolResult(text: Uri.encodeComponent(_reqTrim(i)))),
  'url_decoder': _s((i) {
    try {
      return ToolResult(
        text: Uri.decodeComponent(_reqTrim(i).replaceAll('+', ' ')),
      );
    } on ArgumentError {
      throw const ToolError(
        'That is not valid URL encoding (check the % escapes).',
      );
    }
  }),
  'base64_encoder': _s(
    (i) => ToolResult(text: base64Encode(utf8.encode(_req(i)))),
  ),
  'base64_decoder': _s((i) {
    final t = _reqTrim(i).replaceAll(RegExp(r'\s'), '');
    try {
      final bytes = base64Decode(base64.normalize(t));
      try {
        return ToolResult(text: utf8.decode(bytes));
      } on FormatException {
        return ToolResult(
          text: bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' '),
          note:
              'Decoded ${bytes.length} bytes, but they are not readable text, so here they are in hex.',
        );
      }
    } on FormatException {
      throw const ToolError('That is not valid Base64.');
    }
  }),
  'base32_converter': _s((i) {
    final t = _reqTrim(i);
    final decode =
        i.choice.toLowerCase().contains('decode') ||
        (i.choice.isEmpty &&
            RegExp(r'^[A-Z2-7=\s]+$').hasMatch(t) &&
            t.length % 8 == 0);
    if (decode) {
      final bytes = _base32Decode(t);
      try {
        return ToolResult(text: utf8.decode(bytes));
      } on FormatException {
        throw const ToolError('Decoded bytes are not readable text.');
      }
    }
    return ToolResult(text: _base32Encode(utf8.encode(t)));
  }),
  'hex_encoder_decoder': _s((i) {
    final t = _reqTrim(i);
    final looksHex =
        RegExp(r'^[0-9a-fA-F\s]+$').hasMatch(t) &&
        t.replaceAll(RegExp(r'\s'), '').length.isEven;
    final decode =
        i.choice.toLowerCase().contains('decode') ||
        (i.choice.isEmpty &&
            looksHex &&
            t.length >= 2 &&
            !RegExp(r'^\d+$').hasMatch(t));
    if (decode) {
      var clean = t.replaceAll(RegExp(r'[\s]'), '');
      if (clean.toLowerCase().startsWith('0x')) clean = clean.substring(2);
      if (clean.isEmpty ||
          clean.length.isOdd ||
          !RegExp(r'^[0-9a-fA-F]+$').hasMatch(clean)) {
        throw const ToolError(
          'That is not valid hex. Hex needs an even number of characters using only 0-9 and a-f (two per byte).',
        );
      }
      final bytes = [
        for (var k = 0; k < clean.length; k += 2)
          int.parse(clean.substring(k, k + 2), radix: 16),
      ];
      try {
        return ToolResult(text: utf8.decode(bytes));
      } on FormatException {
        throw const ToolError('Those hex bytes are not readable text.');
      }
    }
    return ToolResult(
      text: utf8
          .encode(t)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join(' '),
    );
  }),
  'binary_encoder_decoder': _s((i) {
    final t = _reqTrim(i);
    final looksBinary =
        RegExp(r'^[01\s]+$').hasMatch(t) && t.contains(RegExp(r'[01]{8}'));
    final decode =
        i.choice.toLowerCase().contains('decode') ||
        (i.choice.isEmpty && looksBinary);
    if (decode) {
      final groups = t
          .split(RegExp(r'\s+'))
          .where((g) => g.isNotEmpty)
          .toList();
      final bytes = <int>[];
      for (final g in groups) {
        if (!RegExp(r'^[01]+$').hasMatch(g) || g.length > 8) {
          throw ToolError('"$g" is not a binary byte (up to 8 digits of 0/1).');
        }
        bytes.add(int.parse(g, radix: 2));
      }
      try {
        return ToolResult(text: utf8.decode(bytes));
      } on FormatException {
        throw const ToolError('Those binary bytes are not readable text.');
      }
    }
    return ToolResult(
      text: utf8
          .encode(t)
          .map((b) => b.toRadixString(2).padLeft(8, '0'))
          .join(' '),
    );
  }),
  'uuid_generator': _s((i) {
    final count = _int(i, 'count', def: 1).clamp(1, 1000);
    return ToolResult(
      text: List.generate(count, (_) => _uuidV4()).join('\n'),
      note: 'Version 4 (random), generated on-device.',
    );
  }),
  'ulid_generator': _s((i) {
    final count = _int(i, 'count', def: 1).clamp(1, 1000);
    return ToolResult(
      text: List.generate(count, (_) => _ulid()).join('\n'),
      note: 'ULIDs sort by creation time.',
    );
  }),
  'jwt_decoder': _s((i) {
    final t = _reqTrim(i, 'a JWT token');
    final parts = t.split('.');
    if (parts.length != 3) {
      throw ToolError(
        'A JWT has 3 parts separated by dots. This has ${parts.length} — check you pasted the whole token.',
      );
    }
    Map<String, dynamic> decodePart(String part, String label) {
      try {
        final bytes = base64Url.decode(base64Url.normalize(part));
        final v = jsonDecode(utf8.decode(bytes));
        if (v is! Map<String, dynamic>) throw const FormatException();
        return v;
      } catch (_) {
        throw ToolError('The JWT $label part could not be decoded.');
      }
    }

    final header = decodePart(parts[0], 'header');
    final payload = decodePart(parts[1], 'payload');
    final notes = <String>[];
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    String when(dynamic v) => v is num
        ? '${DateTime.fromMillisecondsSinceEpoch((v * 1000).toInt()).toLocal()}'
        : '$v';
    if (payload['exp'] is num) {
      final exp = (payload['exp'] as num).toInt();
      notes.add(
        exp < nowSec
            ? 'Expired ${Duration(seconds: nowSec - exp).inHours}h ago (${when(exp)}).'
            : 'Expires in ${Duration(seconds: exp - nowSec).inHours}h (${when(exp)}).',
      );
    }
    if (payload['iat'] != null) notes.add('Issued at: ${when(payload['iat'])}');
    if (payload['nbf'] is num && (payload['nbf'] as num) > nowSec) {
      notes.add('Not valid before: ${when(payload['nbf'])}');
    }
    return ToolResult(
      text:
          'Header:\n${_prettyJson(header)}\n\nPayload:\n${_prettyJson(payload)}\n\nSignature: ${parts[2].length} characters (not checked)',
      note: '${notes.join(' ')} Decoding only — the signature was not verified.'
          .trim(),
    );
  }),
  'cron_expression_parser': _s(_cronTool),
  'unix_timestamp_converter': _s((i) {
    final t = _reqTrim(i, 'a timestamp or a date');
    final asNum = num.tryParse(t.replaceAll(',', ''));
    if (asNum != null) {
      final v = asNum.toDouble();
      // Heuristic: > 1e11 is milliseconds, > 1e14 microseconds.
      final ms = v.abs() > 1e14
          ? v / 1000
          : v.abs() > 1e11
          ? v
          : v * 1000;
      final d = DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true);
      final local = d.toLocal();
      final ago = DateTime.now().difference(local);
      final rel = ago.isNegative
          ? 'in ${_fmt(-ago.inSeconds / 86400, 1)} days'
          : '${_fmt(ago.inSeconds / 86400, 1)} days ago';
      return _big(
        '${(ms / 1000).round()}',
        'seconds since epoch',
        'UTC: ${d.toIso8601String()}\nLocal: ${_prettyDate(local)} at ${_timeStr(local)}:${local.second.toString().padLeft(2, '0')}\nRelative: $rel\nMilliseconds: ${ms.round()}',
      );
    }
    final d = _parseDate(t, 'that date');
    final sec = d.millisecondsSinceEpoch ~/ 1000;
    return _big(
      '$sec',
      'Unix timestamp (seconds)',
      'Seconds: $sec\nMilliseconds: ${d.millisecondsSinceEpoch}\nUTC: ${d.toUtc().toIso8601String()}',
    );
  }),
  'ip_subnet_calculator': _s((i) {
    final t = _reqTrim(i, 'an IP like 192.168.1.10/24');
    final m = RegExp(
      r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?:/(\d{1,2}))?$',
    ).firstMatch(t);
    if (m == null) {
      if (t.contains(':'))
        throw const ToolError(
          'IPv6 subnets are not supported here yet. Use an IPv4 address.',
        );
      throw const ToolError(
        'Type an IPv4 address with a prefix, like 192.168.1.10/24.',
      );
    }
    final octets = [for (var k = 1; k <= 4; k++) int.parse(m.group(k)!)];
    if (octets.any((o) => o > 255))
      throw const ToolError('Each part of an IPv4 address must be 0-255.');
    final prefix = m.group(5) != null ? int.parse(m.group(5)!) : 24;
    if (prefix > 32)
      throw const ToolError('Prefix must be between /0 and /32.');
    final ip =
        (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3];
    final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    final network = ip & mask;
    final broadcast = network | (~mask & 0xFFFFFFFF);
    String ipStr(int v) =>
        '${(v >> 24) & 255}.${(v >> 16) & 255}.${(v >> 8) & 255}.${v & 255}';
    final total = 1 << (32 - prefix);
    final usable = prefix >= 31 ? total : total - 2;
    final first = prefix >= 31 ? network : network + 1;
    final last = prefix >= 31 ? broadcast : broadcast - 1;
    final isPrivate =
        octets[0] == 10 ||
        (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
        (octets[0] == 192 && octets[1] == 168) ||
        octets[0] == 127;
    return _big(
      '/$prefix',
      'subnet',
      'Address: ${ipStr(ip)}/$prefix${isPrivate ? ' (private range)' : ''}\nNetmask: ${ipStr(mask)}\nWildcard: ${ipStr(~mask & 0xFFFFFFFF)}\nNetwork: ${ipStr(network)}\nBroadcast: ${ipStr(broadcast)}\nUsable range: ${ipStr(first)} – ${ipStr(last)}\nTotal addresses: ${_fmt(total.toDouble(), 0)}\nUsable hosts: ${_fmt(usable.toDouble(), 0)}',
    );
  }),
  'mac_address_formatter': _s((i) {
    final t = _reqTrim(i, 'a MAC address');
    final clean = t.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();
    if (clean.length != 12) {
      throw ToolError(
        'A MAC address has 12 hex digits. Found ${clean.length}.',
      );
    }
    final pairs = [for (var k = 0; k < 12; k += 2) clean.substring(k, k + 2)];
    final firstByte = int.parse(pairs[0], radix: 16);
    final multicast = (firstByte & 1) != 0;
    final local = (firstByte & 2) != 0;
    const oui = {
      '000C29': 'VMware',
      '005056': 'VMware',
      '080027': 'VirtualBox',
      '001C42': 'Parallels',
      '525400': 'QEMU/KVM',
      'B827EB': 'Raspberry Pi',
      'DCA632': 'Raspberry Pi',
      'E45F01': 'Raspberry Pi',
      '001A11': 'Google',
      'F4F5D8': 'Google',
      '3C5AB4': 'Google',
      '0017F2': 'Apple',
      'A4B197': 'Apple',
      'F0D1A9': 'Apple',
      '001B63': 'Apple',
      '002500': 'Apple',
      '3C0754': 'Apple',
      '001E52': 'Cisco',
      '00000C': 'Cisco',
      '001B0D': 'Cisco',
      '001422': 'Dell',
      'F8B156': 'Dell',
      '00188B': 'Dell',
      '001B78': 'HP',
      '3C4A92': 'HP',
      '001CC4': 'HP',
      '0024D7': 'Intel',
      '001B21': 'Intel',
      '8C8D28': 'Intel',
      '001E65': 'Samsung',
      '5CF6DC': 'Samsung',
      '002454': 'Samsung',
      '0019DB': 'Huawei',
      '00E0FC': 'Huawei',
      '001882': 'Huawei',
    };
    final vendor = oui[clean.substring(0, 6)];
    return ToolResult(
      text:
          'Colon: ${pairs.join(':')}\nDash: ${pairs.join('-')}\nCisco: ${clean.substring(0, 4)}.${clean.substring(4, 8)}.${clean.substring(8)}\nPlain: $clean\nLowercase: ${pairs.join(':').toLowerCase()}\nType: ${multicast ? 'Multicast' : 'Unicast'}, ${local ? 'locally administered' : 'globally unique (OUI)'}\nVendor (OUI ${clean.substring(0, 6)}): ${vendor ?? 'not in the small built-in list'}',
    );
  }),
  'user_agent_parser': _s((i) {
    final ua = _reqTrim(i, 'a user-agent string');
    String? grab(List<RegExp> patterns) {
      for (final p in patterns) {
        final m = p.firstMatch(ua);
        if (m != null) return m.group(1);
      }
      return null;
    }

    final browser = grab([
      RegExp(r'Edg(?:e|A|iOS)?/([\d.]+)'),
      RegExp(r'OPR/([\d.]+)'),
      RegExp(r'Firefox/([\d.]+)'),
      RegExp(r'CriOS/([\d.]+)'),
      RegExp(r'Chrome/([\d.]+)'),
      RegExp(r'Version/([\d.]+).*Safari/'),
      RegExp(r'Safari/([\d.]+)'),
    ]);
    final browserName = ua.contains('Edg')
        ? 'Microsoft Edge'
        : ua.contains('OPR/')
        ? 'Opera'
        : ua.contains('Firefox/')
        ? 'Firefox'
        : ua.contains('CriOS/')
        ? 'Chrome (iOS)'
        : ua.contains('Chrome/')
        ? 'Chrome'
        : ua.contains('Safari/')
        ? 'Safari'
        : 'Unknown';
    var os = 'Unknown';
    var osVer = '';
    final android = RegExp(r'Android ([\d.]+)').firstMatch(ua);
    final ios = RegExp(r'(?:iPhone|iPad|iPod).*OS ([\d_]+)').firstMatch(ua);
    final win = RegExp(r'Windows NT ([\d.]+)').firstMatch(ua);
    final mac = RegExp(r'Mac OS X ([\d_]+)').firstMatch(ua);
    if (android != null) {
      os = 'Android';
      osVer = android.group(1)!;
    } else if (ios != null) {
      os = ua.contains('iPad') ? 'iPadOS' : 'iOS';
      osVer = ios.group(1)!.replaceAll('_', '.');
    } else if (win != null) {
      os = 'Windows';
      osVer = switch (win.group(1)) {
        '10.0' => '10 / 11',
        '6.3' => '8.1',
        '6.2' => '8',
        '6.1' => '7',
        _ => 'NT ${win.group(1)}',
      };
    } else if (mac != null) {
      os = 'macOS';
      osVer = mac.group(1)!.replaceAll('_', '.');
    } else if (ua.contains('Linux')) {
      os = 'Linux';
    } else if (ua.contains('CrOS')) {
      os = 'ChromeOS';
    }
    final device =
        RegExp(r'bot|crawler|spider|slurp', caseSensitive: false).hasMatch(ua)
        ? 'Bot / crawler'
        : ua.contains('iPad') || ua.contains('Tablet')
        ? 'Tablet'
        : ua.contains('Mobile') ||
              ua.contains('iPhone') ||
              ua.contains('Android')
        ? 'Phone'
        : 'Desktop';
    final model = grab([RegExp(r'Android [\d.]+; ([^;)]+)\)')]);
    final engine = ua.contains('Gecko/') && ua.contains('Firefox')
        ? 'Gecko'
        : ua.contains('AppleWebKit')
        ? (browserName == 'Safari' || browserName.contains('iOS')
              ? 'WebKit'
              : 'Blink (WebKit-derived)')
        : 'Unknown';
    return ToolResult(
      text:
          'Browser: $browserName${browser != null ? ' $browser' : ''}\nOperating system: $os${osVer.isNotEmpty ? ' $osVer' : ''}\nDevice type: $device${model != null ? '\nDevice model: ${model.trim()}' : ''}\nEngine: $engine\n\nFull string:\n$ua',
      note: 'Parsed from the string only; user agents can be spoofed.',
    );
  }),
  'http_status_codes_reference': _s((i) {
    final raw = i.field('code').isNotEmpty ? i.field('code') : i.text.trim();
    if (raw.isEmpty) {
      final b = StringBuffer();
      var lastClass = 0;
      for (final e in _httpCodes.entries) {
        final cls = e.key ~/ 100;
        if (cls != lastClass) {
          lastClass = cls;
          b.writeln(
            '\n${cls}xx ${['', 'Informational', 'Success', 'Redirection', 'Client errors', 'Server errors'][cls]}',
          );
        }
        b.writeln('${e.key}  ${e.value}');
      }
      return ToolResult(text: b.toString().trim());
    }
    final code = int.tryParse(raw);
    if (code == null || code < 100 || code > 599) {
      throw const ToolError(
        'Type a status code between 100 and 599, or leave blank for the full list.',
      );
    }
    final name = _httpCodes[code];
    final cls = [
      'Informational',
      'Success',
      'Redirection',
      'Client error',
      'Server error',
    ][code ~/ 100 - 1];
    return _big(
      '$code',
      name ?? 'Not a standard code',
      '$code ${name ?? '(no standard name)'}\nClass: ${code ~/ 100}xx — $cls',
    );
  }),
  'mime_type_lookup': _s((i) {
    final t = _reqTrim(
      i,
      'a file extension like png, or a MIME type',
    ).toLowerCase();
    if (t.contains('/')) {
      final exts = _mimeTypes.entries
          .where((e) => e.value == t)
          .map((e) => '.${e.key}')
          .toList();
      if (exts.isEmpty)
        throw ToolError(
          'No common extension found for "$t" in the built-in list.',
        );
      return ToolResult(text: '$t\nExtensions: ${exts.join(', ')}');
    }
    final ext = t.replaceAll(RegExp(r'^\.'), '').split('.').last;
    final mime = _mimeTypes[ext];
    if (mime == null) {
      throw ToolError(
        '".$ext" is not in the built-in list. Common ones: ${_mimeTypes.keys.take(20).join(', ')}…',
      );
    }
    return _big(mime, 'MIME type for .$ext', '.$ext → $mime');
  }),
  'markdown_table_generator': _s((i) {
    final t = _reqTrim(i, 'rows separated by commas, tabs or |');
    final delim = t.contains('\t')
        ? '\t'
        : t.contains('|') && !t.contains(',')
        ? '|'
        : ',';
    final rows = delim == '|'
        ? _lines(t)
              .where((l) => l.trim().isNotEmpty)
              .map(
                (l) => l
                    .trim()
                    .replaceAll(RegExp(r'^\||\|$'), '')
                    .split('|')
                    .map((c) => c.trim())
                    .toList(),
              )
              .toList()
        : _parseCsv(t, delim);
    if (rows.isEmpty) throw const ToolError('No rows found.');
    final cols = rows.map((r) => r.length).reduce(math.max);
    String cell(dynamic v) => '$v'.replaceAll('|', r'\|').trim();
    final b = StringBuffer()
      ..writeln(
        '| ${List.generate(cols, (c) => cell(c < rows[0].length ? rows[0][c] : '')).join(' | ')} |',
      )
      ..writeln('| ${List.filled(cols, '---').join(' | ')} |');
    for (final r in rows.skip(1)) {
      b.writeln(
        '| ${List.generate(cols, (c) => cell(c < r.length ? r[c] : '')).join(' | ')} |',
      );
    }
    return ToolResult(
      text: b.toString().trimRight(),
      note: 'First row used as the header.',
    );
  }),
  'jsonpath_tester': _s((i) {
    final pattern = i.field('pattern');
    if (pattern.isEmpty)
      throw const ToolError(
        'Type a JSONPath like \$.store.book[*].title in the pattern field.',
      );
    final root = _parseJson(i);
    final results = _jsonPath(root, pattern);
    if (results.isEmpty) throw const ToolError('No matches for that JSONPath.');
    return _big(
      '${results.length}',
      'matches',
      results
          .map((r) => r is Map || r is List ? _prettyJson(r) : '$r')
          .join('\n'),
    );
  }),
  'xpath_tester': _s(_xpathTool),
  'certificate_decoder': _s(_certTool),
  'env_file_editor': _s((i) {
    final entries = <String, String>{};
    final order = <String>[];
    var dupes = 0;
    for (final raw in _lines(i.text)) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final stripped = line.startsWith('export ') ? line.substring(7) : line;
      final eq = stripped.indexOf('=');
      if (eq < 0)
        throw ToolError(
          'Could not read this line: "$line". Expected KEY=value.',
        );
      final key = stripped.substring(0, eq).trim();
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(key)) {
        throw ToolError(
          '"$key" is not a valid variable name (letters, digits, underscore).',
        );
      }
      if (entries.containsKey(key)) dupes++;
      if (!order.contains(key)) order.add(key);
      var value = stripped.substring(eq + 1).trim();
      if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
        value = value
            .substring(1, value.length - 1)
            .replaceAllMapped(
              RegExp(r'\\(.)'),
              (m) => switch (m.group(1)) {
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                _ => m.group(1)!,
              },
            );
      } else if (value.length >= 2 &&
          value.startsWith("'") &&
          value.endsWith("'")) {
        value = value.substring(1, value.length - 1);
      } else {
        // Unquoted: a space then # starts a comment.
        final comment = value.indexOf(' #');
        if (comment >= 0) value = value.substring(0, comment).trimRight();
      }
      entries[key] = value;
    }
    final removeKey = i.field('remove_key');
    if (removeKey.isNotEmpty) {
      if (entries.remove(removeKey) == null) {
        throw ToolError('No variable named $removeKey to remove.');
      }
      order.remove(removeKey);
    }
    final setKey = i.field('set_key');
    if (setKey.isNotEmpty) {
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(setKey)) {
        throw ToolError('"$setKey" is not a valid variable name.');
      }
      if (!order.contains(setKey)) order.add(setKey);
      entries[setKey] = i.fields['set_value'] ?? '';
    }
    if (entries.isEmpty) {
      throw const ToolError(
        'Paste .env content, or set a variable to create one.',
      );
    }
    String quote(String v) {
      final needs =
          v.isEmpty || RegExp(r'[\s#"\x27$\\]').hasMatch(v) || v != v.trim();
      if (!needs) return v;
      final escaped = v
          .replaceAll(r'\', r'\\')
          .replaceAll('"', r'\"')
          .replaceAll(r'$', r'\$')
          .replaceAll('\n', r'\n')
          .replaceAll('\r', r'\r');
      return '"$escaped"';
    }

    final out = order.map((k) => '$k=${quote(entries[k]!)}').join('\n');
    final masked = order
        .map((k) {
          final v = entries[k]!;
          final secret = RegExp(
            r'KEY|SECRET|TOKEN|PASSWORD|PASS|AUTH',
            caseSensitive: false,
          ).hasMatch(k);
          return '$k=${secret && v.isNotEmpty ? '•••••• (${v.length} chars)' : quote(v)}';
        })
        .join('\n');
    return ToolResult(
      text: out,
      note:
          '${entries.length} variables${dupes > 0 ? ', $dupes duplicate(s) merged (last value wins)' : ''}.\nMasked preview:\n$masked',
    );
  }),
  'gitignore_generator': _s((i) {
    var wanted = i.choice.trim().toLowerCase();
    if (wanted.isEmpty && i.text.trim().isNotEmpty)
      wanted = i.text.trim().toLowerCase();
    if (wanted.isEmpty) wanted = 'flutter';
    final names = wanted
        .split(RegExp(r'[,\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final parts = <String>[];
    for (final name in names) {
      final tpl =
          _gitignoreTemplates[name] ??
          _gitignoreTemplates[name.replaceAll(' ', '')] ??
          _gitignoreTemplates.entries
              .where((e) => e.key.contains(name) || name.contains(e.key))
              .map((e) => e.value)
              .firstOrNull;
      if (tpl == null) {
        throw ToolError(
          'No template for "$name". Available: ${_gitignoreTemplates.keys.join(', ')}.',
        );
      }
      parts.add(tpl.trimRight());
    }
    return ToolResult(
      text: parts.join('\n\n'),
      note: 'Save as .gitignore in your project root. Combine several with commas, e.g. "flutter, macos, vs code".',
    );
  }),
};

// ------------------------------------------------------ Units & converters

/// unit -> factor to base unit. Keys are lowercase canonical names; aliases
/// resolved in [_unitKey].
const _unitTables = <String, Map<String, double>>{
  'length': {
    'mm': 0.001,
    'cm': 0.01,
    'm': 1,
    'km': 1000,
    'inch': 0.0254,
    'ft': 0.3048,
    'yd': 0.9144,
    'mi': 1609.344,
    'nmi': 1852,
    'um': 1e-6,
    'nm': 1e-9,
    'au': 1.495978707e11,
    'ly': 9.4607304725808e15,
  },
  'weight': {
    'mg': 1e-6,
    'g': 0.001,
    'kg': 1,
    't': 1000,
    'oz': 0.028349523125,
    'lb': 0.45359237,
    'st': 6.35029318,
    'ton_us': 907.18474,
    'ton_uk': 1016.0469088,
    'carat': 0.0002,
  },
  'area': {
    'mm2': 1e-6,
    'cm2': 1e-4,
    'm2': 1,
    'km2': 1e6,
    'ha': 10000,
    'acre': 4046.8564224,
    'in2': 0.00064516,
    'ft2': 0.09290304,
    'yd2': 0.83612736,
    'mi2': 2589988.110336,
  },
  'volume': {
    'ml': 0.001,
    'l': 1,
    'm3': 1000,
    'cm3': 0.001,
    'gal_us': 3.785411784,
    'gal_uk': 4.54609,
    'fl_oz': 0.0295735295625,
    'cup': 0.2365882365,
    'tbsp': 0.01478676478125,
    'tsp': 0.00492892159375,
    'pint': 0.473176473,
    'quart': 0.946352946,
    'barrel': 158.987294928,
  },
  'speed': {
    'm/s': 1,
    'km/h': 1000 / 3600,
    'mph': 0.44704,
    'knot': 1852 / 3600,
    'ft/s': 0.3048,
    'mach': 343,
  },
  'time': {
    'ms': 0.001,
    's': 1,
    'min': 60,
    'h': 3600,
    'day': 86400,
    'week': 604800,
    'month': 2629746,
    'year': 31556952,
  },
  'data': {
    'bit': 0.125,
    'byte': 1,
    'kb': 1000,
    'mb': 1e6,
    'gb': 1e9,
    'tb': 1e12,
    'pb': 1e15,
    'kib': 1024,
    'mib': 1048576,
    'gib': 1073741824,
    'tib': 1099511627776,
  },
  'pressure': {
    'pa': 1,
    'kpa': 1000,
    'mpa': 1e6,
    'bar': 100000,
    'atm': 101325,
    'psi': 6894.757293168,
    'mmhg': 133.322387415,
    'inhg': 3386.389,
  },
  'energy': {
    'j': 1,
    'kj': 1000,
    'cal': 4.184,
    'kcal': 4184,
    'wh': 3600,
    'kwh': 3600000,
    'btu': 1055.05585262,
    'ev': 1.602176634e-19,
  },
  'power': {
    'w': 1,
    'kw': 1000,
    'mw': 1e6,
    'hp': 745.6998715822702,
    'ps': 735.49875,
    'btu/h': 0.29307107017,
  },
  'angle': {
    'deg': 1,
    'rad': 57.29577951308232,
    'grad': 0.9,
    'arcmin': 1 / 60,
    'arcsec': 1 / 3600,
    'turn': 360,
  },
  'frequency': {
    'hz': 1,
    'khz': 1000,
    'mhz': 1e6,
    'ghz': 1e9,
    'rpm': 1 / 60,
    'rad/s': 0.15915494309189535,
  },
};

const _unitLabels = {
  'mm': 'mm',
  'cm': 'cm',
  'm': 'm',
  'km': 'km',
  'inch': 'inches',
  'ft': 'feet',
  'yd': 'yards',
  'mi': 'miles',
  'nmi': 'nautical miles',
  'um': 'µm',
  'nm': 'nm',
  'au': 'AU',
  'ly': 'light-years',
  'mg': 'mg',
  'g': 'g',
  'kg': 'kg',
  't': 'tonnes',
  'oz': 'ounces',
  'lb': 'pounds',
  'st': 'stone',
  'ton_us': 'US tons',
  'ton_uk': 'UK tons',
  'carat': 'carats',
  'mm2': 'mm²',
  'cm2': 'cm²',
  'm2': 'm²',
  'km2': 'km²',
  'ha': 'hectares',
  'acre': 'acres',
  'in2': 'in²',
  'ft2': 'ft²',
  'yd2': 'yd²',
  'mi2': 'mi²',
  'ml': 'ml',
  'l': 'liters',
  'm3': 'm³',
  'cm3': 'cm³',
  'gal_us': 'US gallons',
  'gal_uk': 'UK gallons',
  'fl_oz': 'fl oz',
  'cup': 'cups',
  'tbsp': 'tablespoons',
  'tsp': 'teaspoons',
  'pint': 'pints',
  'quart': 'quarts',
  'barrel': 'barrels (oil)',
  'm/s': 'm/s',
  'km/h': 'km/h',
  'mph': 'mph',
  'knot': 'knots',
  'ft/s': 'ft/s',
  'mach': 'Mach',
  'ms': 'ms',
  's': 'seconds',
  'min': 'minutes',
  'h': 'hours',
  'day': 'days',
  'week': 'weeks',
  'month': 'months',
  'year': 'years',
  'bit': 'bits',
  'byte': 'bytes',
  'kb': 'KB',
  'mb': 'MB',
  'gb': 'GB',
  'tb': 'TB',
  'pb': 'PB',
  'kib': 'KiB',
  'mib': 'MiB',
  'gib': 'GiB',
  'tib': 'TiB',
  'pa': 'Pa',
  'kpa': 'kPa',
  'mpa': 'MPa',
  'bar': 'bar',
  'atm': 'atm',
  'psi': 'psi',
  'mmhg': 'mmHg',
  'inhg': 'inHg',
  'j': 'J',
  'kj': 'kJ',
  'cal': 'cal',
  'kcal': 'kcal',
  'wh': 'Wh',
  'kwh': 'kWh',
  'btu': 'BTU',
  'ev': 'eV',
  'w': 'W',
  'kw': 'kW',
  'mw': 'MW',
  'hp': 'hp',
  'ps': 'PS',
  'btu/h': 'BTU/h',
  'deg': 'degrees',
  'rad': 'radians',
  'grad': 'gradians',
  'arcmin': 'arcminutes',
  'arcsec': 'arcseconds',
  'turn': 'turns',
  'hz': 'Hz',
  'khz': 'kHz',
  'mhz': 'MHz',
  'ghz': 'GHz',
  'rpm': 'rpm',
  'rad/s': 'rad/s',
};

const _unitAliases = {
  'millimeter': 'mm',
  'millimeters': 'mm',
  'millimetre': 'mm',
  'centimeter': 'cm',
  'centimeters': 'cm',
  'centimetre': 'cm',
  'meter': 'm',
  'meters': 'm',
  'metre': 'm',
  'metres': 'm',
  'kilometer': 'km',
  'kilometers': 'km',
  'kilometre': 'km',
  'inches': 'inch',
  'in': 'inch',
  'foot': 'ft',
  'feet': 'ft',
  'yard': 'yd',
  'yards': 'yd',
  'mile': 'mi',
  'miles': 'mi',
  'nautical mile': 'nmi',
  'nautical miles': 'nmi',
  'milligram': 'mg',
  'gram': 'g',
  'grams': 'g',
  'kilogram': 'kg',
  'kilograms': 'kg',
  'tonne': 't',
  'tonnes': 't',
  'metric ton': 't',
  'ounce': 'oz',
  'ounces': 'oz',
  'pound': 'lb',
  'pounds': 'lb',
  'lbs': 'lb',
  'stone': 'st',
  'us ton': 'ton_us',
  'uk ton': 'ton_uk',
  'carats': 'carat',
  'sq mm': 'mm2',
  'sq cm': 'cm2',
  'sq m': 'm2',
  'square meters': 'm2',
  'square metres': 'm2',
  'sq km': 'km2',
  'hectare': 'ha',
  'hectares': 'ha',
  'acres': 'acre',
  'sq inch': 'in2',
  'sq inches': 'in2',
  'sq ft': 'ft2',
  'square feet': 'ft2',
  'sq yd': 'yd2',
  'sq mi': 'mi2',
  'square miles': 'mi2',
  'milliliter': 'ml',
  'milliliters': 'ml',
  'millilitre': 'ml',
  'liter': 'l',
  'liters': 'l',
  'litre': 'l',
  'litres': 'l',
  'cubic meters': 'm3',
  'gallon': 'gal_us',
  'gallons': 'gal_us',
  'us gallon': 'gal_us',
  'uk gallon': 'gal_uk',
  'imperial gallon': 'gal_uk',
  'fluid ounce': 'fl_oz',
  'fluid ounces': 'fl_oz',
  'floz': 'fl_oz',
  'cups': 'cup',
  'tablespoon': 'tbsp',
  'tablespoons': 'tbsp',
  'teaspoon': 'tsp',
  'teaspoons': 'tsp',
  'pints': 'pint',
  'quarts': 'quart',
  'kmh': 'km/h',
  'kph': 'km/h',
  'knots': 'knot',
  'kn': 'knot',
  'millisecond': 'ms',
  'milliseconds': 'ms',
  'second': 's',
  'seconds': 's',
  'sec': 's',
  'minute': 'min',
  'minutes': 'min',
  'hour': 'h',
  'hours': 'h',
  'hr': 'h',
  'days': 'day',
  'weeks': 'week',
  'months': 'month',
  'years': 'year',
  'bits': 'bit',
  'bytes': 'byte',
  'kilobyte': 'kb',
  'megabyte': 'mb',
  'gigabyte': 'gb',
  'terabyte': 'tb',
  'kibibyte': 'kib',
  'mebibyte': 'mib',
  'gibibyte': 'gib',
  'pascal': 'pa',
  'kilopascal': 'kpa',
  'atmosphere': 'atm',
  'joule': 'j',
  'joules': 'j',
  'kilojoule': 'kj',
  'calorie': 'cal',
  'calories': 'cal',
  'kilocalorie': 'kcal',
  'watt': 'w',
  'watts': 'w',
  'kilowatt': 'kw',
  'megawatt': 'mw',
  'horsepower': 'hp',
  'degree': 'deg',
  'degrees': 'deg',
  '°': 'deg',
  'radian': 'rad',
  'radians': 'rad',
  'hertz': 'hz',
};

String? _unitKey(String raw, Map<String, double> table) {
  var k = raw.trim().toLowerCase().replaceAll('²', '2').replaceAll('³', '3');
  if (table.containsKey(k)) return k;
  final alias = _unitAliases[k];
  if (alias != null && table.containsKey(alias)) return alias;
  // Label match, e.g. "US gallons".
  for (final e in _unitLabels.entries) {
    if (e.value.toLowerCase() == k && table.containsKey(e.key)) return e.key;
  }
  return null;
}

ToolResult _convertGeneric(
  ToolInput i,
  String kind,
  String defFrom,
  String defTo, {
  String? note,
}) {
  final table = _unitTables[kind]!;
  final value = _num(i, 'value', textOk: true);
  final fromRaw = i.field('from').isEmpty ? defFrom : i.field('from');
  final toRaw = i.field('to').isEmpty ? defTo : i.field('to');
  final from = _unitKey(fromRaw, table);
  final to = _unitKey(toRaw, table);
  if (from == null) {
    throw ToolError(
      'Unknown unit "$fromRaw". Try: ${table.keys.map((k) => _unitLabels[k] ?? k).join(', ')}.',
    );
  }
  if (to == null) {
    throw ToolError(
      'Unknown unit "$toRaw". Try: ${table.keys.map((k) => _unitLabels[k] ?? k).join(', ')}.',
    );
  }
  final result = value * table[from]! / table[to]!;
  final others = table.keys
      .where((k) => k != to)
      .map(
        (k) =>
            '${_fmt(value * table[from]! / table[k]!)} ${_unitLabels[k] ?? k}',
      )
      .join('\n');
  return _big(
    '${_fmt(result)} ${_unitLabels[to] ?? to}',
    '${_fmt(value)} ${_unitLabels[from] ?? from} =',
    '${_fmt(value)} ${_unitLabels[from] ?? from} = ${_fmt(result)} ${_unitLabels[to] ?? to}\n\nAlso:\n$others',
    note,
  );
}

ToolHandler _genericUnit(
  String kind,
  String defFrom,
  String defTo, {
  String? note,
}) => _s((i) => _convertGeneric(i, kind, defFrom, defTo, note: note));

/// Specific pair tool: value field (or text), choice with 'swap'/'reverse'
/// or a reversed label flips direction.
ToolHandler _pair(
  String fromLabel,
  String toLabel,
  double Function(double) fwd,
  double Function(double) rev, {
  String? note,
}) {
  return _s((i) {
    final value = _num(i, 'value', textOk: true);
    final choice = i.choice.toLowerCase();
    bool labelStarts(String text, String label) {
      final first = label.toLowerCase().split(' ').first;
      final stem = first.length > 4 ? first.substring(0, 4) : first;
      return text.startsWith(stem) || first.startsWith(text.split(' ').first);
    }

    final arrowLeft = choice.contains('→')
        ? choice.split('→').first.trim()
        : '';
    final swapped =
        choice.contains('swap') ||
        choice.contains('reverse') ||
        i.field('swap').toLowerCase() == 'true' ||
        (arrowLeft.isNotEmpty &&
            labelStarts(arrowLeft, toLabel) &&
            !labelStarts(arrowLeft, fromLabel));
    final result = swapped ? rev(value) : fwd(value);
    final a = swapped ? toLabel : fromLabel;
    final b = swapped ? fromLabel : toLabel;
    return _big(
      '${_fmt(result)} $b',
      '${_fmt(value)} $a =',
      '${_fmt(value)} $a = ${_fmt(result)} $b',
      note,
    );
  });
}

ToolHandler _factorPair(
  String fromLabel,
  String toLabel,
  double factor, {
  String? note,
}) =>
    _pair(fromLabel, toLabel, (v) => v * factor, (v) => v / factor, note: note);

double _tempToC(double v, String unit) => switch (unit) {
  'c' => v,
  'f' => (v - 32) * 5 / 9,
  'k' => v - 273.15,
  'r' => v * 5 / 9 - 273.15,
  _ => throw ToolError('Unknown temperature unit "$unit". Use C, F, K or R.'),
};

double _tempFromC(double c, String unit) => switch (unit) {
  'c' => c,
  'f' => c * 9 / 5 + 32,
  'k' => c + 273.15,
  'r' => (c + 273.15) * 9 / 5,
  _ => throw ToolError('Unknown temperature unit "$unit". Use C, F, K or R.'),
};

String _tempUnit(String raw, String def) {
  final k = raw.trim().toLowerCase();
  if (k.isEmpty) return def;
  if (k.startsWith('c')) return 'c';
  if (k.startsWith('f')) return 'f';
  if (k.startsWith('k')) return 'k';
  if (k.startsWith('r')) return 'r';
  throw ToolError(
    'Unknown temperature unit "$raw". Use Celsius, Fahrenheit, Kelvin or Rankine.',
  );
}

const _tempLabels = {'c': '°C', 'f': '°F', 'k': 'K', 'r': '°R'};

// Shoe sizes: [eu, us_men, us_women, uk, foot_cm]
const _shoeTable = [
  [35.0, 3.5, 5.0, 2.5, 21.6],
  [36.0, 4.0, 5.5, 3.5, 22.5],
  [37.0, 5.0, 6.5, 4.5, 23.3],
  [38.0, 5.5, 7.5, 5.0, 24.1],
  [39.0, 6.5, 8.5, 6.0, 24.5],
  [40.0, 7.5, 9.0, 6.5, 25.4],
  [41.0, 8.0, 10.0, 7.5, 25.7],
  [42.0, 8.5, 10.5, 8.0, 26.5],
  [43.0, 9.5, 11.5, 9.0, 27.0],
  [44.0, 10.0, 12.0, 9.5, 27.9],
  [45.0, 11.0, 13.0, 10.5, 28.3],
  [46.0, 12.0, 14.0, 11.5, 29.2],
  [47.0, 12.5, 14.5, 12.0, 29.6],
  [48.0, 13.5, 15.5, 13.0, 30.5],
  [49.0, 14.0, 16.0, 13.5, 31.3],
  [50.0, 15.0, 17.0, 14.5, 32.1],
];
const _shoeSystems = ['eu', 'us_men', 'us_women', 'uk', 'cm'];
const _shoeLabels = {
  'eu': 'EU',
  'us_men': 'US men',
  'us_women': 'US women',
  'uk': 'UK',
  'cm': 'foot cm',
};

String _shoeSystem(String raw, String def) {
  final k = raw.trim().toLowerCase().replaceAll(' ', '_');
  if (k.isEmpty) return def;
  if (k == 'us' || k == 'us_mens' || k == 'men') return 'us_men';
  if (k == 'us_womens' || k == 'women' || k == 'womens') return 'us_women';
  if (_shoeSystems.contains(k)) return k;
  throw ToolError(
    'Unknown shoe system "$raw". Use eu, us_men, us_women, uk or cm.',
  );
}

double _shoeConvert(double value, String from, String to) {
  final fi = _shoeSystems.indexOf(from);
  final ti = _shoeSystems.indexOf(to);
  // Interpolate on the from-column.
  if (value <= _shoeTable.first[fi]) {
    final a = _shoeTable[0], b = _shoeTable[1];
    final slope = (b[ti] - a[ti]) / (b[fi] - a[fi]);
    return a[ti] + (value - a[fi]) * slope;
  }
  for (var k = 0; k + 1 < _shoeTable.length; k++) {
    final a = _shoeTable[k], b = _shoeTable[k + 1];
    if (value >= a[fi] && value <= b[fi]) {
      if (b[fi] == a[fi]) return a[ti];
      final t = (value - a[fi]) / (b[fi] - a[fi]);
      return a[ti] + t * (b[ti] - a[ti]);
    }
  }
  final a = _shoeTable[_shoeTable.length - 2], b = _shoeTable.last;
  final slope = (b[ti] - a[ti]) / (b[fi] - a[fi]);
  return b[ti] + (value - b[fi]) * slope;
}

const _paperSizes = {
  'a0': [841.0, 1189.0],
  'a1': [594.0, 841.0],
  'a2': [420.0, 594.0],
  'a3': [297.0, 420.0],
  'a4': [210.0, 297.0],
  'a5': [148.0, 210.0],
  'a6': [105.0, 148.0],
  'a7': [74.0, 105.0],
  'b4': [250.0, 353.0],
  'b5': [176.0, 250.0],
  'letter': [215.9, 279.4],
  'legal': [215.9, 355.6],
  'tabloid': [279.4, 431.8],
  'ledger': [431.8, 279.4],
  'executive': [184.2, 266.7],
  'statement': [139.7, 215.9],
  'index card': [76.2, 127.0],
  'photo 4x6': [101.6, 152.4],
  'photo 5x7': [127.0, 177.8],
  'photo 8x10': [203.2, 254.0],
};

Map<String, ToolHandler> _unitHandlers() => {
  'length_converter': _genericUnit('length', 'm', 'ft'),
  'weight_converter': _genericUnit('weight', 'kg', 'lb'),
  'temperature_converter': _s((i) {
    final value = _num(i, 'value', textOk: true);
    final from = _tempUnit(i.field('from'), 'c');
    final to = _tempUnit(i.field('to'), 'f');
    final c = _tempToC(value, from);
    final result = _tempFromC(c, to);
    final all = _tempLabels.entries
        .map((e) => '${_fmt(_tempFromC(c, e.key))} ${e.value}')
        .join('\n');
    return _big(
      '${_fmt(result)} ${_tempLabels[to]}',
      '${_fmt(value)} ${_tempLabels[from]} =',
      all,
    );
  }),
  'area_converter': _genericUnit('area', 'm2', 'ft2'),
  'volume_converter': _genericUnit('volume', 'l', 'gal_us'),
  'speed_converter': _genericUnit('speed', 'km/h', 'mph'),
  'time_converter': _genericUnit(
    'time',
    'h',
    'min',
    note: 'A month counts as 30.44 days and a year as 365.25 days.',
  ),
  'data_size_converter': _genericUnit(
    'data',
    'mb',
    'gb',
    note: 'KB/MB/GB are decimal (1000-based); KiB/MiB/GiB are binary (1024-based).',
  ),
  'pressure_converter': _genericUnit('pressure', 'bar', 'psi'),
  'energy_converter': _genericUnit('energy', 'kwh', 'btu'),
  'power_converter': _genericUnit('power', 'kw', 'hp'),
  'angle_converter': _genericUnit('angle', 'deg', 'rad'),
  'frequency_converter': _genericUnit('frequency', 'hz', 'rpm'),
  'fuel_economy_converter': _s((i) {
    final value = _num(i, 'value', textOk: true);
    if (value == 0)
      throw const ToolError('Value cannot be zero for fuel economy.');
    String norm(String raw, String def) {
      final k = raw.trim().toLowerCase().replaceAll(' ', '');
      if (k.isEmpty) return def;
      if (k.contains('l/100') || k.contains('l100')) return 'l100';
      if (k.contains('km/l') || k.contains('kml')) return 'kml';
      if (k.contains('uk') || k.contains('imperial')) return 'mpg_uk';
      if (k.contains('mpg')) return 'mpg_us';
      throw ToolError('Unknown unit "$raw". Use mpg, mpg_uk, L/100km or km/L.');
    }

    final from = norm(i.field('from'), 'mpg_us');
    final to = norm(i.field('to'), 'l100');
    // Base: L/100km.
    double toBase(double v, String u) => switch (u) {
      'l100' => v,
      'kml' => 100 / v,
      'mpg_us' => 235.214583 / v,
      _ => 282.480936 / v, // mpg_uk
    };
    double fromBase(double base, String u) => switch (u) {
      'l100' => base,
      'kml' => 100 / base,
      'mpg_us' => 235.214583 / base,
      _ => 282.480936 / base,
    };
    const labels = {
      'mpg_us': 'MPG (US)',
      'mpg_uk': 'MPG (UK)',
      'l100': 'L/100km',
      'kml': 'km/L',
    };
    final base = toBase(value, from);
    final result = fromBase(base, to);
    return _big(
      '${_fmt(result)} ${labels[to]}',
      '${_fmt(value)} ${labels[from]} =',
      labels.entries
          .map((e) => '${_fmt(fromBase(base, e.key))} ${e.value}')
          .join('\n'),
    );
  }),
  'cooking_converter': _s((i) {
    final value = _num(i, 'value', textOk: true);
    const densityPerCup = {
      'water': 236.6,
      'milk': 245.0,
      'flour': 125.0,
      'sugar': 200.0,
      'brown sugar': 220.0,
      'butter': 227.0,
      'rice': 185.0,
      'honey': 340.0,
      'cocoa': 100.0,
      'oats': 90.0,
      'oil': 218.0,
    };
    var ingredient = i.field('ingredient').toLowerCase();
    const ingredientAliases = {
      'all-purpose flour': 'flour',
      'plain flour': 'flour',
      'granulated sugar': 'sugar',
      'caster sugar': 'sugar',
      'rolled oats': 'oats',
      'cocoa powder': 'cocoa',
      'olive oil': 'oil',
      'vegetable oil': 'oil',
      'long grain rice': 'rice',
      'basmati rice': 'rice',
    };
    ingredient = ingredientAliases[ingredient] ?? ingredient;
    if (ingredient.isNotEmpty && !densityPerCup.containsKey(ingredient)) {
      throw ToolError(
        'Unknown ingredient "$ingredient" — I do not know its density, so I will not guess with water. Known: ${densityPerCup.keys.join(', ')}.',
      );
    }
    final gramsPerCup = densityPerCup[ingredient] ?? 236.6;
    // Base: ml. 'g' converts through the ingredient density.
    final table = Map<String, double>.of(_unitTables['volume']!);
    table['g'] = 236.5882365 / gramsPerCup / 1000; // liters per gram
    table['oz_weight'] = table['g']! * 28.349523125;
    String key(String raw, String def) {
      var k = raw.trim().toLowerCase();
      if (k.isEmpty) return def;
      if (k == 'grams' || k == 'gram' || k == 'g') return 'g';
      if (k == 'oz' || k == 'ounces') return 'oz_weight';
      final found = _unitKey(k, table);
      if (found == null) {
        throw ToolError(
          'Unknown cooking unit "$raw". Try cup, tbsp, tsp, ml, l, fl oz, g, oz.',
        );
      }
      return found;
    }

    final from = key(i.field('from'), 'cup');
    final to = key(i.field('to'), 'ml');
    final result = value * table[from]! / table[to]!;
    String label(String k) => k == 'g'
        ? 'grams${ingredient.isNotEmpty ? ' of $ingredient' : ''}'
        : k == 'oz_weight'
        ? 'ounces (weight)'
        : _unitLabels[k] ?? k;
    return _big(
      '${_fmt(result)} ${label(to)}',
      '${_fmt(value)} ${label(from)} =',
      '${_fmt(value)} ${label(from)} = ${_fmt(result)} ${label(to)}',
      (from == 'g' || to == 'g' || from == 'oz_weight' || to == 'oz_weight')
          ? 'Weight uses ${ingredient.isEmpty ? 'water' : ingredient} density (${_fmt(gramsPerCup, 0)} g per cup). Set the ingredient field for flour, sugar, butter, rice, honey, cocoa, oats, oil or milk.'
          : null,
    );
  }),
  'shoe_size_converter': _s((i) {
    final value = _num(i, 'value', textOk: true);
    final reversed = i.choice.toLowerCase().startsWith('us');
    final from = _shoeSystem(i.field('from'), reversed ? 'us_men' : 'eu');
    final to = _shoeSystem(i.field('to'), reversed ? 'eu' : 'us_men');
    final result = _shoeConvert(value, from, to);
    final all = _shoeSystems
        .map(
          (s) => '${_shoeLabels[s]}: ${_fmt(_shoeConvert(value, from, s), 1)}',
        )
        .join('\n');
    return _big(
      '${_shoeLabels[to]} ${_fmt(result, 1)}',
      '${_shoeLabels[from]} ${_fmt(value, 1)} =',
      all,
      'Sizes vary a little by brand; foot length in cm is the reliable measure.',
    );
  }),
  'cm_to_inch': _factorPair('cm', 'inches', 1 / 2.54),
  'meter_to_feet': _factorPair('meters', 'feet', 1 / 0.3048),
  'km_to_miles': _factorPair('km', 'miles', 1 / 1.609344),
  'kg_to_pounds': _factorPair('kg', 'pounds', 1 / 0.45359237),
  'grams_to_ounces': _factorPair('grams', 'ounces', 1 / 28.349523125),
  'liters_to_gallons': _factorPair(
    'liters',
    'US gallons',
    1 / 3.785411784,
    note: 'US gallons. UK gallons are bigger (4.546 L).',
  ),
  'ml_to_fluid_ounces': _factorPair('ml', 'fl oz', 1 / 29.5735295625),
  'celsius_to_fahrenheit': _pair(
    '°C',
    '°F',
    (v) => v * 9 / 5 + 32,
    (v) => (v - 32) * 5 / 9,
  ),
  'celsius_to_kelvin': _pair('°C', 'K', (v) => v + 273.15, (v) => v - 273.15),
  'hectares_to_acres': _factorPair('hectares', 'acres', 2.471053814671653),
  'sq_meters_to_sq_feet': _factorPair('m²', 'ft²', 1 / 0.09290304),
  'km_h_to_mph': _factorPair('km/h', 'mph', 0.621371192237334),
  'knots_to_km_h': _factorPair('knots', 'km/h', 1.852),
  'mb_to_gb': _factorPair(
    'MB',
    'GB',
    0.001,
    note: 'Decimal MB/GB (1000-based). In binary, 1024 MiB = 1 GiB.',
  ),
  'mbps_to_mb_s': _factorPair(
    'Mbps',
    'MB/s',
    1 / 8,
    note: '8 megabits = 1 megabyte, before network overhead.',
  ),
  'inch_to_mm': _factorPair('inches', 'mm', 25.4),
  'yards_to_meters': _factorPair('yards', 'meters', 0.9144),
  'stone_to_kg': _factorPair('stone', 'kg', 6.35029318),
  'tons_to_kg': _factorPair(
    'US tons',
    'kg',
    907.18474,
    note: 'US short tons. A metric tonne is 1000 kg; a UK long ton is 1016 kg.',
  ),
  'cups_to_ml': _factorPair('cups', 'ml', 236.5882365),
  'tablespoons_to_ml': _factorPair('tablespoons', 'ml', 14.78676478125),
  'teaspoons_to_ml': _factorPair('teaspoons', 'ml', 4.92892159375),
  'psi_to_bar': _factorPair('psi', 'bar', 0.06894757293168),
  'hp_to_kw': _factorPair('hp', 'kW', 0.7456998715822702),
  'btu_to_kwh': _factorPair('BTU', 'kWh', 1055.05585262 / 3600000),
  'radians_to_degrees': _factorPair('radians', 'degrees', 57.29577951308232),
  'hz_to_rpm': _factorPair('Hz', 'rpm', 60),
  'mpg_to_l_100km': _pair(
    'MPG (US)',
    'L/100km',
    (v) {
      if (v == 0) throw const ToolError('MPG cannot be zero.');
      return 235.214583 / v;
    },
    (v) {
      if (v == 0) throw const ToolError('L/100km cannot be zero.');
      return 235.214583 / v;
    },
    note: 'US gallons. For UK MPG multiply the result by 1.2.',
  ),
  'eu_to_us_shoe_size': _s((i) {
    final value = _num(i, 'value', textOk: true);
    final swapped =
        i.choice.toLowerCase().contains('swap') ||
        i.choice.toLowerCase().contains('reverse') ||
        i.choice.toLowerCase().startsWith('us');
    final from = swapped ? 'us_men' : 'eu';
    final to = swapped ? 'eu' : 'us_men';
    final result = _shoeConvert(value, from, to);
    return _big(
      '${_shoeLabels[to]} ${_fmt(result, 1)}',
      '${_shoeLabels[from]} ${_fmt(value, 1)} =',
      'EU ${_fmt(_shoeConvert(value, from, 'eu'), 1)} · US men ${_fmt(_shoeConvert(value, from, 'us_men'), 1)} · US women ${_fmt(_shoeConvert(value, from, 'us_women'), 1)} · UK ${_fmt(_shoeConvert(value, from, 'uk'), 1)} · foot ${_fmt(_shoeConvert(value, from, 'cm'), 1)} cm',
      'Sizes vary a little by brand.',
    );
  }),
  'ring_size_converter': _s((i) {
    String system(String raw, String def) {
      final k = raw.trim().toLowerCase();
      if (k.isEmpty) return def;
      if (['us', 'eu', 'uk', 'jp', 'mm', 'diameter'].contains(k)) {
        return k == 'diameter' ? 'mm' : k;
      }
      throw ToolError(
        'Unknown ring system "$raw". Use us, eu, uk, jp or mm (inner diameter).',
      );
    }

    final from = system(i.field('from'), 'us');
    final to = system(i.field('to'), 'eu');
    const ukLetters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    // Base: inner diameter in mm.
    double toDiameter(double v, String sys) => switch (sys) {
      'us' => 11.63 + 0.812 * v,
      'eu' => v / math.pi, // EU size = circumference in mm
      'jp' => 12.53 + 0.33 * v,
      'mm' => v,
      _ => throw const ToolError(
        'UK ring sizes are letters (A-Z). Type the letter as the value, e.g. N.',
      ),
    };
    double fromDiameter(double d, String sys) => switch (sys) {
      'us' => (d - 11.63) / 0.812,
      'eu' => d * math.pi,
      'jp' => (d - 12.53) / 0.33,
      'mm' => d,
      _ => 0,
    };
    double diameter;
    if (from == 'uk') {
      final letter = i.field('value').isNotEmpty
          ? i.field('value').toUpperCase()
          : i.text.trim().toUpperCase();
      final pos = ukLetters.indexOf(letter);
      if (letter.length != 1 || pos < 0) {
        throw const ToolError('UK ring size is a letter A-Z, e.g. N.');
      }
      diameter = 12.04 + 0.406 * pos; // A ≈ 12.04mm, +0.406mm per letter
    } else {
      diameter = toDiameter(_num(i, 'value', textOk: true), from);
    }
    if (diameter < 10 || diameter > 30) {
      throw const ToolError(
        'That size looks off — ring inner diameter is usually 14-22 mm.',
      );
    }
    String ukFor(double d) {
      final pos = ((d - 12.04) / 0.406).round().clamp(0, 25);
      return ukLetters[pos];
    }

    final resultText = to == 'uk'
        ? 'UK ${ukFor(diameter)}'
        : '${to.toUpperCase()} ${_fmt(fromDiameter(diameter, to), 1)}';
    return _big(
      resultText,
      'ring size',
      'US ${_fmt(fromDiameter(diameter, 'us'), 1)}\nEU ${_fmt(fromDiameter(diameter, 'eu'), 1)} (circumference mm)\nUK ${ukFor(diameter)}\nJP ${_fmt(fromDiameter(diameter, 'jp'), 0)}\nInner diameter: ${_fmt(diameter, 2)} mm\nCircumference: ${_fmt(diameter * math.pi, 1)} mm',
      'Jewellers vary slightly; diameter in mm is the safest measure.',
    );
  }),
  'paper_size_converter': _s((i) {
    var from = i.field('from').toLowerCase();
    if (from.isEmpty) from = i.text.trim().toLowerCase();
    if (from.isEmpty) from = 'a4';
    final dims = _paperSizes[from];
    if (dims == null) {
      throw ToolError(
        'Unknown paper size "$from". Try: ${_paperSizes.keys.join(', ')}.',
      );
    }
    final to = i.field('to').toLowerCase();
    String describe(String name, List<double> d) =>
        '${name.toUpperCase()}: ${_fmt(d[0], 1)} × ${_fmt(d[1], 1)} mm '
        '(${_fmt(d[0] / 25.4, 2)} × ${_fmt(d[1] / 25.4, 2)} in), '
        'area ${_fmt(d[0] * d[1] / 1000000, 4)} m², ratio 1:${_fmt(d[1] / d[0], 3)}';
    var text = describe(from, dims);
    if (to.isNotEmpty) {
      final other = _paperSizes[to];
      if (other == null) {
        throw ToolError(
          'Unknown paper size "$to". Try: ${_paperSizes.keys.join(', ')}.',
        );
      }
      final scaleW = other[0] / dims[0] * 100;
      final scaleH = other[1] / dims[1] * 100;
      text +=
          '\n${describe(to, other)}\n'
          'Print scale ${from.toUpperCase()} → ${to.toUpperCase()}: ${_fmt(math.min(scaleW, scaleH), 1)}% to fit '
          '(width ${_fmt(scaleW, 1)}%, height ${_fmt(scaleH, 1)}%)';
    }
    return _big(
      '${_fmt(dims[0], 0)}×${_fmt(dims[1], 0)} mm',
      from.toUpperCase(),
      text,
    );
  }),
  'screen_size_ppi_converter': _s((i) => _ppiTool(i)),
};

/// Simplified ratio for possibly-fractional dimensions (1.5 x 1 -> 3:2),
/// via continued fractions with a bounded denominator.
String _ratioStr(double w, double h) {
  final ratio = w / h;
  var x = ratio;
  var h1 = 1, h2 = 0, k1 = 0, k2 = 1;
  for (var iter = 0; iter < 20; iter++) {
    final a = x.floor();
    final hh = a * h1 + h2;
    final kk = a * k1 + k2;
    if (kk > 1000 || hh > 100000) break;
    h2 = h1;
    h1 = hh;
    k2 = k1;
    k1 = kk;
    final frac = x - a;
    if (frac < 1e-9) break;
    x = 1 / frac;
  }
  if (k1 == 0) return '${_fmt(ratio, 3)}:1';
  return '$h1:$k1';
}

ToolResult _ppiTool(ToolInput i) {
  final diagonal = _num(i, 'diagonal');
  final w = _num(i, 'width');
  final h = _num(i, 'height');
  if (diagonal <= 0 || w <= 0 || h <= 0) {
    throw const ToolError('Diagonal and resolution must be above zero.');
  }
  final diagPx = math.sqrt(w * w + h * h);
  final ppi = diagPx / diagonal;
  final widthIn = diagonal * w / diagPx;
  final heightIn = diagonal * h / diagPx;
  return _big(
    '${_fmt(ppi, 0)} PPI',
    '${_fmt(diagonal, 1)}" ${_fmt(w, 0)}×${_fmt(h, 0)}',
    'Pixel density: ${_fmt(ppi, 1)} PPI\nDot pitch: ${_fmt(25.4 / ppi, 3)} mm\nScreen size: ${_fmt(widthIn, 2)} × ${_fmt(heightIn, 2)} inches (${_fmt(widthIn * 2.54, 1)} × ${_fmt(heightIn * 2.54, 1)} cm)\nAspect ratio: ${_ratioStr(w, h)} (${_fmt(w / h, 3)})\nTotal pixels: ${_fmt(w * h / 1e6, 2)} megapixels',
  );
}

int _gcd(int a, int b) {
  a = a.abs();
  b = b.abs();
  while (b != 0) {
    final t = a % b;
    a = b;
    b = t;
  }
  return a == 0 ? 1 : a;
}

// ------------------------------------------------------- Color & design

class _Rgb {
  final int r, g, b;
  final int a; // alpha 0-255
  const _Rgb(this.r, this.g, this.b, [this.a = 255]);
  String get hex =>
      '#${[r, g, b, if (a < 255) a].map((v) => v.clamp(0, 255).toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';
  (double, double, double) get hsl {
    final rn = r / 255, gn = g / 255, bn = b / 255;
    final max = math.max(rn, math.max(gn, bn));
    final min = math.min(rn, math.min(gn, bn));
    final l = (max + min) / 2;
    if (max == min) return (0, 0, l * 100);
    final d = max - min;
    final s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    double h;
    if (max == rn) {
      h = (gn - bn) / d + (gn < bn ? 6 : 0);
    } else if (max == gn) {
      h = (bn - rn) / d + 2;
    } else {
      h = (rn - gn) / d + 4;
    }
    return (h * 60, s * 100, l * 100);
  }

  (double, double, double, double) get cmyk {
    final rn = r / 255, gn = g / 255, bn = b / 255;
    final k = 1 - math.max(rn, math.max(gn, bn));
    if (k >= 1) return (0, 0, 0, 100);
    return (
      (1 - rn - k) / (1 - k) * 100,
      (1 - gn - k) / (1 - k) * 100,
      (1 - bn - k) / (1 - k) * 100,
      k * 100,
    );
  }

  double get luminance {
    double lin(int v) {
      final s = v / 255;
      return s <= 0.03928
          ? s / 12.92
          : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  }

  _Rgb mix(_Rgb other, double t) => _Rgb(
    (r + (other.r - r) * t).round(),
    (g + (other.g - g) * t).round(),
    (b + (other.b - b) * t).round(),
    (a + (other.a - a) * t).round(),
  );

  String describe() {
    final (h, s, l) = hsl;
    final (c, m, y, k) = cmyk;
    return 'HEX: $hex\nRGB: ${a < 255 ? 'rgba($r, $g, $b, ${_fmt(a / 255, 2)})' : 'rgb($r, $g, $b)'}${a < 255 ? '\nAlpha: ${_fmt(a / 255 * 100, 0)}%' : ''}\nHSL: hsl(${_fmt(h, 0)}, ${_fmt(s, 0)}%, ${_fmt(l, 0)}%)\nCMYK: cmyk(${_fmt(c, 0)}%, ${_fmt(m, 0)}%, ${_fmt(y, 0)}%, ${_fmt(k, 0)}%)';
  }
}

_Rgb _hslToRgb(double h, double s, double l) {
  h = ((h % 360) + 360) % 360;
  s = s.clamp(0, 100) / 100;
  l = l.clamp(0, 100) / 100;
  final c = (1 - (2 * l - 1).abs()) * s;
  final x = c * (1 - ((h / 60) % 2 - 1).abs());
  final m = l - c / 2;
  final (rn, gn, bn) = switch (h) {
    < 60 => (c, x, 0.0),
    < 120 => (x, c, 0.0),
    < 180 => (0.0, c, x),
    < 240 => (0.0, x, c),
    < 300 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  return _Rgb(
    ((rn + m) * 255).round(),
    ((gn + m) * 255).round(),
    ((bn + m) * 255).round(),
  );
}

const _namedColors = {
  'black': _Rgb(0, 0, 0),
  'white': _Rgb(255, 255, 255),
  'red': _Rgb(255, 0, 0),
  'green': _Rgb(0, 128, 0),
  'blue': _Rgb(0, 0, 255),
  'yellow': _Rgb(255, 255, 0),
  'orange': _Rgb(255, 165, 0),
  'purple': _Rgb(128, 0, 128),
  'pink': _Rgb(255, 192, 203),
  'brown': _Rgb(165, 42, 42),
  'gray': _Rgb(128, 128, 128),
  'grey': _Rgb(128, 128, 128),
  'cyan': _Rgb(0, 255, 255),
  'magenta': _Rgb(255, 0, 255),
  'lime': _Rgb(0, 255, 0),
  'navy': _Rgb(0, 0, 128),
  'teal': _Rgb(0, 128, 128),
  'olive': _Rgb(128, 128, 0),
  'maroon': _Rgb(128, 0, 0),
  'gold': _Rgb(255, 215, 0),
  'silver': _Rgb(192, 192, 192),
  'coral': _Rgb(255, 127, 80),
  'salmon': _Rgb(250, 128, 114),
  'khaki': _Rgb(240, 230, 140),
  'beige': _Rgb(245, 245, 220),
  'ivory': _Rgb(255, 255, 240),
  'turquoise': _Rgb(64, 224, 208),
  'violet': _Rgb(238, 130, 238),
  'indigo': _Rgb(75, 0, 130),
  'crimson': _Rgb(220, 20, 60),
  'amber': _Rgb(255, 191, 0),
  'ember': _Rgb(245, 165, 36),
  'charcoal': _Rgb(54, 69, 79),
  'lavender': _Rgb(230, 230, 250),
  'mint': _Rgb(189, 252, 201),
  'peach': _Rgb(255, 218, 185),
  'sky': _Rgb(135, 206, 235),
  'rose': _Rgb(255, 0, 127),
  'slate': _Rgb(112, 128, 144),
};

_Rgb _parseColor(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.isEmpty)
    throw const ToolError(
      'Type a color like #F5A524, rgb(245,165,36) or a name like teal.',
    );
  final named = _namedColors[s];
  if (named != null) return named;
  final hex = RegExp(r'^#?([0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$')
      .firstMatch(s);
  if (hex != null) {
    var h = hex.group(1)!;
    if (h.length == 3 || h.length == 4) {
      h = h.split('').map((c) => '$c$c').join();
    }
    int part(int at) => int.parse(h.substring(at, at + 2), radix: 16);
    return _Rgb(part(0), part(2), part(4), h.length == 8 ? part(6) : 255);
  }
  int alphaOf(String? raw) {
    if (raw == null || raw.isEmpty) return 255;
    final v = double.tryParse(raw.replaceAll('%', ''));
    if (v == null || !v.isFinite) {
      throw const ToolError('Alpha must be 0-1 or a percentage.');
    }
    final frac = raw.contains('%') ? v / 100 : (v > 1 ? v / 255 : v);
    if (frac < 0 || frac > 1) {
      throw const ToolError('Alpha must be between 0 and 1 (or 0%-100%).');
    }
    return (frac * 255).round();
  }

  final rgb = RegExp(
    r'^(?:rgba?\(?)?\s*(\d{1,3}%?)[,\s/]+(\d{1,3}%?)[,\s/]+(\d{1,3}%?)(?:[,\s/]+([\d.]+%?))?\)?$',
  ).firstMatch(s);
  if (rgb != null) {
    int channel(String raw) {
      if (raw.endsWith('%')) {
        final pct = int.parse(raw.substring(0, raw.length - 1));
        if (pct > 100) throw const ToolError('RGB percentages must be 0-100%.');
        return (pct * 255 / 100).round();
      }
      final v = int.parse(raw);
      if (v > 255) throw const ToolError('RGB values must be 0-255.');
      return v;
    }

    return _Rgb(
      channel(rgb.group(1)!),
      channel(rgb.group(2)!),
      channel(rgb.group(3)!),
      alphaOf(rgb.group(4)),
    );
  }
  final hsl = RegExp(
    r'^hsla?\(?\s*(-?\d+(?:\.\d+)?)(?:deg)?[,\s/]+(\d+(?:\.\d+)?)%?[,\s/]+(\d+(?:\.\d+)?)%?(?:[,\s/]+([\d.]+%?))?\)?$',
  ).firstMatch(s);
  if (hsl != null) {
    final sat = double.parse(hsl.group(2)!);
    final light = double.parse(hsl.group(3)!);
    if (sat > 100 || light > 100) {
      throw const ToolError('HSL saturation and lightness must be 0-100%.');
    }
    final base = _hslToRgb(double.parse(hsl.group(1)!), sat, light);
    return _Rgb(base.r, base.g, base.b, alphaOf(hsl.group(4)));
  }
  throw ToolError(
    'Could not read color "$raw". Try #F5A524, rgb(245, 165, 36), hsl(37, 91%, 55%) or a name.',
  );
}

_Rgb _colorField(ToolInput i, String key, {String? def}) {
  final raw = i.field(key).isNotEmpty
      ? i.field(key)
      : (key == 'color' && i.text.trim().isNotEmpty
            ? i.text.trim()
            : (def ?? ''));
  if (raw.isEmpty) throw ToolError('Type a color for "$key" (e.g. #F5A524).');
  return _parseColor(raw);
}

Map<String, ToolHandler> _colorHandlers() => {
  'hex_to_rgb': _s((i) {
    final c = _colorField(i, 'color');
    return _big('rgb(${c.r}, ${c.g}, ${c.b})', c.hex, c.describe());
  }),
  'rgb_to_hex': _s((i) {
    final c = _colorField(i, 'color');
    return _big(c.hex, 'rgb(${c.r}, ${c.g}, ${c.b})', c.describe());
  }),
  'hex_to_hsl': _s((i) {
    final c = _colorField(i, 'color');
    final (h, s, l) = c.hsl;
    return _big(
      'hsl(${_fmt(h, 0)}, ${_fmt(s, 0)}%, ${_fmt(l, 0)}%)',
      c.hex,
      c.describe(),
    );
  }),
  'rgb_to_cmyk': _s((i) {
    final c = _colorField(i, 'color');
    final (cy, m, y, k) = c.cmyk;
    return _big(
      'cmyk(${_fmt(cy, 0)}%, ${_fmt(m, 0)}%, ${_fmt(y, 0)}%, ${_fmt(k, 0)}%)',
      c.hex,
      c.describe(),
      'CMYK from RGB is approximate; print colors shift with paper and printer.',
    );
  }),
  'color_picker_from_image': _h((i) async {
    final file = i.file;
    final bytes = await file.readAsBytes();
    final image = img.decodeImage(bytes);
    if (image == null)
      throw const ToolError('That file is not a readable image.');
    final xPct = _num(i, 'x', def: 50).clamp(0.0, 100.0);
    final yPct = _num(i, 'y', def: 50).clamp(0.0, 100.0);
    final x = ((image.width - 1) * xPct / 100).round();
    final y = ((image.height - 1) * yPct / 100).round();
    final px = image.getPixel(x, y);
    final c = _Rgb(px.r.toInt(), px.g.toInt(), px.b.toInt());
    // Average a 5x5 patch too, for noisy photos.
    var sr = 0, sg = 0, sb = 0, n = 0;
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final xx = x + dx, yy = y + dy;
        if (xx >= 0 && xx < image.width && yy >= 0 && yy < image.height) {
          final p = image.getPixel(xx, yy);
          sr += p.r.toInt();
          sg += p.g.toInt();
          sb += p.b.toInt();
          n++;
        }
      }
    }
    final avg = _Rgb(sr ~/ n, sg ~/ n, sb ~/ n);
    return _big(
      c.hex,
      'at ${_fmt(xPct, 0)}%, ${_fmt(yPct, 0)}%',
      '${c.describe()}\nPixel: ($x, $y) of ${image.width}×${image.height}\n5×5 average: ${avg.hex} rgb(${avg.r}, ${avg.g}, ${avg.b})',
      'Tap position comes from the x/y fields here; the screen version picks by touch.',
    );
  }),
  'color_palette_generator': _s((i) {
    final base = _colorField(i, 'color', def: '#F5A524');
    final (h, s, l) = base.hsl;
    final mode = i.choice.toLowerCase();
    final List<(String, _Rgb)> palette;
    if (mode.contains('analogous')) {
      palette = [
        for (final d in [-60, -30, 0, 30, 60])
          ('${d >= 0 ? '+' : ''}$d°', _hslToRgb(h + d, s, l)),
      ];
    } else if (mode.contains('triadic')) {
      palette = [
        ('Base', base),
        ('+120°', _hslToRgb(h + 120, s, l)),
        ('+240°', _hslToRgb(h + 240, s, l)),
        ('Base light', _hslToRgb(h, s, math.min(90, l + 25))),
        ('Base dark', _hslToRgb(h, s, math.max(10, l - 25))),
      ];
    } else if (mode.contains('tetradic')) {
      palette = [
        for (final d in [0, 90, 180, 270])
          ('${d == 0 ? 'Base' : '+$d°'}', _hslToRgb(h + d, s, l)),
      ];
    } else if (mode.contains('monochrome')) {
      palette = [
        for (final ll in [15.0, 30.0, 45.0, 60.0, 75.0, 90.0])
          ('L ${_fmt(ll, 0)}%', _hslToRgb(h, s, ll)),
      ];
    } else if (mode.contains('split')) {
      palette = [
        ('Base', base),
        ('+150°', _hslToRgb(h + 150, s, l)),
        ('+210°', _hslToRgb(h + 210, s, l)),
        ('Base light', _hslToRgb(h, s, math.min(90, l + 25))),
        ('Base dark', _hslToRgb(h, s, math.max(10, l - 25))),
      ];
    } else {
      palette = [
        ('Base', base),
        ('Complement', _hslToRgb(h + 180, s, l)),
        ('Base light', _hslToRgb(h, s, math.min(90, l + 25))),
        ('Base dark', _hslToRgb(h, s, math.max(10, l - 25))),
        ('Complement light', _hslToRgb(h + 180, s, math.min(90, l + 25))),
      ];
    }
    final cssVars = palette
        .asMap()
        .entries
        .map((e) => '  --color-${e.key + 1}: ${e.value.$2.hex};')
        .join('\n');
    return ToolResult(
      text:
          '${palette.map((p) => '${p.$1}: ${p.$2.hex}  rgb(${p.$2.r}, ${p.$2.g}, ${p.$2.b})').join('\n')}\n\nCSS:\n:root {\n$cssVars\n}',
      note: 'Harmony: ${i.choice.isEmpty ? 'Complementary' : i.choice}.',
    );
  }),
  'gradient_generator': _s((i) {
    final a = _colorField(i, 'color', def: '#F5A524');
    final b = _colorField(i, 'color2', def: '#7C3AED');
    final steps = _int(i, 'count', def: 8).clamp(2, 64);
    final stops = [for (var k = 0; k < steps; k++) a.mix(b, k / (steps - 1))];
    return ToolResult(
      text:
          '${stops.asMap().entries.map((e) => '${_fmt(e.key / (steps - 1) * 100, 0)}%: ${e.value.hex}').join('\n')}\n\nCSS:\nbackground: linear-gradient(90deg, ${stops.map((c) => c.hex).join(', ')});',
      note: 'Steps are mixed in RGB space.',
    );
  }),
  'color_contrast_checker': _s((i) {
    final fg = _colorField(i, 'color', def: '#111111');
    final bg = _colorField(i, 'color2', def: '#FFFFFF');
    final l1 = fg.luminance, l2 = bg.luminance;
    final ratio = (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
    String verdict(double need) => ratio >= need ? 'PASS' : 'FAIL';
    return _big(
      '${_fmt(ratio, 2)} : 1',
      '${fg.hex} on ${bg.hex}',
      'Contrast ratio: ${_fmt(ratio, 2)}:1\n'
          'WCAG AA normal text (4.5:1): ${verdict(4.5)}\n'
          'WCAG AA large text (3:1): ${verdict(3)}\n'
          'WCAG AAA normal text (7:1): ${verdict(7)}\n'
          'WCAG AAA large text (4.5:1): ${verdict(4.5)}',
      ratio >= 4.5
          ? 'Readable for body text.'
          : 'Too low for body text. Darken the text or lighten the background.',
    );
  }),
  'color_blindness_simulator': _s((i) {
    final c = _colorField(i, 'color');
    // Machado et al. (2009) simulation matrices, severity 1.0.
    const matrices = {
      'Protanopia (no red)': [
        0.152286,
        1.052583,
        -0.204868,
        0.114503,
        0.786281,
        0.099216,
        -0.003882,
        -0.048116,
        1.051998,
      ],
      'Deuteranopia (no green)': [
        0.367322,
        0.860646,
        -0.227968,
        0.280085,
        0.672501,
        0.047413,
        -0.011820,
        0.042940,
        0.968881,
      ],
      'Tritanopia (no blue)': [
        1.255528,
        -0.076749,
        -0.178779,
        -0.078411,
        0.930809,
        0.147602,
        0.004733,
        0.691367,
        0.303967,
      ],
      'Achromatopsia (no color)': [
        0.299,
        0.587,
        0.114,
        0.299,
        0.587,
        0.114,
        0.299,
        0.587,
        0.114,
      ],
    };
    final lines = <String>['Original: ${c.hex} rgb(${c.r}, ${c.g}, ${c.b})'];
    matrices.forEach((name, m) {
      int chan(int row) =>
          (m[row * 3] * c.r + m[row * 3 + 1] * c.g + m[row * 3 + 2] * c.b)
              .round()
              .clamp(0, 255);
      final sim = _Rgb(chan(0), chan(1), chan(2));
      lines.add('$name: ${sim.hex} rgb(${sim.r}, ${sim.g}, ${sim.b})');
    });
    return ToolResult(
      text: lines.join('\n'),
      note: 'Simulation uses the Machado model at full severity. Real vision varies.',
    );
  }),
  'shades_tints_generator': _s((i) {
    final base = _colorField(i, 'color');
    final steps = _int(i, 'count', def: 5).clamp(1, 20);
    const black = _Rgb(0, 0, 0);
    const white = _Rgb(255, 255, 255);
    final shades = [
      for (var k = 1; k <= steps; k++)
        'Shade ${_fmt(k / (steps + 1) * 100, 0)}%: ${base.mix(black, k / (steps + 1)).hex}',
    ];
    final tints = [
      for (var k = 1; k <= steps; k++)
        'Tint ${_fmt(k / (steps + 1) * 100, 0)}%: ${base.mix(white, k / (steps + 1)).hex}',
    ];
    return ToolResult(
      text:
          'Base: ${base.hex}\n\nShades (toward black):\n${shades.join('\n')}\n\nTints (toward white):\n${tints.join('\n')}',
    );
  }),
  'css_gradient_code_generator': _s((i) {
    final a = _colorField(i, 'color', def: '#F5A524');
    final b = _colorField(i, 'color2', def: '#7C3AED');
    final angle = _num(i, 'angle', def: 90);
    final radial = i.choice.toLowerCase().contains('radial');
    final css = radial
        ? 'background: radial-gradient(circle, ${a.hex}, ${b.hex});'
        : 'background: linear-gradient(${_fmt(angle, 0)}deg, ${a.hex}, ${b.hex});';
    return ToolResult(
      text:
          '$css\n\nWith a middle stop:\nbackground: linear-gradient(${_fmt(angle, 0)}deg, ${a.hex} 0%, ${a.mix(b, 0.5).hex} 50%, ${b.hex} 100%);',
    );
  }),
  'social_media_image_resizer': _h((i) async {
    const presets = {
      'instagram post': (1080, 1080),
      'instagram portrait': (1080, 1350),
      'instagram story': (1080, 1920),
      'x post': (1600, 900),
      'facebook post': (1200, 630),
      'youtube thumbnail': (1280, 720),
      'linkedin post': (1200, 627),
      'tiktok': (1080, 1920),
      'pinterest pin': (1000, 1500),
    };
    var choice = i.choice.toLowerCase();
    if (choice.isEmpty) choice = 'instagram post';
    final entry = presets.entries
        .where((e) => choice.contains(e.key))
        .firstOrNull;
    if (entry == null) {
      throw ToolError('Pick a preset: ${presets.keys.join(', ')}.');
    }
    final (tw, th) = entry.value;
    final file = i.file;
    final bytes = await file.readAsBytes();
    final image = img.decodeImage(bytes);
    if (image == null)
      throw const ToolError('That file is not a readable image.');
    // Center-crop to the target aspect, then resize (never stretch).
    final targetRatio = tw / th;
    final srcRatio = image.width / image.height;
    img.Image cropped;
    if (srcRatio > targetRatio) {
      final w = (image.height * targetRatio).round();
      cropped = img.copyCrop(
        image,
        x: (image.width - w) ~/ 2,
        y: 0,
        width: w,
        height: image.height,
      );
    } else {
      final h = (image.width / targetRatio).round();
      cropped = img.copyCrop(
        image,
        x: 0,
        y: (image.height - h) ~/ 2,
        width: image.width,
        height: h,
      );
    }
    final resized = img.copyResize(
      cropped,
      width: tw,
      height: th,
      interpolation: img.Interpolation.cubic,
    );
    final png = img.encodePng(resized);
    return ToolResult(
      imageBytes: png,
      text: 'Resized ${image.width}×${image.height} → $tw×$th (${entry.key}).',
      note: 'Center-cropped to fit the shape, never stretched. Saved as PNG.',
    );
  }),
  'aspect_ratio_calculator': _s((i) {
    final w = _num(i, 'width');
    final h = _num(i, 'height');
    if (w <= 0 || h <= 0)
      throw const ToolError('Width and height must be above zero.');
    final lines = <String>['Ratio: ${_ratioStr(w, h)}  (${_fmt(w / h, 4)}:1)'];
    final tw = _num(i, 'target_width', def: 0);
    final th = _num(i, 'target_height', def: 0);
    if (tw > 0)
      lines.add('At width ${_fmt(tw, 0)}: height = ${_fmt(tw * h / w, 1)}');
    if (th > 0)
      lines.add('At height ${_fmt(th, 0)}: width = ${_fmt(th * w / h, 1)}');
    const common = {
      '16:9': 16 / 9,
      '4:3': 4 / 3,
      '1:1': 1.0,
      '3:2': 3 / 2,
      '21:9': 21 / 9,
      '9:16': 9 / 16,
      '4:5': 4 / 5,
      '2:3': 2 / 3,
    };
    final nearest = common.entries.reduce(
      (a, b) => (a.value - w / h).abs() < (b.value - w / h).abs() ? a : b,
    );
    lines.add('Closest common ratio: ${nearest.key}');
    return _big(_ratioStr(w, h), 'aspect ratio', lines.join('\n'));
  }),
  'ppi_calculator': _s((i) => _ppiTool(i)),
  'px_to_rem_converter': _s((i) {
    final value = _num(i, 'value', textOk: true);
    final base = _num(i, 'base', def: 16);
    if (base <= 0) throw const ToolError('Root font size must be above zero.');
    final swapped =
        i.choice.toLowerCase().contains('rem') &&
        i.choice.toLowerCase().contains('px') &&
        i.choice.toLowerCase().indexOf('rem') <
            i.choice.toLowerCase().indexOf('px');
    if (swapped) {
      return _big(
        '${_fmt(value * base)}px',
        '${_fmt(value)}rem =',
        '${_fmt(value)}rem = ${_fmt(value * base)}px at a ${_fmt(base, 0)}px root.',
      );
    }
    return _big(
      '${_fmt(value / base)}rem',
      '${_fmt(value)}px =',
      '${_fmt(value)}px = ${_fmt(value / base)}rem at a ${_fmt(base, 0)}px root.\nCSS: font-size: ${_fmt(value / base)}rem;',
    );
  }),
  'css_shadow_generator': _s((i) {
    final x = _num(i, 'x', def: 0);
    final y = _num(i, 'y', def: 4);
    final blur = _num(i, 'blur', def: 12);
    final spread = _num(i, 'spread', def: 0);
    final color = _colorField(i, 'color', def: '#000000');
    var opacity = _num(i, 'opacity', def: -1);
    if (opacity < 0) opacity = 0.15 + i.slider * 0.5;
    opacity = opacity.clamp(0, 1);
    final inset = i.choice.toLowerCase().contains('inset');
    final css =
        'box-shadow: ${inset ? 'inset ' : ''}${_fmt(x, 0)}px ${_fmt(y, 0)}px ${_fmt(blur, 0)}px ${_fmt(spread, 0)}px rgba(${color.r}, ${color.g}, ${color.b}, ${_fmt(opacity, 2)});';
    return ToolResult(text: css);
  }),
  'border_radius_generator': _s((i) {
    final all = _num(i, 'value', def: 16, textOk: true);
    double corner(String key) => _num(i, key, def: all);
    final tl = corner('top_left'), tr = corner('top_right');
    final br = corner('bottom_right'), bl = corner('bottom_left');
    final uniform = tl == tr && tr == br && br == bl;
    final css = uniform
        ? 'border-radius: ${_fmt(tl, 0)}px;'
        : 'border-radius: ${_fmt(tl, 0)}px ${_fmt(tr, 0)}px ${_fmt(br, 0)}px ${_fmt(bl, 0)}px;';
    return ToolResult(text: css);
  }),
  'placeholder_image_generator': _s((i) {
    final w = _int(i, 'width', def: 600).clamp(1, 4000);
    final h = _int(i, 'height', def: 400).clamp(1, 4000);
    final bg = _colorField(i, 'color', def: '#CCCCCC');
    final label = i.field('label').isEmpty ? '$w × $h' : i.field('label');
    final image = img.Image(width: w, height: h);
    img.fill(image, color: img.ColorRgb8(bg.r, bg.g, bg.b));
    // Border so the edges are visible on white pages.
    final darker = bg.mix(const _Rgb(0, 0, 0), 0.25);
    img.drawRect(
      image,
      x1: 0,
      y1: 0,
      x2: w - 1,
      y2: h - 1,
      color: img.ColorRgb8(darker.r, darker.g, darker.b),
      thickness: 2,
    );
    final fg = bg.luminance > 0.4
        ? const _Rgb(60, 60, 60)
        : const _Rgb(240, 240, 240);
    final font = w >= 400 ? img.arial48 : img.arial24;
    final textWidth = label.length * (w >= 400 ? 28 : 14);
    img.drawString(
      image,
      label,
      font: font,
      x: math.max(4, (w - textWidth) ~/ 2),
      y: math.max(4, h ~/ 2 - (w >= 400 ? 24 : 12)),
      color: img.ColorRgb8(fg.r, fg.g, fg.b),
    );
    return ToolResult(
      imageBytes: img.encodePng(image),
      text: 'Placeholder $w×$h, background ${bg.hex}, label "$label".',
    );
  }),
};

// ----------------------------------------------------- Math, date & time

/// Safe arithmetic expression parser (recursive descent, no eval).
/// Supports + - * / % ^ (right-assoc), parentheses, unary minus,
/// constants pi/e/tau, functions sqrt sin cos tan asin acos atan ln log
/// log2 exp abs floor ceil round, factorial postfix !.
class _ExprParser {
  final String s;
  int pos = 0;
  _ExprParser(this.s);

  double parse() {
    final v = _addSub();
    _skip();
    if (pos != s.length) {
      throw ToolError('Unexpected "${s[pos]}" at position ${pos + 1}.');
    }
    return v;
  }

  void _skip() {
    while (pos < s.length && ' \t\n\r'.contains(s[pos])) pos++;
  }

  bool _eat(String ch) {
    _skip();
    if (pos < s.length && s[pos] == ch) {
      pos++;
      return true;
    }
    return false;
  }

  double _addSub() {
    var v = _mulDiv();
    while (true) {
      if (_eat('+')) {
        v += _mulDiv();
      } else if (_eat('-')) {
        v -= _mulDiv();
      } else {
        return v;
      }
    }
  }

  double _mulDiv() {
    var v = _power();
    while (true) {
      if (_eat('*') || _eat('×')) {
        v *= _power();
      } else if (_eat('/') || _eat('÷')) {
        final d = _power();
        if (d == 0) throw const ToolError('Division by zero.');
        v /= d;
      } else if (_eat('%')) {
        final d = _power();
        if (d == 0) throw const ToolError('Division by zero.');
        v %= d;
      } else {
        return v;
      }
    }
  }

  double _power() {
    // Unary minus binds looser than ^: -2^2 = -(2^2) = -4.
    if (_eat('-')) return -_power();
    if (_eat('+')) return _power();
    final base = _postfix();
    if (_eat('^')) {
      final exp = _power(); // right associative, allows 2^-2
      return math.pow(base, exp).toDouble();
    }
    return base;
  }

  double _postfix() {
    var v = _atom();
    while (_eat('!')) {
      if (v < 0 || v != v.roundToDouble() || v > 170) {
        throw const ToolError('Factorial needs a whole number from 0 to 170.');
      }
      var f = 1.0;
      for (var k = 2; k <= v; k++) {
        f *= k;
      }
      v = f;
    }
    return v;
  }

  double _atom() {
    _skip();
    if (pos >= s.length) throw const ToolError('Expression ended early.');
    final c = s[pos];
    if (c == '(') {
      pos++;
      final v = _addSub();
      if (!_eat(')')) throw const ToolError('Missing closing bracket ).');
      return v;
    }
    final numMatch = RegExp(r'\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|\.\d+')
        .matchAsPrefix(s, pos);
    if (numMatch != null) {
      pos = numMatch.end;
      return double.parse(numMatch.group(0)!);
    }
    final nameMatch = RegExp(r'[a-zA-Z][a-zA-Z0-9]*').matchAsPrefix(s, pos);
    if (nameMatch != null) {
      final name = nameMatch.group(0)!.toLowerCase();
      pos = nameMatch.end;
      const constants = {'pi': math.pi, 'e': math.e, 'tau': 2 * math.pi};
      if (constants.containsKey(name)) return constants[name]!;
      if (!_eat('(')) {
        throw ToolError(
          'Unknown name "$name". Use pi, e, tau or a function like sqrt(2).',
        );
      }
      final arg = _addSub();
      if (!_eat(')')) throw ToolError('Missing ) after $name(...');
      double deg(double x) => x * math.pi / 180;
      return switch (name) {
        'sqrt' =>
          arg < 0
              ? throw const ToolError('Square root of a negative number.')
              : math.sqrt(arg),
        'sin' => math.sin(deg(arg)),
        'cos' => math.cos(deg(arg)),
        'tan' => math.tan(deg(arg)),
        'asin' =>
          (arg < -1 || arg > 1)
              ? throw const ToolError('asin needs a value between -1 and 1.')
              : math.asin(arg) * 180 / math.pi,
        'acos' =>
          (arg < -1 || arg > 1)
              ? throw const ToolError('acos needs a value between -1 and 1.')
              : math.acos(arg) * 180 / math.pi,
        'atan' => math.atan(arg) * 180 / math.pi,
        'ln' =>
          arg <= 0
              ? throw const ToolError('ln needs a positive number.')
              : math.log(arg),
        'log' =>
          arg <= 0
              ? throw const ToolError('log needs a positive number.')
              : math.log(arg) / math.ln10,
        'log2' =>
          arg <= 0
              ? throw const ToolError('log2 needs a positive number.')
              : math.log(arg) / math.ln2,
        'exp' => math.exp(arg),
        'abs' => arg.abs(),
        'floor' => arg.floorToDouble(),
        'ceil' => arg.ceilToDouble(),
        'round' => arg.roundToDouble(),
        _ => throw ToolError(
          'Unknown function "$name". Try sqrt, sin, cos, tan, ln, log, exp, abs.',
        ),
      };
    }
    throw ToolError('Unexpected "$c" at position ${pos + 1}.');
  }
}

bool _tzReady = false;
void _ensureTz() {
  if (!_tzReady) {
    tzdata.initializeTimeZones();
    _tzReady = true;
  }
}

tz.Location _location(String name) {
  _ensureTz();
  try {
    return tz.getLocation(name.trim());
  } catch (_) {
    throw ToolError(
      'Unknown timezone "$name". Use names like Asia/Dubai, Europe/London, America/New_York, UTC.',
    );
  }
}

String _offsetStr(Duration offset) {
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  return 'UTC$sign${abs.inHours.toString().padLeft(2, '0')}:${(abs.inMinutes % 60).toString().padLeft(2, '0')}';
}

(int, int) _parseFraction(String raw, String label) {
  final s = raw.trim();
  if (s.isEmpty) throw ToolError('Type the $label fraction, like 3/4.');
  int parsePart(String raw) {
    final v = int.tryParse(raw);
    if (v == null || v.abs() > 1000000000) {
      throw const ToolError(
        'Those fraction numbers are too large. Keep numerator and denominator under a billion.',
      );
    }
    return v;
  }

  final mixed = RegExp(r'^(-?)(\d+)\s+(\d+)/(\d+)$').firstMatch(s);
  if (mixed != null) {
    final whole = parsePart(mixed.group(2)!);
    final num = parsePart(mixed.group(3)!);
    final den = parsePart(mixed.group(4)!);
    if (den == 0) throw const ToolError('Denominator cannot be zero.');
    // Sign comes from the '-' itself, so -0 1/2 is -1/2, not +1/2.
    final sign = mixed.group(1) == '-' ? -1 : 1;
    return (sign * (whole * den + num), den);
  }
  final frac = RegExp(r'^(-?\d+)/(-?\d+)$').firstMatch(s);
  if (frac != null) {
    final den = parsePart(frac.group(2)!);
    if (den == 0) throw const ToolError('Denominator cannot be zero.');
    return (parsePart(frac.group(1)!), den);
  }
  final dec = double.tryParse(s);
  if (dec != null) {
    if (!dec.isFinite || dec.abs() > 1e12) {
      throw const ToolError('That number is too large to write as a fraction.');
    }
    // Decimal to fraction via continued fractions.
    var x = dec.abs();
    var h1 = 1, h2 = 0, k1 = 0, k2 = 1;
    for (var iter = 0; iter < 30; iter++) {
      final a = x.floor();
      final h = a * h1 + h2;
      final k = a * k1 + k2;
      h2 = h1;
      h1 = h;
      k2 = k1;
      k1 = k;
      final fracPart = x - a;
      if (fracPart < 1e-10 || k1 > 1000000) break;
      x = 1 / fracPart;
    }
    return (dec < 0 ? -h1 : h1, k1);
  }
  throw ToolError(
    'Could not read "$raw" as a fraction. Use 3/4, 1 1/2 or 0.75.',
  );
}

String _fractionStr(int num, int den) {
  if (den < 0) {
    num = -num;
    den = -den;
  }
  final g = _gcd(num, den);
  num ~/= g;
  den ~/= g;
  if (den == 1) return '$num';
  final whole = num ~/ den;
  final rem = num.abs() % den;
  if (whole != 0 && rem != 0) {
    return '$num/$den  (= $whole ${rem}/$den)';
  }
  return '$num/$den';
}

String _numberToWords(BigInt n) {
  if (n == BigInt.zero) return 'zero';
  const ones = [
    '',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
    'thirteen',
    'fourteen',
    'fifteen',
    'sixteen',
    'seventeen',
    'eighteen',
    'nineteen',
  ];
  const tens = [
    '',
    '',
    'twenty',
    'thirty',
    'forty',
    'fifty',
    'sixty',
    'seventy',
    'eighty',
    'ninety',
  ];
  const scales = [
    '',
    'thousand',
    'million',
    'billion',
    'trillion',
    'quadrillion',
    'quintillion',
  ];
  String under1000(int v) {
    final parts = <String>[];
    if (v >= 100) parts.add('${ones[v ~/ 100]} hundred');
    final rest = v % 100;
    if (rest >= 20) {
      parts.add(
        tens[rest ~/ 10] + (rest % 10 > 0 ? '-${ones[rest % 10]}' : ''),
      );
    } else if (rest > 0) {
      parts.add(ones[rest]);
    }
    return parts.join(' ');
  }

  final negative = n < BigInt.zero;
  var v = n.abs();
  final groups = <String>[];
  var scale = 0;
  while (v > BigInt.zero) {
    final chunk = (v % BigInt.from(1000)).toInt();
    if (chunk > 0) {
      if (scale >= scales.length) {
        throw const ToolError(
          'That number is too large to write out (max quintillions).',
        );
      }
      groups.add(
        '${under1000(chunk)}${scales[scale].isEmpty ? '' : ' ${scales[scale]}'}',
      );
    }
    v ~/= BigInt.from(1000);
    scale++;
  }
  final words = groups.reversed.join(' ');
  return negative ? 'minus $words' : words;
}

Map<String, ToolHandler> _mathHandlers() => {
  'scientific_calculator': _s((i) {
    final expr = i.field('expression').isNotEmpty
        ? i.field('expression')
        : _reqTrim(i, 'an expression like 2*(3+4)^2');
    final v = _ExprParser(expr.replaceAll(',', '')).parse();
    if (!v.isFinite) throw const ToolError('That result is too large to show.');
    return _big(
      _fmt(v, 10),
      expr,
      '$expr = ${_fmt(v, 10)}',
      'Angles in degrees. Functions: sqrt sin cos tan asin acos atan ln log log2 exp abs floor ceil round. Constants: pi, e, tau. ! is factorial.',
    );
  }),
  'percentage_calculator': _s((i) {
    final a = _num(i, 'a');
    final b = _num(i, 'b');
    final mode = i.choice.toLowerCase();
    if (mode.contains('what')) {
      if (b == 0) throw const ToolError('Second number cannot be zero.');
      final r = a / b * 100;
      return _big(
        '${_fmt(r)}%',
        '${_fmt(a)} of ${_fmt(b)}',
        '${_fmt(a)} is ${_fmt(r)}% of ${_fmt(b)}',
      );
    }
    if (mode.contains('change')) {
      if (a == 0) throw const ToolError('Starting number cannot be zero.');
      final r = (b - a) / a.abs() * 100;
      return _big(
        '${r >= 0 ? '+' : ''}${_fmt(r)}%',
        'change',
        'From ${_fmt(a)} to ${_fmt(b)} is a ${r >= 0 ? 'rise' : 'fall'} of ${_fmt(r.abs())}% (difference ${_fmt(b - a)}).',
      );
    }
    final r = a / 100 * b;
    return _big(
      _fmt(r),
      '${_fmt(a)}% of ${_fmt(b)}',
      '${_fmt(a)}% of ${_fmt(b)} = ${_fmt(r)}\n${_fmt(b)} + ${_fmt(a)}% = ${_fmt(b + r)}\n${_fmt(b)} − ${_fmt(a)}% = ${_fmt(b - r)}',
    );
  }),
  'discount_calculator': _s((i) {
    final amount = _num(i, 'amount', textOk: true);
    final rate = _num(i, 'rate');
    if (rate < 0 || rate > 100)
      throw const ToolError('Discount must be between 0% and 100%.');
    final saved = amount * rate / 100;
    final pay = amount - saved;
    return _big(
      _money(pay),
      'you pay',
      'Original: ${_money(amount)}\nDiscount: ${_fmt(rate)}% = ${_money(saved)} off\nYou pay: ${_money(pay)}',
    );
  }),
  'tip_calculator': _s((i) {
    final amount = _num(i, 'amount', textOk: true);
    final rate = _num(i, 'rate', def: 15);
    final people = _int(i, 'count', def: 1);
    if (people < 1)
      throw const ToolError('Number of people must be at least 1.');
    final tip = amount * rate / 100;
    final total = amount + tip;
    return _big(
      _money(total),
      'total with tip',
      'Bill: ${_money(amount)}\nTip (${_fmt(rate)}%): ${_money(tip)}\nTotal: ${_money(total)}${people > 1 ? '\nPer person ($people people): ${_money(total / people)}' : ''}',
    );
  }),
  'loan_emi_calculator': _s((i) {
    final principal = _num(i, 'amount');
    final rate = _num(i, 'rate');
    final years = _num(i, 'years');
    if (principal <= 0 || years <= 0) {
      throw const ToolError('Loan amount and years must be above zero.');
    }
    if (rate < 0) throw const ToolError('Interest rate cannot be negative.');
    if (years > 100)
      throw const ToolError('Loan term over 100 years is not supported here.');
    final months = (years * 12).round();
    if (months < 1) {
      throw const ToolError('Loan term is too short — at least one month.');
    }
    final r = rate / 100 / 12;
    final emi = r == 0
        ? principal / months
        : principal *
              r *
              math.pow(1 + r, months) /
              (math.pow(1 + r, months) - 1);
    if (!emi.isFinite) {
      throw const ToolError(
        'Those numbers overflow — check the amount, rate and years.',
      );
    }
    final total = emi * months;
    return _big(
      _money(emi),
      'per month',
      'Loan: ${_money(principal)} at ${_fmt(rate)}% for ${_fmt(years)} years ($months payments)\nMonthly payment (EMI): ${_money(emi)}\nTotal paid: ${_money(total)}\nTotal interest: ${_money(total - principal)}',
    );
  }),
  'compound_interest_calculator': _s((i) {
    final principal = _num(i, 'amount');
    final rate = _num(i, 'rate');
    final years = _num(i, 'years');
    final monthly = _num(i, 'monthly', def: 0);
    if (years < 0) throw const ToolError('Years cannot be negative.');
    if (principal < 0) {
      throw const ToolError('Starting amount cannot be negative.');
    }
    if (rate < 0) throw const ToolError('Interest rate cannot be negative.');
    if (monthly < 0) {
      throw const ToolError('Monthly deposit cannot be negative.');
    }
    if (years > 200)
      throw const ToolError('Over 200 years is not supported here.');
    final mode = i.choice.toLowerCase();
    final perYear = mode.contains('daily')
        ? 365
        : mode.contains('monthly')
        ? 12
        : 1;
    final r = rate / 100 / perYear;
    final periods = (years * perYear).round();
    var balance = principal * math.pow(1 + r, periods);
    if (monthly > 0) {
      // Monthly deposits compounded at the same effective rate.
      final rm = math.pow(1 + rate / 100, 1 / 12) - 1;
      final months = (years * 12).round();
      balance += rm == 0
          ? monthly * months
          : monthly * ((math.pow(1 + rm, months) - 1) / rm) * (1 + rm);
    }
    if (!balance.isFinite) {
      throw const ToolError(
        'Those numbers overflow — check the amount, rate and years.',
      );
    }
    final deposited = principal + monthly * (years * 12).round();
    return _big(
      _money(balance),
      'final amount',
      'Start: ${_money(principal)}${monthly > 0 ? ' + ${_money(monthly)}/month' : ''}\nRate: ${_fmt(rate)}% yearly, compounded ${mode.isEmpty ? 'yearly' : mode}\nAfter ${_fmt(years)} years: ${_money(balance)}\nYou put in: ${_money(deposited)}\nInterest earned: ${_money(balance - deposited)}',
    );
  }),
  'bmi_calculator': _s((i) {
    var weight = _num(i, 'weight');
    var height = _num(i, 'height');
    final imperial = i.choice.toLowerCase().contains('imperial');
    if (imperial) {
      weight *= 0.45359237; // lb -> kg
      height *= 2.54; // in -> cm
    }
    if (weight <= 0 || height <= 0)
      throw const ToolError('Weight and height must be above zero.');
    final heightM = height / 100;
    final bmi = weight / (heightM * heightM);
    final category = bmi < 16
        ? 'Severely underweight'
        : bmi < 18.5
        ? 'Underweight'
        : bmi < 25
        ? 'Healthy weight'
        : bmi < 30
        ? 'Overweight'
        : bmi < 35
        ? 'Obese (class I)'
        : bmi < 40
        ? 'Obese (class II)'
        : 'Obese (class III)';
    final lowKg = 18.5 * heightM * heightM;
    final highKg = 24.9 * heightM * heightM;
    return _big(
      _fmt(bmi, 1),
      'BMI — $category',
      'BMI: ${_fmt(bmi, 1)} ($category)\nWeight: ${_fmt(weight, 1)} kg, height: ${_fmt(height, 0)} cm\nHealthy range for this height: ${_fmt(lowKg, 1)}–${_fmt(highKg, 1)} kg',
      'BMI is a rough guide; it does not account for muscle, age or body shape.',
    );
  }),
  'age_calculator': _s((i) {
    final dobRaw = i.field('date').isNotEmpty ? i.field('date') : i.text.trim();
    final dob = _parseDate(dobRaw, 'the date of birth');
    final on = i.field('to').isNotEmpty
        ? _parseDate(i.field('to'), 'the "on" date')
        : DateTime.now();
    if (DateTime(
      dob.year,
      dob.month,
      dob.day,
    ).isAfter(DateTime(on.year, on.month, on.day))) {
      throw const ToolError('Date of birth is after the "on" date.');
    }
    final (years, months, days) = _calendarDiff(dob, on);
    final totalDays = DateTime(
      on.year,
      on.month,
      on.day,
    ).difference(DateTime(dob.year, dob.month, dob.day)).inDays;
    var nextBirthday = DateTime(on.year, dob.month, dob.day);
    if (!nextBirthday.isAfter(DateTime(on.year, on.month, on.day))) {
      nextBirthday = DateTime(on.year + 1, dob.month, dob.day);
    }
    final daysToBirthday = nextBirthday
        .difference(DateTime(on.year, on.month, on.day))
        .inDays;
    return _big(
      '$years years',
      'old',
      'Age: $years years, $months months, $days days\nBorn: ${_prettyDate(dob)}\nTotal days lived: ${_fmt(totalDays.toDouble(), 0)}\nTotal weeks: ${_fmt(totalDays / 7, 1)}\nNext birthday: ${_prettyDate(nextBirthday)} (in $daysToBirthday days, turning ${nextBirthday.year - dob.year})',
    );
  }),
  'date_difference_calculator': _s((i) {
    final start = _parseDate(
      i.field('date').isNotEmpty ? i.field('date') : i.text.trim(),
      'the start date',
    );
    if (i.field('to').isEmpty) throw const ToolError('Type the end date.');
    final end = _parseDate(i.field('to'), 'the end date');
    final startDay = DateTime(start.year, start.month, start.day);
    final endDay = DateTime(end.year, end.month, end.day);
    final days = endDay.difference(startDay).inDays;
    // Calendar parts are computed in whichever direction is forwards,
    // so reversed ranges give the same positive breakdown.
    final (years, months, d) = days >= 0
        ? _calendarDiff(startDay, endDay)
        : _calendarDiff(endDay, startDay);
    final sign = days < 0 ? ' (end is before start)' : '';
    return _big(
      '${days.abs()} days',
      'difference$sign',
      'From ${_prettyDate(start)} to ${_prettyDate(end)}\nCalendar: $years years, $months months, $d days\nTotal: ${days.abs()} days = ${_fmt(days.abs() / 7, 1)} weeks = ${_fmt(days.abs() * 24.0, 0)} hours',
    );
  }),
  'add_subtract_days': _s((i) {
    final base = i.field('date').isNotEmpty
        ? _parseDate(i.field('date'), 'the date')
        : DateTime.now();
    final count = _int(i, 'count', textOk: true);
    final result = DateTime(
      base.year,
      base.month,
      base.day + count,
      base.hour,
      base.minute,
    );
    return _big(
      _dateStr(result),
      count >= 0 ? '$count days after' : '${-count} days before',
      '${_prettyDate(base)} ${count >= 0 ? '+' : '−'} ${count.abs()} days = ${_prettyDate(result)}',
    );
  }),
  // SPECIAL_UI: live ticking screen; handler computes the real remaining time.
  'countdown_timer': _s((i) {
    final raw = i.field('date').isNotEmpty ? i.field('date') : i.text.trim();
    if (raw.isEmpty) throw const ToolError('Type the target date and time.');
    final target = _parseDate(raw, 'the target date');
    final label = i.field('label');
    final diff = target.difference(DateTime.now());
    if (diff.isNegative) {
      return _big(
        'Passed',
        label.isEmpty ? 'countdown' : label,
        '${label.isEmpty ? 'That moment' : label} was ${_prettyDate(target)} at ${_timeStr(target)} — ${-diff.inDays} days ago.',
      );
    }
    return _big(
      '${diff.inDays} days',
      label.isEmpty ? 'to go' : 'until $label',
      '${label.isEmpty ? 'Target' : label}: ${_prettyDate(target)} at ${_timeStr(target)}\nRemaining: ${diff.inDays} days, ${diff.inHours % 24} hours, ${diff.inMinutes % 60} minutes',
      'The countdown screen ticks live; this is the value right now.',
    );
  }),
  // SPECIAL_UI: live stopwatch screen.
  'stopwatch': _s(
    (i) => const ToolResult(
      text: 'Use the Start button on this screen to time with laps.',
      note: 'The stopwatch runs live on its own screen.',
    ),
  ),
  // SPECIAL_UI: live timer screen.
  'timer': _s((i) {
    final minutes = _num(i, 'count', def: 0, textOk: true);
    return ToolResult(
      text: minutes > 0
          ? 'Timer set for ${_fmt(minutes)} minutes. Press Start on this screen.'
          : 'Set a duration and press Start on this screen.',
      note: 'The timer counts down live on its own screen and rings at zero.',
    );
  }),
  'world_clock': _s((i) {
    _ensureTz();
    var zones = i.text.trim().isEmpty
        ? [
            'Asia/Dubai',
            'Asia/Karachi',
            'Asia/Kolkata',
            'Europe/London',
            'Europe/Paris',
            'America/New_York',
            'America/Chicago',
            'America/Los_Angeles',
            'Asia/Tokyo',
            'Australia/Sydney',
            'UTC',
          ]
        : i.text
              .split(RegExp(r'[,\n]'))
              .map((z) => z.trim())
              .where((z) => z.isNotEmpty)
              .toList();
    final nowUtc = DateTime.now().toUtc();
    final lines = <String>[];
    for (final zone in zones) {
      final loc = _location(zone);
      final t = tz.TZDateTime.from(nowUtc, loc);
      lines.add(
        '${zone.padRight(22)} ${_timeStr(t)}  ${_weekdays[t.weekday - 1].substring(0, 3)} ${t.day} ${_months[t.month - 1].substring(0, 3)}  (${_offsetStr(t.timeZoneOffset)})',
      );
    }
    return ToolResult(
      text: lines.join('\n'),
      note: 'Current time in each zone. Type your own zone names (comma separated) to change the list.',
    );
  }),
  'timezone_converter': _s((i) {
    final rawDate = i.field('date').isNotEmpty
        ? i.field('date')
        : i.text.trim();
    final fromName = i.field('from').isEmpty ? 'Asia/Dubai' : i.field('from');
    final toName = i.field('to').isEmpty ? 'UTC' : i.field('to');
    final fromLoc = _location(fromName);
    final toLoc = _location(toName);
    final naive = rawDate.isEmpty
        ? DateTime.now()
        : _parseDate(rawDate, 'the date/time');
    final fromTime = tz.TZDateTime(
      fromLoc,
      naive.year,
      naive.month,
      naive.day,
      naive.hour,
      naive.minute,
      naive.second,
    );
    final toTime = tz.TZDateTime.from(fromTime, toLoc);
    final diffMinutes =
        (toTime.timeZoneOffset - fromTime.timeZoneOffset).inMinutes;
    String clock(tz.TZDateTime t) =>
        '${_timeStr(t)}${t.second != 0 ? ':${t.second.toString().padLeft(2, '0')}' : ''}';
    String dstMark(tz.TZDateTime t) =>
        t.timeZone.isDst ? ', daylight saving' : '';
    final diffAbs = diffMinutes.abs();
    final diffText = diffAbs % 60 == 0
        ? '${diffAbs ~/ 60} hours'
        : '${diffAbs ~/ 60}h ${diffAbs % 60}m';
    return _big(
      clock(toTime),
      toName,
      '$fromName: ${_prettyDate(fromTime)} at ${clock(fromTime)} (${_offsetStr(fromTime.timeZoneOffset)}${dstMark(fromTime)})\n'
          '$toName: ${_prettyDate(toTime)} at ${clock(toTime)} (${_offsetStr(toTime.timeZoneOffset)}${dstMark(toTime)})\n'
          'Difference: $diffText ${diffMinutes >= 0 ? 'ahead' : 'behind'}',
      'Offsets are for the chosen date, including daylight saving where it applies.',
    );
  }),
  'fraction_calculator': _s((i) {
    final aRaw = i.field('a').isNotEmpty ? i.field('a') : i.text.trim();
    final (an, ad) = _parseFraction(aRaw, 'first');
    if (i.field('b').isEmpty) {
      final g = _gcd(an, ad);
      return _big(
        _fractionStr(an, ad),
        'simplified',
        '$aRaw = ${_fractionStr(an, ad)}\nDecimal: ${_fmt(an / ad, 10)}\nPercent: ${_fmt(an / ad * 100)}%${g > 1 ? '\nDivided top and bottom by $g.' : ''}',
      );
    }
    final (bn, bd) = _parseFraction(i.field('b'), 'second');
    final mode = i.choice.toLowerCase();
    final (rn, rd, symbol) = switch (mode) {
      _ when mode.contains('subtract') => (an * bd - bn * ad, ad * bd, '−'),
      _ when mode.contains('multiply') => (an * bn, ad * bd, '×'),
      _ when mode.contains('divide') =>
        bn == 0
            ? throw const ToolError('Cannot divide by a zero fraction.')
            : (an * bd, ad * bn, '÷'),
      _ => (an * bd + bn * ad, ad * bd, '+'),
    };
    return _big(
      _fractionStr(rn, rd),
      'result',
      '${_fractionStr(an, ad)} $symbol ${_fractionStr(bn, bd)} = ${_fractionStr(rn, rd)}\nDecimal: ${_fmt(rn / rd, 10)}',
    );
  }),
  'gcd_lcm_calculator': _s((i) {
    final raw = i.text.trim().isNotEmpty
        ? i.text
        : '${i.field('a')} ${i.field('b')}';
    final tokens = raw
        .split(RegExp(r'[\s,;]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.length < 2) {
      throw const ToolError('Type at least two whole numbers, like 24 36.');
    }
    final nums = <BigInt>[];
    for (final token in tokens) {
      if (!RegExp(r'^-?\d+$').hasMatch(token)) {
        throw ToolError(
          '"$token" is not a whole number. GCD/LCM need whole numbers.',
        );
      }
      nums.add(BigInt.parse(token).abs());
    }
    if (nums.contains(BigInt.zero)) {
      throw const ToolError('Zero has no meaningful GCD/LCM here.');
    }
    var g = nums.first;
    var l = nums.first;
    for (final n in nums.skip(1)) {
      g = g.gcd(n);
      l = l ~/ l.gcd(n) * n;
    }
    return _big(
      '$g',
      'GCD of ${nums.join(', ')}',
      'Numbers: ${nums.join(', ')}\nGCD (greatest common divisor): $g\nLCM (least common multiple): $l',
    );
  }),
  'prime_number_checker': _s((i) {
    final rawN = i.field('value').isNotEmpty ? i.field('value') : i.text.trim();
    if (!RegExp(r'^-?\d+$').hasMatch(rawN.replaceAll(',', ''))) {
      throw const ToolError('Type a whole number to check, like 97.');
    }
    final parsed = BigInt.parse(rawN.replaceAll(',', ''));
    if (parsed.abs() > BigInt.from(999999999999)) {
      throw const ToolError(
        'That number is too large to check here (limit is just under a trillion).',
      );
    }
    final n = parsed.toInt();
    if (n < 2) {
      return _big('Not prime', '$n', '$n is not prime. Primes start at 2.');
    }
    bool isPrime(int v) {
      if (v < 2) return false;
      if (v % 2 == 0) return v == 2;
      for (var d = 3; d * d <= v; d += 2) {
        if (v % d == 0) return false;
      }
      return true;
    }

    final factors = <int>[];
    var rest = n;
    for (var d = 2; d * d <= rest; d += d == 2 ? 1 : 2) {
      while (rest % d == 0) {
        factors.add(d);
        rest ~/= d;
      }
    }
    if (rest > 1) factors.add(rest);
    var next = n + 1;
    while (!isPrime(next)) {
      next++;
    }
    var prev = n - 1;
    while (prev >= 2 && !isPrime(prev)) {
      prev--;
    }
    final prime = isPrime(n);
    return _big(
      prime ? 'Prime' : 'Not prime',
      '$n',
      '$n is ${prime ? 'a prime number' : 'not prime'}.\nPrime factors: ${factors.join(' × ')}\nNext prime: $next${prev >= 2 ? '\nPrevious prime: $prev' : ''}',
    );
  }),
  'factorial_calculator': _s((i) {
    final n = _int(i, 'value', textOk: true);
    if (n < 0)
      throw const ToolError('Factorial is not defined for negative numbers.');
    if (n > 1000)
      throw const ToolError(
        'Keep it at 1000 or below — the result gets enormous.',
      );
    var result = BigInt.one;
    for (var k = 2; k <= n; k++) {
      result *= BigInt.from(k);
    }
    final s = result.toString();
    return _big(
      s.length > 24 ? '${s.substring(0, 12)}…' : s,
      '$n!',
      '$n! = $s\n(${s.length} digits)',
    );
  }),
  'quadratic_equation_solver': _s((i) {
    final a = _num(i, 'a');
    final b = _num(i, 'b');
    final c = _num(i, 'c');
    if (a == 0) {
      if (b == 0) throw const ToolError('a and b cannot both be zero.');
      return _big(
        _fmt(-c / b),
        'x (linear, a = 0)',
        '${_fmt(b)}x + ${_fmt(c)} = 0\nx = ${_fmt(-c / b)}',
      );
    }
    final disc = b * b - 4 * a * c;
    final vertexX = -b / (2 * a);
    final vertexY = a * vertexX * vertexX + b * vertexX + c;
    final head =
        '${_fmt(a)}x² + ${_fmt(b)}x + ${_fmt(c)} = 0\nDiscriminant: ${_fmt(disc)}\nVertex: (${_fmt(vertexX)}, ${_fmt(vertexY)})';
    if (disc > 0) {
      final sq = math.sqrt(disc);
      final x1 = (-b + sq) / (2 * a);
      final x2 = (-b - sq) / (2 * a);
      return _big(
        'x = ${_fmt(x1)}',
        'and x = ${_fmt(x2)}',
        '$head\nTwo real roots:\nx₁ = ${_fmt(x1, 8)}\nx₂ = ${_fmt(x2, 8)}',
      );
    }
    if (disc == 0) {
      return _big(
        'x = ${_fmt(vertexX)}',
        'one repeated root',
        '$head\nOne repeated root: x = ${_fmt(vertexX, 8)}',
      );
    }
    final real = -b / (2 * a);
    final imag = math.sqrt(-disc) / (2 * a).abs();
    return _big(
      'No real roots',
      'complex roots',
      '$head\nNo real roots. Complex roots:\nx = ${_fmt(real, 6)} ± ${_fmt(imag, 6)}i',
    );
  }),
  'triangle_calculator': _s((i) {
    final a = _num(i, 'a');
    final b = _num(i, 'b');
    final c = _num(i, 'c');
    if (a <= 0 || b <= 0 || c <= 0)
      throw const ToolError('Sides must be above zero.');
    if (a + b <= c || a + c <= b || b + c <= a) {
      throw const ToolError(
        'Those sides cannot form a triangle (two sides must add up to more than the third).',
      );
    }
    double angleOpp(double side, double x, double y) =>
        math.acos(((x * x + y * y - side * side) / (2 * x * y)).clamp(-1, 1)) *
        180 /
        math.pi;
    final angA = angleOpp(a, b, c);
    final angB = angleOpp(b, a, c);
    final angC = 180 - angA - angB;
    final s = (a + b + c) / 2;
    final area = math.sqrt(s * (s - a) * (s - b) * (s - c));
    final sides = [a, b, c]..sort();
    final type = a == b && b == c
        ? 'Equilateral'
        : (a == b || b == c || a == c)
        ? 'Isosceles'
        : 'Scalene';
    final angleType =
        (sides[0] * sides[0] + sides[1] * sides[1] - sides[2] * sides[2])
                .abs() <
            1e-9
        ? 'right-angled'
        : sides[0] * sides[0] + sides[1] * sides[1] > sides[2] * sides[2]
        ? 'acute'
        : 'obtuse';
    return _big(
      _fmt(area),
      'area',
      'Sides: a=${_fmt(a)}, b=${_fmt(b)}, c=${_fmt(c)}\nType: $type, $angleType\nAngles: A=${_fmt(angA, 2)}°, B=${_fmt(angB, 2)}°, C=${_fmt(angC, 2)}°\nPerimeter: ${_fmt(a + b + c)}\nArea: ${_fmt(area)}\nHeight on side a: ${_fmt(2 * area / a)}',
    );
  }),
  'geometry_area_calculator': _s((i) {
    final shape = i.choice.toLowerCase();
    final a = _num(i, 'a', def: 0, textOk: true);
    final b = _num(i, 'b', def: 0);
    final r = _num(i, 'radius', def: 0);
    (double, String) result;
    if (shape.contains('circle')) {
      final radius = r > 0 ? r : a;
      if (radius <= 0) throw const ToolError('Type the radius.');
      result = (
        math.pi * radius * radius,
        'Circle radius ${_fmt(radius)}: area = πr², circumference = ${_fmt(2 * math.pi * radius)}',
      );
    } else if (shape.contains('triangle')) {
      if (a <= 0 || b <= 0)
        throw const ToolError('Type base (a) and height (b).');
      result = (
        a * b / 2,
        'Triangle base ${_fmt(a)}, height ${_fmt(b)}: area = ½ × base × height',
      );
    } else if (shape.contains('square')) {
      if (a <= 0) throw const ToolError('Type the side length (a).');
      result = (a * a, 'Square side ${_fmt(a)}: perimeter = ${_fmt(4 * a)}');
    } else if (shape.contains('trapezoid')) {
      final height = _num(i, 'c', def: 0);
      if (a <= 0 || b <= 0 || height <= 0) {
        throw const ToolError(
          'Type the two parallel sides (a, b) and height (c field).',
        );
      }
      result = (
        (a + b) / 2 * height,
        'Trapezoid sides ${_fmt(a)} and ${_fmt(b)}, height ${_fmt(height)}',
      );
    } else if (shape.contains('ellipse')) {
      if (a <= 0 || b <= 0)
        throw const ToolError('Type the two semi-axes (a, b).');
      result = (
        math.pi * a * b,
        'Ellipse semi-axes ${_fmt(a)} and ${_fmt(b)}: area = πab',
      );
    } else {
      if (a <= 0 || b <= 0)
        throw const ToolError('Type length (a) and width (b).');
      result = (
        a * b,
        'Rectangle ${_fmt(a)} × ${_fmt(b)}: perimeter = ${_fmt(2 * (a + b))}',
      );
    }
    return _big(
      _fmt(result.$1),
      'area',
      '${result.$2}\nArea = ${_fmt(result.$1)}',
    );
  }),
  'geometry_volume_calculator': _s((i) {
    final shape = i.choice.toLowerCase();
    final a = _num(i, 'a', def: 0, textOk: true);
    final b = _num(i, 'b', def: 0);
    final c = _num(i, 'c', def: 0);
    final r = _num(i, 'radius', def: 0);
    (double, String) result;
    if (shape.contains('sphere')) {
      final radius = r > 0 ? r : a;
      if (radius <= 0) throw const ToolError('Type the radius.');
      result = (
        4 / 3 * math.pi * math.pow(radius, 3),
        'Sphere radius ${_fmt(radius)}: surface area = ${_fmt(4 * math.pi * radius * radius)}',
      );
    } else if (shape.contains('cylinder')) {
      final radius = r > 0 ? r : a;
      final height = b > 0 ? b : c;
      if (radius <= 0 || height <= 0)
        throw const ToolError('Type radius and height (b).');
      result = (
        math.pi * radius * radius * height,
        'Cylinder radius ${_fmt(radius)}, height ${_fmt(height)}',
      );
    } else if (shape.contains('cone')) {
      final radius = r > 0 ? r : a;
      final height = b > 0 ? b : c;
      if (radius <= 0 || height <= 0)
        throw const ToolError('Type radius and height (b).');
      result = (
        math.pi * radius * radius * height / 3,
        'Cone radius ${_fmt(radius)}, height ${_fmt(height)}',
      );
    } else if (shape.contains('cube')) {
      if (a <= 0) throw const ToolError('Type the side length (a).');
      result = (
        a * a * a,
        'Cube side ${_fmt(a)}: surface area = ${_fmt(6 * a * a)}',
      );
    } else if (shape.contains('pyramid')) {
      if (a <= 0 || b <= 0 || c <= 0) {
        throw const ToolError(
          'Type base length (a), base width (b) and height (c).',
        );
      }
      result = (
        a * b * c / 3,
        'Pyramid base ${_fmt(a)}×${_fmt(b)}, height ${_fmt(c)}',
      );
    } else {
      if (a <= 0 || b <= 0 || c <= 0) {
        throw const ToolError('Type length (a), width (b) and height (c).');
      }
      result = (
        a * b * c,
        'Box ${_fmt(a)}×${_fmt(b)}×${_fmt(c)}: surface area = ${_fmt(2 * (a * b + b * c + a * c))}',
      );
    }
    return _big(
      _fmt(result.$1),
      'volume',
      '${result.$2}\nVolume = ${_fmt(result.$1)}\nIn liters (if units are cm): ${_fmt(result.$1 / 1000)} L',
    );
  }),
  'random_number_generator': _s((i) {
    final min = _num(i, 'min', def: 1);
    final max = _num(i, 'max', def: 100);
    final count = _int(i, 'count', def: 1).clamp(1, 1000);
    if (max < min)
      throw const ToolError('Maximum must be at least the minimum.');
    final decimal = i.choice.toLowerCase().contains('decimal');
    if (!decimal && (min.abs() > 9e15 || max.abs() > 9e15)) {
      throw const ToolError('That range is too large for whole numbers here.');
    }
    final lo = min.ceil(), hi = max.floor();
    if (!decimal && hi < lo) {
      throw const ToolError('No whole numbers in that range.');
    }
    final values = List.generate(count, (_) {
      if (decimal) return _fmt(min + _rng.nextDouble() * (max - min), 4);
      return '${BigInt.from(lo) + _randBelow(BigInt.from(hi) - BigInt.from(lo) + BigInt.one)}';
    });
    return _big(
      values.first,
      count > 1 ? 'first of $count' : 'random number',
      values.join('\n'),
      'Generated with a secure random source on-device.',
    );
  }),
  'dice_roller': _s((i) {
    final sidesNum = _num(i, 'sides', def: 6);
    if (sidesNum != sidesNum.roundToDouble() || sidesNum > 1e15) {
      throw const ToolError(
        'Sides must be a whole number up to a quadrillion.',
      );
    }
    final sides = sidesNum.round();
    final count = _int(i, 'count', def: 1).clamp(1, 100);
    if (sides < 2) throw const ToolError('A die needs at least 2 sides.');
    final rolls = List.generate(
      count,
      (_) => BigInt.one + _randBelow(BigInt.from(sides)),
    );
    final total = rolls.fold(BigInt.zero, (a, b) => a + b);
    return _big(
      '$total',
      count > 1 ? 'total of $count d$sides' : 'd$sides roll',
      'Rolls: ${rolls.join(', ')}${count > 1 ? '\nTotal: $total\nAverage: ${_fmt(total.toDouble() / count, 2)}' : ''}',
    );
  }),
  'coin_flip': _s((i) {
    final count = _int(i, 'count', def: 1).clamp(1, 10000);
    final flips = List.generate(count, (_) => _rng.nextBool());
    final heads = flips.where((f) => f).length;
    final tails = count - heads;
    return _big(
      count == 1 ? (flips.first ? 'Heads' : 'Tails') : '$heads heads',
      count == 1 ? 'coin flip' : 'of $count flips',
      count <= 100
          ? flips.map((f) => f ? 'Heads' : 'Tails').join(', ')
          : 'Heads: $heads (${_fmt(heads / count * 100, 1)}%)\nTails: $tails (${_fmt(tails / count * 100, 1)}%)',
      count > 1 ? 'Heads $heads, tails $tails.' : null,
    );
  }),
  'roman_numeral_converter': _s((i) {
    final t = _reqTrim(i, 'a number or Roman numeral');
    const table = [
      (1000, 'M'),
      (900, 'CM'),
      (500, 'D'),
      (400, 'CD'),
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    final asNum = int.tryParse(t.replaceAll(',', ''));
    if (asNum != null) {
      if (asNum < 1 || asNum > 3999) {
        throw const ToolError('Roman numerals here cover 1 to 3999.');
      }
      var rest = asNum;
      final b = StringBuffer();
      for (final (value, symbol) in table) {
        while (rest >= value) {
          b.write(symbol);
          rest -= value;
        }
      }
      return _big(b.toString(), '$asNum in Roman numerals', '$asNum = $b');
    }
    final upper = t.toUpperCase();
    if (!RegExp(r'^[IVXLCDM]+$').hasMatch(upper)) {
      throw const ToolError(
        'Type a number (1-3999) or a Roman numeral like XIV.',
      );
    }
    const values = {
      'I': 1,
      'V': 5,
      'X': 10,
      'L': 50,
      'C': 100,
      'D': 500,
      'M': 1000,
    };
    var total = 0;
    for (var k = 0; k < upper.length; k++) {
      final v = values[upper[k]]!;
      final next = k + 1 < upper.length ? values[upper[k + 1]]! : 0;
      total += v < next ? -v : v;
    }
    // Validate by round-tripping.
    var rest = total;
    final b = StringBuffer();
    for (final (value, symbol) in table) {
      while (rest >= value) {
        b.write(symbol);
        rest -= value;
      }
    }
    if (total > 3999) {
      throw ToolError(
        '"$upper" is $total, beyond the standard 1-3999 range (MMMM is not standard).',
      );
    }
    if (b.toString() != upper) {
      throw ToolError(
        '"$upper" is not a standard Roman numeral. Did you mean ${b.toString()} ($total)?',
      );
    }
    return _big('$total', '$upper in numbers', '$upper = $total');
  }),
  'number_to_words_converter': _s((i) {
    final t = _reqTrim(i, 'a number');
    final cleaned = t.replaceAll(',', '').replaceAll(' ', '');
    final parts = cleaned.split('.');
    if (parts.length > 2) throw const ToolError('That is not a valid number.');
    final whole = BigInt.tryParse(
      parts[0].isEmpty || parts[0] == '-' ? '${parts[0]}0' : parts[0],
    );
    if (whole == null)
      throw const ToolError('Type a number like 1234 or 12.50.');
    var words = _numberToWords(whole);
    if (parts[0].startsWith('-') &&
        whole == BigInt.zero &&
        parts.length == 2 &&
        RegExp(r'[1-9]').hasMatch(parts[1])) {
      words = 'minus $words';
    }
    if (parts.length == 2 && parts[1].isNotEmpty) {
      if (!RegExp(r'^\d+$').hasMatch(parts[1])) {
        throw const ToolError('That is not a valid number.');
      }
      final digits = parts[1]
          .split('')
          .map((d) => _numberToWords(BigInt.parse(d)))
          .join(' ');
      words = '$words point $digits';
    }
    final capitalized = '${words[0].toUpperCase()}${words.substring(1)}';
    return ToolResult(text: capitalized);
  }),
};

/// All handlers for Text & writing, Developer & data, Units & converters,
/// Color & design, and Math/date/time — keyed by registry tool id.
Map<String, ToolHandler> textDevHandlers() => {
  ..._textHandlers(),
  ..._devHandlers(),
  ..._unitHandlers(),
  ..._colorHandlers(),
  ..._mathHandlers(),
};
