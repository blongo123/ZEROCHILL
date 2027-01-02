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

## Build an unsigned IPA (for AltStore / SideStore / BariStore / Sideloadly)

On a Mac, from the repository root:

```bash
bash ios/scripts/build-unsigned-ipa.sh
```

The script runs `xcodebuild archive` with code signing disabled, copies `ZEROCHILL.app` into
`Payload/`, packs it with the Mac `zip -qry` command, then checks it with
`ios/scripts/package_ipa.py`. Output: `ios/build/ZEROCHILL.ipa`.
Keep the `/usr/bin/zip -qry` line. It writes the `Payload/` and `Payload/ZEROCHILL.app/` folder
entries that the older working IPA files have. Do not replace it with a Python zip writer:
`package_ipa.py verify` rejects an IPA that has files without their folder entries.

Manual equivalent:

```bash
xcodebuild archive \
  -project ios/ZEROCHILL.xcodeproj -scheme ZEROCHILL -configuration Release \
  -destination 'generic/platform=iOS' -archivePath ios/build/ZEROCHILL.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""

mkdir -p ios/build/ipa/Payload
cp -R ios/build/ZEROCHILL.xcarchive/Products/Applications/ZEROCHILL.app ios/build/ipa/Payload/
(cd ios/build/ipa && /usr/bin/zip -qry ../ZEROCHILL.ipa Payload)
python3 ios/scripts/package_ipa.py verify ios/build/ZEROCHILL.ipa
```

To check an existing file: `python3 ios/scripts/package_ipa.py verify ZEROCHILL.ipa`.
The check fails if the folder entries are missing or the app is incomplete.
The script prints the file size and SHA-256 checksum at the end. Keep `ios/build/` out of git.

Check a published release link before sharing it:

```bash
python3 ios/scripts/verify_release.py verify-url <direct-ipa-url> --sha256 <built-sha256>
python3 ios/scripts/verify_release.py link <direct-ipa-url>
```

