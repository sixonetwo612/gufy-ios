# Your art on the phone: the contract (v1, 2026-12-12)

The owner's art (moving covers, banners, name logos, era images, alt covers) lives on the PC in
`C:\Users\itsvi\Gufy Player`. It travels PC -> gufy_server -> iOS app:

1. `tools/art_upload.py` (gufy_server repo, runs on the PC) reads the art folders, turns every file
   into one of the formats below, uploads the files the server lacks, then uploads one manifest.
2. gufy_server stores the files on disk and serves them to logged-in users.
3. The iOS app downloads the manifest, matches albums by key, and caches files on demand.

The same text lives in `gufy_ios/ART.md`. Change both together, and bump `version` on any breaking change.

## Rules that must always hold

1. Album keys are made by exactly the rule below, in Python and in Swift; both pass the test vectors.
2. Art never blocks playback. A missing manifest, file or network leaves the app's current cover
   and title as they are; no broken or empty view is ever shown.
3. Nothing warps: every picture and video keeps its aspect ratio (fit or fill, never stretch).
4. Nothing is cut off: name logos are drawn aspect-fit inside their box, never clipped.
5. Every file is named by the SHA-256 of its bytes; the server refuses a body that does not hash to its name.
6. Only art owners (`GUFY_ART_OWNERS`) can upload; any logged-in user can read.

## Album key

```
norm(s) = NFKD(s) -> drop combining marks (Unicode Mn) -> lowercase -> keep only a-z and 0-9
          if that leaves nothing: lowercase(NFC(s)) with all whitespace removed
key(album, artist)  = norm(album) + "\u001f" + norm(artist)
base(album, artist) = key(album with every "(...)" and "[...]" part removed, artist)
```
`artist` is the album's artist (Plex `Track.artist` on iOS). Matching on the phone: first an entry
whose `keys` contain the exact key; else an entry whose `base` equals the base; else no art.
Several entries with the same base: take the first in manifest order.

Test vectors (album, artist -> key, base):

| album | artist | key | base |
|---|---|---|---|
| `AftërLyfe (Deluxe)` | `Yeat` | `afterlyfedeluxe␟yeat` | `afterlyfe␟yeat` |
| `Up 2 Më [V1]` | `Yeat` | `up2mev1␟yeat` | `up2me␟yeat` |
| `2 Alivë (Geek Pack)` | `Yeat` | `2alivegeekpack␟yeat` | `2alive␟yeat` |
| `2093` | `Yeat` | `2093␟yeat` | `2093␟yeat` |
| `Lyfë` | `Yeat` | `lyfe␟yeat` | `lyfe␟yeat` |
| `Goodbye & Good Riddance` | `Juice WRLD` | `goodbyegoodriddance␟juicewrld` | `goodbyegoodriddance␟juicewrld` |
| `Straße` | `X` | `strae␟x` | `strae␟x` |
| `ヨット` | `Yeat` | `ヨット␟yeat` | `ヨット␟yeat` |

(`␟` here stands for the single character U+001F.)

## File formats

- Still picture: PNG (may have alpha) or JPEG.
- Anything that moves: H.264 MP4, yuv420p, even width and height, no audio, meant to loop.
- Moving and transparent: "stacked alpha". The video frame is `w` wide and `2*h` tall: the top half
  is the colour, the bottom half is the alpha as grey (white = opaque). The app draws the top half
  with the bottom half as its mask.
- Every moving asset has a `poster`: a PNG of its first frame (with real alpha when transparent),
  shown at once and whenever video is off or still loading.

## Manifest (`GET /api/art/manifest`)

```json
{
  "version": 1,
  "generated": "2026-12-12T18:00:00Z",
  "albums": [
    {
      "artist": "Yeat",
      "album": "AftërLyfe (Deluxe)",
      "keys": ["afterlyfedeluxe\u001fyeat"],
      "base": "afterlyfe\u001fyeat",
      "covers": [ASSET],
      "alt_covers": [ASSET],
      "banner": { "scene": ASSET, "art": ASSET, "art_right": 0.0, "dark": 0.9 },
      "logo": { "still": ASSET, "motion": ASSET },
      "era": { "title": "AftërLyfe", "image": ASSET },
      "pendant": ASSET,
      "pieces": [{ "name": "Bell chain, 2021", "image": ASSET }]
    }
  ]
}
```
ASSET:
```json
{ "sha256": "64 lowercase hex", "type": "mp4|png|jpg", "w": 752, "h": 640,
  "alpha": "none|stacked", "frame_ms": 40, "bytes": 123456, "poster": "sha256 of a png asset or null" }
```
- `w`/`h` are the shown size (for stacked alpha, the half height). `frame_ms` only for mp4.
- Every field after `base` is optional; a missing field means "none". `covers` lists moving covers,
  the first is the default. `keys` may hold more than one key (e.g. an era title and a library title).
