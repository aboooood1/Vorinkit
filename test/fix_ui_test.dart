import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vorinkit/core/registry_data.dart';
import 'package:vorinkit/core/store.dart';
import 'package:vorinkit/ui/theme.dart';
import 'package:vorinkit/ui/tool_screen.dart';

ToolDef toolById(String id) => kTools.firstWhere((t) => t.id == id);

void main() {
  group('contrast (WCAG ratios)', () {
    test('primary text >= 4.5 on bg and card, light and dark', () {
      expect(vkContrastRatio(VK.bone, VK.bg), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.bone, VK.card), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.boneL, VK.bgL), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.boneL, VK.cardL), greaterThanOrEqualTo(4.5));
    });

    test('muted text >= 3 (in fact >= 4.5) on bg and card', () {
      expect(vkContrastRatio(VK.muted, VK.bg), greaterThanOrEqualTo(3));
      expect(vkContrastRatio(VK.muted, VK.card), greaterThanOrEqualTo(3));
      expect(vkContrastRatio(VK.mutedL, VK.bgL), greaterThanOrEqualTo(3));
      expect(vkContrastRatio(VK.mutedL, VK.cardL), greaterThanOrEqualTo(3));
      // Stronger than the floor: muted is body-size text in places.
      expect(vkContrastRatio(VK.mutedL, VK.bgL), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.muted, VK.bg), greaterThanOrEqualTo(4.5));
    });

    test('accent text/icons >= 4.5 on bg, light and dark', () {
      expect(vkContrastRatio(VK.sand, VK.bg), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.sandL, VK.bgL), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.sandL, VK.cardL), greaterThanOrEqualTo(4.5));
    });

    test('blended glass card fills keep text readable', () {
      // vkCard light 0xD9FFFCF5 over bgL; dark 0x9E2A2723 over bg.
      final lightGlass = Color.alphaBlend(const Color(0xD9FFFCF5), VK.bgL);
      final darkGlass = Color.alphaBlend(const Color(0x9E2A2723), VK.bg);
      expect(vkContrastRatio(VK.boneL, lightGlass), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.mutedL, lightGlass), greaterThanOrEqualTo(3));
      expect(vkContrastRatio(VK.bone, darkGlass), greaterThanOrEqualTo(4.5));
      expect(vkContrastRatio(VK.muted, darkGlass), greaterThanOrEqualTo(3));
    });

    test('ratio helper sanity: black/white is 21, same colour is 1', () {
      expect(vkContrastRatio(Colors.black, Colors.white), closeTo(21, 0.1));
      expect(vkContrastRatio(VK.bg, VK.bg), closeTo(1, 0.001));
    });
  });

  group('batch helpers', () {
    test('cap is 20 and summary is plain language', () {
      expect(kBatchCap, 20);
      expect(batchSummaryText(5, 0, 5), 'All 5 files done.');
      expect(batchSummaryText(1, 0, 1), 'All 1 file done.');
      expect(batchSummaryText(3, 2, 5), '3 of 5 done · 2 failed.');
      expect(batchSummaryText(0, 0, 0), 'No files in batch.');
    });
  });

  group('ToolScreen UI', () {
    late Directory tmp;
    final hapticCalls = <String>[];

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('vk_fix_ui');
      hapticCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmp.path,
          );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              hapticCalls.add('${call.arguments}');
            }
            return null;
          });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    Future<void> pumpTool(
      WidgetTester tester,
      Widget child, {
      bool dark = true,
      double textScale = 1,
    }) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: VK.theme(dark),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: child,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('initial file is pre-selected with its display name, '
        'batch offered on single-file tool', (tester) async {
      final f = File('${tmp.path}/cache123.bin')..writeAsBytesSync([1, 2, 3]);
      await pumpTool(
        tester,
        ToolScreen(
          tool: toolById('compress_pdf'),
          store: Store(),
          initialFilePath: f.path,
          initialFileName: 'shared-report.pdf',
        ),
      );
      expect(find.text('shared-report.pdf'), findsOneWidget);
      expect(find.text('Batch: pick multiple files'), findsOneWidget);
      expect(find.textContaining('single-file tool only'), findsOneWidget);
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      expect(find.bySemanticsLabel('Add to favorites'), findsOneWidget);
      expect(find.bySemanticsLabel('Remove shared-report.pdf'), findsOneWidget);
      // 48dp tap targets for the icon-only header buttons.
      expect(
        tester.getSize(find.bySemanticsLabel('Add to favorites')).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.bySemanticsLabel('Back')).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('no batch on multi-file tools', (tester) async {
      await pumpTool(
        tester,
        ToolScreen(tool: toolById('merge_pdf'), store: Store()),
      );
      expect(find.text('Batch: pick multiple files'), findsNothing);
    });

    testWidgets('header does not overflow at 1.3x text scaling', (
      tester,
    ) async {
      await pumpTool(
        tester,
        ToolScreen(
          tool: const ToolDef(
            'compress_pdf',
            'Compress a very long named PDF document tool',
            'PDF',
          ),
          store: Store(),
        ),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('result actions: copy/share/run another, success haptic, '
        'run another resets', (tester) async {
      await pumpTool(
        tester,
        ToolScreen(tool: toolById('word_counter'), store: Store()),
      );
      await tester.enterText(find.byType(TextField).first, 'hello brave world');
      await tester.runAsync(() async {
        await tester.tap(find.text('Word counter').last);
        // Handler + output-dir creation do real IO.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Run another'), findsOneWidget);
      expect(
        hapticCalls.any((c) => c.contains('mediumImpact')),
        isTrue,
        reason: 'success should fire a medium haptic: $hapticCalls',
      );
      await tester.tap(find.text('Run another'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Run another'), findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField).first);
      expect(field.controller!.text, isEmpty);
    });

    testWidgets('haptics off means no success haptic', (tester) async {
      final store = Store()..haptics = false;
      await pumpTool(
        tester,
        ToolScreen(tool: toolById('word_counter'), store: store),
      );
      await tester.enterText(find.byType(TextField).first, 'one two');
      await tester.runAsync(() async {
        await tester.tap(find.text('Word counter').last);
        // Handler + output-dir creation do real IO.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Copy'), findsOneWidget);
      expect(hapticCalls, isEmpty);
    });
  });
}
