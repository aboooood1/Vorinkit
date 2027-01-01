#!/usr/bin/env python3
"""Remove Google Mobile Ads (AdMob) from Vorinkit.

- drops the google_mobile_ads dependency from pubspec.yaml
- deletes the banner widget (lib/ui/ad_banner.dart)
- removes the UMP consent init, the consent settings row and the AdMob
  metadata from AndroidManifest.xml
- leaves kAdsEnabled as a plain false constant so the copy that talks about
  "no ads in this version" is the one that renders

Idempotent.
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent


def edit(rel, pairs, must=True):
    p = ROOT / rel
    s = p.read_text(encoding='utf-8')
    before = s
    for old, new in pairs:
        if old in s:
            s = s.replace(old, new)
        elif must:
            print(f'  WARN {rel}: pattern not found -> {old[:60]!r}')
    p.write_text(s, encoding='utf-8')
    print(rel, 'changed' if s != before else 'unchanged')


def delete(rel):
    p = ROOT / rel
    if p.exists():
        p.unlink()
        print(rel, 'deleted')


# ---- pubspec -------------------------------------------------------------
edit('pubspec.yaml', [
    ('  google_mobile_ads: ^9.3.0\n', ''),
])

# ---- banner widget -------------------------------------------------------
delete('lib/ui/ad_banner.dart')

# ---- ads_config: keep only the constant the copy depends on --------------
(ROOT / 'lib/core/ads_config.dart').write_text(
    "/// Vorinkit ships without advertising: the Google Mobile Ads SDK, the\n"
    "/// banner widget, the UMP consent flow and the AdMob manifest entries\n"
    "/// are all removed from this build.\n"
    "const bool kAdsEnabled = false;\n",
    encoding='utf-8',
)
print('lib/core/ads_config.dart rewritten')

# ---- main.dart -----------------------------------------------------------
edit('lib/main.dart', [
    ("import 'package:google_mobile_ads/google_mobile_ads.dart';\n", ''),
    ("import 'ui/ad_banner.dart';\n", ''),
    ('  // Ads, user-tapped pack downloads from GitHub (and the phone\n'
     '  // maker\'s speech service, if the user opens a speech tool) are the\n'
     '  // only possible network use. The banner\n'
     '  // collapses when there is no connection or no fill.\n'
     '  // UMP consent gate first (GDPR/EEA), async so tools open immediately.\n'
     '  if (kAdsEnabled) unawaited(_initAds());\n',
     '  // The only network use is a user-tapped pack download from GitHub\n'
     '  // (and the phone maker\'s speech service, if the user opens a speech\n'
     '  // tool). There are no ads in this build.\n'),
])

# drop the _initAds function
main = ROOT / 'lib/main.dart'
s = main.read_text(encoding='utf-8')
s2 = re.sub(r"Future<void> _initAds\(\) async \{.*?\n\}\n\n", '', s, count=1, flags=re.S)
if s2 == s:
    print('  WARN main.dart: _initAds block not found')
main.write_text(s2, encoding='utf-8')
print('lib/main.dart _initAds removed' if s2 != s else 'lib/main.dart unchanged')

# ---- home.dart -----------------------------------------------------------
home = ROOT / 'lib/ui/home.dart'
s = home.read_text(encoding='utf-8')
s = s.replace("import 'package:google_mobile_ads/google_mobile_ads.dart';\n", '')
s = s.replace("import 'ad_banner.dart';\n", '')
s = s.replace("import 'ad_banner.dart';\n", '')
s = s.replace('final showAd = tools.length > 10;', 'const showAd = false;')
s = s.replace('        const AdBanner(),\n', '')
s = s.replace('        if (showAd && i == 10) return const AdBanner();\n', '')
# consent settings row
s = re.sub(
    r"        if \(kAdsEnabled\)\n          _row\(\n            context,\n            LucideIcons\.shieldCheck,.*?\n          \),\n        _row\(\n          context,\n          LucideIcons\.info,",
    "        _row(\n          context,\n          LucideIcons.info,",
    s, count=1, flags=re.S)
home.write_text(s, encoding='utf-8')
print('lib/ui/home.dart rewritten')

# ---- manifest ------------------------------------------------------------
man = ROOT / 'android/app/src/main/AndroidManifest.xml'
s = man.read_text(encoding='utf-8')
s = re.sub(r"\n *<!-- Google AdMob TEST app ID\..*?-->\n *<meta-data\n[^>]*?/>\n", '\n', s, count=1, flags=re.S)
s = s.replace(
    '    <!-- Ads (store flavor), extra-pack downloads from GitHub when the\n'
    '         user taps Download, and the phone maker\'s speech service are\n'
    '         the only possible network use; files are never uploaded. -->\n',
    '    <!-- Extra-pack downloads from GitHub when the user taps Download,\n'
    '         and the phone maker\'s speech service, are the only possible\n'
    '         network use; files are never uploaded. No ads. -->\n')
man.write_text(s, encoding='utf-8')
print('AndroidManifest.xml rewritten')

print('leftover references:')
for rel in ['lib/main.dart', 'lib/ui/home.dart', 'lib/ui/about_privacy.dart', 'lib/core/ads_config.dart']:
    s = (ROOT / rel).read_text(encoding='utf-8')
    for token in ('google_mobile_ads', 'MobileAds', 'ConsentInformation', 'AdBanner', 'adMobAppId'):
        if token in s:
            print('  ', rel, '->', token)
