<p align="center"><img src="docs/assets/logo.png" alt="Vorinkit — 433 offline tools by Orin Developers" width="128"></p>

# Vorinkit

433 tools in one app — PDF, image, video, audio, archive & files, text &
writing, developer & data, units & converters, QR & barcode, security &
privacy, OCR & scanning, office & documents, color & design, and math,
date & time.

Tools run on your phone and your files are never uploaded. The only
exceptions: speech tools may use your phone maker's speech service
(which can process audio off-device depending on your settings), and
the store build shows small banner ads.

Honestly: 395 of the 433 tools work fully in this build. The other 38
(mostly video conversion, a few compressed-audio conversions, AI image
tools) need an extra pack; the app says so plainly instead of faking
a result. 7z extraction (LZMA/LZMA2/Copy, pure Dart) is built in.

## Features (1.2.0)

- Home-screen widget and app shortcuts (Search, Scan QR, Remove EXIF,
  Compress image); share images/PDFs/text into Vorinkit from other apps
  and pick a relevant tool, file pre-loaded.
- Batch mode for single-file tools (up to 20 files, per-file results),
  consistent copy/share/save/open actions and Run another.
- Output manager (share/save/delete past results), history search and
  category filter, tool of the day, customizable home categories.
- English/Urdu/Arabic interface chrome with RTL (tool names stay
  English), optional UI sounds, tablet layout, accessibility labels.
- Pack manager: extra packs download from GitHub Releases
  (orindevs/Vorinkit, packs-v1) with SHA-256 verification, progress,
  cancel, delete, and manual zip import. Both flavors can download;
  simple stays ad-free and uses internet only for pack downloads.
  Pack engines (AI/Media) are not implemented yet — installing a pack
  saves its data, tools unlock in a future update, nothing is faked.

## Flavors

- `store` — Play build with AdMob banner placements (test ad IDs until
  real ones are configured in `lib/core/ads_config.dart`).
- `simple` — no ads, no internet permission.

```sh
flutter build apk --release --flavor simple
flutter build apk --release --flavor store
```

Release signing reads `hidden_signing/vorinkit/key.properties` outside
this repo when present; without it, local release builds fall back to
the debug key so they stay installable for testing.

Publisher: Orin Developers.
