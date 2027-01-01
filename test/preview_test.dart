// Renders the real app screens off-device so the Arabic layout can be
// inspected without a phone: the same widgets, the same strings, the same
// fonts. Run with `flutter test --update-goldens test/preview_test.dart`.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vorinkit/core/store.dart';
import 'package:vorinkit/ui/home.dart';
import 'package:vorinkit/ui/theme.dart';

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var added = 0;
  for (final p in paths) {
    final f = File(p);
    if (f.existsSync()) {
      loader.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
      added++;
    }
  }
  if (added > 0) await loader.load();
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

void main() {
  setUpAll(() async {
    // The app listens to a native event channel for share-to-app intents;
    // there is no platform side in a widget test, so answer it quietly.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('vorinkit/incoming_events'),
      (call) async => null,
    );
    // Arabic glyphs: the app's own fonts have none, so the Arabic face is
    // registered under the same family names as a fallback.
    await _font('Inter', ['assets/fonts/Inter.ttf', '/tmp/fonts/NotoNaskhArabic.ttf']);
    await _font('SpaceGrotesk',
        ['assets/fonts/SpaceGrotesk.ttf', '/tmp/fonts/NotoNaskhArabic.ttf']);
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
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/tools_ar.png'));
  });

  testWidgets('settings in Arabic', (tester) async {
    _tolerateOverflow();
    final store = await _store('ar');
    await _pump(tester, Shell(store: store));
    await tester.tap(find.text('الإعدادات').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/settings_ar.png'));
  });
}
