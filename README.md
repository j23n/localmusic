# LocalMusic

A music player for your own audio files on iPhone, iPad and Mac. Import a folder, and your songs and playlists stay in step on all your devices, end-to-end encrypted, with no streaming service and no account.

> **Unfinished.** The library is kept with [SyncKit](https://github.com/j23n/synckit), whose format can still change and hasn't had an outside review. Keep the files you import.

## Features

- **Your files** — import a folder; its subfolders come along, and importing it again adds only what's new
- **Sync** — songs, playlists and artwork on all your devices, through your iCloud, or through a folder you choose, such as one that [Syncthing](https://syncthing.net/) keeps in step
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

## Setup

1. Choose **Import a Folder** and pick a folder with audio files. LocalMusic copies the songs into its own encrypted library, so they take up space twice until you delete the originals. Its library isn't part of the device's backups, so keep the originals until sync is on.
2. In **Settings › Sync**, choose **Turn On Sync** and save the recovery code. The library syncs through your iCloud, unless you choose a folder there. A build that isn't signed for iCloud only has the folder.
3. On each other device, choose **Join Your Other Devices** on the first screen, with the same Apple Account or folder, and type the code that **Add a Device** shows in the settings of the first one. Both then show a number to compare.

After you change a file's tags, importing it adds it as another song, because a song is known by its file's contents. Delete the old one in the app.

## What leaves the device

- **Sync**, once you turn it on: your encrypted library, to your iCloud or the folder you chose.
- **Recognize Music**, each time you use it: a fingerprint of what the microphone hears, to Apple's Shazam. The recording can't be made from it again. LocalMusic then downloads the song's cover from Apple, and keeps neither the recording nor the song.

Both need a connection. Everything else works without one.

## Architecture

One SwiftUI app runs on Mac, iPhone and iPad. The width of its window decides the layout: from 780 points, a sidebar, tables and a player bar (`LibraryWindow`), and below that, tabs (`MainTabs`). An iPhone always has tabs. Settings, sync and the first screen are the same everywhere. SyncKit holds the library: one entity per song and one per playlist, with audio and artwork as blobs.

```mermaid
flowchart LR
  Folder[Picked folder] -->|FolderImporter| Vault[MusicVault]
  Vault --- Engine[(SyncEngine, encrypted)]
  Engine <-->|SyncStore| Shared[iCloud or a sync folder]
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
| `LibraryExporter` | Writes songs and playlists to a folder as ordinary files |
| `SyncStore`, `SyncSetup` | Run sync; the steps to turn it on, add a device and recover |
| `SyncPlaceStore`, `CloudAccess`, `CoordinatedFolderAccess` | Where the library syncs: iCloud, or a folder |
| `KeychainSecretStore` | The keys |
| `SongRecognizer`, `SongListener` | Which song is playing nearby; the microphone and Shazam |
| `AudioPlayerManager`, `SongAssetLoader` | Playback, queue and lock screen; audio decrypted as `AVPlayer` asks for it |

## AI disclaimer

Please see [docs/AI_DISCLAIMER.md](docs/AI_DISCLAIMER.md).

## License

[MPL 2.0](LICENSE)
