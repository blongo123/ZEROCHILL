# ZEROCHILL for iOS

Native iOS version of ZEROCHILL. Swift + SwiftUI, iOS 17+, portrait and landscape, one Xcode project.

- App name: `ZEROCHILL`
- Bundle ID: `com.blongo123.zerochill`
- Version: `1.0.0 (1)`
- Xcode project: `ios/ZEROCHILL.xcodeproj` (shared scheme `ZEROCHILL`)
- Libraries (Swift Package Manager): `SwiftSoup` (HTML parsing), `supabase-swift` (ZEROCHILL ID)

ZEROCHILL is an independent client and does not host content. It loads supported third-party
media at runtime. Adults 18+ only. The 18+ age gate, the 18+ warning and the independent-client
notice are built in.

## Requirements

- Mac with Xcode 16 or newer (the project uses synchronized folders and `objectVersion = 77`).
- Internet access on the first build so Xcode can resolve the two Swift packages.
- iPhone or iPad on iOS 17 or newer. The app is universal: on iPad the layout centers
  readable content, shows more gallery columns and scales hero cards.

The project was written on a Linux machine without Xcode. It has **not** been compiled, run in a
simulator or archived yet. Every build step below must be done on a Mac.

## Open and run

1. Open `ios/ZEROCHILL.xcodeproj` in Xcode 16+.
2. Wait for Swift package resolution to finish.
3. For a device run from Xcode: select the `ZEROCHILL` target, open Signing & Capabilities, pick
   your team and change the bundle ID if your team already uses it.
4. Select an iOS 17+ device or simulator and press Run.

## Build an unsigned IPA (for AltStore / SideStore / Sideloadly)

On a Mac, from the repository root:

```bash
bash ios/scripts/build-unsigned-ipa.sh
```

The script runs `xcodebuild archive` with code signing disabled, copies `ZEROCHILL.app` into
`Payload/` and zips it. Output: `ios/build/ZEROCHILL.ipa`.

Manual equivalent:

```bash
xcodebuild archive \
  -project ios/ZEROCHILL.xcodeproj -scheme ZEROCHILL -configuration Release \
  -destination 'generic/platform=iOS' -archivePath ios/build/ZEROCHILL.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""

mkdir -p ios/build/ipa/Payload
cp -R ios/build/ZEROCHILL.xcarchive/Products/Applications/ZEROCHILL.app ios/build/ipa/Payload/
cd ios/build/ipa && zip -qry ../ZEROCHILL.ipa Payload
```

The script prints the file size and SHA-256 checksum at the end. Keep `ios/build/` out of git.

## Sideload

Free Apple ID (AltStore / SideStore):

1. Install AltServer (Windows/Mac) and AltStore on the iPhone or iPad, or SideStore with a pairing file.
   Sign both with the same Apple ID.
2. Put `ZEROCHILL.ipa` on the iPhone or iPad (AirDrop, Files or iCloud Drive), or serve it from AltServer.
3. In AltStore: My Apps → + → choose `ZEROCHILL.ipa`. In SideStore: Browse/My Apps → +.
4. With a free Apple ID the app must be refreshed every 7 days, you can keep at most 3 sideloaded
   apps, and the free provisioning profile needs a unique bundle ID if a conflict is reported.
5. The first launch needs internet for the first package-free start only if you sideload from a
   Mac with AltServer; the app itself has no account requirement.

Paid Apple Developer account: use Sideloadly or AltStore with the paid Apple ID, or sign the
archive in Xcode with your team and install over the cable. The profile lasts one year.

## Configuration

`ZEROCHILL/Resources/AppConfig.plist` holds only public values:

| Key | Value |
| --- | --- |
| `SupabaseURL` | `https://fketutffusxgjxjlckci.supabase.co` |
| `SupabasePublishableKey` | empty by default. Paste the project's **publishable (anon)** key to enable remote source config and ZEROCHILL ID. Never put a secret or `service_role` key here. |
| `SourceConfigEndpoint` | `https://fketutffusxgjxjlckci.supabase.co/functions/v1/app-config` |

`ZEROCHILL/Resources/source_config_defaults.json` is the bundled copy of the Android
`source_config_defaults.json`. Remote overrides are cached and only accepted after validation.

## What works (implemented in this codebase)

- **Shell**: OLED black, white / cool-gray text, 7 accents (cyan default), glass toggle and
  strength, motion and haptics settings, text size, system font, 6-tab floating glass tab bar
  (Home, Shows, OnlyFap, Spotlight, Library, More), splash, 18+ age gate, onboarding.
- **Sources** (`Sources/SourceAdapter.swift`, one file per source):
  - OnlyHaven (cum.st): creator search, category creators, creator posts (JSON API, media built
    from `storageKey` + variant names), direct media resolve, creator avatars.
  - Pawchive (pawchive.pw): public JSON API. Creator search from the cached creator catalog
    (memory and disk), post search for Spotlight media, creator galleries with post details for
    pending posts, a featured "Pawchive" creator shelf in OnlyFap, direct media resolve.
  - LeakGallery (leakgallery.com): listings from the site state (`ng-state` JSON): New (home),
    Hot (most liked), Popular (trending); creator search via the public search endpoint; creator
    galleries (first page of the creator profile); direct CDN videos, images and thumbnails.
  - CoomerFans (coomerfans.com): creator search (`/?q=`), creator galleries (`/u/<service>/<id>/<name>`,
    30 posts per page), all images and videos of each post, and pasted post/creator links.
  - Bunkr (link-based): `/a/` albums and `/f/` files from pasted links (Spotlight and Source Debug).
  - Removed: Fapello (its config entry stays in the bundled JSON disabled so older remote
    configs still decode). Not ported: Kaotic, WikiFeetX, BaddieHub.
