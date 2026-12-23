# CLAUDE.md

Conventions of this repository, for anyone who changes it, with or without a coding assistant.

## Project

A macOS menu-bar app (SwiftUI, Swift 6, macOS 27 only) that mirrors the **My Day** view of Microsoft To Do for one personal account. [`README.md`](README.md) says what it does and how to build it. [`docs/design.md`](docs/design.md) holds the facts it rests on (§1), the decisions with the rejected options (§2), the interface (§3) and the architecture (§4).

Before a change, read §2 and §4 of `docs/design.md`. An option recorded there as rejected needs a new fact to come back. When the code and that file disagree, the same change corrects the file.

## Commands

```sh
make build          # Debug build in ./build.noindex, then syncs the string catalog with the code
make test           # the tests of TodoCore, no network
make run            # build, quit any running copy, launch the Debug app (L=fr or L=en forces a language)
make check          # secret and personal-data scan, and the French translations
make check-signing  # signature, entitlements and client ID of a build (SIGNED_APP=… for another copy)
make install        # Release build into /Applications
```

`make build`, `make test` and `make check` must pass before a commit. A build needs `Config/Local.xcconfig`: copy `Config/Local.example.xcconfig` and fill it in.

## Code

- **Where code goes:** logic in `Packages/TodoCore` (no SwiftUI, no AppKit, unit-tested); the `TodoMenuBar/` target holds only scenes, views and AppKit glue.
- **Xcode project:** never edit `TodoMenuBar.xcodeproj/project.xcproj` by hand. New files inside `TodoMenuBar/` join the target by themselves; settings, capabilities and packages are changed in Xcode.
- **Concurrency:** `SyncEngine` and `AccessTokenProvider` are actors; `TodayStore` is `@MainActor @Observable`. No `@unchecked Sendable`, no `nonisolated(unsafe)`, no `DispatchQueue`.
- **Network:** requests are serial, except the sweep of the tasks due today, two at a time (decision 29). Bearer tokens go to `graph.microsoft.com`, `substrate.office.com` and `login.microsoftonline.com` only.
- **Undocumented API:** two calls, read the My Day feed and patch `CommittedDay`, only inside `Substrate/` and only through `MyDayService`.
- **Auth:** the `/consumers` authority only. No MSAL and no restricted entitlement (decision 1).
- **Tests:** Swift Testing. No network and no real sleep: inject `HTTPClient`, the clock and the stores. Fixtures are in `Tests/TodoCoreTests/Fixtures/`.
- **Comments** say why: a constraint, a trap, a fact of `docs/design.md` (`S4`, `M19`) or a decision (by its number). Not what the code already says, nor how it used to be.
- **Dependencies:** KeyboardShortcuts is the only third-party package. Scripts use Python 3.9 and its standard library.
- **Recent toolchain** (Xcode 27, Swift 6.4, macOS 27): when an API does not behave as expected, read Apple's current documentation; §1.4 of `docs/design.md` lists what was already found.

## Text and names

- Code, comments, documents and commit messages are in English.
- Every string the user sees is in `TodoMenuBar/Localizable.xcstrings`, with an English key and a French translation that says "vous" (§3.5). `make build` adds the new ones; give each its French and delete the keys marked stale. `TodoCore` contains no such string.
- Dates, times and counts use the system formatters with an injected locale, and plural variants in the catalog.
- The app's name is written in `Config/App.xcconfig` and the README, nowhere else: code reads `AppConfig.displayName`. The bundle identifier never changes; the keychain service, the log subsystem and the redirect URI derive from it.

## Privacy

- Tokens live in the keychain, never in a file of the repository nor in a log. The client ID and the team ID live in `Config/Local.xcconfig`, which git ignores.
- No real task title, list name, ID or email address in a commit: fixtures and documents hold sanitized data. Logs never hold a title or an ID.
- A change to the setup, a setting or a permission updates the README too.

Commits follow Conventional Commits.
