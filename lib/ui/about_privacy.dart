import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/ads_config.dart';
import '../core/app_info.dart';
import 'theme.dart';

/// Push helper matching the tool-screen transition (fade + slight rise),
/// instant when the user picked Reduce motion in Settings.
void openInfoPage(
  BuildContext context,
  Widget page, {
  required bool reducedMotion,
}) {
  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: Duration(milliseconds: reducedMotion ? 0 : 320),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.045),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _InfoScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _InfoScaffold({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, top + 14, 20, 6),
              child: Row(
                children: [
                  Pressable(
                    semanticLabel: 'Back',
                    onTap: () => Navigator.of(context).pop(),
                    child: Glass(
                      radius: 16,
                      // 22 icon + 13 padding each side = 48dp target.
                      padding: const EdgeInsets.all(13),
                      child: Icon(
                        LucideIcons.chevronLeft,
                        size: 22,
                        color: context.vkText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      softWrap: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: vkDisplay,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20, 16, 20, bottom + 40),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String? heading;
  final List<String> paragraphs;
  const _Card({this.heading, required this.paragraphs});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.vkCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.vkLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (heading != null) ...[
            Text(
              heading!,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
          ],
          for (var i = 0; i < paragraphs.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Text(
              paragraphs[i],
              style: TextStyle(
                color: context.vkMuted,
                height: 1.5,
                fontSize: 15,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Full privacy policy, readable offline. Wording matches the hosted
/// policy (vorinkit-privacy-policy.md). The simple/GitHub version has
/// no ads, so its advertising section says exactly that instead.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _InfoScaffold(
      title: 'Privacy policy',
      children: [
        _Card(
          paragraphs: [
            'Effective date: 24 December 2026\n'
                'Publisher: $kPublisher\n'
                'Contact: $kContactEmail',
            'Vorinkit is a toolbox app with 433 tools. It is built so your '
                'files stay yours. This policy explains, in plain language, '
                'what the app does and does not do with your information.',
          ],
        ),
        const _Card(
          heading: 'The short version',
          paragraphs: [
            '• No account. You never sign up or log in.',
            '• Your files are never uploaded to us. PDFs, images, documents, '
                'recordings, scans and text you use in the tools are processed '
                'on your device.',
            '• The tools work on your device. One exception: speech to '
                'text and text to speech may use your phone maker\'s speech '
                'service, which can process speech off-device depending on '
                'your device and settings.',
            kAdsEnabled
                ? '• The app shows small banner ads (Google AdMob) to stay '
                      'free. AdMob collects some device and ad-related data, '
                      'explained below. We do not sell your personal information.'
                : '• This version has no ads. Vorinkit uses the internet '
                      'only when you download an extra pack from GitHub, '
                      'explained below. (Your phone maker\'s speech service, '
                      'if you use a speech tool, is separate and may use its '
                      'own connection.)',
            '• Extra packs (AI, Media) download from the official Vorinkit '
                'GitHub releases only when you tap Download. Nothing about '
                'you or your files is sent with that download.',
          ],
        ),
        const _Card(
          heading: 'What stays on your device',
          paragraphs: [
            'Everything you create or open with the tools stays on your device '
                'unless you choose to share or save it somewhere yourself: '
                'files, photos, documents and archives you pick; QR codes and '
                'barcodes you scan; documents you scan for text; voice '
                'recordings and text you type.',
            'Your favorites, history, theme and other settings are stored only '
                'in the app on your device. You can delete history inside the '
                'app at any time, and uninstalling the app removes this data.',
            'Orin Developers has no server that receives your files or tool '
                'content, and we cannot see them.',
          ],
        ),
        const _Card(
          heading: 'Camera, microphone, photos and files',
          paragraphs: [
            '• Camera is used only when you start a QR/barcode scan or '
                'document scan. Scans are processed on your device.',
            '• Microphone is used only for voice tools you start, such as '
                'the voice recorder and speech to text.',
            '• Photos and files are accessed only through the system '
                'picker, only for the items you choose. The app does not '
                'browse your photo library or storage on its own.',
            '• Speech to text and text to speech may use your phone '
                'maker\'s speech service, depending on your device and '
                'its settings, and that service may process speech '
                'off-device. That processing is done by your device '
                'provider under their terms, not by Orin Developers, '
                'and no audio is sent to us.',
            'You can withdraw camera or microphone permission at any time '
                'in your device Settings. Tools that do not need them keep '
                'working.',
          ],
        ),
        if (kAdsEnabled)
          const _Card(
            heading: 'Advertising (Google AdMob)',
            paragraphs: [
              'The free version of Vorinkit shows small banner ads provided by '
                  'Google AdMob. To serve and measure ads and prevent fraud, '
                  'Google automatically collects and shares with Google: your '
                  'device\'s IP address (which may estimate your general, '
                  'approximate location); ad interaction information such as '
                  'app launches, taps and ad views; diagnostic information '
                  'about app and ad performance; and device identifiers, '
                  'including your advertising ID.',
              'This data is encrypted in transit and is used for advertising, '
                  'analytics and fraud prevention. We do not receive your '
                  'name, email, files or tool content through ads.',
              'Your ad choices: where required by law (for example in the '
                  'EEA/UK), the app asks for your consent before personalized '
                  'ads are shown. You can change your choice later in '
                  'Settings → Privacy options. You can also reset or delete '
                  'your advertising ID, or opt out of ad personalization, in '
                  'your device Settings (Privacy → Ads, wording may vary).',
              'The tools work the same whether or not you consent to '
                  'personalized ads, and they work on your device with no ads loaded '
                  '(speech tools excepted, as explained above).',
            ],
          )
        else
          const _Card(
            heading: 'Advertising',
            paragraphs: [
              'This version of Vorinkit has no ads and no advertising '
                  'identifiers. Nothing about you is collected for '
                  'advertising. Vorinkit itself connects to the internet '
                  'only when you download an extra pack from GitHub, as '
                  'explained below; the only other possible off-device '
                  'processing is your phone maker\'s speech service if you '
                  'use a speech tool, as explained above.',
            ],
          ),
        const _Card(
          heading: 'Extra packs',
          paragraphs: [
            'Some tools need an extra pack (for example the AI and Media '
                'packs). Packs are published on the official Vorinkit '
                'GitHub releases (github.com/orindevs/Vorinkit). When you '
                'open Settings → Extra packs, the app fetches the pack '
                'list from GitHub; when you tap Download, it downloads '
                'that pack file from GitHub and checks it against its '
                'published SHA-256 hash before installing it on your '
                'device.',
            'That connection is a plain download: your files, tool '
                'content and settings are never sent. As with any '
                'download, GitHub can see your IP address and the file '
                'requested, under GitHub\'s own privacy terms. You can '
                'also import a pack zip you downloaded yourself instead; '
                'the app warns you when it cannot verify that file\'s '
                'source. Installed packs live only in the app on your '
                'device and can be deleted any time in Settings → Extra '
                'packs.',
          ],
        ),
        const _Card(
          heading: 'What we do not collect',
          paragraphs: [
            'We do not collect your name, email address, phone number, precise '
                'location, contacts, messages, photos, files, or browsing '
                'history. There is no account system, no analytics about which '
                'tools you use sent to us, and no crash reporting to Orin '
                'Developers. If you email us for support, we use your email '
                'address and message only to reply to you.',
          ],
        ),
        const _Card(
          heading: 'Children',
          paragraphs: [
            'Vorinkit is not designed for children and is intended for users '
                'aged 13 and over. We do not knowingly collect personal '
                'information from children. Ads are not directed at children.',
          ],
        ),
        const _Card(
          heading: 'Deleting your data',
          paragraphs: [
            'Because we hold no account and no server copy of your data, there '
                'is nothing for us to delete on request — your data is on your '
                'device, under your control. Delete history in the app, clear '
                'the app\'s storage in device Settings, or uninstall the app '
                'to remove local data.',
          ],
        ),
        const _Card(
          heading: 'Security',
          paragraphs: [
            'Tool processing happens locally on your device. Some tools let '
                'you encrypt text, files and notes with a password you choose; '
                'keep that password safe, because we cannot recover it for '
                'you. Protect your device with a screen lock.',
          ],
        ),
        const _Card(
          heading: 'Changes and contact',
          paragraphs: [
            'If we change this policy, we will update it and change the '
                'effective date above. Material changes will also be noted in '
                'the app\'s store listing where appropriate.',
            'Questions about privacy in Vorinkit: $kContactEmail '
                '($kPublisher).',
          ],
        ),
        const SizedBox(height: 22),
        Center(
          child: Column(
            children: [
              Text(
                'Made in Love with Pineapple 🍍',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 4),
              Text(
                '© 2026 Orin Developers',
                style: TextStyle(color: context.vkMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// About Vorinkit: version, honest tool count, publisher, licences.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _InfoScaffold(
      title: 'About',
      children: [
        Container(
          padding: const EdgeInsets.all(20),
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
                  const AppMark(size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vorinkit',
                          style: TextStyle(
                            fontFamily: vkDisplay,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Version $kAppVersion (build $kAppBuild)',
                          softWrap: true,
                          style: TextStyle(
                            color: context.vkMuted,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                kAdsEnabled
                    ? '433 tools — 431 work fully on your phone now and the 2 AI '
                          'tools work after a one-time 9.4 MB model-pack '
                          'download. PDF, '
                          'image, video, audio, text, developer, converter, '
                          'QR, security, scanning and more. Your files are '
                          'never uploaded. Internet is used by small banner '
                          'ads and by extra-pack downloads from GitHub when '
                          'you tap Download, and speech tools may use your '
                          'phone maker\'s speech service.'
                    : '433 tools — 431 work fully on your phone now and the 2 AI '
                          'tools work after a one-time 9.4 MB model-pack '
                          'download. PDF, '
                          'image, video, audio, text, developer, converter, '
                          'QR, security, scanning and more. Your files are '
                          'never uploaded. This version has no ads; internet '
                          'is used only when you download an extra pack from '
                          'GitHub, and speech tools may use your phone '
                          'maker\'s speech service.',
                style: TextStyle(
                  color: context.vkMuted,
                  height: 1.5,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Honestly: 431 of the 433 tools work fully in this build, '
                'and the 2 AI tools work after the model-pack download, '
                'including video/audio converting with your phone\'s own '
                'codecs and the LAME MP3 encoder (LGPL, see licences). '
                'AI tools run on your phone with ONNX Runtime (MIT) and '
                'U2-Net (Apache-2.0) / Real-ESRGAN (BSD-3-Clause) '
                'models (see licences). '
                'The app tells you plainly when a tool needs that download '
                '— no fake results, ever.',
                style: TextStyle(
                  color: context.vkMuted,
                  height: 1.5,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Card(
          heading: 'Made by',
          paragraphs: ['$kPublisher\nContact: $kContactEmail'],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: context.vkCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.vkLine),
          ),
          child: Pressable(
            semanticLabel: 'Open-source licences',
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Vorinkit',
              applicationVersion: kAppVersion,
            ),
            child: Row(
              children: [
                Icon(LucideIcons.fileText, color: context.vkSand),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'Open-source licences',
                    softWrap: true,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(LucideIcons.chevronRight, color: context.vkMuted),
              ],
            ),
          ),
        ),
        const SizedBox(height: 34),
        Center(
          child: Column(
            children: [
              Text(
                'Made in Love with Pineapple 🍍',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 4),
              Text(
                '© 2026 Orin Developers',
                style: TextStyle(color: context.vkMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
