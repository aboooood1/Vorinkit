import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';

import '../core/ads_config.dart';
import '../core/i18n.dart';
import '../core/incoming.dart';
import '../core/registry_data.dart';
import '../core/store.dart';
import '../core/kinds.dart';
import 'theme.dart';
import 'tool_screen.dart';
import 'about_privacy.dart';
import 'ad_banner.dart';
import 'outputs.dart';
import 'packs.dart';
import 'share_chooser.dart';

import 'package:google_mobile_ads/google_mobile_ads.dart';

IconData categoryIcon(String c) {
  switch (c) {
    case 'PDF':
      return LucideIcons.fileText;
    case 'Image':
      return LucideIcons.image;
    case 'Video':
      return LucideIcons.circlePlay;
    case 'Audio':
      return LucideIcons.audioLines;
    case 'Archive & files':
      return LucideIcons.folderArchive;
    case 'Text & writing':
      return LucideIcons.type;
    case 'Developer & data':
      return LucideIcons.codeXml;
    case 'Units & converters':
      return LucideIcons.arrowLeftRight;
    case 'QR & barcode':
      return LucideIcons.qrCode;
    case 'Security & privacy':
      return LucideIcons.shield;
    case 'OCR & scanning':
      return LucideIcons.scanText;
    case 'Office & documents':
      return LucideIcons.fileText;
    case 'Color & design':
      return LucideIcons.palette;
    case 'Math, date & time':
      return LucideIcons.calculator;
    default:
      return LucideIcons.wrench;
  }
}

void _playClick(Store store) {
  if (store.uiSounds) SystemSound.play(SystemSoundType.click);
}

/// Tablet guard: content never stretches past 1100 logical px.
class _Constrained extends StatelessWidget {
  final Widget child;
  const _Constrained({required this.child});
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1100),
      child: child,
    ),
  );
}

