# Tests

Tests for LocalMusic. `LocalMusicTests` holds the unit and integration tests, `LocalMusicUITests` one test that uses the real app: it imports a folder, plays a song, turns on sync and opens the app again. Each has a scheme:

```sh
make test-app   # LocalMusic: the unit tests, on an iPhone simulator and on the Mac
make test-ui    # LocalMusicUITests on iPhone and iPad, and ScreenTests on an iPad
```

`IOS_SIMULATOR="iPhone Air"` picks another iPhone, and `TEST_APP_FLAGS=-only-testing:LocalMusicTests/ScreenTests` runs only some tests. In the simulator the tests are signed to run locally, because the Keychain needs a signed app. On a Mac they're unsigned.

The unit tests run on all devices, except `ScreenTests`, which is for iPhone and iPad, and `WindowTests`, which is for the Mac. The UI test is for iPhone and iPad.

CI runs them on `main`, and on a pull request labeled `ci:mac`. The results are in `.build/TestResults`, and pictures of the app in `.build/Pictures`. CI keeps both, as `mac` and `iphone-ipad`:

- **iPhone:** `ScreenTests` and the UI test attach their pictures to the test results.
- **iPad:** `make test-ui` takes the pictures of `ScreenTests` from the iPad's screen, into `.build/Pictures/ipad`.
- **Mac:** `make ci-macos` takes pictures of the windows of `WindowTests`, into `.build/Pictures/mac`.

`tools/with-pictures.sh` takes the pictures, because the tests may not.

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
| `WindowTests.swift` | the windows on a Mac, wide and narrow, in pictures; the first import; a window that changes its size |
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
| `SongRecognizerTests.swift` | what each of Shazam's answers shows, the microphone, pausing the player, finding the song in the library |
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
- `SongListener` stands between the app and the microphone, Shazam and the covers. `AppModel` and `SongRecognizer` take one.
- `ArtworkCache.init(data:)` — tests give the image data.
- `LibraryStore._testSeedTracks` / `_testWaitForApply` / `_testWaitForEdits` — `#if DEBUG` only.
- `SyncedLyricsView.activeIndex(in:at:)` — static helper so tests don't need a `View`.

## Not covered

- iCloud with a real account, a folder that is really in iCloud Drive, and the Keychain of a real device.
- Two devices with the real app. `SyncStoreTests` and `SyncSetupTests` do it without the views.
- Shazam and the microphone. They need a signed app, a real device and a person.
- The system's folder picker, which XCUITest can't drive. In debug builds, `LocalMusicApp` takes folders from the environment instead (`UITest`).
- Import of tagged MP3/M4A files. The importer's tests use plain WAV files, which have no tags.
- `LibraryStore.scheduleApply` waits 250 ms before it searches, which makes search tests slow. An injectable interval would help.
