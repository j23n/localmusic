# Slipcase

A music player for your own audio files on iPhone, iPad and Mac. Import a folder, and your songs and playlists stay in step on all your devices, end-to-end encrypted, with no streaming service and no account.

Slipcase was called LocalMusic. This repository, the code and the app's IDs still are.

> **Unfinished.** The library is kept with [SyncKit](https://github.com/j23n/synckit), whose format can still change and hasn't had an outside review. Keep the files you import.

## Features

- **Your files** — import a folder; its subfolders come along, and importing it again adds only what's new
- **Purchases** — on a Mac, songs you buy in the iTunes Store are copied into the library by themselves
- **Sync** — songs, playlists and artwork on all your devices, through your iCloud, a folder you choose, or your Nextcloud
- **Private** — everything is encrypted on the device and wherever it syncs; only your devices can read it
- **Space** — keep every song on the device, or download songs when you play them
- **A way out** — export the whole library, or some songs, as ordinary audio files and `.m3u8` playlists
- **Rich metadata** — reads title, artist, album, artwork, and duration from file tags
- **Lyrics** — displays embedded unsynced and synced (SYLT) lyrics with auto-scrolling
- **Playlists** — imports `.m3u` / `.m3u8` / `.pls` files; edits made on two devices at once merge
- **Now Playing** — full-screen artwork with ambient background color, seek bar, shuffle, and repeat modes
- **Lock screen & Control Center** — playback controls and now-playing info via `MPNowPlayingInfoCenter`
- **Search** — filter your library by title, artist, or album
- **Recognize music** — finds out which song is playing around you, with [ShazamKit](https://developer.apple.com/shazamkit/), and plays it if it's in your library
- **Supported formats** — MP3, M4A, AAC, WAV, AIFF, FLAC, CAF, Opus

## Requirements

- Xcode 26+
- iOS 26.0+ or macOS 26.0+, which SyncKit's cryptography needs
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build

After a fresh clone, and after every pull:

```bash
git pull
xcodegen
open LocalMusic.xcodeproj
```

Then pick a Mac, an iPhone or an iPad next to the `LocalMusic` scheme, and run.

Once per Mac, install Xcode and XcodeGen (`brew install xcodegen`), and put your Apple Developer team in your shell's profile: `export J23N_TEAM=ABCDE12345`. `xcodegen` writes it into `Signing.xcconfig`, which git ignores, when that file is missing. Don't pick a team in Xcode, because the next `xcodegen` replaces it.

Recognizing music needs ShazamKit turned on for the app's ID, once: at [Identifiers](https://developer.apple.com/account/resources/identifiers/list), open `com.j23n.localmusic.app` and check **ShazamKit** under **App Services**. It has no entitlement. Without it, the app says that it couldn't reach Shazam.

`make` is for tests and development. `make help` lists its commands, most of which come from [apple-ci](https://github.com/j23n/apple-ci).

### Sync through iCloud

A build can sync through iCloud when a team signs it whose App ID `com.j23n.localmusic.app` has iCloud with CloudKit and the container `iCloud.com.j23n.localmusic.app`. Builds for the simulator, and unsigned ones, offer only the other places.

Xcode's own builds use the container's Development environment, and TestFlight and the App Store use Production. The two don't share anything. Production needs the record types first: turn on sync in a build from Xcode, wait until a song has gone up, and choose **Deploy Schema Changes** in the [CloudKit Console](https://icloud.developer.apple.com).

## Setup

1. Choose **Get Started**, then **Import Music…**, and pick a folder with audio files. Slipcase copies the songs into its own encrypted library, so they take up space twice until you delete the originals. The library isn't part of the device's backups, so keep the originals until sync is on.
2. Choose **Turn On Sync** above your songs or in **Settings › Sync**, and save the recovery code. The library then syncs through your iCloud. **Settings › Sync** has other places too (see below).
3. On each other device, choose **Join Another Device** on the first screen. Scan or type the code that **Add a Device** shows in **Settings › Sync** of the first one. Both then show a number to compare. For iCloud, sign in to the same account on both.

**Turn Off Sync**, at the bottom of **Settings › Sync**, first downloads the songs that aren't on the device, and keeps the whole library there.

After you change a file's tags, importing it adds it as another song, because a song is known by its file's contents. Delete the old one in the app.

### Places to sync

iCloud is the first choice. Before you turn on sync, you can pick another place:

- **A folder,** such as one in iCloud Drive or one that Syncthing keeps in step. Slipcase makes a folder called `LocalMusic Sync` in it, after the app's old name. The app that owns the folder brings it to your other devices.
- **Nextcloud.** You type your server's address, and sign in on its own page. Slipcase gets a password of its own, which opens all of your files there, not only its own folder. It's deleted on the server when sync goes elsewhere.

Every place gets only encrypted files. To change the place, turn off sync and turn it on again.

### Songs from the iTunes Store

On a Mac, turn on **Copy iTunes Store purchases** in **Settings › Library**, and choose the folder where the Music app keeps its files, usually `Music` in your home folder. Slipcase copies the songs you bought, and then new ones while it's open. Sync brings them to your other devices.

- The Music app has to download a purchase first. Slipcase only reads its files.
- A song counts as bought when the store wrote the buyer's account or the purchase date into it. Songs from an Apple Music subscription are protected, and are left out.
- Each purchase is copied once. When you delete it in Slipcase, it stays deleted, and **Import Music** brings it back.
- If you have several Macs, turn this on on one of them. A purchase that two Macs download may not be the same file on both, and would then be in the library twice.

## What leaves the device

- **Sync**, once you turn it on: your encrypted library, to your iCloud, or to the folder or the Nextcloud server you chose.
- **Recognize Music**, each time you use it: a fingerprint of what the microphone hears, to Apple's Shazam. The recording can't be made from it again. Slipcase then downloads the song's cover from Apple, and keeps neither the recording nor the song.

Both need a connection. Everything else works without one.

## Architecture

One SwiftUI app runs on Mac, iPhone and iPad. The width of its window decides the layout: from 780 points, a sidebar, tables and a player bar (`LibraryWindow`), and below that, tabs (`MainTabs`). An iPhone always has tabs. Settings, sync and the first screen are the same everywhere. The screens for sync are SyncKit's own (`SyncKitUI`), as in every j23n app, and [docs/SYNC.md](docs/SYNC.md) says what Slipcase puts into SyncKit. SyncKit holds the library: one entity per song and one per playlist, with audio and artwork as blobs.

```mermaid
flowchart LR
  Folder[Picked folder] -->|FolderImporter| Vault[MusicVault]
  Vault --- Engine[(SyncEngine, encrypted)]
  Engine <-->|MusicSync| Shared[iCloud, a folder or Nextcloud]
  Vault --> Library[LibraryStore] --> Views
  Engine -->|SongAssetLoader| Player[AudioPlayerManager]
```

| File | Role |
|---|---|
| `LocalMusicApp` | The entry point; opens the library |
| `AppWindow`, `AppModel` | A window and its layout; what its views share |
| `MusicVault` | What a song and a playlist look like in SyncKit; every read and edit |
| `LibraryStore` | The library as the views show it; edits, search, sorting, import |
| `FolderImporter`, `MetadataLoader` | Copy a folder's songs and playlists into the library; read tags, lyrics and playlist files |
| `PurchaseStore`, `Purchase`, `FolderWatcher` | On a Mac, find songs bought in the iTunes Store in the Music app's folder, and copy new ones |
| `LibraryExporter` | Writes songs and playlists to a folder as ordinary files |
| `SyncStore`, `MusicSync` | Connect the library to SyncKit's sync and its screens; send and fetch songs |
| `SyncPlaces`, `CloudAccess` | Where the library can sync; iCloud, in a build that's signed for it; the keys |
| `SongRecognizer`, `SongListener` | Which song is playing nearby; the microphone and Shazam |
| `AudioPlayerManager`, `SongAssetLoader` | Playback, queue and lock screen; audio decrypted as `AVPlayer` asks for it |

## AI disclaimer

Please see [docs/AI_DISCLAIMER.md](docs/AI_DISCLAIMER.md).

## License

[MPL 2.0](LICENSE)