- Poster files are listed only through `poster`; they are ordinary blobs.
- `banner.scene` is the wide background, `banner.art` the transparent figure drawn over it,
  `art_right` its horizontal place (0 = right edge), `dark` the strength of the dark veil (0..1)
  behind text, as in the desktop's `banner.json`.
- `pendant` and `pieces` (both optional) are pieces of the era's jewellery: transparent PNGs. The pendant also
  hangs in the Chain header and the Wheel look. Chain's album page shows a "Pieces from this era" strip
  (the pendant first, then `pieces`) once there are two different pictures; `name` may be missing.
  Older manifests simply lack both fields.

## Server endpoints (gufy_server)

| Method and path | Who | What |
|---|---|---|
| `GET /api/art/manifest` | any logged-in user (Bearer) | the manifest; `ETag` = its SHA-256; `If-None-Match` gives 304; 404 if none uploaded |
| `GET /api/art/blobs/{sha256}` | any logged-in user | the bytes, `application/octet-stream`, `Cache-Control: private, max-age=31536000, immutable`, Range requests work |
| `HEAD /api/art/blobs/{sha256}` | art owner | 200 if stored, 404 if not |
| `PUT /api/art/blobs/{sha256}` | art owner | body at most 64 MiB, must hash to the name (else 400); 201 stored, 200 already there |
| `PUT /api/art/manifest` | art owner | JSON at most 4 MiB, `version` must be 1, every sha256 it names must be stored (else 409 with `{"missing": [...]}`); replaces the manifest atomically and keeps the previous one |

- Storage: files on disk under `GUFY_ART_DIR` (default `<server data dir>/art`): `blobs/<sha256>`,
  `manifest.json`, `manifest.prev.json`. Write to a temp file, then rename. Not in Postgres (videos are MBs).
- Art owners: env `GUFY_ART_OWNERS`, comma-separated usernames. Anyone else gets 403 on owner routes.
- After a manifest PUT, blobs named by neither the new nor the previous manifest and older than 24 h are deleted.
- The 64 KiB global body limit stays for every other route.

## Where the art comes from (for `tools/art_upload.py`)

Root `C:\Users\itsvi\Gufy Player` (`--root`). Facts found 2026-12-12, check them before trusting:
- Moving covers: `album_motion.json` `covers` maps a desktop album key `"{album}\u001f{artist}"`
  (lowercase) to kept names like `apple_7813d33c05772f73_3`; the files are in `motion_art/`
  (`.mp4` + `.png` + `.json` with `width,height,alpha,frame_ms`). How a kept name maps to a file
  name: see `album_motion_name` in secret_player `src/main.rs` and `src/motion_art.rs`.
- Era covers: `eras/eras.json` maps an era title to `made/<slug>.webp`; the artist comes from `eras/tabs_*.json`.
- Era images: `eras/downloaded/<era title>.jpg|png`.
- Banners: `banners/<artist-slug>/<album-slug>/` with `banner.json` (`art_right`, `dark`), `scene.*`, `art.*`
  (+ `scene.json`/`art.json` with `width,height,alpha,frame_ms`).
- Name logos: `logos/<artist-slug>/<album-slug>/`: `manual.png` (hand-made, use first) else `key.png`;
  `anim.json` (`fps, frames, canvas, layers[{file, role, x, y, parallax}], track[{dx, dy, scale, rot, bright, tint}]`)
  describes the moving logo, to be rendered into a stacked-alpha MP4. Look for an existing renderer
  in the secret_player `logo-art` branch/worktree before writing one.
- Alt covers: `alt_covers.json` (by desktop album key) with files in `alt_covers/`, if present.
- Pendant and pieces: `pieces/<artist-slug>/<album-slug>/`, the same folders as secret_player's
  `tools/logolab/manual/yeat/pieces/` (branch `claude/logo-art`; copy them to `pieces/yeat/`). Only PNGs with
  `pendant` in the file name are jewellery; the other cut-outs there (figures, scenes) are left out.
  `pendant.png` (else the first such file by name) is the `pendant`; the rest, by file name, are `pieces`.
  A piece's `name` comes from that folder's `pieces.json` (`{"pieces": [{"file": ..., "name": ...}]}`) if listed.
- Folder slugs look like: accents dropped, lowercase, other characters become `-` (`AftërLyfe (Deluxe)` ->
  `afterlyfe-deluxe`), with some hand-made exceptions (`2-alive-green`). Match folders to real titles
  with the library list in `library_cache.json`; folders that match nothing go in `tools/art_aliases.json`
  (`"yeat/2-alive-green": {"album": "...", "artist": "Yeat"}`) and are printed so the owner can fill them in.