`verify-url` downloads the public address (following GitHub's redirect), rejects an HTML
page, a partial download or non-zip bytes, runs the same archive checks as
`package_ipa.py`, compares the SHA-256 with the built file, and prints a BariStore link.
CI runs it for the new build and for `ios-latest` after publishing.

BariStore links must use **unpadded Base64url**. BariStore's link parser rejects a
trailing `=` with "This link's Base64 is broken." Always make the link with
`verify_release.py link`, never with plain `base64.b64encode` (which adds padding).
The release notes show the checked link and the SHA-256 of the attached file.

## Sideload

Free Apple ID (AltStore / SideStore / BariStore):

1. Install AltServer (Windows/Mac) and AltStore on the iPhone or iPad, or SideStore with a pairing file,
   or BariStore (it runs in a-Shell mini). Sign with the same Apple ID.
2. Put `ZEROCHILL.ipa` on the iPhone or iPad (AirDrop, Files or iCloud Drive), or serve it from AltServer.
3. In AltStore: My Apps → + → choose `ZEROCHILL.ipa`. In SideStore: Browse/My Apps → +.
   In BariStore: Add IPA → From Files → choose `ZEROCHILL.ipa`.
4. In BariStore's Add IPA → From a link, paste the direct IPA link. Each build release uses
   its own file name, for example
   `https://github.com/blongo123/ZEROCHILL/releases/download/ios-build-<build>/ZEROCHILL-ios-<build>.ipa`
   (shown in that build's release notes), or the rolling link
   `https://github.com/blongo123/ZEROCHILL/releases/download/ios-latest/ZEROCHILL.ipa`.
   Do not paste the GitHub release page link: that is a web page, not the IPA, and BariStore
   reports "This file is not an IPA." That error only means BariStore received bytes that are
   not a zip (a web page, another file or a broken download); it does not mean the published
   IPA is bad. Use the direct link or the checked BariStore tap link from the release notes.
   If you use Add IPA → Choose a file, delete older `ZEROCHILL.ipa` downloads first so the
   old file is not picked again, and check that the file size and SHA-256 match the release.
5. With a free Apple ID the app must be refreshed every 7 days, you can keep at most 3 sideloaded
   apps, and the free provisioning profile needs a unique bundle ID if a conflict is reported.
6. The first launch needs internet for the first package-free start only if you sideload from a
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
  - OnlyHaven (cum.st): creator search with post/video/image counts, category creators, paged
    creator posts (`/api/v1/{service}/user/{id}/posts?o=&n=`, 50 per page) with text, tags,
    dates and media built from `storageKey` + variant names, unique post and media IDs, direct
    media resolve, creator avatars, post page links on cum.st.
  - Pawchive (pawchive.pw): public JSON API. Creator search from the cached creator catalog
    (memory and disk), post search for Spotlight media, paged creator posts (50 per page) with
    text, tags, dates and files, post detail enrichment, a featured "Pawchive" creator shelf in
    OnlyFap, direct media resolve.
  - LeakGallery (leakgallery.com): listings from the site state (`ng-state` JSON): New (home),
    Hot (most liked), Popular (trending); creator search via the public search endpoint; creator
    posts paged through the profile API (`X-App-Token` from the page state, 40 per page) with
    type, sort and tag filters plus site tags; direct CDN videos, images and thumbnails.
  - CoomerFans (coomerfans.com): creator search (`/?q=`), paged creator posts
    (`/u/<service>/<id>/<name>?page=N`, 30 per page) with post text, date, tags and every image
    and video of each post, and pasted post/creator links.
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
- **OnlyFap**: category creator shelves, creator search, favorite creators, and a Sources
  button in the top bar to turn Pawchive, OnlyHaven, LeakGallery and CoomerFans on or off
  (the same switches are in More → Settings → Sources). The choice is saved in UserDefaults
  and also hides turned-off sources from Spotlight, feeds and creator pages.
- **Creator pages (pawchive.pw / cum.st style)**: profile header with avatar, sources and stats
  (posts, videos, images, tags), a row of source chips (OnlyHaven, Pawchive, LeakGallery,
  CoomerFans; tap one to turn it off or back on everywhere), Posts | Tags tabs, Search posts field, filter icon that opens
  the Sort by + Filters sheet (Type: All / Photos / Videos / Audio / Text / Non-text; video
  length range slider 0s–2h+ with Min/Max Any; Exact match; tag choice), Reset / Show, grid or
  list layout, "Showing X–Y of Z" line and a numbered pager (`‹ 1 2 3 … N › »`). When a creator
  page opens, the app looks up the same creator on every other active source (by handle and
  name), so posts load from Pawchive, OnlyHaven, LeakGallery and CoomerFans and not only from
  the source where the creator was opened. The first page of each source is shown as soon
  as it arrives, and the lookup of the other sources stops after 6 seconds. A source whose
  first page does not answer within 18 seconds shows an error instead of an endless spinner.
  The remaining pages load in the background (up to 12 pages for OnlyHaven, 6 for Pawchive,
  8 for LeakGallery, 2 for CoomerFans and 10 for other sources), and the list is updated as
  they arrive. Copies of the same post from different sources become one post (the copy with
  more data wins and missing length, popularity and tags are copied from the other), then the
  list is filtered and sorted as one list. The sorted list is split into fixed pages of 50
  posts, so sorting by video length, most recent, oldest, import date, popular or attachments
  continues in order across all loaded pages (longest first on page 1, then the next longest
  on page 2, and so on). The same applies to every media type. Tag counts, type, length,
  search and tags all use the full loaded list, not only the page on screen.
- **Length, popularity and tags from every source**: OnlyHaven and LeakGallery report video
  length in their API. For Pawchive and any other video without a length, the app reads the
  length from the video stream header with AVFoundation (HTTP range requests, no download) and
  caches the result on disk; up to 80 videos per source are read in a 12 second budget on
  first load. OnlyHaven popularity is its bookmark count; LeakGallery uses likes and views
  from its single-media JSON endpoint (`likes × 3 + views ÷ 20`); CoomerFans reads like, view
  and favorite counters from the post page when shown; Pawchive uses the creator's favorites
  from its catalog because its post API has no per-post counts. Tags come from Pawchive post
  tags, OnlyHaven tags, CoomerFans tag links and hashtags, and LeakGallery per-post tag lists
  plus hashtags.
- **Post page and tags**: tapping a post opens its post page with Previous / Next, creator line
  with source badge, date and Bookmark, media pager (images load inline; videos and audio show
  a poster with a play button and never autoplay), transport bar and linkable caption directly
  under the image or video. Text-only posts show just their plain text, with no "Text post" box
  and no repeated title. OnlyHaven posts fetch the full caption from the post detail API when
  opened, because listing captions are cut short. There is no "Open on {source}" button.
  Tapping a link opens an in-app browser (X, back, forward, reload) without leaving ZEROCHILL;
  tapping a hashtag or tag chip opens that tag's paged posts. Date, aspect ratio, attachment
  count, video length and popularity appear as small pills, then tag chips. Thumbnails send
  per-source Referer / User-Agent headers with a retry without Referer, and posts with no source
  thumbnail show a text card instead of a broken tile.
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
- Pawchive creator search needs the large creator catalog (about 3 MB compressed), downloaded
  once and then cached for 5 minutes in memory and on disk. Pawchive's API gives no thumbnail
  for video or audio files, so those cards show a title card in the grid (the post page still
  plays them).
- Creator and tag pages load a limited number of pages per source (OnlyHaven 12, Pawchive 6,
  LeakGallery 8, CoomerFans 2, other 10), so a creator with a long history does not load every
  post. The first page shows at once; more pages and light detail enrichment join the list in
  the background. Pawchive and OnlyHaven ignore tag parameters on creator posts, so tags, search, type,
  length and sorting are applied by the app over the loaded posts. LeakGallery tags come from
  its own tag API; a tag LeakGallery does not know shows no LeakGallery posts. Video length
  for Pawchive and other sources without it comes from reading the stream header; when the
  file host refuses range requests the post has no length and goes last for Video length.
  Popularity uses the best signal each source offers, so the numbers are not on the same
  scale between sources and Most popular is an estimate across sources. LeakGallery
  enrichment reads the newest 120 posts of a creator; older posts keep their title only and
  go last for Most popular.
- The in-app browser is a WKWebView; sites that block embedded browsers or need a login may
  still refuse to load. LeakGallery post pages (`/{user}/{slug}-{id}`) refused the authoring
  machine with HTTP 403, so LeakGallery posts open with the data from the profile API and the
  browser button may show a block page.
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
                                  More, Account, Post (post page, browser, filters, pager, cards)
    Resources/                    AppConfig.plist, source_config_defaults.json, Assets.xcassets
  scripts/
    build-unsigned-ipa.sh         macOS: unsigned IPA builder
    swift_sanity.py               bracket / duplicate type check (used during authoring)
    check_source_config.py        checks SourceConfig model against the bundled JSON
    verify_release.py             checks a published IPA link and prints a BariStore link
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
