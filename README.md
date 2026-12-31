# Vorinkit

433 tools in one app — PDF, image, video, audio, archive & files, text &
writing, developer & data, units & converters, QR & barcode, security &
privacy, OCR & scanning, office & documents, color & design, and math,
date & time.

Tools run on your phone and your files are never uploaded. The only
exceptions: speech tools may use your phone maker's speech service
(which can process audio off-device depending on your settings), and
the store build shows small banner ads.

Honestly: 431 of the 433 tools work fully in this build. The other 2
(AI background removal with U2-Net/u2netp, Apache-2.0, and AI upscaling
with Real-ESRGAN general-x4v3, BSD-3-Clause) work after a one-time
9.4 MB model-pack download from the models' official sources, verified
by SHA-256 and run on-device with ONNX Runtime (MIT); the app says so
plainly instead of faking a result. 7z extraction
(LZMA/LZMA2/Copy, pure Dart) is built in. Video/audio converting and
editing use Android's built-in codecs (MediaCodec) plus the bundled
LAME 3.100 MP3 encoder (LGPL-2.0+, separate .so, source offer in
About/licences); a few formats depend on the phone (HEVC encode,
WebM, AVI) and fail with a plain message where unsupported.

## Features (1.4.0)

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
  Media/Archive tools are built in; the AI model pack is the future
  download. Nothing is faked.

## Flavors

- `store` — Play build with AdMob banner placements (test ad IDs until
  real ones are configured in `lib/core/ads_config.dart`).
- `simple` — no ads; internet only for user-tapped pack downloads.

```sh
flutter build apk --release --flavor simple
flutter build apk --release --flavor store
```

Release signing reads `hidden_signing/vorinkit/key.properties` outside
this repo when present; without it, local release builds fall back to
the debug key so they stay installable for testing.

Publisher: Orin Developers.
