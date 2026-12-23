# Developer commands. Run `make check` before any commit.

# The app's name is written only in Config/App.xcconfig (design.md decision 22),
# so it is read from there: the text after "APP_DISPLAY_NAME =", up to a "//"
# comment or the end of the line. "TodoMenuBar" below is only the Xcode project
# and scheme name, an internal codename that users never see.
APP_NAME := $(shell sed -nE 's|^[[:space:]]*APP_DISPLAY_NAME[[:space:]]*=[[:space:]]*([^/]*[^/[:space:]]).*|\1|p' Config/App.xcconfig)
ifeq ($(APP_NAME),)
$(error APP_DISPLAY_NAME not found in Config/App.xcconfig)
endif

PROJECT  := TodoMenuBar.xcodeproj
SCHEME   := TodoMenuBar
# Where xcodebuild writes everything. Spotlight does not index a folder whose
# name ends in ".noindex" (Xcode names its own folders so), so the builds here
# do not show in Spotlight next to the copy in /Applications (design.md M22).
BUILD_DIR := build.noindex
APP_PATH := $(BUILD_DIR)/Build/Products/Debug/$(APP_NAME).app
# The Release build, and where `make install` puts it.
RELEASE_APP_PATH := $(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app
INSTALL_PATH     := /Applications/$(APP_NAME).app

# The copy `make check-signing` looks at: the Debug build, unless the command
# names another (`make check-signing SIGNED_APP=/Applications/….app`).
SIGNED_APP ?= $(APP_PATH)

# One build command for Debug and Release; the configuration comes after it.
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
  -destination 'platform=macOS' -derivedDataPath $(BUILD_DIR) -quiet

# Config/Local.xcconfig holds the client ID and the team ID; without it the app
# would build but could neither sign in nor be signed with your team, so stop
# early and say why. Used as the first line of a recipe: `$(REQUIRE_LOCAL_CONFIG)`.
REQUIRE_LOCAL_CONFIG := @test -f Config/Local.xcconfig || { \
  echo "Config/Local.xcconfig is missing: copy Config/Local.example.xcconfig to it and fill it in (README, step 3)." >&2; \
  exit 1; }

# Waits up to 5 s for the running copy, Debug or installed, to be gone after
# `pkill`, so that the next copy does not start beside it.
QUIT_RUNNING_APP := pkill -x "$(APP_NAME)" || true; \
  for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -qx "$(APP_NAME)" || break; sleep 0.5; done

# Every user-visible string, English and French (design.md §4.8).
CATALOG  := TodoMenuBar/Localizable.xcstrings
# While it compiles the app, the Swift compiler writes the strings it finds in
# each source file to a .stringsdata file (build setting SWIFT_EMIT_LOC_STRINGS),
# one folder per architecture. "TodoMenuBar.build" is the project, then the target.
STRINGSDATA := $(BUILD_DIR)/Build/Intermediates.noindex/TodoMenuBar.build/Debug/TodoMenuBar.build/Objects-normal/*/*.stringsdata

.PHONY: build test run check check-signing install

# Debug build of the app into ./build.noindex.
#
# Then the string catalog is synced with the code, as Xcode does after each
# build; xcodebuild does not (design.md P6). A new string in the code appears in
# the catalog without a translation, and a string the code no longer uses is
# marked stale: `make check` fails on both until the catalog is fixed. The tool
# leaves the file untouched when nothing changed.
#
# The build changes the files inside the bundle but not the date of the bundle
# folder itself; `touch` moves it, so that the Dock and Spotlight show a changed
# icon instead of the one they cached for that version (design.md P25).
build:
	$(REQUIRE_LOCAL_CONFIG)
	$(XCODEBUILD) -configuration Debug build
	touch "$(APP_PATH)"
	xcrun xcstringstool sync $(CATALOG) --stringsdata $(STRINGSDATA)

# Logic tests of the TodoCore package (design.md §4.9): no network, no Xcode.
# A missing package is an error, not "nothing to test".
test:
	swift test --package-path Packages/TodoCore

# Build, quit the running copy if there is one, launch the new build.
# `make run L=fr` (or L=en) forces the UI language without touching the system
# setting: macOS reads -AppleLanguages from the command line before its defaults.
run: build
	@$(QUIT_RUNNING_APP)
	open "$(APP_PATH)" $(if $(L),--args -AppleLanguages '($(L))')

# Secret and personal-data scan, then the translations. Run it before any commit.
# Each script first checks that its own rules still work (--self-test). The
# scan covers every file git would commit; the translation check fails on a
# string of the catalog without French, stale, or with wrong placeholders.
check:
	python3 scripts/check_repo.py --self-test
	python3 scripts/check_repo.py
	python3 scripts/check_strings.py --self-test
	python3 scripts/check_strings.py

# What macOS sees of the built app (the Debug build unless SIGNED_APP names
# another copy). Fails on the three things that would break the free Personal
# Team setup: an ad hoc signature (the keychain would ask again at each build,
# design.md M17), an embedded provisioning profile (it would expire after 7 days,
# design.md decision 1) and a missing client ID. Only the kind of certificate is
# printed: its full name holds the Apple account's name, and the client ID is
# reported as "set" or "empty", never printed.
check-signing: PLIST = $(SIGNED_APP)/Contents/Info.plist
check-signing:
	@test -d "$(SIGNED_APP)" || { echo "No app at $(SIGNED_APP): run make build first." >&2; exit 1; }
	@echo "App:          $(SIGNED_APP)"
	@echo "Bundle name:  $$(plutil -extract CFBundleName raw -o - "$(PLIST)")"
	@echo "Bundle ID:    $$(plutil -extract CFBundleIdentifier raw -o - "$(PLIST)")"
	@cert="$$(codesign -dvv "$(SIGNED_APP)" 2>&1 | sed -n 's/^Authority=\([^:]*\).*/\1/p' | head -n 1)"; \
	if [ -z "$$cert" ]; then \
	  echo "FAIL: signed ad hoc (\"Sign to Run Locally\"), not with your team's certificate (README, step 2)." >&2; exit 1; \
	else \
	  echo "Certificate:  $$cert"; \
	fi
	@echo "Entitlements:"
	@codesign -d --entitlements - --xml "$(SIGNED_APP)" 2>/dev/null | plutil -p -
	@if [ -e "$(SIGNED_APP)/Contents/embedded.provisionprofile" ]; then \
	  echo "FAIL: a provisioning profile is embedded in the app." >&2; exit 1; \
	else \
	  echo "Provisioning profile: none"; \
	fi
	@id="$$(plutil -extract MSClientID raw -o - "$(PLIST)" 2>/dev/null)"; \
	if [ -z "$$id" ] || [ "$$id" = "00000000-0000-0000-0000-000000000000" ]; then \
	  echo "FAIL: client ID empty (set MS_CLIENT_ID in Config/Local.xcconfig)." >&2; exit 1; \
	else \
	  echo "Client ID: set"; \
	fi

# Release build, installed into /Applications: the copy that "Open at login"
# opens, and the one to use day to day. Run it again once a year, when the
# signing certificate is renewed (README, Known limits).
#
# The Release build is checked before anything is replaced, so a build that
# would not work never takes the place of one that does. Then the running copy
# quits, Debug or installed, the old copy goes, and `ditto` copies the bundle as
# macOS made it (permissions, extended attributes, signature). A plain `cp -R`
# into an existing folder would merge the two versions; `ditto` merges too,
# hence the `rm` first. `ditto` also keeps the bundle folder's date, which
# the build never moves: `touch` makes it the date of the install, or the Dock
# and Spotlight keep the icon they cached for that version (design.md P25). The
# copy's signature is verified, then it opens.
# The sign-in, the settings and the cached tasks are kept: they belong to the
# bundle identifier and the signing certificate, not to this file (design.md M17).
install:
	$(REQUIRE_LOCAL_CONFIG)
	$(XCODEBUILD) -configuration Release build
	@$(MAKE) --no-print-directory check-signing SIGNED_APP="$(RELEASE_APP_PATH)"
	@$(QUIT_RUNNING_APP)
	rm -rf "$(INSTALL_PATH)"
	ditto "$(RELEASE_APP_PATH)" "$(INSTALL_PATH)"
	touch "$(INSTALL_PATH)"
	codesign --verify --strict "$(INSTALL_PATH)"
	open "$(INSTALL_PATH)"
