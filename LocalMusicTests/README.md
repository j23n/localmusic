# Tests

Tests for LocalMusic. `LocalMusicTests` holds the unit and integration tests, `LocalMusicUITests` one test that uses the real app: it imports a folder, plays a song, turns on sync and opens the app again. Each has a scheme:

```sh
xcodegen
xcodebuild test \
  -scheme LocalMusic \
  -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test \
  -scheme LocalMusicUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test -scheme LocalMusic -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

The unit tests run on all devices, except `ScreenTests`, which is for iPhone and iPad, and `WindowTests`, which is for the Mac. The UI test is for iPhone and iPad.

CI runs them on every PR via `.github/workflows/test.yml`, and keeps pictures of the apps:

- `screenshots`: the app on an iPhone and on an iPad, from `ScreenTests` and the UI test. They're attachments of the test results, except those in `ipad-screen`, which the workflow takes of the iPad's screen. Only these tests also run on an iPad.
- `mac-screenshots`: the app on a Mac, from `WindowTests`. It saves them to the folder in `TEST_RUNNER_SCREENSHOTS`.

Unit tests use [Swift Testing](https://developer.apple.com/xcode/swift-testing/)
(`@Test`, `#expect`, `#require`). XCTest assertions and `XCTestCase`
subclasses are only for the UI test, which Swift Testing can't do.

## Layout

| File | Coverage |
|---|---|
| `Fixtures.swift` | Shared `Track` builders for in-memory tests |
| `VaultFixtures.swift` | `TestFolder` (vaults for several devices that share a sync folder), secrets and iCloud in memory, pairing |
| `SampleLibrary.swift` | songs with artwork and lyrics, and playlists, for pictures of the app |
| `ScreenTests.swift` | the screens on iPhone and iPad, in pictures |
| `WindowTests.swift` | the windows on a Mac, wide and narrow, in pictures; the first import |
| `WindowTextTests.swift` | texts with numbers, and the sync status in the sidebar |
| `WAV.swift` | makes playable audio files, also for the UI test |
| `MusicVaultTests.swift` | songs, artwork, lyrics and playlists in SyncKit; merging between two devices |
| `PlaylistTests.swift` | positions of playlist entries |
| `LibraryStoreTests.swift` | search, sort, sectioning, opening, edits and that they're saved |
| `FolderImporterTests.swift` | importing real audio files and playlists, and importing again |
| `MetadataLoaderTests.swift` | SYLT (UTF-8/Latin-1/UTF-16BE), m3u/pls parsing, path resolution, folder walk |
| `SyncStoreTests.swift` | sync, downloads and evicting, removed devices, warnings; iCloud or a folder |
| `CloudAccessTests.swift` | whether a build is signed for iCloud |
| `SyncSetupTests.swift` | turning on sync, pairing, recovery, changing the code |
| `SyncFolderTests.swift` | the sync folder with file coordination, bookmarks, names of shared files |
| `SyncWarningTests.swift` | which trouble is worth a warning, and when |
| `SongAssetLoaderTests.swift` | AVFoundation decoding and playing the encrypted copy |
| `LibraryExporterTests.swift` | exported files and playlists, and songs that are on another device |
| `KeychainSecretStoreTests.swift` | keeping, changing and removing a secret |
| `ArtworkCacheTests.swift` | memory cache, scaling, missing pictures |
| `PlaybackQueueTests.swift` | Queue/shuffle/repeat state machine; `Action` dispatch |
| `PlaylistDropTests.swift` | dropping songs on a playlist, and sorting by column |
| `TrackTests.swift` | `RepeatMode` raw values, `TrackLyrics` Codable |
| `HelpersTests.swift` | `Collection[safe:]`, `SongTime`, `SyncedLyricsView.activeIndex` binary search |

## Refactor seams

These keep the production code testable. Don't remove without a replacement.

- `PlaybackQueue` (`LocalMusic/Services/PlaybackQueue.swift`) — pure value-type state machine. `AudioPlayerManager` delegates to it and applies a returned `Action`.
- `LibraryStore.open(_:)` takes a closure that makes the vault. Tests give one with secrets in memory, so that they never touch the real library.
- `SyncStore.init(cloud:access:bookmark:defaults:)` and `FolderBookmark.init(key:userDefaults:)` — tests inject a store in place of iCloud, local file access and a private `UserDefaults` suite.
- `JoinSetup` and `OfferSetup` take the interval at which they look for the other device.
- `ArtworkCache.init(data:)` — tests give the image data.
- `LibraryStore._testSeedTracks` / `_testWaitForApply` / `_testWaitForEdits` — `#if DEBUG` only.
- `SyncedLyricsView.activeIndex(in:at:)` — static helper so tests don't need a `View`.

## Not covered

- iCloud with a real account, a folder that is really in iCloud Drive, and the Keychain of a real device.
- Two devices with the real app. `SyncStoreTests` and `SyncSetupTests` do it without the views.
- The system's folder picker, which XCUITest can't drive. In debug builds, `LocalMusicApp` takes folders from the environment instead (`UITest`).
- Import of tagged MP3/M4A files. The importer's tests use plain WAV files, which have no tags.
- `LibraryStore.scheduleApply` waits 250 ms before it searches, which makes search tests slow. An injectable interval would help.
