# Vorinkit extra packs

`packs.json` in this folder is the pack manifest the app fetches from
`https://raw.githubusercontent.com/orindevs/Vorinkit/main/packs/packs.json`
(Settings → Extra packs, and the two AI tools). It lists one pack today:
the **AI pack**. Media and Archive/7z tools are built into the app and
must **not** be published as downloadable packs.

The AI pack is not hosted by Vorinkit: the app downloads its two model
files directly from their official upstream URLs, verifies each file's
exact size and SHA-256, and only then installs them into
`<app support>/packs/ai/` (recorded in `<app support>/packs/installed.json`
with per-file hashes). A tampered, truncated or cancelled download
installs nothing. The same entry (URLs + hashes) is embedded in the app
(`kAiPackInfo` in `lib/core/pack_manager.dart`), so the pack can be
downloaded and verified even if the manifest cannot be fetched, and a
manually imported zip containing exactly the two model files is
verified against the embedded hashes.

## AI pack contents, licences and attribution

Total download: 9,441,289 bytes (9.4 MB). Models run on the phone;
photos are never uploaded.

### `u2netp.onnx` — background removal (4,574,861 bytes)

- SHA-256: `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8`
- Download: https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx
- Model: U2-Net (u2netp, the lightweight variant), Apache License 2.0.
  U2-Net is by Xuebin Qin et al. ("U2-Net: Going Deeper with Nested
  U-Structure for Salient Object Detection").
- ONNX distribution: the rembg project by Daniel Gatis, MIT License.

### `realesr-general-x4v3.onnx` — AI upscaling (4,866,428 bytes)

- SHA-256: `a946f7a9397021b9b6b7e71df3d2821b04cc09ff244423b7ca79cb191ce4a00e`
- Download: https://huggingface.co/skillsafe-ai/realesr-general-x4v3/resolve/main/model.onnx
- Model: Real-ESRGAN (realesr-general-x4v3), BSD 3-Clause License,
  Copyright (c) 2021, Xintao Wang. Real-ESRGAN is by Xintao Wang et al.
- ONNX conversion: skillsafe-ai (Hugging Face `skillsafe-ai/realesr-general-x4v3`).

Licence texts: Apache-2.0 <https://www.apache.org/licenses/LICENSE-2.0>,
MIT <https://opensource.org/license/mit>,
BSD-3-Clause <https://opensource.org/license/bsd-3-clause>. The models
are downloaded by the user from upstream at install time; they are not
bundled in the app or in this repository.

## Manifest format (`packs.json`)

Two entry shapes are supported (see `lib/core/pack_manager.dart`):

### Multi-file pack (the AI pack)

```json
{
  "packs": [
    {
      "id": "ai",
      "name": "AI pack",
      "version": "1.0.0",
      "minAppVersion": "1.4.0",
      "tools": ["remove_image_background_ai_pack", "upscale_image_ai_pack"],
      "files": [
        {
          "name": "u2netp.onnx",
          "url": "https://…/u2netp.onnx",
          "sha256": "<64 lowercase hex chars>",
          "size": 4574861
        }
      ],
      "size": 9441289
    }
  ]
}
```

Rules the app enforces:

- `id` is lowercase letters/digits/`-`/`_`; no duplicate ids.
- Each file `name` is a plain file name installed at the pack root
  (no directories/traversal; `manifest.json`/`installed.json` are
  reserved); no duplicate file names.
- Each file `url` must be https, `size` must be positive, and
  `sha256` must be the real hash — every file is verified before the
  pack installs, and one bad file rejects the whole pack.
- `size` (optional) must equal the sum of the file sizes.
- `minAppVersion` blocks installs on older app builds. `tools` lists
  the tool ids the pack belongs to.
- A multi-file entry must not also carry a single-zip `url`/`sha256`.

On install the app writes a generated `manifest.json` next to the
files and records the pack (version, total size, per-file
name/size/SHA-256) in `installed.json`. Deleting the pack in
Settings → Extra packs removes the folder and frees the space.

### Zip pack (compatibility)

```json
{
  "packs": [
    {
      "id": "media",
      "name": "Media pack",
      "version": "1.0.0",
      "url": "https://…/media-1.0.0.zip",
      "sha256": "<64 lowercase hex chars: SHA-256 of the zip file>",
      "size": 123456,
      "minAppVersion": "1.1.2",
      "tools": ["convert_video", "..."]
    }
  ]
}
```

The zip must contain `manifest.json` at its root
(`{"id","name","version","minAppVersion","tools"}`) plus the pack's
data files; the zip's `id`/`version` must match the manifest entry.
Entries with `..`, absolute paths or links are rejected whole
(zip-slip protection).

## Manual import

Settings → Extra packs → Import pack file accepts:

- a zip containing exactly the two AI model files above (at the zip
  root or inside one top folder, optionally with a `manifest.json`) —
  each model is verified against the embedded size + SHA-256; a
  tampered, incomplete or extra-file zip is rejected; or
- a classic pack zip with `manifest.json`, verified against a known
  whole-zip hash when one exists (otherwise the app warns that the
  source is unverified and asks first).

## Publishing / updating

`packs.json` is served from the repo's `main` branch — pushing an
updated manifest is the publish step; there is no separate release
asset to upload for the AI pack. When changing a model file:

1. Download it from its official upstream URL and compute the real
   hash and size — never invent them:
   `sha256sum <file>` and `stat -c %s <file>`
   (macOS: `shasum -a 256`, `stat -f %z`).
2. Update `packs.json` here **and** the embedded copy in
   `lib/core/pack_manager.dart` (`kAiPackFiles`/`kAiPackInfo`/
   `kKnownPackFileSha256`) in the same change, and bump the pack
   `version` so installed copies see an update.
3. Verify from a phone: Settings → Extra packs shows the AI pack with
   the real size, Download installs it, both AI tools run, and Delete
   frees the space.
