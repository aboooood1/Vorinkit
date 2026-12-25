import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/ads_config.dart';
import '../core/i18n.dart';
import '../core/store.dart';
import 'home.dart';
import 'theme.dart';

/// Animated splash, then onboarding on first launch, then the app.
/// The native launch screen is static; this is the animated part.
class SplashGate extends StatefulWidget {
  final Store store;
  const SplashGate({super.key, required this.store});
  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    if (widget.store.reducedMotion) {
      _c.value = 1;
      _splashDone = true;
    } else {
      _c.forward();
      Timer(const Duration(milliseconds: 1250), () {
        if (mounted) setState(() => _splashDone = true);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final Widget page;
    if (!_splashDone) {
      page = _Splash(
        animation: _c,
        strings: VkStrings.of(store.language),
        key: const ValueKey('splash'),
      );
    } else if (!store.onboarded) {
      page = OnboardingPage(
        key: const ValueKey('onboarding'),
        store: store,
        onDone: () => setState(() {}),
      );
    } else {
      page = Shell(key: const ValueKey('shell'), store: store);
    }
    return Directionality(
      textDirection: VkStrings.of(store.language).direction,
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: store.reducedMotion ? 0 : 420),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.03),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        child: page,
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  final Animation<double> animation;
  final VkStrings strings;
  const _Splash({super.key, required this.animation, required this.strings});

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutBack,
    );
    final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: Center(
          child: FadeTransition(
            opacity: fade,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTransition(
                  scale: Tween(begin: 0.72, end: 1.0).animate(curved),
                  child: Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFF5A524), Color(0xFFC47F5A)],
                      ),
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFF5A524)
                              .withValues(alpha: 0.45),
                          blurRadius: 42,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: const Icon(
                      LucideIcons.wrench,
                      size: 52,
                      color: Color(0xFF201A12),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                const Text(
                  'Vorinkit',
                  style: TextStyle(
                    fontFamily: vkDisplay,
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  strings.splashTagline,
                  style: TextStyle(color: context.vkMuted, fontSize: 16),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OnboardingPage extends StatefulWidget {
  final Store store;
  final VoidCallback onDone;
  const OnboardingPage({super.key, required this.store, required this.onDone});
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pager = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _finish() {
    widget.store.completeOnboarding();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final strings = VkStrings.of(widget.store.language);
    final texts = strings.onboardingPages(kAdsEnabled);
    final icons = [
      LucideIcons.layoutGrid,
      LucideIcons.shield,
      LucideIcons.star,
    ];
    final pages = <(IconData, String, String)>[
      for (var i = 0; i < texts.length; i++)
        (icons[i], texts[i].$1, texts[i].$2),
    ];
    final last = _page == pages.length - 1;
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 16),
                      for (final (code, label) in [
                        ('en', 'English'),
                        ('ur', 'اردو'),
                        ('ar', 'العربية'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Pressable(
                            onTap: () => widget.store.setLanguage(code),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: widget.store.language == code
                                    ? VK.sand
                                    : context.vkCard,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: context.vkLine),
                              ),
                              child: Center(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: widget.store.language == code
                                        ? const Color(0xFF201A12)
                                        : context.vkText,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: _finish,
                        child: Text(
                          strings.skip,
                          style: TextStyle(color: context.vkMuted),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pager,
                      itemCount: pages.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (context, i) {
                        final (icon, title, body) = pages[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  color: VK.sand.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(28),
                                  border: Border.all(color: context.vkLine),
                                ),
                                child: Icon(
                                  icon,
                                  size: 44,
                                  color: context.vkSand,
                                ),
                              ),
                              const SizedBox(height: 30),
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: vkDisplay,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                body,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.vkMuted,
                                  fontSize: 16,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < pages.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: i == _page ? 26 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == _page ? context.vkSand : context.vkLine,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
                    child: Pressable(
                      onTap: () {
                        if (last) {
                          _finish();
                        } else {
                          _pager.nextPage(
                            duration: const Duration(milliseconds: 420),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          color: VK.sand,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Center(
                          child: Text(
                            last ? strings.getStarted : strings.next,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF201A12),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
