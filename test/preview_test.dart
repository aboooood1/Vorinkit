// Renders the real app screens off-device so the Arabic layout can be
// inspected without a phone: the same widgets, the same strings, the same
// layout engine. Run with `flutter test --update-goldens test/preview_test.dart`.
//
// The app's own fonts (Inter, Space Grotesk) carry no Arabic glyphs. On a
// phone Android falls back to its Arabic system font; here there is no system
// font, so Noto Naskh Arabic is registered under the same family names the app
// asks for. Latin text therefore renders in Noto rather than Inter, which is
// the price of seeing the Arabic at all in this harness.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vorinkit/core/store.dart';
import 'package:vorinkit/ui/home.dart';
import 'package:vorinkit/ui/theme.dart';

Future<void> _font(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) {
    // ignore: avoid_print
    print('MISSING FONT $path');
    return;
  }
  final loader = FontLoader(family)
    ..addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
  await loader.load();
}

/// Overflow shows up in the render as the yellow/black stripe; record it
/// instead of failing the run so the screenshot is still produced.
void _tolerateOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exception.toString();
    if (text.contains('overflowed')) {
      // ignore: avoid_print
      print('OVERFLOW: $text');
      return;
    }
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

Future<Store> _store(String lang) async {
  SharedPreferences.setMockInitialValues({
    'language': lang,
    'onboarded': true,
  });
  final s = Store();
  await s.load();
  return s;
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: VK.theme(false),
    home: home,
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('vorinkit/incoming_events'),
      (call) async => null,
    );
    // One face for every family the app asks for, so no glyph is ever tofu.
    for (final family in ['Inter', 'SpaceGrotesk', 'Roboto', 'Ahem']) {
      await _font(family, '/tmp/fonts/NotoNaskhArabic.ttf');
    }
  });

  testWidgets('home in Arabic', (tester) async {
    _tolerateOverflow();
    final store = await _store('ar');
    await _pump(tester, Shell(store: store));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/home_ar.png'));
  });

  testWidgets('tools list in Arabic', (tester) async {
    _tolerateOverflow();
    final store = await _store('ar');
    await _pump(tester, Shell(store: store));
    await tester.tap(find.text('الأدوات').last);
    await _settle(tester);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/tools_ar.png'));
  });

  testWidgets('category list in Arabic', (tester) async {
    _tolerateOverflow();
    final store = await _store('ar');
    await _pump(tester, Shell(store: store));
    await tester.tap(find.text('PDF').first);
    await _settle(tester);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/category_ar.png'));
  });

  testWidgets('tool screen in Arabic', (tester) async {
    _tolerateOverflow();
    final store = await _store('ar');
    await _pump(tester, Shell(store: store));
    await tester.tap(find.text('الأدوات').last);
    await _settle(tester);
    final row = find.byType(ToolRow).first;
    await tester.ensureVisible(row);
    await _settle(tester);
    await tester.tap(row);
    await _settle(tester);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/tool_ar.png'));
  });

  testWidgets('settings in Arabic', (tester) async {
    _tolerateOverflow();
    final store = await _store('ar');
    await _pump(tester, Shell(store: store));
    await tester.tap(find.text('الإعدادات').last);
    await _settle(tester);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/settings_ar.png'));
  });
}
