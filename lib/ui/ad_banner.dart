import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ads_config.dart';
import 'theme.dart';

/// Set true after UMP consent + Mobile Ads init (see main.dart).
final ValueNotifier<bool> adsReady = ValueNotifier<bool>(false);

/// One small inline adaptive banner (height capped at 90dp), placed only at:
/// end of Home scroll and after the 10th All-tools row, always with
/// clear matte space around it. Never anchored near the pill nav /
/// magic-plus, never on tool/processing/result screens (accidental-click
/// and deceptive-navigation risk). Starts collapsed; expands only when an
/// ad actually loads, so offline/no-fill leaves no empty box and nothing
/// tappable ever shifts.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});
  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  AdSize? _loadedSize;

  @override
  void initState() {
    super.initState();
    adsReady.addListener(_maybeLoad);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeLoad());
  }

  void _maybeLoad() {
    if (!kAdsEnabled || !adsReady.value || _ad != null || !mounted) return;
    final width = (MediaQuery.of(context).size.width - 72).truncate();
    if (width <= 0) return; // degenerate layout; retry on next frame
    final ad = BannerAd(
      adUnitId: AdsConfig.bannerAdUnitId,
      size: AdSize.getInlineAdaptiveBannerAdSize(width, 90),
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) async {
          final size = await (ad as BannerAd).getPlatformAdSize();
          if (mounted) setState(() => _loadedSize = size ?? ad.size);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _ad = null;
              _loadedSize = null;
            });
          }
        },
      ),
    );
    _ad = ad;
    ad.load();
  }

  @override
  void dispose() {
    adsReady.removeListener(_maybeLoad);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kAdsEnabled) return const SizedBox.shrink();
    final ad = _ad;
    final size = _loadedSize;
    if (ad == null || size == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ad',
            style: TextStyle(
              color: context.vkMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              border: Border.all(color: context.vkLine),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: SizedBox(
                width: size.width.toDouble(),
                height: size.height.toDouble(),
                child: AdWidget(ad: ad),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
