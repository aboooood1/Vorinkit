import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Vorinkit ember glassmorphism tokens (Getrix/Oxide family, v9 layout).
/// Warm frosted glass over soft ember/clay/olive ambient washes.
/// No neon, rainbow aurora or heavy glow (Qasim rejected that as too much);
/// translucency + backdrop blur + 1px light edge, contrast kept readable.
class VK {
  /// Android renders the same tokens flatter than iOS (Impeller/surface
  /// compositing + shorter aspect = weaker ambient behind glass), so
  /// Android gets richer washes, more saturated bands and softer,
  /// more translucent glass. iOS values stay exactly as shipped.
  static bool get isAndroid => defaultTargetPlatform == TargetPlatform.android;
  static const bg = Color(0xFF121216); // warm charcoal
  static const card = Color(0xFF1C1B19); // solid warm surface
  static const card2 = Color(0xFF24221F);
  static const ember = Color(0xFFF5A524); // ember amber, sparingly
  static const sand = ember; // legacy token name = ember accent
  static const steel = Color(0xFFC08552); // clay secondary (legacy name)
  static const bone = Color(0xFFF5F1EA); // warm off-white
  static const muted = Color(0xFFA89F93); // muted warm
  static const line = Color(0xFF2E2B27);

  // Light warm ember variant (muted, no glow).
  // WCAG contrast ratios (relative-luminance formula, see
  // [vkContrastRatio]; asserted in test/fix_ui_test.dart):
  //   dark:  bone/bg 16.60, bone/card 15.29, muted/bg 7.16,
  //          muted/card 6.59, ember/bg 9.16
  //   light: boneL/bgL 14.88, boneL/cardL 16.35, mutedL/bgL 6.16,
  //          mutedL/cardL 6.77, sandL/bgL 5.46, sandL/cardL 6.00
  // Primary text >= 4.5 and muted >= 3 in both modes, with headroom
  // for the ambient washes (worst light wash peak: boneL 11.42,
  // mutedL 4.73). The old light sandL (0xFFA66A08) was only 3.98 on
  // bgL and the old white glass borders were invisible on cream.
  static const bgL = Color(0xFFF6F1E7);
  static const cardL = Color(0xFFFFFCF5);
  static const sandL = Color(
    0xFF8A5606,
  ); // darker amber for light-mode contrast (5.46 on bgL)
  static const boneL = Color(0xFF211D18);
  static const mutedL = Color(0xFF63584B); // 6.16 on bgL
  // Warm taupe edge: visible on cream (1.61 vs bgL, 1.76 vs cardL)
  // where the old near-white line vanished. Decorative border, not text.
  static const lineL = Color(0xFFD3BE9C);

  static const bandColors = <Color>[
    Color(0xFFF0A832), // ember - PDF
    Color(0xFFC98A6B), // clay - Image
    Color(0xFFA3A380), // olive - Video
    Color(0xFFD9C08A), // sand - Audio
    Color(0xFFB08D9E), // mauve - Archive
    Color(0xFFB8AC97), // stone - Text
    Color(0xFF9DB38A), // sage - Dev
    Color(0xFFC2A878), // brass - Units
    Color(0xFFC47F5A), // terracotta - QR
    Color(0xFFC09A9A), // dusty rose - Security
    Color(0xFFA8B07E), // moss - OCR
    Color(0xFFB0A090), // taupe - Office
    Color(0xFFD9A05B), // apricot - Color
    Color(0xFFB5AC7D), // khaki - Math
  ];

  static ThemeData theme(bool dark) {
    final base = dark ? ThemeData.dark() : ThemeData.light();
    return base.copyWith(
      // Opaque scaffold colour: routes must never be transparent, or the
      // previous screen ghosts through during transitions. Each screen
      // paints AmbientBackground over this for the warm washes.
      scaffoldBackgroundColor: dark ? bg : bgL,
      dialogTheme: DialogThemeData(
        backgroundColor: dark
            ? const Color(0xE62A2723)
            : const Color(0xE6FFFCF5),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: dark ? const Color(0x33FFFFFF) : lineL),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      colorScheme: base.colorScheme.copyWith(
        primary: dark ? sand : sandL,
        secondary: steel,
        surface: dark ? card : cardL,
        onSurface: dark ? bone : boneL,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: dark ? bone : boneL,
        displayColor: dark ? bone : boneL,
        fontFamily: 'Inter',
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: dark ? sand : sandL,
        thumbColor: dark ? sand : sandL,
        inactiveTrackColor: dark ? line : lineL,
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        // Translucent glass fill; ambient wash shows through.
        fillColor: dark ? const Color(0x992A2723) : const Color(0xCCFFFCF5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: dark ? const Color(0x33FFFFFF) : lineL),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: dark ? const Color(0x33FFFFFF) : lineL),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: dark ? sand : sandL, width: 1.6),
        ),
        hintStyle: TextStyle(color: dark ? muted : mutedL),
      ),
    );
  }
}

