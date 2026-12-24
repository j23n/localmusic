# LocalMusic: every command a contributor, an agent and CI run (j23n/apple-ci, README.md).
# The settings, the shared rules (.apple-ci/apple.mk, a copy of apple-ci's make/apple.mk), then
# test, ci-linux and ci-macos, and the app's own: test-ui and test-launch.

SHELL := /bin/bash

PROJECT_SPEC := project.yml
XCODEPROJ := LocalMusic.xcodeproj
SCHEME ?= LocalMusic
PLATFORMS := ios mac
TEST_APP_PLATFORMS := ios mac
# The folders, whose dates change when a file comes or goes, because the project lists each file.
PROJECT_INPUTS := Config/Project.xcconfig $(shell find LocalMusic LocalMusicTests LocalMusicUITests -name '*.xcassets' -prune -o -type d -print | grep -v ' ')

include .apple-ci/apple.mk

# The newest large iPad that Xcode has.
IPAD_SIMULATOR ?= $(shell xcrun simctl list devices available | grep -o 'iPad Pro 13-inch ([A-Z0-9]*)' | tail -1)
PICTURES := $(CURDIR)/.build/Pictures
WITH_PICTURES := tools/with-pictures.sh

# In the simulator, the Keychain needs a signed app. On a Mac, an app that's signed without a team
# may not have the entitlement for the Keychain, so its tests run unsigned.
test-app-ios: UNSIGNED = CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=
test-app-mac: SIGNED_LOCALLY = CODE_SIGNING_ALLOWED=NO

.PHONY: help bootstrap test test-team test-ui test-ui-iphone test-ui-ipad test-screens-ipad \
	test-launch ci-linux ci-macos clean

help:
	@echo "make bootstrap  the tools and the Xcode project"
	@echo "make signing TEAM=…   your Apple Developer team, for this clone only"
	@echo "make test       the checks that need no Mac"
	@echo "make build      the app for the iOS Simulator and the Mac, unsigned"
	@echo "make test-app   the unit tests on an iPhone simulator and on the Mac"
	@echo "make test-ui    the UI test on iPhone and iPad, and the screens on an iPad"
	@echo "make ci-linux | ci-macos   what CI runs"

bootstrap: tools project

# The app has no package, so there are no Swift tests without a Mac.
test: test-team

# The owner's team stays out of git.
test-team:
	@! git grep -nE 'DEVELOPMENT_TEAM[^=:]*[=:][[:space:]]*"?[A-Z0-9]{10}' -- project.yml '*.xcconfig' || \
		{ echo "A team is tracked: move it to Signing.xcconfig (make signing TEAM=…)"; exit 1; }

test-ui: test-ui-iphone test-ui-ipad test-screens-ipad

# In a folder of its own, because this scheme builds an app without the unit tests in it.
UI_TESTS = $(MAKE) --no-print-directory test-app-ios SCHEME=LocalMusicUITests DERIVED_DATA='$(CURDIR)/.build/DerivedDataUI'

test-ui-iphone:
	$(UI_TESTS) TEST_RESULTS='$(CURDIR)/.build/TestResults/ui-iphone'

test-ui-ipad:
	$(UI_TESTS) TEST_RESULTS='$(CURDIR)/.build/TestResults/ui-ipad' IOS_SIMULATOR='$(IPAD_SIMULATOR)'

test-screens-ipad:
	$(WITH_PICTURES) '$(IPAD_SIMULATOR)' '$(PICTURES)/ipad' \
	  $(MAKE) --no-print-directory test-app-ios IOS_SIMULATOR='$(IPAD_SIMULATOR)' \
	  TEST_RESULTS='$(CURDIR)/.build/TestResults/screens-ipad' TEST_APP_FLAGS=-only-testing:LocalMusicTests/ScreenTests

# Tests don't open the real library. This does, with the Keychain, so it only runs in CI.
test-launch: build-mac
	@[ -n "$$CI" ] || { echo "test-launch opens this Mac's own library, so it only runs in CI"; exit 1; }
	tools/test-launch.sh '$(DERIVED_DATA)/Build/Products/$(CONFIG)/LocalMusic.app' '$(PICTURES)/mac'

ci-linux: test

ci-macos: test build test-app-ios
	$(WITH_PICTURES) mac '$(PICTURES)/mac' $(MAKE) --no-print-directory test-app-mac
	@[ -z "$$CI" ] || $(MAKE) --no-print-directory test-launch

clean:
	rm -rf $(XCODEPROJ) .build
