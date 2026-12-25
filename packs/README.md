# Vorinkit packs-v1 release assets

This folder is the staging area for the GitHub release that the app
downloads extra packs from. Nothing here is published yet: `packs.json`
is an empty template (`{"packs": []}`), and no pack zip exists. Until
the release below is created, the app's manifest URL returns 404 and
the packs page honestly shows "Not published yet".

- Repo: `github.com/orindevs/Vorinkit`
- Release tag: `packs-v1`
- Manifest URL the app fetches:
  `https://github.com/orindevs/Vorinkit/releases/download/packs-v1/packs.json`

## Manifest format (`packs.json`)

```json
{
  "packs": [
    {
      "id": "media",
      "name": "Media pack",
      "version": "1.0.0",
      "url": "https://github.com/orindevs/Vorinkit/releases/download/packs-v1/media-1.0.0.zip",
      "sha256": "<64 lowercase hex chars: SHA-256 of the zip file>",
      "size": 123456,
      "minAppVersion": "1.1.2",
      "tools": ["convert_video", "..."]
    }
  ]
}
```

Rules the app enforces (see `lib/core/pack_manager.dart`):

- `id` is lowercase letters/digits/`-`/`_` (known ids: `ai`, `media`;
  `archive` is built into the app and must **not** be published as a
  downloadable pack).
- `url` must be https. `sha256` must be the real hash of the zip —
  the app refuses to install anything that does not match.
- `size` is the zip size in bytes. `minAppVersion` blocks installs on
  older app builds. `tools` lists the tool ids the pack belongs to.
- No duplicate ids.

## Pack zip format

Each pack zip must contain `manifest.json` at its root:

```json
{
  "id": "media",
  "name": "Media pack",
  "version": "1.0.0",
  "minAppVersion": "1.1.2",
  "tools": ["convert_video", "..."]
}
```

plus the pack's data files (subfolders are kept). The zip's
`id`/`version` must match the manifest entry. Entries with `..`,
absolute paths or links are rejected whole (zip-slip protection).
The app unpacks into `<app support>/packs/<id>/` and records the
install in `<app support>/packs/installed.json`.

Note: installing a pack currently saves its data only — the pack
engines are not in the app yet, so pack tools keep erroring honestly
until an app update ships the engines. Do not publish pack marketing
copy claiming the tools work before that update exists.

## Publishing (parent, when a real pack exists)

1. Build the pack zip, e.g. `media-1.0.0.zip`, with `manifest.json`
   at its root.
2. Compute its real hash and size — never invent them:
   `sha256sum media-1.0.0.zip` and `stat -c %s media-1.0.0.zip`
   (macOS: `shasum -a 256`, `stat -f %z`).
3. Fill in `packs.json` here with those exact values.
4. Create/upload the release (first time):

   ```sh
   gh release create packs-v1 \
     --repo orindevs/Vorinkit \
     --title "Vorinkit extra packs" \
     --notes "Extra pack downloads for Vorinkit. The app fetches packs.json from this release." \
     packs.json media-1.0.0.zip
   ```

   Later updates to the same release:

   ```sh
   gh release upload packs-v1 --repo orindevs/Vorinkit \
     packs.json media-1.1.0.zip --clobber
   ```

5. Optionally embed the published hashes in the app
   (`kKnownPackSha256` in `lib/core/pack_manager.dart`) so manually
   imported zips can be verified without the online manifest.
6. Verify from a phone: Settings → Extra packs shows the pack as
   Available with the real size, Download installs it, and the
   installed version/size match this manifest.
