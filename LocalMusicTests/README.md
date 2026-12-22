# Tests

Unit and integration tests for LocalMusic. Run via:

```sh
xcodegen
xcodebuild test \
  -scheme LocalMusic \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

CI runs the suite on every PR via `.github/workflows/test.yml`.

Tests use [Swift Testing](https://developer.apple.com/xcode/swift-testing/)
(`@Test`, `#expect`, `#require`). XCTest assertions and `XCTestCase`
subclasses are not used.

## Layout

| File | Coverage |
|---|---|
| `Fixtures.swift` | Shared `Track` builders for in-memory tests |
| `VaultFixtures.swift` | `TestFolder` (vaults for several devices that share a sync folder), secrets in memory, pairing, a WAV generator |
| `MusicVaultTests.swift` | songs, artwork, lyrics and playlists in SyncKit; merging between two devices |
| `PlaylistTests.swift` | positions of playlist entries |
| `LibraryStoreTests.swift` | search, sort, sectioning, opening, edits and that they're saved |
| `FolderImporterTests.swift` | importing real audio files and playlists, and importing again |
| `MetadataLoaderTests.swift` | SYLT (UTF-8/Latin-1/UTF-16BE), m3u/pls parsing, path resolution, folder walk |
| `SyncStoreTests.swift` | sync, downloads and evicting, removed devices, warnings |
| `SyncSetupTests.swift` | turning on sync, pairing, recovery, changing the code |
| `SyncFolderTests.swift` | the sync folder with file coordination, bookmarks, names of shared files |
| `SyncWarningTests.swift` | which trouble is worth a warning, and when |
| `SongAssetLoaderTests.swift` | AVFoundation decoding and playing the encrypted copy |
| `ArtworkCacheTests.swift` | memory cache, scaling, missing pictures |
| `PlaybackQueueTests.swift` | Queue/shuffle/repeat state machine; `Action` dispatch |
| `TrackTests.swift` | `RepeatMode` raw values, `TrackLyrics` Codable |
| `HelpersTests.swift` | `Collection[safe:]`, `SyncedLyricsView.activeIndex` binary search |

## Refactor seams

These keep the production code testable. Don't remove without a replacement.

- `PlaybackQueue` (`LocalMusic/Services/PlaybackQueue.swift`) — pure value-type state machine. `AudioPlayerManager` delegates to it and applies a returned `Action`.
- `LibraryStore.open(_:)` takes a closure that makes the vault. Tests give one with secrets in memory: an unsigned test host can't use the Keychain.
- `SyncStore.init(access:bookmark:defaults:)` and `FolderBookmark.init(key:userDefaults:)` — tests inject local file access and a private `UserDefaults` suite.
- `JoinSetup` and `OfferSetup` take the interval at which they look for the other device.
- `ArtworkCache.init(data:)` — tests give the image data.
- `LibraryStore._testSeedTracks` / `_testWaitForApply` / `_testWaitForEdits` — `#if DEBUG` only.
- `SyncedLyricsView.activeIndex(in:at:)` — static helper so tests don't need a `View`.

## Not covered

- `KeychainSecretStore`, and a folder that is really in iCloud Drive. Both need a signed app on a device.
- The views. `UIDocumentPickerViewController` can't be driven from XCUITest, so UI tests need a debug-only launch argument that points to a folder in the test bundle.
- Import of tagged MP3/M4A files. The importer's tests use plain WAV files, which have no tags.
- `LibraryStore.scheduleApply` waits 250 ms before it searches, which makes search tests slow. An injectable interval would help.
