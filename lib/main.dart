import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'core/ads_config.dart';
import 'core/store.dart';
import 'ui/onboarding.dart';
import 'ui/ad_banner.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // LAME MP3 encoder (LGPL-2.0+): credit + source offer in licences.
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['LAME MP3 encoder'],
      '''
Vorinkit bundles the LAME 3.100 MP3 encoder as a separate shared
library (libvorinkit_lame.so), dynamically linked, under the GNU
Lesser General Public License v2.0 or later. LAME is copyright the
LAME project (lame.sourceforge.io). The full licence text ships in
the app at assets/licenses/lame-LGPL.txt. Corresponding source
(LAME 3.100, unmodified) is available from
https://downloads.sourceforge.net/project/lame/lame/3.100/lame-3.100.tar.gz
and on request from the publisher. You may replace the shared
library with your own build of LAME.''',
    );
  });
  // ONNX Runtime (MIT) + AI pack models (U2-Net Apache-2.0,
  // Real-ESRGAN BSD-3-Clause): credits in licences. Models are
  // user-downloaded pack files, never bundled.
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['ONNX Runtime'],
      '''
Vorinkit bundles ONNX Runtime 1.28.0 for on-device AI inference,
under the MIT License. Copyright (c) Microsoft Corporation. The
full licence text ships in the app at
assets/licenses/onnxruntime-MIT.txt. Source:
https://github.com/microsoft/onnxruntime''',
    );
    yield const LicenseEntryWithLineBreaks(
      ['U2-Net (u2netp model)'],
      '''
The background-removal AI pack model is U2-Net (u2netp) by Xuebin
Qin et al. (https://github.com/xuebinqin/U-2-Net), under the Apache
License 2.0. The full licence text ships in the app at
assets/licenses/u2net-Apache-2.0.txt. Model file downloaded when
you install the pack:
https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx''',
    );
    yield const LicenseEntryWithLineBreaks(
      ['Real-ESRGAN (realesr-general-x4v3 model)'],
      '''
The image-upscaling AI pack model is Real-ESRGAN
(realesr-general-x4v3) by Xintao Wang et al.
(https://github.com/xinntao/Real-ESRGAN), under the BSD 3-Clause
License. Copyright (c) 2021, Xintao Wang. The full licence text
ships in the app at assets/licenses/realesrgan-BSD-3-Clause.txt.
Model file downloaded when you install the pack:
https://huggingface.co/skillsafe-ai/realesr-general-x4v3/resolve/main/model.onnx''',
    );
  });
  LucideIcons.forceCompileTimeTreeShaking();
  await pdfrxFlutterInitialize();
  // Ads, user-tapped pack downloads from GitHub (and the phone
  // maker's speech service, if the user opens a speech tool) are the
  // only possible network use. The banner
  // collapses when there is no connection or no fill.
  // UMP consent gate first (GDPR/EEA), async so tools open immediately.
  if (kAdsEnabled) unawaited(_initAds());
  unawaited(_cleanOldOutputs());
  final store = Store();
  await store.load();
  runApp(VorinkitApp(store: store));
}

class VorinkitApp extends StatelessWidget {
  final Store store;
  const VorinkitApp({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final platform = MediaQuery.platformBrightnessOf(context);
        final dark = switch (store.themeMode) {
          ThemeMode.dark => true,
          ThemeMode.light => false,
          ThemeMode.system => platform == Brightness.dark,
        };
        // Edge-to-edge like iOS: ambient wash flows seamlessly under
        // status + navigation bars (kills Android's grey status band
        // in light mode and the solid nav strip in dark).
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: dark
                ? Brightness.light
                : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          ),
        );
        return MaterialApp(
          title: 'Vorinkit',
          debugShowCheckedModeBanner: false,
          theme: VK.theme(false),
          darkTheme: VK.theme(true),
          themeMode: store.themeMode,
          // No AmbientBackground here: every screen paints its own, so
          // routes are opaque (no ghosting) and washes paint once.
          home: SplashGate(store: store),
        );
      },
    );
  }
}

Future<void> _initAds() async {
  try {
    final params = ConsentRequestParameters();
    final completer = Completer<void>();
    void done() {
      if (!completer.isCompleted) completer.complete();
    }

    ConsentInformation.instance.requestConsentInfoUpdate(params, () async {
      try {
        await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
      } catch (_) {
        // Consent form failed: never hang ad init on it.
      } finally {
        done();
      }
    }, (_) => done());
    // Belt and braces: a consent callback that never fires must not
    // block ads (or anything else) forever.
    await completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {},
    );
    if (await ConsentInformation.instance.canRequestAds()) {
      await MobileAds.instance.initialize();
      adsReady.value = true;
    }
  } catch (_) {
    // Offline or consent unavailable: app works fully, banner stays hidden.
  }
}

/// Delete tool outputs older than 7 days so results don't pile up in
/// app storage forever. Only ever touches the app's own outputs dir;
/// anything the user saved/shared elsewhere is untouched.
Future<void> _cleanOldOutputs() async {
  try {
    final docs = await getApplicationDocumentsDirectory();
    final outDir = Directory('${docs.path}/outputs');
    if (!await outDir.exists()) return;
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    await for (final entity in outDir.list()) {
      try {
        if (entity is File && (await entity.stat()).modified.isBefore(cutoff)) {
          await entity.delete();
        }
      } catch (_) {}
    }
  } catch (_) {}
}
