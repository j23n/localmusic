# LocalMusic

A music player for your own audio files on iPhone, iPad and Mac. Import a folder, and your songs and playlists stay in step on all your devices, end-to-end encrypted, with no streaming service and no account.

> **Unfinished.** The library is kept with [SyncKit](https://github.com/j23n/synckit), whose format can still change and hasn't had an outside review. Keep the files you import.

## Features

- **Your files** — import a folder; its subfolders come along, and importing it again adds only what's new
- **Sync** — songs, playlists and artwork on all your devices, through a folder you choose, such as one in iCloud Drive or one that [Syncthing](https://syncthing.net/) keeps in step
- **Private** — everything is encrypted on the device and in the sync folder; only your devices can read it
- **Space** — keep every song on the device, or download songs when you play them
- **A way out** — on the Mac, export the whole library as ordinary audio files and `.m3u8` playlists
- **Rich metadata** — reads title, artist, album, artwork, and duration from file tags
- **Lyrics** — displays embedded unsynced and synced (SYLT) lyrics with auto-scrolling
- **Playlists** — imports `.m3u` / `.m3u8` / `.pls` files; edits made on two devices at once merge
- **Now Playing** — full-screen artwork with ambient background color, seek bar, shuffle, and repeat modes
- **Lock screen & Control Center** — playback controls and now-playing info via `MPNowPlayingInfoCenter`
- **Search** — filter your library by title, artist, or album
- **Supported formats** — MP3, M4A, AAC, WAV, AIFF, FLAC, CAF, Opus

## Requirements

- Xcode 26+
- iOS 26.0+ or macOS 26.0+, which SyncKit's cryptography needs
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build

```bash
# Install XcodeGen if you don't have it
brew install xcodegen

# Generate the Xcode project
xcodegen

# Open in Xcode
open LocalMusic.xcodeproj
```

Then build and run. The `LocalMusic` scheme is the app for iPhone and iPad, and `LocalMusicMac` the one for the Mac.

## Setup

On a Mac, the first window and **Settings › Sync** have the same steps, with **Join** for adding this Mac.

1. Tap **Choose Folder** and pick a folder with audio files. LocalMusic copies the songs into its own encrypted library, so they take up space twice until you delete the originals. Its library isn't part of the device's backups, so keep the originals until sync is on.
2. In **Settings › Sync**, choose a sync folder, tap **Turn On Sync** and save the recovery code.
3. On each other device, choose the same sync folder, tap **Add This Device to a Synced Library**, and enter the code that **Add a Device** shows on the first one. Both then show a number to compare.

After you change a file's tags, importing it adds it as another song, because a song is known by its file's contents. Delete the old one in the app.

## Architecture

There are two SwiftUI apps. The one for the Mac (`LocalMusicMac/`) has a window with a sidebar, tables and a player bar. The one for iPhone and iPad (`LocalMusic/`) has the same window on an iPad, and tabs on an iPhone or in a narrow iPad window. Both use the same models and services. SyncKit holds the library: one entity per song and one per playlist, with audio and artwork as blobs.

```mermaid
flowchart LR
  Folder[Picked folder] -->|FolderImporter| Vault[MusicVault]
  Vault --- Engine[(SyncEngine, encrypted)]
  Engine <-->|SyncStore| Shared[Sync folder]
  Vault --> Library[LibraryStore] --> Views
  Engine -->|SongAssetLoader| Player[AudioPlayerManager]
```

| File | Role |
|---|---|
| `LocalMusicApp`, `LocalMusicMacApp` | The apps' entry points; `AppModel` opens the library on the Mac |
| `MusicVault` | What a song and a playlist look like in SyncKit; every read and edit |
| `LibraryStore` | The library as the views show it; edits, search, sorting, import |
| `FolderImporter`, `MetadataLoader` | Copy a folder's songs and playlists into the library; read tags, lyrics and playlist files |
| `LibraryExporter` | Writes songs and playlists to a folder as ordinary files |
| `SyncStore`, `SyncSetup` | Run sync; the steps to turn it on, add a device and recover |
| `SyncFolderStore`, `CoordinatedFolderAccess` | The sync folder and access to it |
| `KeychainSecretStore` | The keys |
| `AudioPlayerManager`, `SongAssetLoader` | Playback, queue and lock screen; audio decrypted as `AVPlayer` asks for it |

## AI disclaimer

Please see [docs/AI_DISCLAIMER.md](docs/AI_DISCLAIMER.md).

## License

[MPL 2.0](LICENSE)
