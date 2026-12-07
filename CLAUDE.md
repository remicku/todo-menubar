# CLAUDE.md

## Project

A macOS menu-bar app (SwiftUI, Swift 6, macOS 27 only, personal use) that mirrors the **My Day** view of Microsoft To Do for one personal Microsoft account: a panel with today's tasks and checkboxes, an "add a task" field, and a global shortcut that opens a quick-add popup. Official Microsoft Graph v1.0 is used for everything documented; My Day membership goes through an undocumented endpoint isolated in `Packages/TodoCore/Sources/TodoCore/Substrate/`; the M0 spike showed that it works with the owner's account ("Mode A", results in `docs/spike-results.md`). The repository is English and will probably become public; the UI is localized (English base + French) and follows the system language. The owner is learning Swift: prefer current, idiomatic Apple APIs and add a short comment where a choice is not obvious.

`PLAN.md` is the source of truth for scope, architecture and the ordered steps. `docs/journal.md` is the running record of what each session did, the choices it made and what it rejected, so that any agent, with any tool, can pick the project up with full context.

## Working rule

1. Read `PLAN.md` (§2 decisions, §4 architecture, then the requested step in §6) and `docs/journal.md`. Do not propose again an option that either file records as rejected, unless a new fact changes the reasoning: then say which fact.
2. Implement **only the requested step**. Do not start the next one, and do not add features from §9.
3. Run `make build`, `make test` and `make check`. All three must pass (before step 1.1 only `make check` exists).
4. Tell the owner exactly which "Check" items to verify by hand, and which `[MANUAL]` actions the step needs. The owner is new to Xcode and Apple development: when a question or an instruction uses an Apple term (team ID, entitlement, provisioning profile, scheme…), say in one sentence what it is and why it matters here.
5. Tick the step's checkbox in `PLAN.md` once the owner confirms the checks. If reality contradicted the plan, correct the plan in the same change.
6. Append an entry to `docs/journal.md` in the same change: what was done, the choices made and why, what was considered and rejected, open points. The format is at the top of that file. Discussions with the owner that settle something outside a step get an entry too.

## Commands

```sh
make build          # xcodebuild, Debug, output in ./build.noindex; then syncs the string catalog with the code
make test           # swift test --package-path Packages/TodoCore
make run            # build, quit any running copy, launch the Debug app
make run L=fr       # same, forced to French (L=en for English)
make check          # secret and personal-data scan, plus the French translations of the string catalog
make check-signing  # bundle ID, certificate, entitlements, client ID present; fails if a provisioning profile is embedded or the signature is ad hoc (SIGNED_APP=… for another copy)
make install        # Release build into /Applications (from step 6.4)
```

The `Makefile` starts in step 0.2 with `check` only and gets the other targets in step 1.1. `Config/Local.xcconfig` must exist before a build: copy `Config/Local.example.xcconfig` and fill it in.

## Conventions

- **Where code goes:** logic in `Packages/TodoCore` (no SwiftUI, no AppKit, fully unit-tested); the `TodoMenuBar/` app target holds only scenes, views and AppKit glue.
- **Never hand-edit the Xcode project file** (`TodoMenuBar.xcodeproj/project.xcproj`: Xcode 27 replaced `project.pbxproj` with this readable format, `PLAN.md` P15; the rule stands). New files inside `TodoMenuBar/` are picked up automatically. Any project setting, capability or package change is a `[MANUAL]` step for the owner: stop and ask.
- **Concurrency:** Swift 6 mode. `SyncEngine` and `AccessTokenProvider` are actors; `TodayStore` is `@MainActor @Observable`. No `@unchecked Sendable`, no `nonisolated(unsafe)`, no `DispatchQueue`.
- **Tests:** Swift Testing (`@Test`, `#expect`). No network and no real sleeps: inject `HTTPClient`, the clock and the stores. Fixtures live in `Tests/TodoCoreTests/Fixtures/`.
- **Network:** requests are serial, with one exception: the sweep for tasks due today (one Graph request per list) sends two at a time (`PLAN.md` decision 29). Bearer tokens only go to `graph.microsoft.com`, `substrate.office.com`, `login.microsoftonline.com`.
- **Undocumented API:** exactly two calls (read the My Day feed; patch `CommittedDay`, with `CommittedOrder` when adding), only inside `Substrate/`, only through `MyDayService`. No `x-anchormailbox` header.
- **Checking against To Do:** compare with the phone or the web app. The official Mac app can show stale data (`PLAN.md` S12).
- **Auth:** authority `/consumers` only. No MSAL. No restricted entitlements (no Keychain Sharing, no data-protection keychain): they would require a provisioning profile that expires after 7 days on the free Apple account.
- **Secrets and privacy:** tokens live in the Keychain (app) or in `~/Library/Application Support/com.remibrenaut.todomenubar.spike/` (spike), never in the working tree, never in a log. The client ID and team ID live in git-ignored `Config/Local.xcconfig`. Never commit real task titles, list names, IDs or email addresses: fixtures and docs hold sanitized data. Task titles are logged as private. Run `make check` before any commit.
- **Text:** code, comments, docs and commit messages are English. Every user-visible string goes through `TodoMenuBar/Localizable.xcstrings` with an English key and a French translation that says "vous", never "tu" (`PLAN.md` §3.5); `TodoCore` contains no user-visible string. Dates, times and counts use system formatters with an injected locale: no hard-coded locale, no format strings, plural variants in the catalog. `make build` adds new strings to the catalog (`xcodebuild` alone does not, `PLAN.md` P6): give each one its French, and delete the keys it marks stale, or `make check` fails. A translator `comment:` goes through a `Text` label (`Button { … } label: { Text("…", comment: "…") }`). The French puts a no-break space (U+00A0) before `:`, `!` and `?`.
- **Naming:** the app's name is `APP_DISPLAY_NAME` in `Config/App.xcconfig` and is written nowhere else. No string literal contains it: read it from the bundle (`AppConfig.displayName`) or, in the Makefile, from that file. The bundle ID `com.remibrenaut.todomenubar` never changes; derive the keychain service, logger subsystem and redirect URI from it.
- **Scripts:** Python 3.9, standard library only.
- **Dependencies:** KeyboardShortcuts is the only third-party package. Ask before adding another.
- **Yearly signing renewal:** the free Personal Team signing certificate lasts a year (the current one until 2027-12-01). When it runs out, the installed app stops launching (`Code Signature Invalid`) and `make install` finds no signing certificate; a rebuild alone does not renew it. The fix is `PLAN.md` §5C C3 (a new certificate from Xcode, then `make install`); look there first when the owner says the app no longer starts.
- **Toolchain is recent** (Xcode 27, Swift 6.4, macOS 27). When an API does not behave as expected, read the current Apple documentation instead of guessing; `PLAN.md` §1.4 lists the macOS 27 menu-bar changes already found.
- **Commits:** only when asked; one per completed step, Conventional Commits (`feat(m3): …`).
