# LocalMusic

Music player for iPhone, iPad and Mac, for the user's own audio files. SwiftUI. The library, audio included, lives in [SyncKit](https://github.com/j23n/synckit), encrypted, and syncs between devices through a folder the user picks. Dependencies: SyncKit, and automerge-swift, which it brings.

## Build

Project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`.

```
xcodegen generate   # regenerate LocalMusic.xcodeproj
xcodebuild -project LocalMusic.xcodeproj -scheme LocalMusic -destination 'generic/platform=iOS' build
xcodebuild -project LocalMusic.xcodeproj -scheme LocalMusicMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

Requires Xcode 26+, targets iOS 26+ and macOS 26+ (SyncKit needs it), Swift 6 with `SWIFT_STRICT_CONCURRENCY: complete`. Unit tests live in `LocalMusicTests/`, which run on both platforms, and `LocalMusicMacTests/`. They run via `xcodebuild test`; CI runs them on every PR. Cross-app conventions are documented in `.claude/CONVENTIONS.md`.

## Architecture

Two SwiftUI apps, both called LocalMusic. `LocalMusic/` is the iOS app, with three tabs on an iPhone: Library, Now Playing, Playlists. An iPad has the Mac app's window instead, and the tabs only when its window is narrow (`AppWindow`). `LocalMusicMac/` is the Mac app, with one window; its target also compiles the iOS app's `Models/`, `Services/`, `Components/` and `Window/`. State lives in `@Observable` stores injected via `@Environment(_:)`.

```
LocalMusic/
  LocalMusicApp.swift         # @main; opens the library
  Logging.swift               # Log.<category> wrapping os.Logger
  Acknowledgments.txt         # licenses of the libraries
  Models/                     # Track, Playlist, SongMetadata, TrackLyrics,
                              # SyncWarning, RepeatMode, SyncedLyricLine
  Services/                   # see below
  Window/                     # the window of the Mac and the iPad: AppModel (what its
                              # views share), LibraryWindow, SidebarView, LibraryPage,
                              # PlaylistPage, SongTable (cells, menu), NowPlayingPage,
                              # PlayerBar, WindowText (texts that depend on numbers)
  Views/                      # AppWindow, MainTabs, LibraryView, NowPlayingView, PlaylistsView,
                              # PlaylistDetailView, MiniPlayerView,
                              # SettingsView, SyncView, SyncSetupViews
  Components/                 # views and texts for both apps; DocumentPicker is iOS only
LocalMusicMac/
  LocalMusicMacApp.swift      # @main; windows and Settings
  AppModel+Mac.swift          # opens the library; export
  AppCommands.swift           # menus
  Views/                      # MainWindow, NewPlaylistSheet, AddTracksSheet, WelcomeView,
                              # SettingsWindow, SyncSettings, SyncSheets
```

The library:

- `Services/MusicVault.swift` — what songs and playlists look like in SyncKit (fields are listed there), and every read and edit. No other file touches an Automerge document
- `Services/LibraryStore.swift` — `@Observable @MainActor`; the slim `Track` array, debounced filter/sort pipeline, playlists, import. An edit shows at once and is saved right after, in order
- `Services/FolderImporter.swift` — copies a folder's songs and playlists into the vault, skipping what's there
- `Services/MetadataLoader.swift` — folder walk, ID3/iTunes metadata and lyrics, playlist (m3u/pls) parsing. Reads only
- `Services/LibraryExporter.swift` — writes songs and playlists to a folder as ordinary files
- `Services/ArtworkCache.swift` — decoded artwork, in memory only
- `Services/LibraryFolder.swift` — where SyncKit's folder is; readable copies for the share sheet

Playback:

- `Services/AudioPlayerManager.swift` — `@Observable @MainActor`; wraps `AVPlayer`, downloads a song that isn't here, owns lock-screen/Control Center integration
- `Services/SongAssetLoader.swift` — decrypts audio for AVFoundation as it asks for it
- `Services/PlaybackQueue.swift` — queue, shuffle and repeat as a pure state machine

Sync:

- `Services/SyncStore.swift` — `@Observable @MainActor`; when to sync, uploads and downloads, devices, warnings
- `Services/SyncSetup.swift` — the steps to turn on sync, pair, recover and change the code, without views
- `Services/SyncFolderStore.swift`, `CoordinatedFolderAccess.swift`, `FolderBookmark.swift` — the sync folder, file coordination, and the security-scoped bookmarks of both folders
- `Services/KeychainSecretStore.swift` — SyncKit's keys
- `Services/SyncMessage.swift` — what the app says for each error

## Key patterns

- **SyncKit is the source of truth.** A picked music folder is only read, during an import
- **Never change what a field in `MusicVault` means, or `MusicVault.app`'s ID.** Devices with other versions of the app read the same library. Add a new field instead
- A song's ID is `track:<SHA-256 of its file>`, so the same file is one song on every device. A song without `blob.audio` isn't imported yet and doesn't count
- A playlist's entries are a map from an ID to a song and a position. Change only the positions of what moved, so edits on two devices merge
- **Nothing readable on the disk**, except the copy for the share sheet and artwork on its way into SyncKit, both in the temporary folder
- `CoordinatedFolderAccess.listFiles` throws when the sync folder can't be reached. It must never return an empty list then
- `KeychainSecretStore.read` returns `nil` only when a secret isn't there. Otherwise this device gives up its place in the vault
- SyncKit is pinned to a commit in `project.yml`. Its format isn't final: read its README before moving the pin
- `Models/`, `Services/`, `Components/` and `Window/` compile for iOS and macOS. Only `AudioPlayerManager` imports UIKit or AppKit, for the picture it gives the system
- `LocalMusicMacTests/WindowTests.swift` opens the Mac app's windows. `LocalMusicTests/ScreenTests.swift` shows the screens on iPhone and iPad. CI keeps pictures of both in the `mac-screenshots` and `screenshots` artifacts: look at them after changing a view