/// Display font for headlines, band counts, oversized results.
const vkDisplay = 'SpaceGrotesk';

/// WCAG 2.x contrast ratio between two opaque colours (1.0–21.0).
/// Used by tests to keep the tokens above honest; translucent fills
/// should be alpha-blended over their background first.
double vkContrastRatio(Color a, Color b) {
  double lum(Color c) {
    double f(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  final la = lum(a), lb = lum(b);
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

extension VKX on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  // Translucent glass card fill (no per-row backdrop blur in long lists;
  // ambient wash shows through). Blended over the base bg, text
  // contrast is: dark glass bone 14.58 / muted 6.29; light glass
  // boneL 16.10 / mutedL 6.67 (Android light 16.06 / 6.65). Light
  // fill is nearer opaque than before: at 60% it blended to almost
  // the bg colour and cards looked washed out / borderless.
  Color get vkCard => VK.isAndroid
      ? (isDark ? const Color(0x8A2A2723) : const Color(0xCCFFFCF5))
      : (isDark ? const Color(0x9E2A2723) : const Color(0xD9FFFCF5));
  Color get vkText => isDark ? VK.bone : VK.boneL;
  Color get vkMuted => isDark ? VK.muted : VK.mutedL;
  // 1px edge: light highlight on dark glass; on cream a white edge is
  // invisible, so light mode uses the warm taupe line instead.
  Color get vkLine => isDark ? const Color(0x2EFFFFFF) : VK.lineL;
  Color get vkSand => isDark ? VK.sand : VK.sandL;
}

/// Warm ambient background: static soft ember/clay/olive radial washes
/// over the base colour, so translucent glass + blur actually read.
/// Subtle and static (no aurora, no animation, reduce-motion safe).
class AmbientBackground extends StatelessWidget {
  final bool dark;
  final Widget child;
  const AmbientBackground({super.key, required this.dark, required this.child});
  @override
  Widget build(BuildContext context) {
    Widget wash(Color c, double a, Alignment at, double size) {
      return Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: at,
              radius: size,
              colors: [
                c.withValues(alpha: a),
                c.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        // Background isolated so scrolling never repaints the washes.
        Positioned.fill(
          child: RepaintBoundary(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(color: dark ? VK.bg : VK.bgL),
                ),
                wash(
                  const Color(0xFFF5A524),
                  (dark ? 0.30 : 0.26) * (VK.isAndroid ? 1.45 : 1.0),
                  const Alignment(1.15, -0.95),
                  1.05,
                ), // ember, top-right
                wash(
                  const Color(0xFFC47F5A),
                  (dark ? 0.22 : 0.20) * (VK.isAndroid ? 1.4 : 1.0),
                  const Alignment(-1.25, -0.1),
                  1.0,
                ), // clay, mid-left
                wash(
                  const Color(0xFFA3A380),
                  (dark ? 0.18 : 0.18) * (VK.isAndroid ? 1.35 : 1.0),
                  const Alignment(0.75, 1.15),
                  1.1,
                ), // olive, bottom
                wash(
                  const Color(0xFFB08D9E),
                  (dark ? 0.12 : 0.12) * (VK.isAndroid ? 1.35 : 1.0),
                  const Alignment(-0.9, 0.85),
                  0.9,
                ), // mauve, lower-left
              ],
            ),
          ),
        ),
        child,
        // Status-bar scrim on every screen: content scrolls edge-to-edge
        // under the notification panel, so fade it out under the
        // clock/icons instead of colliding with them.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.of(context).padding.top + 20,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    (dark ? VK.bg : VK.bgL).withValues(alpha: 0.96),
                    (dark ? VK.bg : VK.bgL).withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Frosted ember-glass container with real backdrop blur.
/// Used for chrome (search, pill nav, sheets, back buttons) and,
/// with [tint], the Home category bands. Long lists use translucent
/// [VKX.vkCard] fills without per-row blur for scroll performance.
Widget _maybeBlur({
  required bool enabled,
  required double sigma,
  required Widget child,
}) {
  if (!enabled) return child;
  return BackdropFilter(
    filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    child: child,
  );
}

class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tint;
  final double blur;
  const Glass({
    super.key,
    required this.child,
    this.radius = 28,
    this.padding,
    this.margin,
    this.tint,
    this.blur = 26,
  });
  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    // Band tints stay mostly opaque for dark-text contrast (worst band
    // 4.38:1 dark / 6.39:1 light); chrome glass is far more translucent.
    // Android: saturate+lift band tints and keep them nearer opaque so
    // they read as rich as iOS (sampled iOS PDF band #E59C21 vs Android
    // #DA9E3F dark); chrome glass goes more translucent like iOS nav.
    Color? richTint;
    if (tint != null && VK.isAndroid) {
      final hsl = HSLColor.fromColor(tint!);
      richTint = hsl
          .withSaturation((hsl.saturation + 0.14).clamp(0.0, 1.0))
          .withLightness((hsl.lightness + 0.025).clamp(0.0, 1.0))
          .toColor();
    }
    final fill = tint != null
        ? (richTint ?? tint!).withValues(
            alpha: VK.isAndroid ? (dark ? 0.94 : 0.92) : (dark ? 0.88 : 0.85),
          )
        : VK.isAndroid
        ? (dark ? const Color(0x5926221F) : const Color(0x99FFFCF5))
        : dark
        ? const Color(0x7326221F)
        : const Color(0xB3FFFCF5);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: VK.isAndroid ? (dark ? 0.22 : 0.08) : (dark ? 0.28 : 0.10),
            ),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        // Tinted bands are ~94% opaque: backdrop blur under them is
        // invisible but costs a full blur pass per band while scrolling
        // (14 bands on Home = the scroll jank). Only chrome glass blurs,
        // capped at sigma 16.
        child: _maybeBlur(
          enabled: tint == null,
          sigma: blur > 16 ? 16 : blur,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              // Diagonal sheen: light catches the glass at top-left.
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(
                      alpha:
                          (tint != null ? 0.16 : 0.10) *
                          (VK.isAndroid ? 1.35 : 1.0),
                    ),
                    fill,
                  ),
                  fill,
                ],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                // Light glass needs a warm edge, not white-on-cream.
                color: VK.isAndroid
                    ? (dark ? const Color(0x52FFFFFF) : const Color(0x73A68B5F))
                    : dark
                    ? const Color(0x38FFFFFF)
                    : const Color(0x66A68B5F),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Press feedback: subtle scale + haptic tick (respecting settings via callback).
/// [semanticLabel] is required in spirit for icon-only children so screen
/// readers announce the action, not just "button". [selected] marks
/// toggle/chip state. Callers should still give icon-only targets at
/// least 48x48dp of tappable area (padding or a sized box).
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool? selected;
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.selected,
  });
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      // Own node, so the label never merges with neighbouring text.
      container: true,
      button: widget.onTap != null,
      enabled: widget.onTap != null,
      label: widget.semanticLabel,
      selected: widget.selected,
      // Merge so an icon-only child doesn't create a second, unlabelled
      // node next to the labelled button. Only pass a label on leaf
      // buttons, not containers holding other tappable children.
      child: ExcludeSemantics(
        excluding: widget.semanticLabel != null,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.975 : 1,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// App mark: ember rounded square, four dark warm shapes.
/// Staggered entrance: fade + rise + slight scale, delayed by [index].
/// Used for home header, category bands and tool rows so scrolling and
/// screen entry visibly animate. [enabled] false = instant (reduced motion).
class Entrance extends StatelessWidget {
  final int index;
  final bool enabled;
  final Widget child;
  const Entrance({
    super.key,
    this.index = 0,
    this.enabled = true,
    required this.child,
  });
  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final delay = (index * 70).clamp(0, 560);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 560 + delay),
      curve: Interval(delay / (560 + delay), 1, curve: Curves.easeOutCubic),
      builder: (_, v, child) => Opacity(
        opacity: v.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, 30 * (1 - v)),
          child: Transform.scale(scale: 0.97 + 0.03 * v, child: child),
        ),
      ),
      child: child,
    );
  }
}