void _pushPage(BuildContext context, Store store, Widget page) {
  _playClick(store);
  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: Duration(milliseconds: store.reducedMotion ? 0 : 320),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0.06, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

void openTool(
  BuildContext context,
  Store store,
  ToolDef tool, {
  String? initialText,
  String? initialFilePath,
  String? initialFileName,
}) {
  _playClick(store);
  store.touchRecent(tool.id);
  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: Duration(milliseconds: store.reducedMotion ? 0 : 320),
      pageBuilder: (_, __, ___) => ToolScreen(
        tool: tool,
        store: store,
        initialText: initialText,
        initialFilePath: initialFilePath,
        initialFileName: initialFileName,
      ),
      transitionsBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
        );
        // Pages are opaque now, so fade + rise + scale is smooth,
        // no ghosting of the previous screen.
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.07),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween(begin: 0.97, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

class Shell extends StatefulWidget {
  final Store store;
  const Shell({super.key, required this.store});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0; // 0 home, 1 tools, 2 history, 3 settings
  StreamSubscription<Map<String, dynamic>>? _incomingSub;
  String? _lastIncomingSig;
  DateTime? _lastIncomingAt;

  void _haptic() {
    if (widget.store.haptics) HapticFeedback.selectionClick();
  }

  @override
  void initState() {
    super.initState();
    _incomingSub = Incoming.stream.listen(_handleIncoming);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await Incoming.initial();
      if (initial != null && mounted) _handleIncoming(initial);
    });
  }

  @override
  void dispose() {
    _incomingSub?.cancel();
    super.dispose();
  }

  void _handleIncoming(Map<String, dynamic> payload) {
    if (!mounted) return;
    // initial() and the stream may both deliver the launch payload.
    final sig = payload.toString();
    final now = DateTime.now();
    if (sig == _lastIncomingSig &&
        _lastIncomingAt != null &&
        now.difference(_lastIncomingAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastIncomingSig = sig;
    _lastIncomingAt = now;

    final action = payload['action'] as String?;
    final shareType = payload['shareType'] as String?;
    final text = payload['text'] as String?;
    final files =
        (payload['files'] as List?)?.whereType<String>().toList() ??
        const <String>[];
    final names =
        (payload['names'] as List?)?.whereType<String>().toList() ??
        const <String>[];

    if (action == 'search') {
      setState(() => _tab = 1);
      return;
    }
    if (action != null && action.startsWith('tool:')) {
      final id = action.substring(5);
      final tool = kTools.where((t) => t.id == id).firstOrNull;
      if (tool != null) openTool(context, widget.store, tool);
      return;
    }
    if (shareType != null || text != null || files.isNotEmpty) {
      showShareChooser(
        context,
        store: widget.store,
        shareType: shareType,
        text: text,
        files: files,
        names: names,
        onPick: (tool, sharedText, filePath) {
          if (!mounted) return;
          // Shared file is pre-selected in the tool, as if picked there.
          openTool(
            context,
            widget.store,
            tool,
            initialText: sharedText,
            initialFilePath: filePath,
            initialFileName: names.isNotEmpty ? names.first : null,
          );
        },
      );
    }
  }

  Future<void> _magicPlus() async {
    _haptic();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NewTaskSheet(store: widget.store),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final strings = VkStrings.of(store.language);
    final pages = [
      HomePage(store: store, onSeeAll: () => setState(() => _tab = 1)),
      ToolsPage(store: store),
      HistoryPage(store: store),
      SettingsPage(store: store),
    ];
    return Directionality(
      textDirection: strings.direction,
      child: Scaffold(
        body: AmbientBackground(
          dark: context.isDark,
          child: Stack(
            children: [
              // Tabs keep scroll/search state alive and cross-fade.
              for (var i = 0; i < pages.length; i++)
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: i != _tab,
                    child: AnimatedOpacity(
                      opacity: i == _tab ? 1 : 0,
                      duration: Duration(
                        milliseconds: store.reducedMotion ? 0 : 240,
                      ),
                      curve: Curves.easeOutCubic,
                      child: _Constrained(child: pages[i]),
                    ),
                  ),
                ),
              Positioned(
                left: 16,
                right: 16,
                bottom: MediaQuery.of(context).padding.bottom + 14,
                child: _Constrained(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: _pillNav(strings)),
                      const SizedBox(width: 14),
                      _plusButton(strings),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pillNav(VkStrings strings) {
    final items = <(IconData, String)>[
      (LucideIcons.house, strings.home),
      (LucideIcons.layoutGrid, strings.tools),
      (LucideIcons.history, strings.history),
      (LucideIcons.settings, strings.settings),
    ];
    return Glass(
      radius: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: _tab == i,
                label: items[i].$2,
                child: Pressable(
                  onTap: () {
                    _haptic();
                    _playClick(widget.store);
                    setState(() => _tab = i);
                  },
                  child: AnimatedContainer(
                    duration: Duration(
                      milliseconds: widget.store.reducedMotion ? 0 : 260,
                    ),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: _tab == i
                          ? VK.ember.withValues(
                              alpha: context.isDark ? 0.30 : 0.38,
                            )
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          items[i].$1,
                          size: 22,
                          color: _tab == i ? context.vkSand : context.vkMuted,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: _tab == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _tab == i ? context.vkText : context.vkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _plusButton(VkStrings strings) {
    return Semantics(
      button: true,
      label: strings.newTask,
      child: Pressable(
        onTap: _magicPlus,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF8BC55), VK.ember],
            ),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
            boxShadow: [
              BoxShadow(
                color: VK.ember.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(
            LucideIcons.plus,
            size: 32,
            color: Color(0xFF201A12),
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  final Store store;
  final VoidCallback onSeeAll;
  const HomePage({super.key, required this.store, required this.onSeeAll});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final strings = VkStrings.of(store.language);
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final favTools = kTools.where((t) => store.isFav(t.id)).toList();
    final q = _query.trim().toLowerCase();
    final results = q.isEmpty
        ? const <ToolDef>[]
        : kTools
              .where(
                (t) =>
                    t.name.toLowerCase().contains(q) ||
                    t.category.toLowerCase().contains(q),
              )
              .toList();
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 18,
        20,
        130,
      ),
      children: [
        Entrance(
          enabled: !store.reducedMotion,
          child: Row(
            children: [
              const AppMark(size: 46),
              const SizedBox(width: 13),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vorinkit',
                    style: TextStyle(
                      fontFamily: vkDisplay,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      height: 1.05,
                    ),
                  ),
                  Text(
                    strings.toolsOffline,
                    style: TextStyle(color: context.vkMuted, fontSize: 13),
                  ),
                ],
              ),
              const Spacer(),
              Glass(
                radius: 20,
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.shield, color: context.vkSand, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      strings.private,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 30),
        Entrance(
          index: 1,
          enabled: !store.reducedMotion,
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontFamily: vkDisplay,
                fontSize: VK.isAndroid ? 50 : 48,
                fontWeight: FontWeight.w700,
                letterSpacing: VK.isAndroid ? -1.2 : 0,
                height: 1.04,
                color: context.vkText,
              ),
              children: [
                TextSpan(text: strings.headlineA),
                TextSpan(
                  text: strings.headlineB,
                  style: TextStyle(color: context.vkSand),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          strings.homeSubtitle(kAdsEnabled),
          style: TextStyle(fontSize: 13, color: context.vkMuted),
        ),
        const SizedBox(height: 20),
        // Real search: typing filters tools right here on Home.
        Glass(
          radius: 30,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              icon: Icon(LucideIcons.search, color: context.vkMuted),
              hintText: strings.searchHint,
              hintStyle: TextStyle(color: context.vkMuted, fontSize: 16),
              // Glass pill is the container; the field itself must be
              // invisible or the theme draws a second box inside it.
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: strings.clearSearch,
                      icon: Icon(LucideIcons.x, color: context.vkMuted),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
        ),
        if (q.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            results.isEmpty
                ? strings.noMatch(_query)
                : strings.results(results.length),
            style: TextStyle(color: context.vkMuted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < results.length; i++)
            ToolRow(store: store, tool: results[i], index: i),
        ] else ...[
          const SizedBox(height: 22),
          _ToolOfDay(store: store, strings: strings),
          const SizedBox(height: 12),
          Pressable(
            onTap: () => _pushPage(context, store, PacksPage(store: store)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                color: context.vkCard,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: context.vkLine),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.package, color: context.vkSand, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      strings.packsNote,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, color: context.vkMuted),
                ],
              ),
            ),
          ),
          if (favTools.isNotEmpty) ...[
            const SizedBox(height: 26),
            Text(
              strings.favorites,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final t in favTools.take(8))
                  Pressable(
                    onTap: () => openTool(context, store, t),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: context.vkCard,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: context.vkLine),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.star,
                            size: 16,
                            color: context.vkSand,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            t.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 26),
          Builder(
            builder: (context) {
              final cats = store.visibleCategories(kCategories);
              Widget band(int i) => _Band(
                index: kCategories.indexOf(cats[i]),
                category: cats[i],
                count: kCategoryCounts[cats[i]]!,
                animate: !store.reducedMotion,
                onTap: () {
                  if (store.haptics) HapticFeedback.selectionClick();
                  _pushPage(
                    context,
                    store,
                    CategoryPage(store: store, category: cats[i]),
                  );
                },
              );
              if (!wide) {
                return Column(
                  children: [for (var i = 0; i < cats.length; i++) band(i)],
                );
              }
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 0,
                  mainAxisExtent: 92,
                ),
                itemCount: cats.length,
                itemBuilder: (_, i) => band(i),
              );
            },
          ),
        ],
        const AdBanner(),
      ],
    );
  }
}

/// Deterministic by calendar date, working (non-pack) tools only,
/// plus a rotating tip from the same day number.
class _ToolOfDay extends StatelessWidget {
  final Store store;
  final VkStrings strings;
  const _ToolOfDay({required this.store, required this.strings});

  @override
  Widget build(BuildContext context) {
    final working = kTools.where((t) => !isPackToolId(t.id)).toList();
    final now = DateTime.now();
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(2026, 1, 1)).inDays;
    final tool = working[day % working.length];
    final tip = strings.tips[day % strings.tips.length];
    return Entrance(
      index: 2,
      enabled: !store.reducedMotion,
      child: Pressable(
        onTap: () => openTool(context, store, tool),
        child: Glass(
          radius: 24,
          blur: 14,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.sparkles, color: context.vkSand, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    strings.toolOfDay.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.6,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tool.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          tool.category,
                          style: TextStyle(color: context.vkMuted),
                        ),
                      ],
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, color: context.vkMuted),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.lightbulb, color: context.vkSand, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${strings.tipLabel}: $tip',
                      style: TextStyle(
                        fontSize: 13,
                        color: context.vkMuted,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Band extends StatelessWidget {
  final int index;
  final String category;
  final int count;
  final bool animate;
  final VoidCallback onTap;
  const _Band({
    required this.index,
    required this.category,
    required this.count,
    required this.animate,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = VK.bandColors[index % VK.bandColors.length];
    final band = Semantics(
      button: true,
      label: '$category, $count tools',
      child: Pressable(
        onTap: onTap,
        child: Glass(
          radius: VK.isAndroid ? 24 : 20,
          blur: 14,
          tint: color,
          margin: EdgeInsets.only(bottom: VK.isAndroid ? 13 : 12),
          padding: EdgeInsets.symmetric(
            horizontal: 20,
            vertical: VK.isAndroid ? 19 : 18,
          ),
          child: Row(
            children: [
              Icon(
                categoryIcon(category),
                size: 28,
                color: const Color(0xFF201A12),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  category,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF201A12),
                  ),
                ),
              ),
              Text(
                '$count',
                style: const TextStyle(
                  fontFamily: vkDisplay,
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                  color: Color(0xFF201A12),
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Entrance(index: index, enabled: animate, child: band);
  }
}

class ToolRow extends StatelessWidget {
  final Store store;
  final ToolDef tool;
  final int index;
  const ToolRow({
    super.key,
    required this.store,
    required this.tool,
    this.index = 0,
  });
  @override
  Widget build(BuildContext context) => Entrance(
    index: index,
    enabled: !store.reducedMotion,
    child: AnimatedBuilder(
      animation: store,
      builder: (context, _) => _build(context),
    ),
  );

  Widget _build(BuildContext context) {
    final fav = store.isFav(tool.id);
    return Pressable(
      onTap: () => openTool(context, store, tool),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: context.vkCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.vkLine),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: VK
                    .bandColors[kCategories.indexOf(tool.category) %
                        VK.bandColors.length]
                    .withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                categoryIcon(tool.category),
                size: 21,
                color: context.vkSand,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tool.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tool.category,
                    style: TextStyle(fontSize: 13, color: context.vkMuted),
                  ),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: VkStrings.of(store.language).favoriteTool(tool.name, fav),
              child: Pressable(
                onTap: () {
                  if (store.haptics) HapticFeedback.selectionClick();
                  store.toggleFav(tool.id);
                },
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: AnimatedScale(
                      scale: fav ? 1.18 : 1,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.elasticOut,
                      child: Icon(
                        LucideIcons.star,
                        color: fav ? context.vkSand : context.vkMuted,
                      ),
                    ),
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

class CategoryPage extends StatelessWidget {
  final Store store;
  final String category;
  const CategoryPage({super.key, required this.store, required this.category});
  @override
  Widget build(BuildContext context) {
    final tools = kTools.where((t) => t.category == category).toList();
    final strings = VkStrings.of(store.language);
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: Directionality(
          textDirection: strings.direction,
          child: _Constrained(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    MediaQuery.of(context).padding.top + 14,
                    20,
                    6,
                  ),
                  child: Row(
                    children: [
                      Semantics(
                        button: true,
                        label: strings.back,
                        child: Pressable(
                          onTap: () => Navigator.of(context).pop(),
                          child: Glass(
                            radius: 24,
                            padding: const EdgeInsets.all(13),
                            child: const Icon(LucideIcons.arrowLeft, size: 22),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              category,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              strings.toolsOnPhone(tools.length),
                              style: TextStyle(color: context.vkMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                    children: [
                      for (var i = 0; i < tools.length; i++)
                        ToolRow(store: store, tool: tools[i], index: i),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ToolsPage extends StatefulWidget {
  final Store store;
  const ToolsPage({super.key, required this.store});
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  String _query = '';
  String _filter = 'All';

  @override
  Widget build(BuildContext context) {
    final strings = VkStrings.of(widget.store.language);
    final cats = widget.store.visibleCategories(kCategories);
    final filter = cats.contains(_filter) ? _filter : 'All';
    final q = _query.toLowerCase();
    final tools = kTools.where((t) {
      final okFilter = filter == 'All' || t.category == filter;
      final okQuery =
          q.isEmpty ||
          t.name.toLowerCase().contains(q) ||
          t.category.toLowerCase().contains(q) ||
          descOf(t).toLowerCase().contains(q);
      return okFilter && okQuery;
    }).toList();
    final showAd = tools.length > 10;
    // Lazy builder: 433 rows are only built as they scroll into view.
    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 18,
        20,
        130,
      ),
      itemCount: 1 + tools.length + (showAd ? 1 : 0) + (tools.isEmpty ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.allTools,
                style: const TextStyle(
                  fontFamily: vkDisplay,
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: strings.searchToolsHint,
                  prefixIcon: const Icon(LucideIcons.search),
                ),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final c in ['All', ...cats])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Pressable(
                          onTap: () => setState(() => _filter = c),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: filter == c ? VK.sand : context.vkCard,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: context.vkLine),
                            ),
                            child: Text(
                              c == 'All' ? strings.all : c,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: filter == c
                                    ? const Color(0xFF201A12)
                                    : context.vkText,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
          );
        }
        if (tools.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Text(
              strings.noMatch(_query),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.vkMuted, fontSize: 16),
            ),
          );
        }
        var i = index - 1;
        if (showAd && i == 10) return const AdBanner();
        if (showAd && i > 10) i -= 1;
        return ToolRow(store: widget.store, tool: tools[i], index: i % 12);
      },
    );
  }
}

class HistoryPage extends StatefulWidget {
  final Store store;
  const HistoryPage({super.key, required this.store});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String _query = '';
  String _filter = 'All'; // category name or All

  Store get store => widget.store;

  String _when(int at, VkStrings strings) {
    if (at <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(at);
    final now = DateTime.now();
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${strings.today} $hh:$mm';
    }
    return '${d.day}/${d.month}/${d.year} $hh:$mm';
  }

  String _categoryOf(HistoryEntry e) =>
      kTools.where((t) => t.id == e.toolId).firstOrNull?.category ?? '';

  Future<void> _confirmClear(VkStrings strings) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.clearHistoryTitle),
        content: Text(strings.clearHistoryBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.keep),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.clear),
          ),
        ],
      ),
    );
    if (ok == true) store.clearHistory();
  }

  @override
  Widget build(BuildContext context) {
    final strings = VkStrings.of(store.language);
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final presentCats = <String>{
          for (final e in store.history)
            if (_categoryOf(e).isNotEmpty) _categoryOf(e),
        };
        final cats = [
          for (final c in store.orderedCategories(kCategories))
            if (presentCats.contains(c)) c,
        ];
        final filter = cats.contains(_filter) ? _filter : 'All';
        // Keep the original index so delete hits the right entry.
        final entries = <(int, HistoryEntry)>[
          for (var i = 0; i < store.history.length; i++)
            if ((filter == 'All' || _categoryOf(store.history[i]) == filter) &&
                (q.isEmpty ||
                    store.history[i].toolName.toLowerCase().contains(q) ||
                    store.history[i].detail.toLowerCase().contains(q) ||
                    _categoryOf(store.history[i]).toLowerCase().contains(q)))
              (i, store.history[i]),
        ];
        final scans = <(int, String)>[
          for (var i = 0; i < store.scanHistory.length; i++)
            if (filter == 'All' &&
                (q.isEmpty || store.scanHistory[i].toLowerCase().contains(q)))
              (i, store.scanHistory[i]),
        ];
        final filtering = q.isNotEmpty || filter != 'All';
        return ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            MediaQuery.of(context).padding.top + 18,
            20,
            130,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.history,
                    style: const TextStyle(
                      fontFamily: vkDisplay,
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (store.history.isNotEmpty)
                  TextButton(
                    onPressed: () => _confirmClear(strings),
                    child: Text(strings.clearAll),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              strings.historySubtitle,
              style: TextStyle(color: context.vkMuted),
            ),
            const SizedBox(height: 16),
            Pressable(
              onTap: () => _pushPage(context, store, OutputsPage(store: store)),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: context.vkCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: context.vkLine),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.folderOpen, color: context.vkSand),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.outputs,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            strings.outputsSubtitle,
                            style: TextStyle(
                              fontSize: 13,
                              color: context.vkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(LucideIcons.chevronRight, color: context.vkMuted),
                  ],
                ),
              ),
            ),
            if (store.history.isNotEmpty || store.scanHistory.isNotEmpty) ...[
              const SizedBox(height: 16),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: strings.searchHistoryHint,
                  prefixIcon: const Icon(LucideIcons.search),
                ),
              ),
              if (cats.isNotEmpty) ...[
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final c in ['All', ...cats])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Pressable(
                            onTap: () => setState(() => _filter = c),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: filter == c ? VK.sand : context.vkCard,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(color: context.vkLine),
                              ),
                              child: Text(
                                c == 'All' ? strings.all : c,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: filter == c
                                      ? const Color(0xFF201A12)
                                      : context.vkText,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
            const SizedBox(height: 20),
            if (store.history.isEmpty && store.scanHistory.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 50),
                child: Column(
                  children: [
                    Icon(LucideIcons.history, size: 52, color: context.vkMuted),
                    const SizedBox(height: 14),
                    Text(
                      strings.historyEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.vkMuted, fontSize: 16),
                    ),
                  ],
                ),
              )
            else if (entries.isEmpty && scans.isEmpty && filtering)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Text(
                  strings.noHistoryMatch,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.vkMuted, fontSize: 16),
                ),
              ),
            for (final (i, entry) in entries)
              Pressable(
                onTap: () {
                  final tool = kTools
                      .where((t) => t.id == entry.toolId)
                      .firstOrNull;
                  if (tool != null) openTool(context, store, tool);
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: context.vkCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: context.vkLine),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.toolName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (entry.detail.isNotEmpty)
                              Text(
                                entry.detail,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.vkMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            if (_when(entry.at, strings).isNotEmpty)
                              Text(
                                _when(entry.at, strings),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.vkMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(LucideIcons.trash2, color: context.vkMuted),
                        tooltip: strings.deleteEntry,
                        onPressed: () async {
                          if (await confirmDestructive(
                            context,
                            title: strings.deleteEntry,
                            body: entry.toolName,
                            cancelLabel: strings.cancel,
                            confirmLabel: strings.delete,
                          )) {
                            store.deleteHistory(i);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            if (scans.isNotEmpty) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.scannedCodes,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (await confirmDestructive(
                        context,
                        title: strings.clearScans,
                        body: strings.clearHistoryBody,
                        cancelLabel: strings.cancel,
                        confirmLabel: strings.clear,
                      )) {
                        store.clearScans();
                      }
                    },
                    child: Text(strings.clearScans),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final (i, scan) in scans)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: context.vkCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: context.vkLine),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          scan,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        icon: Icon(LucideIcons.copy, color: context.vkMuted),
                        tooltip: strings.copyScan,
                        onPressed: () =>
                            Clipboard.setData(ClipboardData(text: scan)),
                      ),
                      IconButton(
                        icon: Icon(LucideIcons.trash2, color: context.vkMuted),
                        tooltip: strings.deleteScan,
                        onPressed: () async {
                          if (await confirmDestructive(
                            context,
                            title: strings.deleteScan,
                            body: scan,
                            cancelLabel: strings.cancel,
                            confirmLabel: strings.delete,
                          )) {
                            store.deleteScan(i);
                          }
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

class SettingsPage extends StatelessWidget {
  final Store store;
  const SettingsPage({super.key, required this.store});

  Widget _row(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    Widget trailing, {
    VoidCallback? onTap,
  }) {
    final card = Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: context.vkCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.vkLine),
      ),
      child: Row(
        children: [
          Icon(icon, color: context.vkSand),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 13, color: context.vkMuted),
                ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
    return onTap == null ? card : Pressable(onTap: onTap, child: card);
  }

  @override
  Widget build(BuildContext context) {
    final strings = VkStrings.of(store.language);
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 18,
        20,
        130,
      ),
      children: [
        Text(
          strings.settings,
          style: const TextStyle(
            fontFamily: vkDisplay,
            fontSize: 34,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 22),
        _row(
          context,
          LucideIcons.moon,
          strings.theme,
          strings.themeSubtitle,
          const SizedBox.shrink(),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              for (final (mode, label) in [
                (ThemeMode.system, strings.themeSystem),
                (ThemeMode.light, strings.themeLight),
                (ThemeMode.dark, strings.themeDark),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pressable(
                      onTap: () => store.setThemeMode(mode),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        decoration: BoxDecoration(
                          color: store.themeMode == mode
                              ? VK.sand
                              : context.vkCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: context.vkLine),
                        ),
                        child: Center(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: store.themeMode == mode
                                  ? const Color(0xFF201A12)
                                  : context.vkText,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _row(
          context,
          LucideIcons.languages,
          strings.language,
          strings.languageSubtitle,
          const SizedBox.shrink(),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              for (final (code, label) in [
                ('en', 'English'),
                ('ur', 'اردو'),
                ('ar', 'العربية'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pressable(
                      onTap: () => store.setLanguage(code),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        decoration: BoxDecoration(
                          color: store.language == code
                              ? VK.sand
                              : context.vkCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: context.vkLine),
                        ),
                        child: Center(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: store.language == code
                                  ? const Color(0xFF201A12)
                                  : context.vkText,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _row(
          context,
          LucideIcons.layoutDashboard,
          strings.customizeHome,
          strings.customizeHomeSubtitle,
          Icon(LucideIcons.chevronRight, color: context.vkMuted),
          onTap: () =>
              _pushPage(context, store, CustomizeHomePage(store: store)),
        ),
        _row(
          context,
          LucideIcons.folderOpen,
          strings.outputs,
          strings.outputsSubtitle,
          Icon(LucideIcons.chevronRight, color: context.vkMuted),
          onTap: () => _pushPage(context, store, OutputsPage(store: store)),
        ),
        _row(
          context,
          LucideIcons.package,
          strings.packs,
          strings.packsSubtitle,
          Icon(LucideIcons.chevronRight, color: context.vkMuted),
          onTap: () => _pushPage(context, store, PacksPage(store: store)),
        ),
        _row(
          context,
          LucideIcons.vibrate,
          strings.haptics,
          strings.hapticsSubtitle,
          Switch(
            value: store.haptics,
            activeThumbColor: VK.sand,
            onChanged: store.setHaptics,
          ),
        ),
        _row(
          context,
          LucideIcons.volume2,
          strings.uiSounds,
          strings.uiSoundsSubtitle,
          Switch(
            value: store.uiSounds,
            activeThumbColor: VK.sand,
            onChanged: (v) {
              store.setUiSounds(v);
              if (v) SystemSound.play(SystemSoundType.click);
            },
          ),
        ),
        _row(
          context,
          LucideIcons.accessibility,
          strings.reduceMotion,
          strings.reduceMotionSubtitle,
          Switch(
            value: store.reducedMotion,
            activeThumbColor: VK.sand,
            onChanged: store.setReducedMotion,
          ),
        ),
        _row(
          context,
          LucideIcons.lock,
          strings.privacyPolicy,
          strings.privacyPolicySubtitle,
          Icon(LucideIcons.chevronRight, color: context.vkMuted),
          onTap: () => openInfoPage(
            context,
            const PrivacyPolicyScreen(),
            reducedMotion: store.reducedMotion,
          ),
        ),
        if (kAdsEnabled)
          _row(
            context,
            LucideIcons.shieldCheck,
            strings.privacyOptions,
            strings.privacyOptionsSubtitle,
            Icon(LucideIcons.chevronRight, color: context.vkMuted),
            onTap: () async {
              // Only meaningful where UMP requires it; elsewhere the
              // form does nothing, so say so instead of a dead tap.
              try {
                final required = await ConsentInformation.instance
                    .getPrivacyOptionsRequirementStatus();
                if (required == PrivacyOptionsRequirementStatus.required) {
                  await ConsentForm.showPrivacyOptionsForm((error) {
                    if (error != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Ad privacy options could not be opened: ${error.message}',
                          ),
                        ),
                      );
                    }
                  });
                } else if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'No ad consent choices are required in your region.',
                      ),
                    ),
                  );
                }
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Ad privacy options are not available right now.',
                      ),
                    ),
                  );
                }
              }
            },
          ),
        _row(
          context,
          LucideIcons.info,
          strings.about,
          strings.aboutSubtitle,
          Icon(LucideIcons.chevronRight, color: context.vkMuted),
          onTap: () => openInfoPage(
            context,
            const AboutScreen(),
            reducedMotion: store.reducedMotion,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: context.vkCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.vkLine),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppMark(size: 38),
                  const SizedBox(width: 12),
                  const Text(
                    'Vorinkit',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                strings.aboutBody(kAdsEnabled),
                style: TextStyle(color: context.vkMuted, height: 1.45),
              ),
              const SizedBox(height: 14),
              Pressable(
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Vorinkit',
                ),
                child: Text(
                  strings.licences,
                  style: TextStyle(
                    color: context.vkSand,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 34),
        const Center(
          child: Column(
            children: [
              Text(
                'Made in Love with Pineapple 🍍',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 4),
              Text(
                '© 2026 Orin Developers',
                style: TextStyle(color: VK.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Reorder / hide Home categories. Persisted in Store; Home bands and
/// the Tools filter respect it, search still finds everything.
class CustomizeHomePage extends StatelessWidget {
  final Store store;
  const CustomizeHomePage({super.key, required this.store});

  void _move(List<String> cats, int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= cats.length) return;
    final next = List<String>.of(cats);
    final item = next.removeAt(i);
    next.insert(j, item);
    store.setCategoryOrder(next);
  }

  @override
  Widget build(BuildContext context) {
    final strings = VkStrings.of(store.language);
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: Directionality(
          textDirection: strings.direction,
          child: _Constrained(
            child: AnimatedBuilder(
              animation: store,
              builder: (context, _) {
                final cats = store.orderedCategories(kCategories);
                return Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        MediaQuery.of(context).padding.top + 14,
                        20,
                        6,
                      ),
                      child: Row(
                        children: [
                          Semantics(
                            button: true,
                            label: strings.back,
                            child: Pressable(
                              onTap: () => Navigator.of(context).pop(),
                              child: Glass(
                                radius: 24,
                                padding: const EdgeInsets.all(13),
                                child: const Icon(
                                  LucideIcons.arrowLeft,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              strings.customizeHome,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              if (await confirmDestructive(
                                context,
                                title: strings.reset,
                                body: strings.customizeNote,
                                cancelLabel: strings.cancel,
                                confirmLabel: strings.reset,
                              )) {
                                store.resetCategories();
                              }
                            },
                            child: Text(strings.reset),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                        children: [
                          Text(
                            strings.customizeNote,
                            style: TextStyle(
                              color: context.vkMuted,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          for (var i = 0; i < cats.length; i++)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: context.vkCard,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: context.vkLine),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    categoryIcon(cats[i]),
                                    color: context.vkSand,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      cats[i],
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color:
                                            store.hiddenCategories.contains(
                                              cats[i],
                                            )
                                            ? context.vkMuted
                                            : context.vkText,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(LucideIcons.chevronUp),
                                    tooltip: strings.moveUp(cats[i]),
                                    onPressed: i == 0
                                        ? null
                                        : () => _move(cats, i, -1),
                                  ),
                                  IconButton(
                                    icon: const Icon(LucideIcons.chevronDown),
                                    tooltip: strings.moveDown(cats[i]),
                                    onPressed: i == cats.length - 1
                                        ? null
                                        : () => _move(cats, i, 1),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      store.hiddenCategories.contains(cats[i])
                                          ? LucideIcons.eyeOff
                                          : LucideIcons.eye,
                                      color:
                                          store.hiddenCategories.contains(
                                            cats[i],
                                          )
                                          ? context.vkMuted
                                          : context.vkSand,
                                    ),
                                    tooltip:
                                        store.hiddenCategories.contains(cats[i])
                                        ? strings.showCategory(cats[i])
                                        : strings.hideCategory(cats[i]),
                                    onPressed: () =>
                                        store.toggleHiddenCategory(cats[i]),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Magic-plus sheet: morphs up from the + button (Things pattern).
class NewTaskSheet extends StatelessWidget {
  final Store store;
  const NewTaskSheet({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final strings = VkStrings.of(store.language);
    final recents = store.recents
        .map((id) => kTools.where((t) => t.id == id).firstOrNull)
        .whereType<ToolDef>()
        .take(4)
        .toList();
    void go(ToolDef t) {
      Navigator.of(context).pop();
      openTool(context, store, t);
    }

    ToolDef byId(String id) => kTools.firstWhere((t) => t.id == id);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Glass(
        radius: 32,
        padding: EdgeInsets.fromLTRB(
          22,
          14,
          22,
          30 + MediaQuery.of(context).padding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: context.vkMuted.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.newTask,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: strings.close,
                  child: Pressable(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: context.vkCard,
                        shape: BoxShape.circle,
                        border: Border.all(color: context.vkLine),
                      ),
                      child: const Icon(LucideIcons.x, size: 20),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _sheetRow(
              context,
              LucideIcons.filePlus2,
              'Merge PDF files',
              () => go(byId('merge_pdf')),
            ),
            _sheetRow(
              context,
              LucideIcons.scanText,
              'Scan document',
              () => go(byId('document_scanner')),
            ),
            _sheetRow(
              context,
              LucideIcons.clipboardPaste,
              'Paste text',
              () async {
                // Actually paste: read the clipboard and pre-fill the
                // word counter with it.
                final data = await Clipboard.getData('text/plain');
                if (!context.mounted) return;
                Navigator.of(context).pop();
                openTool(
                  context,
                  store,
                  byId('word_counter'),
                  initialText: data?.text ?? '',
                );
              },
            ),
            if (recents.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                strings.recent,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6,
                  color: context.vkMuted,
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < recents.length; i++)
                ToolRow(store: store, tool: recents[i], index: i),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sheetRow(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return Pressable(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: context.vkCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.vkLine),
        ),
        child: Row(
          children: [
            Icon(icon, color: context.vkSand),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(LucideIcons.chevronRight, color: context.vkMuted),
          ],
        ),
      ),
    );
  }
}
