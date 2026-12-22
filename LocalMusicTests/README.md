# Tests

Tests for LocalMusic. `LocalMusicTests` holds the unit and integration tests, `LocalMusicUITests` one test that uses the real app: it imports a folder, plays a song, turns on sync and opens the app again. Run both via:

```sh
xcodegen
xcodebuild test \
  -scheme LocalMusic \
  -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test -scheme LocalMusicMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

The unit tests in this folder run on both platforms. The ones for the Mac app alone are in
`LocalMusicMacTests/`. There, `WindowTests` opens the app's windows with a small
library. With `TEST_RUNNER_SCREENSHOTS=<folder>` in the environment, it saves
pictures of them, as CI does in the `mac-screenshots` artifact.