class AppMark extends StatelessWidget {
  final double size;
  const AppMark({super.key, this.size = 40});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: VK.sand,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF201A12);
    final s = size.width;
    canvas.drawCircle(Offset(s * 0.32, s * 0.32), s * 0.13, p);
    canvas.drawRect(Rect.fromLTWH(s * 0.56, s * 0.19, s * 0.25, s * 0.25), p);
    final tri = Path()
      ..moveTo(s * 0.32, s * 0.56)
      ..lineTo(s * 0.46, s * 0.82)
      ..lineTo(s * 0.18, s * 0.82)
      ..close();
    canvas.drawPath(tri, p);
    final t = s * 0.07;
    canvas.drawRect(Rect.fromLTWH(s * 0.65 - t / 2, s * 0.56, t, s * 0.26), p);
    canvas.drawRect(Rect.fromLTWH(s * 0.56, s * 0.65 - t / 2, s * 0.26, t), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Count-up oversized number (Not Boring tactile result).
class CountUpText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final bool animate;
  const CountUpText({
    super.key,
    required this.text,
    required this.style,
    this.animate = true,
  });
  @override
  Widget build(BuildContext context) {
    if (!animate) return Text(text, style: style);
    final m = RegExp(r'^([\d.]+)(.*)$').firstMatch(text.trim());
    if (m == null) return Text(text, style: style);
    final target = double.tryParse(m.group(1)!) ?? 0;
    final suffix = m.group(2)!;
    final decimals = m.group(1)!.contains('.')
        ? m.group(1)!.split('.')[1].length
        : 0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 750),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) =>
          Text('${v.toStringAsFixed(decimals)}$suffix', style: style),
    );
  }
}

