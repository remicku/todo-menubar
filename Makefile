# Developer commands (PLAN.md §6, step 1.1). Run `make check` before any commit.

# The app's name is written only in Config/App.xcconfig (PLAN.md decision 22),
# so it is read from there: the text after "APP_DISPLAY_NAME =", up to a "//"
# comment or the end of the line. "TodoMenuBar" below is only the Xcode project
# and scheme name, an internal codename that users never see.
APP_NAME := $(shell sed -nE 's|^[[:space:]]*APP_DISPLAY_NAME[[:space:]]*=[[:space:]]*([^/]*[^/[:space:]]).*|\1|p' Config/App.xcconfig)
ifeq ($(APP_NAME),)
$(error APP_DISPLAY_NAME not found in Config/App.xcconfig)
endif

PROJECT  := TodoMenuBar.xcodeproj
SCHEME   := TodoMenuBar
APP_PATH := build/Build/Products/Debug/$(APP_NAME).app
PLIST    := $(APP_PATH)/Contents/Info.plist

# Every user-visible string, English and French (PLAN.md §4.8).
CATALOG  := TodoMenuBar/Localizable.xcstrings
# While it compiles the app, the Swift compiler writes the strings it finds in
# each source file to a .stringsdata file (build setting SWIFT_EMIT_LOC_STRINGS),
# one folder per architecture. "TodoMenuBar.build" is the project, then the target.
STRINGSDATA := build/Build/Intermediates.noindex/TodoMenuBar.build/Debug/TodoMenuBar.build/Objects-normal/*/*.stringsdata

# These names are commands, not files to build.
.PHONY: build test run check check-signing

# Debug build of the app into ./build. Config/Local.xcconfig holds the client ID
# and the team ID; without it the app would build but could neither sign in nor
# be signed with your team, so stop early and say why.
#
# Then the string catalog is synced with the code, as Xcode does after each
# build; xcodebuild does not (PLAN.md P6). A new string in the code appears in
# the catalog without a translation, and a string the code no longer uses is
# marked stale: `make check` fails on both until the catalog is fixed. The tool
# leaves the file untouched when nothing changed.
build:
	@test -f Config/Local.xcconfig || { \
	  echo "Config/Local.xcconfig is missing: copy Config/Local.example.xcconfig to it and fill it in (PLAN.md §4.8)." >&2; \
	  exit 1; }
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug \
	  -destination 'platform=macOS' -derivedDataPath build -quiet build
	xcrun xcstringstool sync $(CATALOG) --stringsdata $(STRINGSDATA)

# Logic tests of the TodoCore package (PLAN.md §7): no network, no Xcode.
# A missing package is an error, not "nothing to test".
test:
	swift test --package-path Packages/TodoCore

# Build, quit the running copy if there is one, launch the new build.
# `make run L=fr` (or L=en) forces the UI language without touching the system
# setting: macOS reads -AppleLanguages from the command line before its defaults.
run: build
	@pkill -x "$(APP_NAME)" || true
	@for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -qx "$(APP_NAME)" || break; sleep 0.5; done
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

# What macOS sees of the built app. Fails on the two things that would break the
# free Personal Team setup: an embedded provisioning profile (it would expire
# after 7 days, PLAN.md decision 1) and a missing client ID. The client ID is
# reported as "set" or "empty", never printed.
check-signing:
	@test -d "$(APP_PATH)" || { echo "No app at $(APP_PATH): run make build first." >&2; exit 1; }
	@echo "Bundle name:  $$(plutil -extract CFBundleName raw -o - "$(PLIST)")"
	@echo "Bundle ID:    $$(plutil -extract CFBundleIdentifier raw -o - "$(PLIST)")"
	@echo "Entitlements:"
	@codesign -d --entitlements - --xml "$(APP_PATH)" 2>/dev/null | plutil -p -
	@if [ -e "$(APP_PATH)/Contents/embedded.provisionprofile" ]; then \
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
