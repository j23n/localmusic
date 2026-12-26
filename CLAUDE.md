@.apple-ci/claude/j23n.md
@.apple-ci/claude/apps.md

# LocalMusic

Music player for iPhone, iPad and Mac, for the user's own audio files. SwiftUI. The library, audio included, lives in [SyncKit](https://github.com/j23n/synckit), encrypted, and syncs between devices through iCloud or a folder the user picks. Dependencies: SyncKit, and automerge-swift, which it brings.

## Build

```
xcodegen         # LocalMusic.xcodeproj from project.yml; then build in Xcode
make build       # for the iOS Simulator and the Mac, unsigned
make test-app    # the unit tests, on an iPhone simulator and on the Mac
make test-ui     # the UI test on iPhone and iPad, and the screens on an iPad
```

Requires Xcode 26+, targets iOS 26+ and macOS 26+ (SyncKit needs it), Swift 6 with `SWIFT_STRICT_CONCURRENCY: complete`. Unit tests live in `LocalMusicTests/` and run on iOS and macOS. `LocalMusicUITests/` is only for iOS and has a scheme of its own.

Where LocalMusic differs from the shared rules above:

- There's no Swift package, so nothing builds on Linux. `make test` only checks that no team is in git
- FeedbackKit and the workflows for Claude on GitHub aren't set up here

`.claude/CONVENTIONS.md` has the older conventions for architecture and UI. Where they disagree with the shared rules, the shared rules win.

## Architecture

One SwiftUI app, with one target for Mac, iPhone and iPad. `AppWindow` picks the layout by the window's size, never by the device: a sidebar, tables and a player bar from 780 points (`Window/LibraryWindow`), and three tabs below that and on an iPhone on its side (`Views/MainTabs`). State lives in `@Observable` stores injected via `@Environment(_:)`.

```
LocalMusic/
  LocalMusicApp.swift         # @main; AppStores opens the library
  AppCommands.swift           # a Mac's menus and space bar
  Logging.swift               # Log.<category> wrapping os.Logger
  Acknowledgments.txt         # licenses of the libraries
  Models/                     # Track, Playlist, SongMetadata, TrackLyrics, RecognizedSong,
                              # SyncWarning, RepeatMode, SyncedLyricLine
  Services/                   # see below
  Window/                     # AppModel (what a window's views share), and the wide
                              # layout: LibraryWindow, SidebarView, LibraryPage,
                              # PlaylistPage, SongTable (cells, menu), NowPlayingPage,
                              # PlayerBar, WindowText (texts that depend on numbers)
  Views/                      # AppWindow, WelcomeView, SettingsView, SyncView, SyncSetupViews,
                              # and the narrow layout: MainTabs, LibraryView, NowPlayingView,
                              # RecognizeView (a sheet of both layouts),
                              # PlaylistsView, PlaylistDetailView, MiniPlayerView
  Components/                 # parts of both layouts; Platform (what differs between the
                              # systems), FormParts, FolderPickers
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

Recognizing music:

- `Services/SongRecognizer.swift` — `@Observable @MainActor`; listens once and holds what the sheet shows
- `Services/SongListener.swift` — the microphone, ShazamKit and the cover's download, as closures that tests replace

Sync:

- `Services/SyncStore.swift` — `@Observable @MainActor`; when to sync, uploads and downloads, devices, warnings
- `Services/SyncSetup.swift` — the steps to turn on sync, pair, recover and change the code, without views
- `Services/SyncPlaceStore.swift`, `CloudAccess.swift` — where SyncKit's objects go: iCloud, or a picked folder; whether this build is signed for iCloud
- `Services/CoordinatedFolderAccess.swift`, `FolderBookmark.swift` — the sync folder, file coordination, and the security-scoped bookmarks of both folders
- `Services/KeychainSecretStore.swift` — SyncKit's keys
- `Services/SyncMessage.swift` — what the app says for each error

## Key patterns

- **SyncKit is the source of truth.** A picked music folder is only read, during an import
- **Never change what a field in `MusicVault` means, or `MusicVault.app`'s ID.** Devices with other versions of the app read the same library. Add a new field instead
- A song's ID is `track:<SHA-256 of its file>`, so the same file is one song on every device. A song without `blob.audio` isn't imported yet and doesn't count
- A playlist's entries are a map from an ID to a song and a position. Change only the positions of what moved, so edits on two devices merge
- A playlist that was deleted on one device and changed on another comes back, and so does a song that another device imported again. It stays, and each device that knew of the deletion says so in Settings › Sync, with a way to delete it (`SyncWarning.returned`)
- **Nothing readable on the disk**, except the copy for the share sheet and artwork on its way into SyncKit, both in the temporary folder
- What Shazam says about a song is only shown, with its link to Apple Music. Don't save it, its cover included, into the library: Apple's license for ShazamKit restricts copies
- The app itself links ShazamKit (`project.yml`). Without that, a Mac's sandbox keeps it from Shazam
- `CoordinatedFolderAccess.listFiles` throws when the sync folder can't be reached. It must never return an empty list then
- Make the iCloud store only with `CloudAccess.store()`. CloudKit stops an app that isn't signed for it, as tests and CI builds aren't
- `KeychainSecretStore.read` returns `nil` only when a secret isn't there. Otherwise this device gives up its place in the vault
- SyncKit is pinned to a commit in `project.yml`. Its format isn't final: read its README before moving the pin
- **Everything compiles for iOS and macOS.** Put what differs into `Components/Platform.swift` or `FormParts.swift`, and keep `#if os` out of the screens where you can
- A cell or menu of a `Table` gets the stores with `stores(of:)`. A Mac can make them without the page's environment, and then the app stops
- In a narrow window's `List`, rows above the first header don't go into a `Section`. A Mac adds an empty row as that section's header, as high as the title bar
- `LocalMusicTests/WindowTests.swift` opens the windows on a Mac. `LocalMusicTests/ScreenTests.swift` shows the screens on iPhone and iPad. `tools/with-pictures.sh` takes the pictures. They're in `.build/Pictures` and `.build/TestResults`, and in CI's `mac` and `iphone-ipad` artifacts: look at them after changing a view