/// Animated processing indicator: rotating ember arc with a pulsing
/// core. Determinate when [progress] > 0, indeterminate otherwise.
class EmberSpinner extends StatefulWidget {
  final double size;
  final double progress;
  const EmberSpinner({super.key, this.size = 54, this.progress = 0});
  @override
  State<EmberSpinner> createState() => _EmberSpinnerState();
}

class _EmberSpinnerState extends State<EmberSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final pulse = 0.82 + 0.18 * (0.5 + 0.5 * (t * 2 - 1).abs());
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.rotate(
                angle: t * 6.283185307179586,
                child: CircularProgressIndicator(
                  value: widget.progress > 0 ? widget.progress : null,
                  strokeWidth: 4.5,
                  strokeCap: StrokeCap.round,
                  color: context.vkSand,
                  backgroundColor: context.vkLine,
                ),
              ),
              Transform.scale(
                scale: pulse,
                child: Container(
                  width: widget.size * 0.30,
                  height: widget.size * 0.30,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF8BC55), VK.ember],
                    ),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Processing card shown while a tool runs: spinner, status text,
/// progress bar and a Stop button. Animates in.
class ProcessingCard extends StatelessWidget {
  final String label;
  final double progress;
  final VoidCallback onStop;
  const ProcessingCard({
    super.key,
    required this.label,
    required this.progress,
    required this.onStop,
  });
  @override
  Widget build(BuildContext context) {
    return Entrance(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        decoration: BoxDecoration(
          color: context.vkCard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: context.vkLine),
        ),
        child: Column(
          children: [
            EmberSpinner(progress: progress),
            const SizedBox(height: 16),
            Text(
              label,
              softWrap: true,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              progress > 0
                  ? '${(progress * 100).round()}% · on your phone'
                  : 'Working on your phone…',
              style: TextStyle(color: context.vkMuted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress > 0 ? progress : null,
                minHeight: 7,
                color: context.vkSand,
                backgroundColor: context.vkLine,
              ),
            ),
            const SizedBox(height: 16),
            Pressable(
              semanticLabel: 'Stop',
              onTap: onStop,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.vkLine),
                ),
                child: const Center(
                  child: Text(
                    'Stop',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Error card with plain-language message, Retry and Dismiss.
/// Animates in so failures are noticed, not silent.
class ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final VoidCallback onDismiss;
  const ErrorCard({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onDismiss,
  });
  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFD98A8A);
    return Entrance(
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
        decoration: BoxDecoration(
          color: context.vkCard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: red.withValues(alpha: 0.65)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: red.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.error_outline_rounded,
                    color: red,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Something went wrong',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: onDismiss,
                  tooltip: 'Dismiss error',
                  icon: Icon(Icons.close_rounded, color: context.vkMuted),
                  // Keep a full 48dp tap target.
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              message,
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              Pressable(
                semanticLabel: 'Try again',
                onTap: onRetry,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: VK.sand,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(
                    child: Text(
                      'Try again',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF201A12),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Success header shown above a tool result, with a pop-in check.
class SuccessHeader extends StatelessWidget {
  const SuccessHeader({super.key});
  @override
  Widget build(BuildContext context) {
    return Entrance(
      child: Row(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 480),
            curve: Curves.elasticOut,
            builder: (_, v, child) =>
                Transform.scale(scale: v.clamp(0, 1.15), child: child),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFF8FBF7A).withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Color(0xFF8FBF7A),
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              header: true,
              child: const Text(
                'Done',
                softWrap: true,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Destructive-action confirmation: Cancel / Delete (red).
/// Every delete/clear/reset in the app goes through this so a
/// mistaken tap never destroys data.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String body,
  String cancelLabel = 'Cancel',
  String confirmLabel = 'Delete',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: const Color(0xFFD98A8A)),
          child: Text(
            confirmLabel,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
  return ok == true;
}