- **Loading speed and reliability**: feed, Shows, OnlyFap and creator-posts requests run in
  parallel; OnlyFap publishes shelves as each request finishes; Spotlight caps every source at
  8 seconds; HTTP 401/403 fail fast instead of retrying; thumbnails use an in-memory cache with a
  12 second timeout.
- **Player**: AVPlayer with custom controls, play/pause, seek bar with scrub, 6 speeds,
  double-tap ±10 s, fullscreen landscape rotation, picture-in-picture, resume positions, error
  overlay with retry, save and download buttons.
- **Home (ShitTok)**: 5 paged feeds (Chaos, Straight, Gay, Trans, Groups). Chaos mixes listing
  feeds; the other four use OnlyHaven category creators and their recent posts. Preloads the next
  item, remembers the position per feed, records history progress, mute and favorite buttons.
- **OnlyFap**: category creator shelves, creator search, favorite creators, paginated gallery grid
  (2 or 3 columns), full-screen gallery viewer with double-tap zoom for images and video pages.
- **Shows**: Continue Watching rail from history, featured hero, rails per source and listing
  kind, creator category shelves, detail page with Play/Resume, Save, description and related items.
- **Spotlight**: one search across all enabled sources in parallel (creators and media),
  Bunkr links when a URL is pasted, merged results with source labels, per-source error notes,
  recent searches, load more.
- **Library**: Favorites, Watch Later, History with resume progress and clear, custom named
  collections (create, rename, delete, add/remove items), favorite creators, downloads, JSON
  backup export through the share sheet, backup restore through the file picker with confirmation.
- **Downloads**: background `URLSession` (`com.blongo123.zerochill.downloads`), one task per file,
  live progress, cancel, retry (re-resolves signed URLs), duplicate detection, files in
  `Documents/Downloads` (Files app: ZEROCHILL/Downloads), offline playback from Library.
- **Smart Cache**: opt-in batch pre-fetch of thumbnails and video copies up to 60 MB each for
  Favorites, Watch Later and recent history, in-app while active plus a `BGAppRefreshTask`
  (`com.blongo123.zerochill.refresh`) when Smart Cache is on.
- **ZEROCHILL ID**: optional account on the existing Supabase project with the public key:
  sign up (username, 18+ and terms metadata), sign in, sign out, session restore, profile read,
  display name update for the own profile.
- **More**: searchable Settings, 18+ Warning, About (version 1.0.0 (1)), Smart Cache, ZEROCHILL ID,
  Source Debug (config info, adapters, test calls, resolve sheet with Copy URL and Play).

## What is partial or missing

- Nothing here was built or run (no Xcode on the authoring machine). Expect to fix a few compile
  errors on the first Mac build, mostly around the `supabase-swift` API if the resolved version
  differs.
- ZEROCHILL ID is account and profile only. Social feeds, comments, followers and push
  notifications are not included. No new backend was created.
- Remote source config and ZEROCHILL ID stay off until `SupabasePublishableKey` is filled in.
- OnlyHaven, Pawchive, LeakGallery, CoomerFans and Bunkr parsing follow the sites as observed
  on 2026-12-31; sites can change their markup or API at any time. Bunkr is link-based only (no
  Balbums search). CoomerFans shows a browser check (HTTP 503 challenge) on some networks and
  regions; nothing in the app can bypass that. A CoomerFans request has no media feed; it
  searches creators, and each creator gallery page reads the post pages to list every image and
  video.
- LeakGallery pages do not expose working page numbers, so galleries show the first profile
  page (about 40 items) and "load more" stops there. Pawchive creator search needs the large
  creator catalog (about 3 MB compressed), downloaded once and then cached for 5 minutes in
  memory and on disk.
- Gallery GIF items show a still frame (SwiftUI `Image` does not animate GIFs).
- Picture-in-picture and background downloads need a real device to confirm.
- CoomerFans media is served from `img*.coomerfans.com`; the app sends the post page as the
  Referer, but the CDN may reject requests from some networks.
- Only listing sources with feed capability feed Chaos; category feeds depend on OnlyHaven.

## Project layout

```
ios/
  ZEROCHILL.xcodeproj/            Xcode project and shared scheme
  ZEROCHILL/
    App/                          entry point, app delegate, root, tab shell
    Core/Theme/                   colors, accents, glass components, devil mark
    Core/Persistence/             settings, resume store
    Core/Utilities/               app config, diagnostics, download paths, image fetcher
    Data/                         SwiftData models, LibraryStore, BackupService
    Sources/                      config, HTTP, HTML, adapters (OnlyHaven, Bunkr, Pawchive, LeakGallery, CoomerFans), registry
    Player/                       AVPlayer view model, surface, screen
    Features/                     Onboarding, Home, Shows, OnlyFap, Spotlight, Library, Downloads,
                                  More, Account
    Resources/                    AppConfig.plist, source_config_defaults.json, Assets.xcassets
  scripts/
    build-unsigned-ipa.sh         macOS: unsigned IPA builder
    swift_sanity.py               bracket / duplicate type check (used during authoring)
    check_source_config.py        checks SourceConfig model against the bundled JSON
    make_icon.py                  regenerates AppIcon-1024.png
```

## Local data

- SwiftData store: favorites, Watch Later, history, collections, favorite creators, downloads
  metadata, recent searches, cache entries.
- `UserDefaults`: age gate, onboarding, settings, per-feed positions, resume positions.
- Files: `Documents/Downloads` (downloads, visible in Files), `Caches/SmartCache` (Smart Cache).
- Backup: JSON file with favorites, Watch Later, history, collections, favorite creators and
  recent searches. Downloads and Smart Cache are not in the backup.
- No secrets are stored in the repository; only the public Supabase publishable key is allowed.
