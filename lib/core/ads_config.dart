import 'dart:io' show Platform;

/// AdMob configuration.
///
/// IMPORTANT: these are Google's official TEST ad IDs. They show test ads
/// only and earn nothing. Before a Play release, Qasim must:
///  1. Create the app in his AdMob account and replace [adMobAppId] here
///     AND the `com.google.android.gms.ads.APPLICATION_ID` meta-data in
///     android/app/src/main/AndroidManifest.xml.
///  2. Create a banner ad unit and replace [bannerAdUnitId].
///  3. Set up UMP consent (GDPR/EEA) in AdMob and link the privacy policy.
///  4. Add app-ads.txt on the developer website and update Play Data safety
///     (advertising ID + ad interactions are collected by Google).
/// Build flavor: `store` = store build with the 4 AdMob placements;
/// `simple` = GitHub build, no ads anywhere (no SDK init, no consent,
/// no ad permissions in its manifest). See build report for commands.
// Android flavors set FLUTTER_APP_FLAVOR automatically. iOS has no
// flavor schemes yet, so the simple/GitHub iOS variant is built with
// --dart-define=VORINKIT_FLAVOR=simple (store is the default).
const String kAppFlavor = String.fromEnvironment(
  'VORINKIT_FLAVOR',
  defaultValue: String.fromEnvironment(
    'FLUTTER_APP_FLAVOR',
    defaultValue: 'store',
  ),
);
const bool kAdsEnabled = kAppFlavor != 'simple';

class AdsConfig {
  /// Google test app ID. Android value must also match the
  /// `com.google.android.gms.ads.APPLICATION_ID` meta-data in
  /// AndroidManifest.xml; iOS value must match `GADApplicationIdentifier`
  /// in ios/Runner/Info.plist. Replace all three with Qasim's real IDs.
  static String get adMobAppId => Platform.isIOS
      ? 'ca-app-pub-3940256099942544~1458002511' // Google iOS test app ID
      : 'ca-app-pub-3940256099942544~3347511713'; // Google Android test app ID

  /// Google test banner ad unit ID, per platform.
  static String get bannerAdUnitId => Platform.isIOS
      ? 'ca-app-pub-3940256099942544/2934735716' // Google iOS test banner
      : 'ca-app-pub-3940256099942544/9214589741'; // Google Android test banner

  static const bool usingTestAds = true;
}
