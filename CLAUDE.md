# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AlarmDM is the SwiftUI radio/podcast app for "Daško i Mlađa", shipped in the App Store
(3.1.x). Live radio, podcast playback, offline downloads, bookmarks, CarPlay.
The Android clone lives in `~/Documents/android-alarmdm` and treats this repo as its
reference (see its `docs/FEATURES.md`).

## Build Commands

```bash
open AlarmDM/AlarmDM.xcodeproj
xcodebuild -project AlarmDM/AlarmDM.xcodeproj -scheme AlarmDM -destination 'platform=iOS Simulator,name=iPhone 16' build
xcodebuild -project AlarmDM/AlarmDM.xcodeproj -scheme AlarmDM -destination 'platform=iOS Simulator,name=iPhone 16' test
```

The project lists its files by hand: a new Swift file is a change to `project.pbxproj`,
not just to the code. `tools/screenshots.sh` + `frame_screenshots.py` produce App Store
screenshots (`tools/AlarmDM` is the copy those scripts build).

## Conventions

- Comments explain *why*, at length, including the bug a rule fixed. Read them before
  changing behaviour; keep the style when adding code.
- "One place" rule: each concern (capturing a bookmark, writing a listen, saving an
  episode) has exactly one owner that phone UI, CarPlay and the lock screen all call.
- Source language is Serbian (`sr-Latn`) in `Localizable.xcstrings`, English is the
  translation. The app defaults to Serbian whatever the phone language (`AppLanguage`).

## Architecture

### Model (`Model/`)
- `Show` — enum of 15 shows + `ostalo` (unclassified, never listed). Hand-ordered
  `featured`, the rest under Arhiva. Display name, description, image, optional Patreon
  URL, fallback `outroSeconds`.
- `Podcast` — episode: feed fields, `airedAt` (full cut only), `isWithMusic`,
  `outroSeconds`, plus listening state (position, played, favourite) and `fileUrl`.
  Resume rules live here (`resumeFloor` = 20 s; position wins over `isPlayed`).
- `PodcastResponse` — API DTO. `Bookmark` — bookmark domain model.
- Episode id = `UUID.stable(from: podcastUrl)` (MD5-derived, `AppConstants.swift`). The API
  has no stable ids; never generate random ones.

### Player (`Player/`)
- `PlaybackEngine.shared` — **single source of truth for playback.** One AVPlayer, one
  audio session, Now Playing info, remote commands. App UI and CarPlay both drive it.
  Swaps a streaming episode for its finished download without losing position.
- `ListeningRecorder` — the only writer of listening position: on pause, on source change,
  on app exit, once a minute while playing. Watches the engine, not a screen (CarPlay can
  launch the app with no phone UI). Writes only what was actually played.
- `RadioClient` / `RadioCaster` — hands a stream over to the FM Online Radio (ESP32 on the
  LAN, plain HTTP). Hidden until an address is entered in settings
  (`NSLocalNetworkUsageDescription`, `NSAllowsLocalNetworking`).

### Store (`Store/`) — SwiftData + CloudKit
`AppDatabase` owns one container with two stores:
- **Local** (`Local.store`, not synced): `PodcastEntity` (feed cache), `DownloadEntity`.
- **Synced** (`Synced.store`, CloudKit private DB `iCloud.com.msorg.daskoimladja`):
  `BookmarkEntity`, `EpisodeStateEntity`, `BookmarkCategoryEntity`.
- Falls back to unsynced, then in-memory, if the store cannot open (`isEphemeral`).
- `didChangeRemotely` (debounced 400 ms) tells screens another device wrote something.

On top of it:
- `PodcastRepository` — the one place that reads/writes episodes (stable ids, preserved
  downloads). Used by app, CarPlay and view models.
- `EpisodeLibrary` — favourite / download / delete (file system + store together).
- `BookmarkRepository` — reads/writes bookmarks. `BookmarkLibrary` — captures a bookmark
  from phone, CarPlay or lock screen.
- `BookmarkCategories` / `BookmarkCatalog` — built-in + user categories, user order.
- `LiveBookmarkMatcher` — places a bookmark captured on live radio into the episode once
  published: position = `createdAt − airedAt`. Recomputed, never frozen; nil rather than a guess.

### Service layer (`ServiceLayer/`)
- `PodcastService` — endpoints and fetching. `NetworkManager` — HTTP client + downloads.

### Helpers (`Helpers/`)
`AppSettings` (Wi-Fi-only downloads default ON, stats opt-out, radio address, show played
episodes), `AppLanguage`, `Analytics` (Aptabase, counts only, EU, nothing in debug or with
an empty key), `AppLog` (console + system log + shareable file), `NetworkMonitor`
(metered connection), `PlaybackState` (what was playing, restored at launch), `FileService`.

### Views (`Views/`) — MVVM, SwiftUI
- `Root/RootView` + custom `TabBar`: Radio, Emisije, Podrži, Ostalo (sidebar on iPad).
- `PlayerView/`: `MiniPlayerView`, `FullscreenPlayerView`, `LiveIndicatorViews`,
  `PlayerViewModel` (thin façade over `PlaybackEngine.shared`: presentation + download
  progress, mirrors engine state so CarPlay/lock screen changes show up in the app).
- `RadioView`, `ShowView`, `PodcastEpisodesView` (paginated, "Prikaži preslušane").
- `SupportView`: Patreon, PayPal, webshop, phone, bank transfer with NBS IPS QR
  (preset amount, full-screen with max brightness). No in-app purchases.
- `SettingsView` (Ostalo): bookmarks (`BookmarksView`, `CategorySettingsView`), downloads,
  settings, links, hidden radio field unlocked from the version row.
- `Shared/`: `PodcastRowView`, `EpisodeRowActions`, `BookmarkToastView`.

### CarPlay
`CarPlaySceneDelegate` (`CPTemplateApplicationSceneDelegate`): tabs Radio and Emisije,
"continue" item, bookmark button on `CPNowPlayingTemplate`. Owns no player; everything
goes through `PlaybackEngine.shared`. Entitlement `com.apple.developer.carplay-audio`.

### Backend
Two Firebase Cloud Functions, project `dasko-i-mladja`, `us-central1`; source in
`~/Documents/ios-alarmdm-firebase`. They parse `https://podcast.daskoimladja.com/feed.xml`.
- `getPodcasts` — `show`, `page` (100/page), `date`, `is_before`.
  Returns `{page, pageSize, totalItems, totalPages, podcasts[]}`; computes `showType`,
  `withMusic`, `airedAt`, `outroSeconds`.
- `getLivestreamUrl` — `{success, url}`; fallback in `AppConstants.fallbackStreamURL`.
Single point of failure: if the functions are down, both tabs are empty.

### Tests
`AlarmDMTests`: `ListeningRulesTests`, `PlayerStateTests`, `SyncStateTests`.

### Dependencies
SwiftData, CloudKit, AVFoundation, MediaPlayer, CarPlay, Aptabase (SPM).
Background audio via `UIBackgroundModes: audio`.
