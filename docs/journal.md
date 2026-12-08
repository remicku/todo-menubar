# Project journal

A running record of what each work session did, the choices it made and why, and what it considered and set aside. Its purpose: any agent or person who picks the project up, with any tool, has the full context and does not propose again something that was already rejected.

## Where things are recorded

| What | Where |
| --- | --- |
| Scope, architecture, ordered steps | `PLAN.md` (source of truth) |
| Design decisions and the options rejected with them (MSAL, delta sync, change notifications, a right-click menu, SwiftData…) | `PLAN.md` §2, with the facts behind them in §1 |
| Ideas postponed to later versions | `PLAN.md` §9 |
| Results of the M0 experiments | `docs/spike-results.md` (from step 0.4) |
| What each session did, the choices made while implementing, surprises, open points | this file |
| Rules for agents | `CLAUDE.md` |

A decision that changes the plan is written in `PLAN.md`; this file says when and why it changed, and links to the section.

## How to write an entry

- One entry per session or per step, newest at the bottom. Never rewrite an old entry: add a new one that corrects it.
- Title: date, step, agent (tool and model).
- Sections, each only if there is something to say: **Done**, **Choices** (what and why), **Considered and rejected** (what and why), **Departures from the plan**, **Open points**.
- Keep it short: what a newcomer could not guess from the code or from `PLAN.md`.
- This file is committed, so the privacy rules apply: no token, no client ID, no email address, no real task title, list name or ID. `make check` scans it.

---

## 2026-11-14 — Planning (Claude Code, Claude Fable 5.2)

**Done.** Wrote `PLAN.md` and `CLAUDE.md` from the owner's private brief and a question-and-answer session. Nothing was implemented.

The reasoning of that session is in `PLAN.md` itself: verified facts in §1, the 25 decisions in §2 (items marked ⚠ depart from the brief), the table of decisions taken with the owner in §0.

## 2026-11-14 — Step 0.2, repository scaffolding (Claude Code, Claude Fable 5.2)

**Done.** `.gitignore`, `Config/Local.example.xcconfig`, `Config/Local.xcconfig` (git-ignored copy; the owner put the client ID in it, §5A A7), `scripts/check_repo.py`, `.githooks/pre-commit`, `Makefile` (`check` only), `README.md` stub. `git init` on branch `main`, `core.hooksPath` set to `.githooks`. The owner confirmed step 0.1 (§5A A1 to A6) in the same session. First commits of the repository: plan and agent instructions, then the scaffolding, then this journal.

Verified: `make check` passes; in a throwaway copy of the repository the hook refused a client ID (also in upper case, also with `git commit -a`), an email address, a token, and a forced `git add -f` of the two forbidden files; `--history` found a secret committed with `--no-verify` and deleted afterwards, and an address in a commit message. With the real `Local.xcconfig`, the hook refuses a scratch file that holds the client ID.

**Choices.**

- *The default scan covers untracked files too* (everything not git-ignored). Scanning only tracked files would scan nothing before the first `git add`, which is exactly when `make check` is run.
- *A token value is "real" from 32 characters, with at least one digit.* Real tokens are hundreds of characters long. Tests in later steps need short fake tokens (`"fake-refresh-token"`), and code such as `access_token = response.body.value` must not match.
- *Findings are printed cut short* (three characters and the length). The scan output ends up in terminals, logs and agent transcripts; it must not copy the secret there.
- *The staged scan reads the index, not the working copy*, and lets git's `GIT_INDEX_FILE` through, so `git commit -a` and partial commits are scanned as committed.
- *`--history` also reads commit messages.* They are published with the repository. Author and committer addresses are not scanned: the owner keeps the global git address during development and rewrites it before publication (`PLAN.md` §5D D2).
- *Two paths are refused whatever they contain*: `Config/Local.xcconfig` and `PLAN_PROMPT.md`. `.gitignore` does not stop `git add -f`.
- *Values of `Local.xcconfig` that also appear in the example file are not searched for*, otherwise the committed placeholders would fail the scan. Values under 8 characters are skipped too.
- *Email allow-list*: `example.com`, `example.org`, `example.net`, `noreply` addresses, and two things that only look like addresses: the SSH form `git@host:owner/repo` and Retina file names such as `Icon@2x.png`.
- *Binary files are skipped* (same test as git: a NUL byte in the first 8000 bytes); UTF-16 text is decoded.
- *The README title does not contain the app's name*, because of the rule that the name is written only in `Config/App.xcconfig`.

**Considered and rejected.**

- *An inline marker to silence the scan on one line* (for instance a comment saying "allow"). It would be the easy way around the guard. A test that needs a fake JWT or a long fake token builds it at run time, as the self-test of `check_repo.py` does.
- *Scanning only the added lines of a commit* instead of the whole staged file. More code, and a secret already present in a file would go unnoticed.

**Departures from the plan.** None in scope. `PLAN.md` §4.8 described a slightly narrower scan; the paragraph now matches the script. `docs/journal.md` (this file) was added at the owner's request, with a rule in `CLAUDE.md` and a line in `PLAN.md` §4.1.

**Open points.**

- Step 1.1: decision 20 says that if Xcode writes the Apple team ID back into the project file, it stays there. The scan fails on any value of `Local.xcconfig`, so `make check` would then fail on `project.pbxproj`. To settle in step 1.1: either the team ID really stays out of the project file, or `DEVELOPMENT_TEAM` is exempted from the scan.
- `PLAN.md` names Claude Opus as the implementer; step 0.2 was done by Claude Fable 5.2.

## 2026-11-14 — Step 0.3, spike script (Claude Code, Claude Fable 5.2)

**Done.** `spike/todo_spike.py` and `spike/README.md`. The owner chose to do this step in the same session as 0.2. The owner then ran `login` and `lists` with the real account: both work, so the app registration and the Graph token are good (experiment E1). The token for the undocumented endpoint (E2) is not tested yet.

Verified without the owner's account: a harness that replaces the network function by a fake Microsoft ran every command and checked that no token, ID token, device code or `Authorization` header is printed or saved, that `token.json` holds only the rotated refresh token with mode 600, that IDs are percent-encoded in URL paths, that a sign-in from another tenant saves nothing, and that `sanitize` leaves no real value and gives the same list the same fake ID in two fixtures. Against a local HTTP server: a redirect is not followed, and an error status comes back as a response. One real request was sent: the first leg of the device-code flow, which Microsoft accepts with the owner's client ID for both APIs at once, for Graph alone and for Outlook alone. Whether the token leg then succeeds with two APIs is only known after a real `login`.

**Choices.**

- *`sanitize` removes by default.* A text value survives only if it is a date, or if its key is a known enum and the value looks like one. Unknown keys become `<removed>`. The other way round (remove what is known to be personal) would let through any field of the undocumented API that nobody has seen yet. The keep-list is a guess made before seeing real responses: extend it in step 0.5 from the report `sanitize` prints.
- *Stable fakes come from a table kept in the state folder* (`sanitize_map.json`), next to the raw responses that hold the same data. Considered: a salted hash of the real ID, which needs no table. Rejected because titles need a table anyway ("Task 1", "List A"), and one mechanism is simpler than two.
- *Fake IDs are short and plain* (`fake-id-0001`). Real Exchange IDs are long and can contain `/`, `+` and `=`. A Swift test that needs such characters must build its own ID; note the real alphabet in step 0.4.
- *Redirects are never followed.* Python's `urllib` resends the `Authorization` header to the redirect target, which can be another host.
- *`raw` accepts two hosts only*, as `CLAUDE.md` requires. Sources say the same API also answers on `outlook.office.com`; testing that host needs the owner's agreement first, because it widens the allow-list.
- *`add` sends `CommittedDay` as `YYYY-MM-DD` by default* (the form shown in the dszp post), with `PostponedDay: null`. `--committed-day` sends any other value, because another source filters on `YYYY-MM-DDT00:00:00Z`.
- *Access tokens are minted once per command and never stored.* Each mint prints the granted scope and the lifetime, which is the answer to experiments E1 and E2.
- *The state folder can be moved with the environment variable `TODO_SPIKE_STATE_DIR`*, for testing the script. The "not inside a git working tree" check applies to it too.
- *Sign-in error texts from Microsoft are printed* (`error`, `error_description`). They hold trace IDs and a timestamp, no token.

**Hints for step 0.4, from the sources read again today.** The `x-target-resource-metadata` response header reportedly looks like `CID:…@…`; the part before `@` is the candidate value for `x-anchormailbox` (E8). The feed reportedly also returns a field named `UncommittedDue`, which may be how tasks due today appear (E12).

**Fix to step 0.2.** `check_repo.py` did not count `_` as a token character, although base64url tokens contain it. It does now.

**Departures from the plan.** Options added to several commands for the experiments; `PLAN.md` step 0.3 and §4.8 list them.

## 2026-11-15 — Step 0.4, the experiments (Claude Code, Claude Fable 5.2)

**Done.** The fourteen experiments, in one night session with the owner at the phone and the Mac. Results, one section each: `docs/spike-results.md`. **Mode A works**, for reading and for writing, with the personal account. `PLAN.md` is not corrected yet: that is the gate, step 0.6.

**What contradicts or completes the plan (to carry into step 0.6).**

- `CommittedOrder` is a date-time string, not a number. My Day is sorted on it, descending; tasks without it come last. It can be written with the same `PATCH` as `CommittedDay`.
- The feed never contains tasks that are only due today (the owner's To Do setting shows them in My Day). The app must add them from Graph, and show them last among the open tasks, as the official apps do.
- The due date differs between the APIs: Graph gives local midnight converted to UTC, Substrate gives the calendar day in `DueDate`.
- A Graph filter `dueDateTime/dateTime le …` also returns tasks without a due date, unless a lower bound is added.
- Without a `date` the feed uses the UTC day; with it, strict equality. The phone empties My Day at local midnight in the same way.
- No `x-anchormailbox` is needed: the phone shows a write at once without it. The app then never handles the account's CID.
- Completing through Graph without a date records the UTC day as the completed day.
- Graph names the default list in the account's language and the flagged-email list in English.
- No link opens a given task in the Mac app. `ms-to-do://search/{text}` opens a search there; the web link opens the exact task in a signed-in browser.

**Decisions taken with the owner on 2026-11-15** (to write into `PLAN.md` at step 0.6).

- *A task added by the app goes to the top of My Day*, as on the phone: the app writes `CommittedOrder` above the current top. The owner's reason: the same behaviour everywhere.
- *A clickable title opens a search for that title in the To Do Mac app* (`ms-to-do://search/{text}`). The web link opens the exact task, but the owner does not want a third place (browser) next to the panel and the Mac app.
- *Tasks due today are fetched with one Graph request per list, as planned.* Batching was measured and rejected, see below. The owner had no preference; this is the agent's recommendation.

**Considered and rejected: Graph JSON batching for "due today".** Measured on 34 lists: 7.7 s for one request per list; 3.6 s for two plain batches but more than half the answers were `429` (the mailbox accepts 4 requests at a time); 5.6 s for two chained batches. Two seconds gained do not pay for a second code path, and a chained batch blocks the queue for about 3 s where a single request blocks it for 0.2 s. Details in `docs/spike-results.md`, E12.

**Choices.**

- *The agent ran the read-only requests itself, and the write requests only on tasks named "test spike" that the spike had created*, after saying so. The owner checked the result of each write on the phone afterwards.
- *Experiment E8 was not run as written.* Its purpose was to find the header that makes other devices refresh fast; without any header the phone already refreshed at once.
- *Some reads were run on purpose between 00:00 and 01:00 local time*, the one hour when the local day and the UTC day differ, and one was scheduled just after 01:00 to rule out a UTC effect on tasks due today.
- *Saved responses were analysed through throwaway scripts that mask titles, names and IDs.* One of them failed to mask a list of the owner's lists, which was printed in the agent's tool output; nothing of it went into the repository.

**Considered and rejected.**

- *Finding tasks due today through the undocumented `/tasks` endpoint* (it queries all lists at once, which Graph cannot do). Three filter forms on the due date failed (`500`, `400`, `400`), and it would have been a third undocumented call, against the rule of two. Not pursued: Graph does it officially.

**Seen on the way.** The official Mac app kept showing an old order after a manual sync and was right again only after a relaunch. That is the staleness this project is meant to escape, and a reminder that the Mac app is not a reference for checks: use the phone or the web app.

**Open points.** The three test tasks ("test spike" twice, "test spike 3") and the owner's own test task can be deleted: the raw responses needed for the fixtures of step 0.5 are already saved.

## 2026-11-15 — "Due today" sweep: batching or a few requests at a time (Claude Code, Claude Fable 5.2)

**Context.** The owner asked whether chained batching could be added anyway, for the two seconds it gains.

**Measured.** The same sweep (34 lists) with plain requests sent a few at a time: 6.9 s one at a time, 3.9 s two at a time, 2.5 s three at a time, 3.8 s four at a time; no `429`. Chained batching took 5.6 s.

**Decided with the owner.** No batching. Instead, the sweep sends **two requests at a time**: it halves the time with a few lines of structured concurrency, where batching needs an envelope format, per-item errors and a fallback when one item of a chain fails. Two, not three: a feed refresh and a write can run at the same moment as the sweep, and 2 + 2 stays within the mailbox's limit of 4. This changes the rule "requests are serial" (`CLAUDE.md`, `PLAN.md` §4.5) into "serial, except the due-today sweep, two at a time". The owner accepted. Both files are corrected at step 0.6.

## 2026-11-15 — Step 0.5, fixtures (Claude Code, Claude Fable 5.2)

**Done.** Seven fixtures in `spike/fixtures/`, each produced by `sanitize` from one saved response; `spike/README.md` has a table of them. The sanitizer was adjusted to what real responses contain. The owner read the fixtures before they were committed.

Verified: a separate throwaway script took every text value of every saved response (265 of them, enum values aside) and found none in the fixtures; the account's CID and address are in no committed file, in any spelling; `make check` passes.

**Found (fact P12, now in `PLAN.md`).** Graph writes the account's email address in `@odata.context`, with `%40` in place of `@`. The email rule of `check_repo.py` did not match that spelling: it does now, with a self-test case. Substrate puts the account's CID in a response header and in `CreatedByUser.Id` and `CompletedByUser.Id` of every task.

**Choices.**

- *Fixtures are response bodies only*, with no status and no headers: that is what the Swift tests decode. `sanitize --envelope` exists for the day a test needs header names.
- *Two fixtures beyond the five of the plan*, because no single response had every shape: a feed task with a due date and a recurrence, and Graph tasks without a due date.
- *The names of the two built-in lists are kept* ("Tâches", "Flagged Emails"). They are Microsoft's, not the owner's, and the mix of languages is a case the app must handle (E14).
- *Next-page links keep their shape, with fake IDs*, so that paging and the host allow-list can be tested on a realistic link. An opaque `$skiptoken` would be replaced; none was seen.
- *Dates and times are kept as they are.* They are needed for the date-mapping tests, and they do not identify anyone.
- *Added to the keep-list after seeing real responses*: `RecurrenceType`, `ReminderType`.

**Considered and rejected.** *Editing a fixture by hand to add a missing case.* The plan forbids it, and a hand-made response proves nothing about the API. A missing shape means another real response, or a value built inside the test.

**Open points.** `graph_tasks.json` holds only recurring tasks (four titles over twenty tasks): fine for decoding and dates, poor for variety. A Graph response with importance, categories or a note body does not exist in the saved set; if a test of step 3.1 needs one, capture it then.

## 2026-11-15 — Step 0.6, the gate (Claude Code, Claude Fable 5.2)

**Done.** `PLAN.md` and `CLAUDE.md` corrected with the results of M0. Mode A is ticked in the decision log of §0. The owner read the corrections before the commit. M0 is complete.

Where the plan changed:

- §0: summary, a table of the decisions of 2026-11-15, the decision log.
- §1: G10 to G12 answered; G13 to G17 added (completed day, list names, sweep timings, recurring tasks, ID format); S1 to S10 rewritten from what was observed; S12 added (the Mac app can be stale); M11 rewritten (deep links).
- §2: decisions 12 and 24 updated; decisions 26 to 33 added.
- §3: order of the rows, clickable titles, the "Include tasks due today" checkbox and its French string.
- §4: `MyDayService.setMyDay` takes an `order`; the three provider paragraphs of §4.4; the serial rule of §4.5; `create` in §4.6; a note on recurring tasks.
- §6: steps 3.1, 3.3, 3.4, 3.7, 4.2, 4.3 and 6.5.
- §8 and §9: risks 1, 6 and 8 updated, risks 12 and 13 added; `$batch` dropped from the backlog; "reorder by dragging" added to it.
- `CLAUDE.md`: the network rule (one exception), the undocumented API rule (`CommittedOrder`, no `x-anchormailbox`), and a new line: check against the phone or the web app, not the Mac app.

**Choices made by the agent while writing the corrections** (each is marked "my addition" in `PLAN.md` or listed here; the owner can change any of them).

- *The due-today sweep runs when the panel opens and every 5 minutes*, not every 60 s as the first plan said. It costs one request per list (34 today), and due dates change rarely. Decision 29.
- *The due day from Graph is "the UTC day of `dueDateTime` plus 12 hours".* Graph stores local midnight converted to UTC. Converting back with the Mac's current time zone gives the wrong day after travel; adding 12 hours gives the right day for any zone between UTC−11 and UTC+12 without knowing the zone. The same rule defines the window of the sweep filter. Only Paris values were seen in M0, so the tests of step 3.1 pin the two known cases. Decision 31.
- *The order written for a new task is "top value plus one hour"* (or now plus one hour when My Day has no ordered task). The phone uses about 70 minutes. A wide gap matters: the phone reorders by taking midpoints, and a gap of one hour leaves room for about eleven moves between two neighbours. Decision 27.
- *Tasks without `CommittedOrder`, tasks due today included, are listed oldest first.* It fits the single case seen (a task due today shown above two tasks created a few minutes later); it is not settled, and §4.4 says so.
- *The flagged-email list is left out of the sweep*, as the fallback provider already did. Whether the official apps show flagged emails due today is unknown.
- *The app does not send `completedDateTime`.* The completed day is not used by the app, so the UTC quirk has no effect. Decision 33.

**Considered and rejected.**

- *Converting Graph due dates with the account's mailbox time zone.* It needs `GET /me/mailboxSettings`, hence one more permission and consent, and it still assumes the date was set in that zone.
- *Showing tasks due today in their own section.* The official apps mix them into My Day, last among the open tasks; a separate section would break "same view as the phone" (decision 12).

**Open points for later steps.** Step 4.2: what ticking then unticking a recurring task does. Step 4.3: `CommittedDay` and `CommittedOrder` in one `PATCH` (M0 wrote them separately). Step 1.1: the team ID and the secret scan (see the entry of step 0.2).

## 2026-12-02 — Step 1.1, project and tooling (Claude Code, Claude Opus 5.5)

**Done.** The owner did §5B B1 to B9 in Xcode 27.2, with the agent checking each result in the project file. The agent flattened the project to the repository root (`TodoMenuBar.xcodeproj` and `TodoMenuBar/` moved together), wrote `Config/App.xcconfig`, copied the team ID that Xcode chose into `Config/Local.xcconfig` (read with `xcodebuild -showBuildSettings`, never printed), and gave the `Makefile` the targets `build`, `test`, `run` and `check-signing`.

Verified from the command line: `make build`, `make test`, `make check` and `make check-signing` pass; the app is `com.remibrenaut.todomenubar`, signed "Apple Development" with the owner's team, no provisioning profile, entitlements `app-sandbox`, `network.client` and, in Debug, `get-task-allow`; the client ID is set. With `APP_DISPLAY_NAME = Renamed` the product is `Renamed.app` (then restored). `DEVELOPMENT_TEAM` does not appear in the project file. `make run L=fr` launches the app with `-AppleLanguages (fr)`.

**Where Xcode 27 differed from the plan** (`PLAN.md` P3, P15, P16, M12, §5B and decision 20 corrected):

- File → New → Project → *App* opens an untitled multiplatform project at once, in `~/Library/Developer/Xcode/UntitledProjects/`; the assistant of B2 is behind *Choose Template*. The owner hit this first.
- "Create Git repository" is ticked by default and was left ticked: Xcode made `TodoMenuBar/.git` with an "Initial Commit". The owner deleted that folder.
- The project file is now `project.xcproj`, readable text in a JSON-like syntax, not `project.pbxproj`. `CLAUDE.md` keeps the rule "never hand-edit it", under the new name.
- Xcode wrote `DEVELOPMENT_TEAM` at project **and** target level; B9 deleted both. After that Xcode did not write it back, so the open point of step 0.2 is settled without exempting anything from the scan.
- B8 first **copied** `App.xcconfig` to the repository root. Its `#include? "Local.xcconfig"` then found nothing, silently: no team ("Sign to Run Locally"), no client ID. The owner deleted the copy and added `Config/App.xcconfig` by reference. Xcode had also staged the copy in git (`git add`) and unstaged it when it was deleted.
- Xcode had already created the signing certificate during the setup, so `xcodebuild` signs without `-allowProvisioningUpdates`.

**Choices.**

- *`make test` says "nothing to test" and succeeds until step 1.2 creates the package*, so that the rule "build, test and check must pass" holds from this step. Step 1.2 removes that branch (written into the plan), so a missing package can never pass silently later.
- *`make check-signing` also treats the placeholder of the example file as an empty client ID.* An all-zero ID is as useless as none.
- *`make run` waits up to 5 s for the old copy to quit before opening the new one*, otherwise `open` can bring the dying copy forward.
- *The app's name is read by the Makefile with `sed`, up to a `//` comment*, and the Makefile stops at once if it finds none.

**Considered and rejected.**

- *Fixing the copied `App.xcconfig` reference by editing `project.xcproj`*, which is now easy to read. `CLAUDE.md` makes every project change a manual step; the owner did it in Xcode.
- *Exempting `DEVELOPMENT_TEAM` from the scan* (the other branch of the step 0.2 open point): not needed.

**Open points.**

- Each `xcodebuild` run logs `IDERunDestination: Supported platforms for the buildables in the current scheme is empty`. The build and the destination (`My Mac`) are fine; it comes with the scheme that Xcode creates by itself (no shared scheme is committed). Harmless so far.
- Xcode stages in git the files it adds: look at `git status` before a commit.
- Template leftovers stay until step 1.3: `ContentView.swift`, `AccentColor`, `AppIcon`.
- The readable `project.xcproj` might one day justify letting the agent edit it; that is the owner's call, not taken.

## 2026-12-02 — Step 1.2, `TodoCore` package (Claude Code, Claude Opus 5.5)

**Done.** `Packages/TodoCore` (macOS 27, Swift 6 language mode, no dependency) with `Models/LocalDay.swift`, `Formatting/DayText.swift` and 19 Swift Testing tests in two suites. `make test` now always runs the package and fails when it is missing (checked by moving the folder away). The owner linked the package to the app in Xcode (§5B B10). Verified from the command line: `make build` from an empty `build/` (`TodoCore` linked once, statically, so nothing is embedded in the app), `make test`, `make check`, `make check-signing` (same entitlements as step 1.1).

**B10 in practice** (`PLAN.md` P17, B10 corrected). The owner added the package, thought the first try had gone wrong, added it again and answered "Replace package". The project file then held two `TodoCore` entries in the target, while the General tab showed one row. The build linked it once and printed no warning. Removing the row and adding it again with **+** left one entry, plus an empty `Frameworks` group that Xcode creates on the way. This time Xcode staged nothing in git. Its new per-user files (`xcuserdata/`, including in `Packages/TodoCore/.swiftpm/`) are already git-ignored.

**Choices.**

- *The package enables approachable concurrency, like the app target, but keeps the default isolation* (`nonisolated`). The app target runs everything on the main actor by default; `TodoCore` holds actors and background logic, so each type states its own isolation (`CLAUDE.md`: `SyncEngine` and `AccessTokenProvider` are actors, `TodayStore` is `@MainActor`). The settings are the ones the 6.4 package template writes, plus an explicit `swiftLanguageModes: [.v6]`.
- *`LocalDay` is always a Gregorian day.* `init(date:calendar:)` uses only the calendar's time zone. With the Japanese calendar, which a user can choose in System Settings, the year component of 2026 is 8 (checked on this Mac). The APIs exchange Gregorian `YYYY-MM-DD`.
- *`LocalDay` adds `init?(year:month:day:)`, `isoString`, `Strideable` and string coding to what the plan lists.* The init refuses impossible dates (February 30, years outside 1 to 9999). `isoString` is the wire form that step 3.3 needs for `date=`. `Strideable` gives `advanced(by:)` and `distance(to:)`, computed in UTC where every day is 24 hours long, and brings `Comparable`. `Codable` writes the string `"2026-11-14"` instead of three numbers, so the cache stays readable and decoding rejects invalid dates.
- *`init?(isoPrefix:)` is strict:* ASCII digits only, and after the ten characters either nothing or `T`. `2026-11-145` and `2026-11-14 00:00` are refused. It does not convert time zones, which is right for Substrate's `DueDate` and `CommittedDay` and wrong for Graph's `dueDateTime` (decision 31). The doc comment says so.
- *`DayText` turns a day into a `Date` at noon in the calendar's time zone*, never midnight: in a few time zones a summer-time change skips or repeats midnight. The header uses capitalization context `.standalone` ("Samedi 14 novembre"); `relative(_:today:)` uses `.middleOfSentence` because it fills "Due %@".
- *Only −1, 0 and +1 get a word; the app decides that from `LocalDay.distance`, not the formatter.* Left alone, the formatter says "avant-hier" and "après-demain" in French, but "2 days ago" in English. Every other day is a short date ("Fri, Nov 20", "ven. 20 nov.").
- *My addition: the short date shows the year when it is not today's year*, as counted by the user's calendar. Otherwise an overdue task from last December would read like a date in the coming year.
- *Tests check that the header contains the weekday, the day and the month, and compare the three named days exactly.* An OS update can change the punctuation of a full date; the words "hier, aujourd’hui, demain" are what the plan asks for. Tests run in Paris and in the two time zones furthest from UTC (Kiritimati, UTC+14; Pago Pago, UTC−11), and on both summer-time change days in Paris.

**Considered and rejected.**

- *`RelativeDateTimeFormatter.localizedString(from: DateComponents(day:))`.* It formats a day offset directly and gives the same words, but it is the older `Formatter` API. `Date.AnchoredRelativeFormatStyle` is the current one; its inverted anchor is explained in a comment and in `PLAN.md` P7.
- *`String(format: "%04d-…")` for `isoString`.* Correct, but `CLAUDE.md` bans format strings for dates; a reader should not have to work out that this one is not shown to anyone. Zero padding by hand is three lines.
- *Hand-editing `project.xcproj` to remove the duplicate.* Proposed as a fallback only; the owner fixed it in Xcode.

**Open points.**

- Steps 1.3 and 1.5: the locale given to `DayText` must be the app's UI language (from `Bundle.main.preferredLocalizations`), not `Locale.current`. With a system language the app does not have, German for instance, the UI falls back to English but `Locale.current` is German, and a due line would read "Due gestern".
- `LocalDay(date:calendar:)` traps (`preconditionFailure`) for a date outside years 1 to 9999. "Now" never is; step 3.1 must range-check dates parsed from Graph before turning them into days.

## 2026-12-02 — Step 1.3, menu-bar icon and empty panel (Claude Code, Claude Opus 5.5)

**Done.** The `MenuBarIcon` image set (the SVG of `PLAN.md` §3.4, template, vector data kept), `TodoMenuBarApp.swift` with one `MenuBarExtra` scene in `.window` style, and `Panel/PanelView.swift`: "My Day", today's date, an empty area, and a bottom bar whose two buttons do nothing yet. The template's `ContentView.swift` is deleted. `TodoCore` gains `Formatting/InterfaceLocale.swift` and five tests (24 tests in all). The owner checked by hand: no Dock icon, nothing in ⌘Tab, two shades in light and dark bars and when highlighted, a click opens the panel, a click outside and Esc close it.

Verified from the command line: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged); `assetutil` shows the image set compiled as a template, with 18 and 36 px rasters and the vector; the icon, drawn from the built app on a light, a dark and an accent background, has two shades; the status item's accessibility name is "My Day".

**Where reality differed from the plan** (`PLAN.md` §3.4, M6, M14, M15 corrected or added):

- *The SVG of §3.4 gave one shade only.* CoreSVG, which the asset compiler uses, ignores `stroke-opacity` when the stroke colour is inherited from `<svg>`, with no warning. Five spellings were drawn side by side: `opacity` on the path works, and so does `stroke-opacity` next to the path's own `stroke`. The icon uses `opacity="0.5"`.
- *Without a label, VoiceOver reads the asset's name* ("MenuBarIcon"). The image now has the accessibility label "My Day", a string already in §3.5.
- *Esc closes the panel with no code*, so the `.onExitCommand` fallback of the plan was not needed.
- *The panel cannot be opened from a script.* `AXPress` on the status item returns success and opens nothing (M6), and the app owns no window that `CGWindowList` can see. The agent did not post a synthetic mouse click on the owner's screen; the panel checks were done by hand.

**Choices.**

- *The open point of step 1.2 about the date's locale is settled here, in `TodoCore`.* `Locale(interfaceLanguage:regionalSettings:)` takes the UI language (`Bundle.main.preferredLocalizations.first`) and the user's locale. When they speak the same language, the user's locale is returned unchanged. Otherwise the language and script are replaced and the rest is kept: region, clock, calendar, first weekday. An English UI in France then writes "13:00" and "Wednesday 2 December". The region lives in `Locale.Components.languageComponents`; replacing the whole `languageComponents` lost it (seen in a scratch test before writing the code).
- *Until step 1.5 the panel is in English even on a French Mac, date included*: the bundle has no `.lproj` folder yet, so `preferredLocalizations` is `["en"]`. That is the intended behaviour: the date follows the UI.
- *`Image(.menuBarIcon)` instead of `Image("MenuBarIcon")`.* Xcode generates the symbol from the asset catalog (`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`), so a typo is a compile error.
- *The dead buttons are enabled, with empty actions*, so the owner sees them as they will look; disabled buttons would be greyed. The gear has the title "Settings", shown as a tooltip and read by VoiceOver.
- *The header reads the day each time SwiftUI draws the panel.* Following midnight while the panel stays open is the sync engine's job (step 3.6, `NSCalendarDayChanged`).

**Considered and rejected.**

- *`Locale(identifier: preferredLocalizations.first)`*: two lines, but it drops the region, so an English UI in France would write "1:00 PM".
- *Removing `AccentColor` and `AppIcon`* (template leftovers, journal of step 1.1). The target's build settings name both, so removing them means a project change in Xcode for no gain; an app icon is `PLAN.md` §9, item 6.
- *A synthetic mouse click to open the panel and test Esc from the command line.* It takes over the owner's pointer and could click something else if the menu bar moved.

**Open points.**

- Step 1.4 creates `AppConfig.swift`; the computation of the date's locale, now in `PanelView`, can move next to it once a second view needs it.
- Step 1.5: "My Day", "Open To Do" and "Settings" are the strings used so far (the first one twice: header and accessibility label).

## 2026-12-02 — Menu-bar icon redrawn on the To Do logo (Claude Code, Claude Opus 5.5)

**Context.** After step 1.3 the owner found the icon too thin and too rounded next to the To Do logo, and asked for the same shape.

**Done.** The icon's proportions were measured on the To Do app's own icon (`AppIcon-Release.icns`, converted to a 1024 px PNG in a scratch folder, nothing copied into the repository), with throwaway scripts that keep only the solid colours of each bar and measure along the two 45° axes. Result: both bars have the same thickness t (189 px), the long one is 3t long, the visible part of the short one is a t × t square (so the short bar is 2t long), their outer sides are aligned and meet at the bottom corner, and the corners are rounded by about 0.18t (34 to 35 px). The new SVG draws exactly that in an 18 pt square, t = 4.4 pt; `PLAN.md` §3.4 is rewritten. Checked: CoreSVG honours the group's rotation, the `rx` of the rectangles and `opacity`; drawn next to the logo at the same size, the outline matches; drawn from the built app, two shades on a light, a dark and an accent background.

**Choices.**

- *Rectangles in a rotated group*, not computed paths: the SVG then reads as the measurements (`4.4`, `8.8 = 2t`, `13.2 = 3t`).
- *The short bar stays the lighter one*, the reverse of the logo on white. A template image has one colour: the long bar has to be opaque to hide the end of the short one; a semi-transparent long bar would let the short one show through.

**Considered and rejected.**

- *Matching the logo's shades as well* (short bar opaque, long bar lighter), with the short bar cut down to its visible square so that nothing overlaps. In a dark menu bar the main bar would then be the dim one, and the cut needs a hand-made path around the long bar's rounded corner.
- *The logo's shadow* on the short bar along the long one: invisible at 18 pt and impossible in a template image.

**Open points.** The icon now reproduces the shape of Microsoft's logo in one colour. Fine for personal use; if the repository goes public (§5D), decide whether to keep it, given the "unofficial, not affiliated" notice of decision 25.

## 2026-12-02 — Step 1.4, settings window and Dock behaviour (Claude Code, Claude Opus 5.5)

**Done.** `AppConfig.swift` (`displayName`, read from the bundle), `Settings/SettingsWindowBehavior.swift` (opens the window, switches the activation policy), `Settings/SettingsView.swift` (the layout of `PLAN.md` §3.3 with inert controls; Quit works and reads "Quit <app name>"), a `Window` scene in `TodoMenuBarApp.swift`, and the panel's gear wired to it. No change to `TodoCore` (24 tests). The owner checked by hand: the gear opens the window in front of the other apps and the panel closes; the Dock icon and the ⌘Tab entry are there while it is open and leave when it closes; a second click on the gear keeps one window; nothing opens at launch; Quit quits.

Verified from the command line: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged). The real build launches as an agent with no window. A scratch copy of the project (in the session's scratch folder, deleted afterwards), whose label opened the settings at launch twice, showed: one window after two opens; the app `Foreground` while it is open and `UIElement` again once it is closed through its close button (Accessibility `AXPress`, aimed at the app's own window only); a second open after the close brings it back; zoom disabled, size not settable (`PLAN.md` M16). The layout was drawn off-screen (an `NSHostingView` in a window that is never shown, `cacheDisplay` to a PNG), in light and dark, and once with the longest French strings of §3.5 to check that they fit in 460 pt.

**Where reality differed from the plan** (`PLAN.md` M16 added, §3.3 completed):

- *`NSApp.activate()` does not bring the app forward when no user action is behind it.* From the scratch copy's launch timer, the other app stayed in front while the window appeared. From the gear, the click is the user's own, which is the case cooperative activation is meant to allow, and the owner's check confirmed that the window comes to the front. Only a check by hand could tell, because the panel cannot be opened from a script (M6).
- *A grouped form draws toggles as switches* and puts the two radio buttons of "Today's tasks" side by side when they fit, one above the other, under their label, when they do not (the French ones do not). The sketch of §3.3 shows checkboxes and a stacked pair; the platform's default is kept.

**Choices.**

- *A grouped form*, the look of System Settings, rather than the classic two-column form (`.formStyle(.columns)`). Drawn side by side, the column form needs hand-made section titles and separators to be readable; the grouped one has them.
- *Inert means bound to a constant* (`.constant(true)`): a click leaves the control as it is, so nothing pretends to work. The values shown are the future defaults: "Include tasks due today" on (decision 24), "Show completed tasks" on, the count off, "Open at login" off (the app is not registered).
- *The account row shows the signed-out state*, a "Sign In…" button: it is the app's real state until step 2.4. The sketch's address would be made up.
- *The shortcut is shown as text*, `⌃⌥T` with `Text(verbatim:)` so that key symbols stay out of the string catalog; the recorder comes in step 5.1. "Last sync" shows a dash until step 6.3, also verbatim.
- *The window comes back to `.accessory` from `onDisappear`* on its content, not from `NSWindow.willCloseNotification`: one modifier, no AppKit window to find, and the scratch copy showed that it runs on close.
- *No delays and no hidden helper window*, unlike the article behind M8. Its workarounds are for the `Settings` scene and `openSettings`, which need a SwiftUI tree; the gear is inside the panel's tree and opens a plain `Window` with `openWindow`.
- *`AppConfig.displayName` reads `CFBundleDisplayName`, then `CFBundleName`*: the second is the product name, `$(APP_DISPLAY_NAME)`; the first would win in the Finder if it were ever set (P4). Rendered in the off-screen harness, the Quit button showed the harness's own name, so the value really comes from the bundle.
- *The date's locale stays in `PanelView`* (open point of step 1.3): the settings window shows no date yet.

**Considered and rejected.**

- *`NSApp.activate(ignoringOtherApps: true)`*, deprecated since macOS 14, or calling `orderFrontRegardless()` on the window. Not needed: the window comes to the front from the gear. If a later macOS changes that, `PLAN.md` step 1.4 names the next fallback (an `NSWindow` owned by `SettingsWindowBehavior`).
- *A launch argument that opens the settings at launch*, to test from the command line. A debug-only feature in the app for one check; the scratch copy did the same without touching the repository.
- *Closing the panel explicitly (`dismiss`) when the gear is pressed.* The panel ends its session when focus leaves it (M5, M15), and the owner saw it close by itself.

**Open points.**

- Step 1.5: the strings added here are "Settings" (window title, already used by the gear), "Account", "Microsoft account", "Sign In…", "Display", "Today's tasks", "My Day (To Do)", "Due today and overdue", "New tasks go to", "Tasks", "Include tasks due today", "Show completed tasks", "Show the remaining count in the menu bar", "Shortcut", "Quick add", "General", "Open at login", "Last sync: %@", "Refresh", "Quit %@".

## 2026-12-02 — Step 1.5, localization: English base, French (Claude Code, Claude Opus 5.5)

**Done.** `TodoMenuBar/Localizable.xcstrings` (source language English; French for the 22 strings the code uses, and for "%lld remaining", entered by hand with its plural variants), `scripts/check_strings.py` with a `--self-test`, `make check` running both, and `make build` syncing the catalog with the code after the build. Translator comments on the strings whose meaning is not obvious, in `PanelView.swift`, `SettingsView.swift` and `TodoMenuBarApp.swift`. No change to `TodoCore` (24 tests). The owner confirmed the step's hand checks and approved the commits.

Verified from the command line: `make build`, `make test`, `make check`; the built app holds `en.lproj` and `fr.lproj`; formatted from the built tables, "%lld remaining" gives "0 restante, 1 restante, 2 restantes, 1 000 000 restantes" and "0 remaining … 1,000,000 remaining"; the running app's status item is named "Ma journée" with `make run L=fr` and with plain `make run` (this Mac is in French), "My Day" with `make run L=en`; a copy of the catalog with one French translation removed, one `needs_review` state and one wrong placeholder fails the check with exactly those three lines. A scratch Swift file with a new string, built then deleted: the string appeared in the catalog, then left it with the file's `.stringsdata`.

**Where reality differed from the plan** (`PLAN.md` P6 answered, P18 added, §3.5, §4.8 and step 1.5 corrected):

- *`xcodebuild` does not add new strings to the catalog.* A catalog written without "Refresh" came out of `make build` byte for byte the same. Xcode does it in the IDE after each build, from the `.stringsdata` files the compiler writes; `xcrun xcstringstool sync` does the same from the command line (P6 lists what it does).
- *No `make strings`: `make build` runs the sync itself.* The sync needs the `.stringsdata` of a fresh build, so a separate target would only ever run right after a build. Inside it, the catalog ends up the same whether one builds in Xcode or with `make`, and "build, test, check" catches a new untranslated string without a third command to remember. The tool leaves the file untouched when nothing changed, so the catalog is not recompiled at every build.
- *SwiftUI controls take no `comment:`.* Only `Text` does; the `LocalizedStringResource` forms of `Button`, `Toggle`… are disfavoured, so a literal never reaches them. The strings that need a comment use the label form (`Button { … } label: { Text(…, comment: …) }`, `Section { … } header: { … }`).

**Choices.**

- *"%lld remaining" is a manual entry* (`"extractionState": "manual"`): no code uses it before step 3.7, and the sync would mark an extracted key stale. Because of `STRING_CATALOG_GENERATE_SYMBOLS` (a template default), the build generates `LocalizedStringResource.remaining(_:)` for it. The symbol's `defaultValue` holds only the number; the text comes from the tables, which always have it, English included.
- *French plural variants `one`, `many` and `other`*, the three categories of French. `many` (1 000 000) has the same text as `other`; it is filled so that no category looks untranslated in Xcode's editor. English has no variants: "remaining" does not change.
- *Comments on nine strings*: the two names that must match Microsoft's own French ("My Day", "Tasks"), the app's name inside "Open To Do", the two placeholders ("Last sync: %@", "Quit %@"), and labels that are ambiguous out of context ("Display", "Quick add", the two sources of today's tasks). Both uses of "My Day" carry the same comment.
- *A no-break space before ":" in the French* ("Dernière synchro : %@", "Échéances : …"), so that a wrapped line never starts with a colon. Now a rule in `PLAN.md` §3.5 and `CLAUDE.md`, because it looks like a plain space in the file and in Xcode's editor.
- *My addition: `check_strings.py` also compares placeholders* by type and length, not by position. A `%@` translated as `%lld` shows garbage or crashes the app. A plural variant may leave its number out ("one task"); a plain string must keep every placeholder.
- *The required languages are one tuple in `check_strings.py`* (`fr`): another UI language (`PLAN.md` §9, item 11) is one more entry.
- *The catalog is in the tool's own format* (keys sorted, `" : "`, no final newline): the file was last written by `xcstringstool sync`, and "Refresh" was then translated in the same layout, so a later sync by Xcode or `make build` makes no spurious diff.

**Considered and rejected.**

- *Comments written only in the catalog.* The sync keeps them when the code has none, which would spare the long control forms; but the comment would live away from the code that uses the string. Apple's usual place is the `comment:` in the code.
- *`Button(LocalizedStringResource("…", comment: "…"), systemImage: …)`*, shorter than a label closure: two string types side by side, for no gain.
- *Turning `STRING_CATALOG_GENERATE_SYMBOLS` off*: a project change (a manual step in Xcode) to avoid one harmless generated function that step 3.7 may even use.

**Open points.**

- Step 3.7: when the panel shows the count, `Text("\(count) remaining")` extracts the same key as the manual entry. See what the sync then does to `"manual"` and to the generated symbol, or use the symbol (`Text(.remaining(count))`).
- The sync reads the Debug build's `.stringsdata` only. `make install` (step 6.4) builds Release and has no need to sync: any Debug build keeps the catalog current.

## 2026-12-02 — Step 2.1, OAuth building blocks (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Net/HTTPClient.swift` (`HTTPRequest`, `HTTPResponse`, the `HTTPClient` protocol, `URLSessionHTTPClient`, form encoding), `Auth/PKCE.swift`, `Auth/OAuthModels.swift` (`APIResource`, `OAuthConfiguration`, `AccessToken`, `TokenGrant`, `SignIn`, `IDTokenClaims`, `OAuthError`) and `Auth/OAuthClient.swift`. Tests: `PKCETests.swift`, `OAuthClientTests.swift` (suites "OAuth client" and "ID token") and `FakeHTTPClient.swift`; 47 tests in all, 23 of them new. The app target does not use any of it yet, so there are no new strings. The step has no hand checks; the owner approved the commits.

Verified: `make build`, `make test`, `make check`, with no compiler warnings. Six bugs were put in one at a time, and the tests failed for each: a form encoder that lets `+ & =` through, no tenant check, no state check, base64url read as plain base64, only `invalid_grant` mapped to a new sign-in, and a refresh without `offline_access`. `URLSessionHTTPClient` was run against a local Python server from a scratch package in the session's scratch folder: a 302 came back unfollowed with its `Location`, a form POST arrived intact with its `Content-Type`, a response header was read, and a 1 s timeout failed with `URLError.timedOut` after 1.0 s. No request went to Microsoft.

**Where reality differed from the plan** (`PLAN.md` A8 to A10 and P19 added; steps 2.1, 2.2, 2.4 and 3.2 corrected):

- *The compiler crashed on the `async` redirect method of `URLSessionTaskDelegate`.* Reduced in a scratch package: Swift 6.4.2 crashes in SILGen when `NonisolatedNonsendingByDefault` is on, a feature that approachable concurrency includes; it compiles without it. `@concurrent` on the method fixes it, and so would the completion-handler form. P19.
- *A token request names the scopes of one API only* (A8, from Microsoft's documentation of the flow). `refresh` therefore takes an `APIResource` (`.graph`, `.substrate`) instead of a scope string, and `redeem` asks for Graph.

**Choices.**

- *`redeem` checks the tenant itself* and throws `notPersonalAccount` before it returns anything. Guard 4 of §4.3 then cannot be forgotten by a caller, and the tokens of another account never reach code that could store them.
- *My addition: `authorizationCode(from:for:)` reads the redirect and checks `state`.* It is the middle leg of the flow and pure logic; left to step 2.4, it would have landed in the app target, untested. A code is taken only with the attempt's `state`. An error redirect is reported whatever its `state`: Microsoft does not document `state` on error redirects (A9), and an error carries no code, so a forged one can only stop a sign-in. `access_denied` has its own case, so that step 2.4 can treat a refusal on Microsoft's page like a cancelled sheet.
- *Error mapping* (A9): `invalid_grant`, `interaction_required`, `consent_required` → `reauthenticationRequired` (the plan named the first only; Microsoft's advice for the other two is also "back to the sign-in page"); `temporarily_unavailable`, 429 and 5xx → `temporarilyUnavailable`; any other code → `rejected(code:)`; a 200 that does not decode → `invalidResponse`. A network failure is not wrapped: the `URLError` comes through, so that step 2.3 can tell "offline" from "refused".
- *One form encoder for the token body and the sign-in URL*, which keeps only RFC 3986's unreserved characters. `URLComponents` and `CharacterSet.urlQueryAllowed` leave `+` as it is, and a form reads it as a space; Microsoft's codes and refresh tokens use characters such as `!`, `*` and `$`. The tests read forms the way a server does, `+` as a space, so that a missed escape shows.
- *`URLSessionHTTPClient`* uses an ephemeral session with no cookie store and no response cache: a cached answer would be stale data for a polling app, and a cache on disk would hold task titles. It gives the whole exchange 15 s (§4.5), because the token requests go through it directly, before the rules of step 3.2 exist. It never follows a redirect, as the spike did, because a followed redirect could carry the bearer token to another host. It is a class so that `deinit` can invalidate the session, which otherwise keeps itself and its delegate alive.
- *`OAuthConfiguration(clientID:redirectScheme:)` builds `<scheme>://auth`*: the redirect URI cannot get a query (A5), and step 2.4 needs the same scheme for `ASWebAuthenticationSession`. Step 2.2's `AppConfig` passes the bundle identifier.
- *An access token's expiry counts from when its request was sent*, read from an injected clock, so it errs early.
- *The ID token's signature is not checked*: the token comes straight from the token endpoint over TLS, which OpenID Connect accepts in place of the signature (A10).
- *Random values come from `SystemRandomNumberGenerator`* (`arc4random_buf` on Apple platforms): 32 bytes for the verifier (43 characters, as RFC 7636 recommends), 16 for the state.
- *The tests build their fake ID tokens at run time*, as the self-test of `check_repo.py` does, because the scan refuses JWT-shaped text. Three addresses cover the three padding cases of base64url, and one test adds a claim chosen so that the payload holds both `-` and `_`, with a `#require` that proves it does.
- *`FakeHTTPClient` is an actor*: it records requests from any task without a lock.

**Considered and rejected.**

- *A redacted `description` on the token types*, so that printing one never shows a token. Without `CustomStringConvertible`, `os.Logger` refuses to interpolate them at all, which is the stronger guard.
- *Typed throws* (`throws(OAuthError)`): the network's `URLError` has to come through as well.
- *`URLQueryItem` for the sign-in URL*: fine with today's values, but a second encoder with other rules than the token body's.
- *An automated test of `URLSessionHTTPClient`.* A local server is network, which `make test` does not use; a `URLProtocol` stub would test URLSession's plumbing more than the class's three settings. The scratch run checked those settings once.

**Open points.**

- Step 2.3: when `TokenGrant.refreshToken` is `nil`, keep the old refresh token. A `URLError` means offline, not signed out.
- That `invalid_grant` on a refresh means a dead refresh token comes from §4.3 and A3; it has not been observed.
- P19 applies to any `async` Objective-C delegate method in `TodoCore` or in the app target, since both enable approachable concurrency.

## 2026-12-02 — Step 2.2, token storage (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Auth/TokenStore.swift` (the `TokenStore` protocol, `load`, `save`, `delete`, and `InMemoryTokenStore`), `Auth/KeychainTokenStore.swift` (`KeychainTokenStore`, `KeychainError`), and `OAuthConfiguration(configuredClientID:redirectScheme:)` in `Auth/OAuthModels.swift`. In the app: `AppConfig.bundleIdentifier` and `AppConfig.oauth`, and `Settings/KeychainCheckSection.swift`, a section of the settings window compiled into Debug builds only, for the step's hand check. Tests: `TokenStoreTests.swift` (suites "Token store" and "Keychain item") and `OAuthConfigurationTests.swift`; 53 tests in all, 6 of them new.

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged), with no compiler warnings. A Release build in the session's scratch folder compiles, and its binary has no trace of the debug section. A scratch executable, linked to the package, ran `KeychainTokenStore` against the real login keychain with a service of its own (`scratch.todomenubar.keychain-check`), never the app's: an empty read, a first save (update, not found, then add), a read back, a second save (update in place), a non-ASCII value read back intact, a delete, a second delete without error. `security find-generic-password` found nothing left afterwards. No request went to Microsoft.

The owner checked by hand, in the Debug build: the client ID is set and the redirect URI is `com.remibrenaut.todomenubar://auth`; "Save Test Value" then reads back the test value; after quitting and a second `make run`, "Read" still finds it; "Delete" empties the item. **No keychain prompt appeared at any point**, not even the first one that C1 expected.

**Where reality differed from the plan** (`PLAN.md` M17 added, C1 and risk 10 corrected): no keychain prompt at all. The app creates the item, so it is on the item's access list from the start, and a rebuild keeps the same designated requirement (bundle identifier and certificate). The sandbox does not get in the way of the file-based keychain.

**Choices.**

- *The store's methods are `async`, and `KeychainTokenStore` runs them `@concurrent`.* Apple's documentation of `SecItemCopyMatching` and `SecItemAdd` says they block the calling thread and can hang the UI on the main thread; with the file-based keychain the wait can last as long as a password dialog. `@concurrent` puts the work on the shared background threads whatever the caller, so neither the settings button nor, later, `AccessTokenProvider` has to remember it. `InMemoryTokenStore` is an actor, like `FakeHTTPClient`; its methods satisfy the protocol's `async throws` requirements without throwing.
- *The protocol stores the refresh token only*, a `String`, as §4.3 says. Method names are `load`, `save(_:)` and `delete`: the type's name already says what is stored.
- *`save` updates the item, and adds it only when it is missing*, Apple's usual pattern. An update keeps the item's access list, so the app stays trusted after each rotation; a delete and add would create a new item each time.
- *The item carries three attributes and no more*: class, service, account. `kSecAttrAccessible` is left out too: the Security headers say macOS honours it only in the data protection keychain. A test pins the three attributes, because adding any of the others would ask for an entitlement this free setup cannot have.
- *A value that is not UTF-8 is `KeychainError(status: errSecDecode)`*, not a separate error type. `KeychainError` wraps the `OSStatus` and describes it with the system's own text (`SecCopyErrorMessageString`), for logs; it never holds the item's value.
- *The "not configured" rule lives in `TodoCore`*, as a failable initializer of `OAuthConfiguration`, rather than in `AppConfig`, so that it is tested. It accepts a GUID other than the all-zero placeholder, kept as written. The plan named "empty or the placeholder"; refusing any non-GUID also catches an unexpanded `$(MS_CLIENT_ID)` or a value pasted with quotes, which would otherwise end on an error page of Microsoft's.
- *`AppConfig` reads, it does not build services.* It has the bundle identifier and the OAuth configuration; making the `KeychainTokenStore` the app will use is `AppEnvironment`'s job (step 2.4, `PLAN.md` §4.1). The debug section makes its own.
- *The debug section is in English only, with `Text(verbatim:)`*, and inside `#if DEBUG`. It is a developer's tool, absent from Release builds; going through the catalog would have added a dozen French translations that step 2.4 would then delete as stale.
- *It writes to the real item* (service = bundle identifier, account = `refresh-token`), because the check is about that item and its access list. So that a real refresh token can never appear on screen, it never shows what the item holds, only "empty", "holds the test value" or "holds another value (not shown)". It also shows whether the client ID is set (never its value, like `make check-signing`) and the redirect URI that `AppConfig` built.

**Considered and rejected.**

- *Synchronous store methods.* Simpler signatures, but every caller on the main actor would block on the Keychain, against Apple's advice.
- *Automated tests of `KeychainTokenStore`.* They would write into the login keychain of whoever runs `make test`, and a test binary rebuilt with a new signature could trigger password dialogs. A private test keychain needs the `SecKeychain` APIs, deprecated since macOS 12. The scratch run covered the four Keychain calls once; `PLAN.md` §7 already puts the keychain among the hand checks.
- *Injecting the SecItem functions as closures* to unit-test the branches of `save` and `load`: an indirection in a small file, only to test four `switch` statements that the scratch run exercised for real.
- *`NSError(domain: NSOSStatusErrorDomain, …)` instead of `KeychainError`*: it gives a localized description for free, but a named type is clearer to catch and to compare.

**Open points.**

- A prompt may come back once the certificate changes (renewal, C3), or with `make install` if Release is ever signed differently from Debug: step 6.4 checks it (C2).
- Step 2.4: the account's address (`preferred_username`) is not stored, since only the refresh token is (§4.3). After a relaunch the settings need it to show who is signed in: from the ID token of a refresh that asks `openid`, or stored next to the token. To decide there.
- Step 2.4 deletes `KeychainCheckSection.swift` (written into the plan).

## 2026-12-02 — Step 2.3, `AccessTokenProvider` (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Auth/AccessTokenProvider.swift` and a new case `OAuthError.notSignedIn`. Tests: `AccessTokenProviderTests.swift` (13 tests); `FakeHTTPClient` can now hold requests back and say when they arrived, and `tokenAnswer` takes the access token's value. 66 tests in all. The app target is untouched, so there are no new strings. The step has no hand checks, and no request went to Microsoft.

Verified: `make build`, `make test`, `make check`, with no compiler warnings. Seven bugs were put in one at a time, and each made at least one test fail: callers that do not share a refresh, no queue, no session check at the start of a refresh, none after its answer, the refused token kept, the five-minute margin ignored, the rotated token not saved. The provider's tests ran 30 times in a row without a failure.

**Choices.**

- *One queue for every operation on the store*, a chain of tasks in which each waits for the one before: the refreshes of both APIs, and the sign-out. A queue per API was not enough: a Graph and a Substrate refresh at the same moment would send the same refresh token and race to save the new one.
- *Callers of the same API share the refresh under way*, `forceRefresh` included: that refresh's token is newer than the one the API refused.
- *A session number guards the sign-out.* `signOut()` forgets the access tokens and moves the number at once; a refresh checks it after each `await` and, if it moved, saves nothing, keeps nothing and throws `CancellationError`, the usual "this work was abandoned", which a caller can ignore. The deletion itself waits its turn in the queue: on two background threads, a save and a deletion could otherwise land in either order and leave a token after a sign-out.
- *"Keeps nothing stale", read as*: the access token of the API is dropped when its refresh starts, so a refused or expiring token can never come back, and a failure is not remembered, so the next call asks Microsoft again. The refresh token stays in the store (`PLAN.md` §4.3 now says so).
- *`OAuthError.notSignedIn`* when the store is empty: no request is sent, and the caller can tell "never signed in, or signed out" from "Microsoft refused the token".
- *A refresh token that cannot be saved fails the call*, with the store's own error, and the access token is not kept: the plan says the rotated token is saved before returning. The old refresh token stays in the store for the next try.
- *No retry, no logging.* Retries and backoff belong to steps 3.2 and 3.6. `TodoCore` has no logger yet (its subsystem comes from the bundle identifier): step 2.5 logs the Substrate result, step 6.6 is the logging pass.
- *The concurrency tests never sleep.* They wait for a state where one can be seen (`waitForRequests`, the session number, internal and read through `@testable`) and otherwise give way 100 times with `Task.yield()`. With correct code they cannot fail; the bugs above showed that they catch broken code. The test clock keeps its date in a `Mutex` (module `Synchronization`), not in an `@unchecked Sendable` class.

**Considered and rejected.**

- *Deleting the refresh token on `reauthenticationRequired`*, the other reading of "keeps nothing stale". A consent error for Substrate alone (the Exchange permission removed from the registration, for instance) comes back as `invalid_grant` or `consent_required` while Graph still works, and `PLAN.md` §4.4 falls back to Graph on exactly that. Deleting would sign the whole app out.
- *Remembering the failure*, to answer later calls without a request. The sync engine stops polling in the "Sign-in required" state anyway (steps 3.6, 4.5), and a remembered failure would hide Substrate's return from the probe of §4.4.
- *`forceRefresh(_:rejecting:)`*, which would refresh only if the refused token is still the one in memory. It saves a request when a 401 arrives after another caller already refreshed; sharing covers the overlapping case, so the plan's signature stays.
- *A sign-out that does not wait for the queue*: faster when a refresh hangs (15 s at most), but see the save and deletion race above. Step 2.4 can show "signed out" before it awaits `signOut()`.

**Open points.**

- Step 2.4: the sign-in goes through the provider (`signIn(with:)`, written into the plan) so that the provider stays the only writer of the store; otherwise a refresh of the previous session could save after the new sign-in.
- Step 3.2: on a 401, call `forceRefresh` once. A `CancellationError` from the provider means the account signed out meanwhile: drop the request silently.

## 2026-12-02 — Step 2.4, sign-in and sign-out UI (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Store/AccountStore.swift` and `AccessTokenProvider.signIn(with:)`. In the app: `AppEnvironment.swift`, `Platform/WebAuthentication.swift`, `Settings/AccountRows.swift`, `Settings/NotConfiguredText.swift`, the account section of `SettingsView`, the signed-out and not-configured states of `PanelView`, and the environment in `TodoMenuBarApp`. `Settings/KeychainCheckSection.swift` is deleted. Seven strings, with their French: the three of §3.5 that the code now uses ("Sign Out", the signed-out sentence, "No client ID configured…") and four new ones for a failed sign-in or sign-out, now in §3.5. Tests: `AccountStoreTests.swift` (10 tests, with a fake sign-in page) and 4 more provider tests; `TestTokenStore` moves to `TestStores.swift` and can fail on load, save or delete; 80 tests in all.

Verified: `make build` from an empty `build/` and `make test` from an empty `.build/`, with no warnings; `make check`; `make check-signing` (entitlements unchanged). The catalog diff only adds the seven entries, and a second sync leaves it as it is. The Debug app launches and stays up; at launch it reads the Keychain and sends nothing. The app's keychain item did not exist before the hand checks, so the app starts signed out.

The owner checked by hand, and everything passed: sign-in with the personal account shows the address; after Quit and a second `make run` the app is still signed in, with no keychain prompt; Microsoft refuses the school account on its own page and the app stays signed out; closing the sheet shows no error; with `MS_CLIENT_ID` empty, the panel and the settings say "No client ID configured". The owner signed out at the end: the agent then found no keychain item and no remembered username. The owner had left `MS_CLIENT_ID` empty after that last check; the agent put it back from the only copy left on the Mac, the Release build made in the session scratch folder during step 2.2, without printing it, and `make check-signing` says "set" again.

**Fix to step 2.3.** Its entry says "no compiler warnings": the provider's tests had nine (a `try` before the test store's `load()`, which does not throw). The last test run of that step reused a build whose output the bug-injection script had swallowed. Fixed here; this step's numbers come from clean builds.

**Where reality differed from the plan** (step 2.4, §3.5, §4.1 and §4.3 corrected): no `WebAuthPresenter`. SwiftUI's `WebAuthenticationSession`, read from a view's environment, opens the sheet over that view's window, so there is no presentation anchor to write. `Platform/WebAuthentication.swift` only asks for the ephemeral session and the custom scheme, and turns `ASWebAuthenticationSessionError.canceledLogin` into `CancellationError`.

**Choices.**

- *`AccountStore` lives in `TodoCore`*, `@MainActor @Observable` like the future `TodayStore`: Observation is not SwiftUI, and the store's whole flow is then tested, page included (a function stands in for the sheet). The app passes the real sheet as a closure.
- *Not configured means no `AccountStore` at all.* `AppEnvironment` builds no HTTP client, no `OAuthClient` and no store without a usable client ID, so "no request sent" holds by construction. The views read the store as an optional from the environment.
- *The sign-in goes through `AccessTokenProvider.signIn(with:)`* (the open point of step 2.3): the refresh token is saved through the provider's queue, after any refresh still under way, and the previous session's access tokens are forgotten. The new access token is kept only once the refresh token is stored.
- *The username is kept in `UserDefaults`*, the open point of step 2.2. The keychain item holds the token only, and the ID token is not kept. Written at sign-in, removed at sign-out. It also gives the first state at launch without waiting for the Keychain; `loadSavedAccount()` then checks it: no token means signed out (and the name is forgotten), a token without a name is still signed in, and a Keychain that cannot be read changes nothing, so a passing error does not look like a sign-out.
- *Problems are an enum in `TodoCore`, sentences in the app* (decision 18). A closed sheet and `access_denied` report nothing. A `URLError` is "Microsoft could not be reached", `notPersonalAccount` has its own sentence, anything else is "Sign-in failed. Try again."
- *A sign-out whose deletion fails puts the account back*, with "Sign-out failed. Try again.". The token is still in the Keychain, so the next launch would find the account signed in anyway; better to say so now. The provider has forgotten its access tokens, and mints new ones from that token.
- *The panel's "Sign In…" opens the settings window*, as the plan says: the sheet needs a window to open over, and the panel closes when focus leaves it.
- *The address is shown with `Text(verbatim:)`* and can be selected: it is data, not a string to translate.

**Considered and rejected.**

- *`ASWebAuthenticationSession` with a hand-written presentation context* (the planned `WebAuthPresenter`): the SwiftUI action does the same with the view's own window, in fewer lines.
- *The username in the Keychain*, as a second item or an attribute of the first: a change to `TokenStore` for a value that is not a secret.
- *The username from a refresh that asks `openid profile` too*: not tested against Microsoft, and an offline launch would show no name.
- *A "checking" state while the Keychain is read at launch*: the remembered username answers first, and the settings window is not open at launch anyway.

**Open points.**

- "Sign Out deletes local caches": there are none yet. `snapshot.json` (step 3.5) and `outbox.json` (step 4.4) must be cleared from `AccountStore.signOut()`; whether queued writes are dropped at sign-out is step 4.4's call.
- The "Sign-in required" state (§3.1, step 4.5) will be another state of `AccountStore`, entered when the provider throws `reauthenticationRequired`.
- No logging yet (step 6.6).

## 2026-12-02 — Step 2.5, prove both tokens work (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Net/GraphAPI.swift` (`lists()`, all pages), `Net/GraphDTO.swift` (`GraphPage`, `GraphTaskList`) and `Store/AccessCheck.swift`. In the app: `AppEnvironment` builds the check, and the account row of the settings shows "%lld lists" under the address, a new string with plural forms in English ("1 list") and French ("1 liste", "2 listes"). `graph_lists.json` is copied into `Tests/TodoCoreTests/Fixtures/`, declared as a resource of the test target in `Package.swift`. Tests: `GraphAPITests.swift` and `AccessCheckTests.swift`; 90 tests in all.

Verified: `make build`, `make test`, `make check`, `make check-signing`, with no warnings. The built app's tables give "%lld list" / "%lld lists" in English and "%lld liste" / "%lld listes" in French. The Debug app launches and stays up; the owner had signed out at the end of step 2.4, so it sent nothing.

The owner signed in again: the settings show **35 lists**, as the M0 fixture has. The owner counted 37 in To Do's sidebar, My Day, Important, Planned and Tasks included. My Day, Important and Planned are views, not lists, which leaves 34; Graph also returns the flagged-email list, which the sidebar does not show here, hence 35. The owner could not find the lines in Console.app, so the agent read the log from the terminal: `graph lists ok` and `substrate token ok` (Mode A), once at sign-in and once when the settings were reopened. A scan of the 1,242 lines the app's process wrote since launch, at every level, macOS's own included, found no JWT, no `Bearer` value, no `…_token` field, no Microsoft ticket and no `code=`; the only string of 100 characters or more was a Swift class name in a FrontBoard message.

*For the next agent:* in zsh, `log` is a shell builtin, and `log show …` fails with "too many arguments", or prints nothing once its output is filtered. Call `/usr/bin/log show --predicate 'subsystem == "com.remibrenaut.todomenubar"'`.

**Choices.**

- *The check is a `TodoCore` type*, not code in the view: the app target holds only views (`CLAUDE.md`), and it is tested. It reads the lists, then asks for a Substrate token; each half fails on its own. It runs from `.task` on the account row, so when the settings open while signed in and right after a sign-in, and SwiftUI cancels it when the row goes away.
- *The count is every list Graph returns*, the two built-in ones included ("Tasks" and "Flagged email"): 35 in the fixture, where the sweep of M0 counted 34 because it leaves out the flagged-email list.
- *The log*: subsystem = `Bundle.main.bundleIdentifier`, so `com.remibrenaut.todomenubar` in the app (decision 22); category `AccessCheck`; level `notice` for success, so that Console.app shows it without "Include Info Messages". A failure logs the error's case (`reauthenticationRequired`, `status(503)`), or only the code of a `URLError`, whose description holds the URL it failed on: later URLs hold list and task IDs.
- *`GraphAPI` checks the host of every page before it sends the token*, `https` and exactly `graph.microsoft.com`. Step 3.2 moves the bearer and this check into `AuthorizedClient`; doing it now keeps the `CLAUDE.md` rule true from the first Graph call. `GraphError` (status, unreadable answer, untrusted host) is minimal; step 3.2 classifies.
- *`GraphTaskList` keeps `wellknownListName` as text*, so that a value Microsoft adds one day still decodes. The model `TaskList` comes in step 3.1.
- *Fixtures load through `Bundle.module`*, SwiftPM's resource bundle, rather than a path built from `#filePath`.

**Considered and rejected.**

- *Showing the Substrate result in the settings too*: the plan asks for the log only, and it would be two more strings for a check that matters once.
- *A cap on the number of pages*: Graph's links end; a cap would be speculative code.

**Open points.**

- The count and the check stay in the settings until a later step has a use for them; §3.3 does not show a count.

## 2026-12-02 — Step 3.1, models and mapping (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Models/TodoTask.swift`, `Models/TaskList.swift`, `Models/TodaySnapshot.swift`, `Substrate/SubstrateDTO.swift` (the first file of that folder), the Graph task and the two mappings in `Net/GraphDTO.swift`, and `Net/WireValues.swift`, the date and enum rules both APIs share. The six other M0 fixtures are copied, byte for byte, next to `graph_lists.json` in `Tests/TodoCoreTests/Fixtures/`; `spike/README.md` says that a regenerated fixture goes there too. Tests: `TaskMappingTests.swift` (suites "Tasks from the My Day feed", "Tasks from Graph", "Lists from Graph") and `WireValuesTests.swift`; 120 tests in all, 30 of them new. The app target is untouched, so the catalog does not change. The step has no hand checks, and no request went to Microsoft; the owner approved the change and the commits.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (a clean build of a scratch copy of the package). Eight bugs were put in one at a time, in that scratch copy, and each made at least one test fail: Graph's due day read from the first ten characters, the zone-less date style tried first, no era check, "in My Day" whenever `CommittedDay` is set, only `Value` read, a case-sensitive status, only Graph's lower-case date keys, recurrence ignored.

**Where reality differed from the plan** (`PLAN.md` P20 added, step 3.1 and §4.1 corrected):

- *Foundation's ISO 8601 style has a trap.* The full style reads every date-time Microsoft writes with a zone (`Z`, 0, 6 or 7 fractional digits) and refuses one without a zone. Built without a zone component, the style reads a zone-less time in the zone it is given, but also accepts `…Z`, `…+05:00` and even `…junk`, ignoring what follows the seconds. `DateTimeTimeZone.date` tries the full style first, so a zone written in the text is never dropped.
- *No `completedAt`.* The plan listed it, but Microsoft records only a day at UTC midnight (G12), the UTC day of the completion (G13), and decision 33 already says the app does not use it: the "Completed" section is what the feed returns.

**Choices.**

- *My addition: `createdAt`.* §4.4 lists the tasks without `CommittedOrder` "oldest first", which needs a creation date, and the snapshot cache of step 3.5 must keep it. Optional: a date the app cannot read costs the order, not the task.
- *One date type for both APIs*, `DateTimeTimeZone` (Graph's name for the object). It reads Graph's object, Substrate's capitalized one and a bare string, because S9 says Substrate's fields switch between them. It keeps the text, and offers three readings: the instant; the day as written, for Substrate's `DueDate` and `CommittedDay` (S4); the day of a midnight converted to UTC, for Graph's due date (decision 31). A bare string without a zone is read in UTC, the zone of every bare string seen.
- *The open point of step 1.2 is settled here*: `dayOfMidnight` builds the day through `LocalDay(year:month:day:)`, which refuses year 10000, after an era check (a date before year 1 has era 0 and would read as a year after it). A due date the app cannot place gives no due day, never a crash.
- *`isInMyDay` compares `CommittedDay` with the day the feed was asked for*, rather than testing that it is set: a task of another day is then never taken for one of today's My Day.
- *Required: the ID, the list and the title*; every other field is optional and an unknown enum value is the default (an open task, normal importance; compared without case, since Graph writes `completed` and Substrate `Completed`). A task without them makes the whole answer a `DecodingError`. Skipping it would hide it from the panel without a trace; a decoding failure is a structural failure, and three of them switch to the fallback (§4.4).
- *Recurrence is read for its presence only*, through `NonNull`, a type that decodes any value and keeps nothing: the app needs "is it recurring", and the content of the object does not have to stay stable for that.
- *DTOs and mappings are internal, each mapping next to its DTO* (`TodoTask(substrate:feedDay:)` in `Substrate/`, `TodoTask(graph:listID:)` in `Net/`), so that Substrate's shapes stay in their folder (§4.2). The models are public, with `let` properties and the memberwise initializer, which is internal: only `TodoCore` builds them so far. Tests use `@testable import`.
- *Shapes no fixture has are built inside the test*: the fixture is read as plain JSON, one field is changed, and the result is decoded. The fixtures on disk stay as `sanitize` made them (journal, step 0.5).
- *A cross-API test*: the three tasks that are in both `myday_feed.json` and `graph_tasks_open.json` give the same title, list, dates and flags from both mappings, and the recurring task of `myday_feed_due_recurring.json` has the same due day as in `graph_tasks.json`. Decision 31 is checked on real data, not only on values written in the test.

**Considered and rejected.**

- *A hand-written date parser*, like `LocalDay(isoPrefix:)`. Foundation's style reads every shape seen; the trap is avoided by trying the full style first.
- *Falling back from Substrate's `DueDate` to `DueDateTime`.* Decision 31 names `DueDate`; a second source would guess at a drift nobody has seen.
- *Lossy decoding of the feed* (skip the tasks that cannot be read): see "Required" above.
- *List names in `TodaySnapshot` now.* How names reach the panel is step 3.4's "attach list names"; the snapshot keeps the four fields of §4.4 until then.
- *`Codable` on the models now*: step 3.5 writes the cache and tests its round trip. `LocalDay` already is.

*For the next agent:* in this toolchain, `#expect(tasks.allSatisfy(\.isInMyDay))` does not compile ("call can throw, but it is not marked with 'try'"): the macro passes the key path to a `rethrows` function as a closure that can throw. Write `tasks.allSatisfy { $0.isInMyDay }`.

**Open points.**

- Step 3.3: decoding the feed is `SubstrateCollection<SubstrateTask>` then `TodoTask(substrate:feedDay:)`. No next-page link is read yet; none was seen (S5).
- Step 3.4: the snapshot needs the list names, so that the cache shows them at launch; a task whose `createdAt` is `nil` needs a place in the "oldest first" order.
- Step 3.5: the models need `Codable`.
- Step 3.7: SwiftUI previews need a public initializer for `TodoTask`. A reminder can be on with a date long past: both tasks with a reminder in `myday_feed.json` ring months before the feed's day (in September and in February). What the second line shows then is to decide there.

## 2026-12-02 — Step 3.2, HTTP rules (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Net/AuthorizedClient.swift` (`AuthorizedClient`, `APIError`, the host of each `APIResource`), `Net/RetryPolicy.swift` (`RetryPolicy.classify`, `RetryPolicy.FailureKind`, the reading of `Retry-After`), and a header lookup on `HTTPResponse` that ignores case. `GraphAPI` now goes through `AuthorizedClient`: the bearer and the host check of step 2.5 moved there, and `GraphError` became `APIError`, which `SubstrateAPI` will share (step 3.3). `AppEnvironment` builds one `AuthorizedClient`. Tests: `AuthorizedClientTests.swift` (11 tests) and `RetryPolicyTests.swift` (9); `GraphAPITests` and `AccessCheckTests` follow the rename. 140 tests in all. No new string, so the catalog does not change. The step has no hand checks, and no request went to Microsoft; the owner approved the change and the commits.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (clean build of a scratch copy of the package). Sixteen bugs were put in one at a time, in that copy, and each made at least one test fail: no retry after a 401; a retry after any error status; the host compared with case; the scheme not checked; the port not checked; the host checked only after the token was asked for; the Graph token for every API; `Retry-After` read on any status; its name compared with case; no cap; a past date not floored at zero; 401 transient; 404 transient; `URLError.cancelled` transient; a refused token request taken for a sign-in problem; a decoding failure transient.

**Where reality differed from the plan** (`PLAN.md` P21 added; step 3.2, §4.1, §4.2, §4.5 and §4.7 corrected):

- *Foundation reads HTTP dates in one form only.* `Date.HTTPFormatStyle` reads `Fri, 15 Jan 2027 08:00:30 GMT` and refuses the two obsolete forms that RFC 9110 also asks a recipient to accept; like the style of P20, it ignores what follows the zone. Graph's throttling sends seconds (G9), and a value the app cannot read only means that its own backoff applies, so no hand-written parser.
- *Header names keep the server's case.* A local server's `retry-after` reached `allHeaderFields` in lower case, and HTTP/2 writes every name that way: `headers["Retry-After"]` would miss it. `HTTPResponse.value(forHeader:)` ignores case.

**Choices.**

- *The client reads `Retry-After` but does not wait.* The plan said the client "honours" it; it now says how. The wait, capped at a minute, travels in `APIError.status(_:retryAfter:)`, and the sync engine (step 3.6) and the outbox (step 4.4) wait, `Retry-After` winning over their backoff as §4.5 already said. Waiting inside the client would hold a refresh on "Syncing…" for up to a minute where the indicator should say "Error · retrying in 30 sec.", and the engine would then retry a second time on top of it.
- *Each API's token goes to its own host only*, not to any host of the allow-list. The caller names the API (`send(_:to:)`), and a Substrate link to Graph's host is refused like any other. Scheme and host are compared without case (`URL` keeps the case it was given, P21); the port must be the default one. The check comes before the token is asked for, so a bad link costs no refresh.
- *One retry after a 401, then the status.* A second 401 with a fresh token is not about the token's age: it is `.auth` ("Sign-in required", §4.6). A `POST` goes out twice only in that case, when the API refused its token and so did not act on it.
- *Cancellation is a fourth kind* (`.cancelled`), the open point of step 2.3: a sign-out during a refresh, or a cancelled task, is dropped without a word, neither retried nor shown.
- *What is not an HTTP status.* Every `URLError` but `.cancelled` is transient: no answer came. `OAuthError.reauthenticationRequired` and `.notSignedIn` are auth. `.temporarilyUnavailable` and `.invalidResponse` are transient: the sign-in server serves both APIs, so its hiccup says nothing about the API. `.rejected` is structural (A9: the request or the registration needs a fix). `DecodingError`, `APIError.invalidResponse` and `.untrustedHost` are structural. An error the app does not know, such as a Keychain that cannot be read, is transient: structural could drop a write or switch to the fallback for a local hiccup.
- *My addition: 408 is transient*, with 429 and 5xx: it is the server's own timeout. A 3xx is structural: the app follows no redirect, and Microsoft's APIs send none.
- *`GraphError` is renamed `APIError`* rather than kept next to a second type: the host check now belongs to both APIs, and Substrate fails in the same three ways. `APIError.status(503)` still compiles, the wait defaulting to `nil`; the log of step 2.5 now reads `status(503, retryAfter: nil)`.
- *`Duration` for the wait*, not `TimeInterval`: it is what `Clock.sleep(for:)` takes, which the engine of step 3.6 will call with an injected clock.

**Considered and rejected.**

- *Waiting inside the client for a short `Retry-After`*: see above.
- *Inferring the API from the URL's host*, which makes a mismatch impossible: a link of one API to the other API's host would then be followed with the other token.
- *Parsing the two obsolete HTTP date forms by hand*: two parsers for forms nobody has seen from Microsoft.
- *Decoding the error body (`{"error": {"code", "message"}}`) here*: step 3.3 asks for it, for Substrate.

**Open points.**

- Step 3.3: `SubstrateAPI` sends through `AuthorizedClient` with `.substrate`, so a `NextLink` gets the same check. Decide there whether the error code joins `APIError.status`.
- Step 3.4: a 429 on one list fails the whole due-today sweep; the last result stays (§4.4) and the engine tries again.
- Step 3.6: the backoff sequence (2, 5, 15, 60 s, then 5 minutes) can join `RetryPolicy`; `.transient(retryAfter:)` gives the wait that wins.
- Step 4.4: `URLError.timedOut` on a create is the ambiguous case of §4.6 (look before retrying), and a 404 on complete is dropped silently, though they classify as transient and structural.
- Step 6.2: `classify` puts a consent error under `.auth`, while §4.4 counts a consent error of the feed as structural when Graph still works. The fallback policy has to tell them apart: an auth failure of Substrate alone.

## 2026-12-02 — Step 3.3, Substrate client (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Substrate/SubstrateAPI.swift` (`myDayFeed(day:)`, every page read), a next-page link in `SubstrateCollection` (`Substrate/SubstrateDTO.swift`), and Microsoft's error code in `APIError.status` (`Net/AuthorizedClient.swift`, for both APIs; `Net/RetryPolicy.swift` follows). Tests: `SubstrateAPITests.swift` (9 tests), one more in `AuthorizedClientTests.swift`, and `AccessCheckTests` follows the new case; 150 tests in all. Nothing uses the client yet (step 3.4 wraps it), the app target is untouched, and the catalog does not change. The step has no hand checks, and no request went to Microsoft; the owner approved the change and the commits.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (clean build of a scratch copy of the package). Nine bugs were put in one at a time, in that copy, and each made at least one test fail: no `date` in the query; an `x-anchormailbox` header; the Graph token for the feed; the next-page link ignored; its name compared with case; only `@odata.nextLink` read; the error code not read; a `DecodingError` passed through; the tasks mapped for another day than the one asked for.

**Where reality differed from the plan** (`PLAN.md` S9 completed, step 3.3 corrected). The error bodies of Substrate were read again in the spike's saved answers, outside the repository (status, keys and code; messages printed with long values masked; nothing copied): `{"error": {"code", "message"}}`, plus `innerError` on a 500; codes `invalidRequest` (400) and `generalException` (500). The message can quote the request's path: "Endpoint not supported: v1/myDayFeed".

**Choices.**

- *The error code joins `APIError.status`* (open point of step 3.2), as a third value with a default, so `APIError.status(503)` still compiles. `AuthorizedClient` reads it: it builds the error, it is the only one to see the body, and Graph sends the same shape (G15's `activityLimitReached`). Nothing decides on the code, `RetryPolicy` still looks at the status only: the code is for the log, where "400 invalidRequest" says more than "400". The access-check log now reads `status(503, retryAfter: nil, code: nil)`.
- *The message is not kept*, although the plan said to decode it: it is English for developers, which the app never shows (decision 18), and it can quote the request's path, which holds list and task IDs once step 4.3 writes. An error that may reach a log must not carry them. A body of another shape (a proxy's text, an empty body, the token endpoint's `{"error": "invalid_grant"}`) gives no code, not a failure.
- *`SubstrateAPI` is internal and returns `TodoTask`*, mapped for the day asked for: Substrate's shapes stay in their folder (§4.2), and the compiler, not a convention, keeps other modules out. Its tests use `@testable import`.
- *The next-page link is any key that ends in `nextlink`, whatever its case.* None was ever seen; OData writes `@odata.nextLink`, the plan said `NextLink`, and this API changes the case of its keys (S9). A relative link has no host: `AuthorizedClient` refuses it before asking for a token.
- *Every decoding failure becomes `APIError.invalidResponse`*, as in `GraphAPI`: structural either way (§4.4).
- *The test of the explicit date builds the day from 00:30 in Paris*, when the UTC day, the server's default (S5), is still the day before.

**Considered and rejected.**

- *Keeping the message, or the whole body, in the error*: see above.
- *Deciding from the code* (`invalidRequest` structural whatever the status): the status already says it, and only two codes are known.
- *A cap on pages, or a guard against a link that repeats*: code for a shape nobody has seen, as Graph's cap in step 2.5.
- *One JSON `get` shared by `GraphAPI` and `SubstrateAPI`*: ten lines in each for now; step 4 adds PATCH and POST to both, a better time to see what they share.

**Open points.**

- Step 3.4: `SubstrateMyDayService` wraps `myDayFeed(day:)`, and `AppEnvironment` builds it from the one `AuthorizedClient`.
- Step 6.6: log the code with the status when a request fails.

## 2026-12-02 — Step 3.4, providers (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`, the `Today/` folder: `MyDayService` (the read), `SubstrateMyDayService` (the one public way into `Substrate/`), `TodayProvider`, `MyDayFeedProvider` (an actor: the feed, the order, the list names, the due-today sweep and when it runs) and `DueTaskSweep` (one Graph request per list, two at a time). Also `GraphAPI.openTasks(listID:dueFrom:dueTo:)`, `URL.appending(idSegment:)` in `Net/HTTPClient.swift`, `TodaySnapshot.lists` and `list(of:)`, and `AccessCheck.summary(of:)` made `nonisolated` so that the provider's log can use it. `AppEnvironment` builds the provider; nothing calls it before step 3.6. Tests: `MyDayFeedProviderTests.swift` (suites "My Day feed provider" and "Order of today's tasks"), `DueTaskSweepTests.swift`, two more in `GraphAPITests` and one in `SubstrateAPITests`; a fake Graph that answers by URL and a fake `MyDayService` in `FakeGraph.swift`; `FakeHTTPClient` can answer by request and let held requests go one at a time. 180 tests in all, 30 of them new. No new string, so the catalog does not change. The step has no hand checks, and no request went to Microsoft; the owner approved the change and the commits.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (`make build` and a build of the tests). Twenty-three bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: every list swept at once; the sweep's results in the order the answers came; a task of both My Day and the sweep shown twice; My Day's order ascending; tasks without order newest first; tasks without a creation date first; completed tasks mixed with open ones; a list ID the read lacked read again at each refresh; an unknown list ID ignored; the lists never read again; the first snapshot held back until the sweep ends; no minute between two sweeps; the panel's opening ignored; yesterday's sweep shown today; the flagged emails swept; no check of the due day; a failed sweep failing the refresh; failed lists failing the refresh; the setting turned off keeping the last sweep; the lists read before the feed; the list ID not percent-encoded; the window a second short; no lower bound in the filter. Three first tries did not count (one did not compile, two crashed the test run): each was planted again so that it compiles and makes a test fail.

**Choices.**

- *A refresh hands over one or two snapshots*, as an `AsyncThrowingStream` (`TodayProvider.snapshots(for:panelOpened:)`): the first as soon as the feed has answered, with the tasks of the last sweep, and a second once a sweep has run. The sweep takes seconds (3.9 s for 34 lists, G15) and is due at almost every opening of the panel; a single snapshot after the sweep would delay the feed as much, and the check of step 3.7 ("add a task to My Day on the phone, open the panel: it is there within 2 s") would fail. E12 already said it: show the last tasks due today at once, refresh them in the background. `PLAN.md` §4.4 now says how.
- *The stream throws only before its first snapshot*, with the feed's error. A failure of the lists or of the sweep is logged and not reported: it can never count toward the fallback, which is about the feed alone (§4.4).
- *When the sweep runs is decided in the provider*, with an injected clock; the engine says only whether the panel just opened. A sweep is due when the setting is on, the lists are known, no sweep of the same day started less than 60 s ago, and the last result is of another day, five minutes old, or the panel opened. The 60 s count from any start, success or failure: that is the cap on `Retry-After` too, so a throttled sweep never comes back early, and the error need not be read. A new day forgets the last result at once: tasks due yesterday are not "due today".
- *`DueTaskSweep` is a type of its own*, a file the plan did not list: step 6.2 runs the same sweep with another window. Its result is in the lists' order whatever order the answers come back in; the first error cancels the requests still out and asks no other list.
- *The lists live in the snapshot* (`TodaySnapshot.lists`, the lists of its tasks only), the open point of step 3.1, rather than in `TodoTask`, whose values come from the APIs. The panel will read `snapshot.list(of:)`. A list the app does not know gives no name; it never hides the task.
- *A list ID the lists lack is read for once*, then waits for the six-hour read. A list shared with the account, or deleted since, would otherwise cost a read at every refresh, every 15 s while the panel is open.
- *The lists are read before the first snapshot*, every six hours or for a new list: one request, so that the names come with it.
- *A task with no creation date comes after the dated ones*, the other open point of step 3.1: an unknown age is no reason to come first. Equal keys keep the order they came in, because `sorted(by:)` does not promise to.
- *Completed tasks keep the feed's order*, after the open ones: no completed date is read (decision 33), and the feed's order is the only one known.
- *The provider checks the due day of what Graph returns* (open, and due that day by the rule of decision 31). The filter already does it; the check costs nothing and makes the panel follow the app's own rule at the edges of the window. It also let the fake Graph of the tests ignore `$filter`.
- *List IDs are percent-encoded in the path* (`=` becomes `%3D`), as G17 says and as the spike did. `appending(path:)` and `appending(component:)` both leave `=` as it is, and `appending(path:)` given `%3D` writes `%253D` (checked in a scratch script); `URLComponents.percentEncodedPath` takes the text as already encoded. Step 4.3 needs the same for its `PATCH`.
- *The setting is a property of the provider* (`setIncludesDueTasks`), on by default; step 6.3 binds it to the preference. Off, the last sweep is forgotten, so turning it back on sweeps at once.
- *Two log lines*, `lists failed:` and `due-today sweep failed:` (category `MyDayFeedProvider`, the error's kind only): those failures show nowhere else. Step 6.6 is still the logging pass.
- *`MyDayService` has the read only.* With `setMyDay` in it, `SubstrateMyDayService` would have to write `CommittedDay`, which is step 4.3; §4.2 and step 4.3 now say so.

**Considered and rejected.**

- *One snapshot per refresh, after the sweep*: see above.
- *A sweep in a background task of its own, merged at the next refresh*: one call fewer for the engine, but the tasks due today would show one poll late (15 to 60 s), and a task that outlives its refresh is harder to cancel at sign-out.
- *Two provider methods, the feed and the sweep, called in turn by the engine*: the engine would have to know that Mode A has two parts, which is what `TodayProvider` hides.
- *A closure that receives each snapshot*: the same work inside, but `for try await` is the usual way to read values that come over time.
- *A list cache of its own type, shared with step 6.2*: nothing shares it yet; 6.2 can move it.
- *Reading `Retry-After` to time the next sweep*: the minute between two starts already covers the longest wait the app honours.

**Open points.**

- Step 3.5: the snapshot now carries `lists`, so `TaskList` needs `Codable` too.
- Step 3.6: read `snapshots(for:panelOpened:)` to its end and show each snapshot; pass `panelOpened: true` when the panel opens. A refresh lasts as long as its sweep, seconds: if a refresh asked for while one runs only joins it (§4.5), the refresh that follows a write may get a feed read before the write. Run one more refresh after the current one in that case.
- Step 4.2: a task due today, ticked in the panel, leaves the next sweep (its filter keeps open tasks) and was never in the feed, so it leaves the panel instead of going to "Completed". Watch what the phone does with it.
- Step 4.4: the sweep does not pause while a write is out. With the feed and a write at the same moment that is 2 + 1 + 1, within the limit of 4 (G9).
- Step 6.2: `DueDateProvider` reuses `DueTaskSweep` with a window from 2000-01-01, and needs the lists too.

## 2026-12-03 — Step 3.5, snapshot cache and store (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Sync/SnapshotStore.swift` (`load`, `save`, `delete` of `snapshot.json`), `Store/TodayStore.swift` (`@MainActor @Observable`), `Codable` on `TodoTask`, `TaskList` and `TodaySnapshot` (their enums get `String` raw values), a `forgetLocalData` hook in `AccountStore`, and `CocoaError` in `AccessCheck.summary(of:)`. In the app: `AppEnvironment` builds the store and passes `today.forget()` to the account; the provider's property is renamed `provider`. Tests: `SnapshotStoreTests.swift` (7 tests, 11 cases), `TodayStoreTests.swift` (9), four more expectations in `AccountStoreTests`, `TemporaryDirectory` in `TestStores.swift`; 196 tests in all. No new string, so the catalog does not change. The session began on 2026-12-02 and stopped at the usage limit after the models and `SnapshotStore`; it went on the next day.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (clean build of a scratch copy of the package). Seventeen bugs were put in one at a time, in that copy, and each made at least one test fail: a corrupt file kept; no folder created; deleting a missing file an error; dates written as ISO text; stale only when older; never stale; `show` not saving; `show` skipped when the save fails; `forget` keeping the file; `forget` keeping the screen; the cache ignored at launch; completed tasks holding the open ones; the count of all tasks; sign-out forgetting before the token is deleted; forgetting nothing; a launch without a token keeping the data; a launch with one forgetting it. The Debug app launches and stays up. The step has no hand checks, and no request went to Microsoft.

**Where reality differed from the plan** (`PLAN.md` §4.2, §4.3, §4.5, steps 3.5 and 3.6 corrected):

- *`status` moves to step 3.6.* Its type, `SyncStatus`, is a file of that step, and in this one nothing could set it.
- *`TodayStore` owns the file, not the engine.* §4.2 drew `SnapshotStore` under `SyncEngine`. With two owners, the engine saving off the main actor and the store deleting at sign-out, a late save could bring the cache back after a sign-out. One owner on one actor writes in order.

**Choices.**

- *The file is written on the main actor, synchronously.* 45 tasks make 11 KB: 0.3 ms per save (0.7 ms at most over 50), 0.2 ms per read, measured in a scratch test. Off the main actor, two saves could finish in the wrong order and leave the older snapshot; ordering them needs a queue like `AccessTokenProvider`'s, for a fraction of a millisecond every 15 s.
- *The cache's format is the models' synthesized `Codable`*, with no version number. A model that changes shape makes the old file undecodable, and an undecodable file is deleted: the cost is one launch without instant content. A version would only catch a change of meaning with the same shape.
- *Dates keep `JSONEncoder`'s default, a number of seconds.* ISO 8601 text keeps milliseconds at best, and `myDayOrder` is a sort key whose gaps shrink with each move on the phone (S4). The round-trip test compares snapshots with `==`, so a rounded date fails it (one of the planted bugs).
- *`today` is a stored property, set by the engine at midnight (step 3.6).* Read from the clock in `isStale`, SwiftUI would not see it change, and a snapshot of yesterday would not grey while offline at midnight.
- *A snapshot that cannot be saved is shown anyway*, with a log line: the file only matters at the next launch.
- *Local data exists only while someone is signed in*, like the username (step 2.4, open point). `AccountStore` calls `forgetLocalData` after the token is deleted (a failed sign-out keeps the account and its tasks), and at a launch that finds no token (a session ended some other way). A closure rather than a `TodayStore` reference: the outbox joins it in step 4.4.
- *The folder is `Application Support/<bundle identifier>/`.* In the sandbox, Application Support is already the app's own (in its container); the folder keeps the file in its place if the sandbox is turned off (decision 13).
- *Logs hold no path*: a `CocoaError` describes itself with the file's path, which names the Mac's user, so `AccessCheck.summary(of:)` keeps its code only. A file that cannot be decoded logs a fixed line, not the decoder's message, which can quote a character of the file.
- *The test snapshot is built from the M0 fixtures* (the feed, the recurring feed task, one Graph task, every list), with a test that checks it holds every shape the cache must keep: the first version of that test found that `myday_feed.json` alone has no due date and no recurrence.

**Considered and rejected.**

- *A `Caches` folder.* The system may empty it, which suits a cache, but the plan names Application Support, and the outbox (step 4.4), which must never be emptied, goes next to it.
- *Saving only when the tasks changed.* `fetchedAt` changes at every refresh, and a save costs less than the comparison would explain.
- *Keeping the snapshot after sign-out for a faster next sign-in*: it may be another account's, and it holds task titles.
- *File permissions 600.* The app's container is already closed (`drwx------`, and macOS refuses even the owner's terminal), so it changes nothing.

**Open points.**

- Step 3.6: hand each snapshot to `TodayStore.show(_:)`, set `today` on `NSCalendarDayChanged`, add `status`. A snapshot that arrives after a sign-out (a request sent before it) must be dropped, or `show` saves the cache again.
- Step 3.7: what the header's count says for a stale snapshot. It counts the open tasks shown, so yesterday's while greyed.
- Step 4.4: the outbox joins `forgetLocalData` if queued writes are dropped at sign-out.

## 2026-12-03 — Step 3.6, sync engine (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Sync/SyncEngine.swift` (an actor), `Models/SyncStatus.swift`, `TodayStore.status` (and `today` now set by the engine only), `RetryPolicy.backoff(afterFailures:)`, `delay(after:failures:)` and `isOffline(_:)`, `AccountStore.isSignedIn`. In the app: `Platform/SystemTriggers.swift` (wake, day change, network) and `AppEnvironment`, which builds the engine and starts or stops it with the account. Tests: `SyncEngineTests.swift` (22 tests), four more in `RetryPolicyTests`, two expectations in `AccountStoreTests`, and `FakeSync.swift`: a clock that moves only when the test says so (`ManualClock`), a provider that answers, fails or holds on demand, and `eventually`, which waits for a state by yielding, never by sleeping. 222 tests in all. No new string, so the catalog does not change. Nothing calls `setPanelVisible(_:)` before step 3.7, nor `writeSucceeded()` before step 4.2.

Verified: `make build`, `make test`, `make check`, with no compiler warnings; the whole package suite 30 times in a row without a failure. Twenty-eight bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: no coalescing; no follow-up for a write or a day; the panel's flag lost in the follow-up; the panel never joining the panel; the backoff one step off; `Retry-After` ignored; its wait not holding the triggers; the timer kept after an `.auth` failure; "synced" only at the end of the stream; `stop()` keeping the session; `stop()` cancelling nothing; the sign-in not checked; one interval open or closed; a watchdog that never trips; the watchdog while offline; the watchdog hiding a failure; a success leaving it tripped; the day change not shown at once; the day read once; writes not grouped; a write refreshing at once; the network's return ignored; "offline" shown as an error; a success keeping the failure count; a dropped refresh stopping the timer; a timeout taken for "offline"; `isSignedIn` always true; `today` not moved at each refresh. Two of them did not compile as first written and were planted again so that they do.

The real app, launched with the owner's account signed in: the engine started by itself, and a live `log stream --level debug` showed `refresh ok: 0 tasks` at once and again 67 s later (60 s after the end of the first refresh, whose sweep of every list took the rest), with no error line and no token or URL in the log. Zero fits 02:00: My Day empties at local midnight (S4). The line counts the first snapshot, the feed's; the sweep's result is not logged, and the owner has not compared it with the phone, which is step 3.7's check. Only read requests were sent, as the app always does once signed in.

**Where reality differed from the plan** (`PLAN.md` §3.1, §4.1, §4.5, steps 3.6 and 3.7 corrected):

- *A refresh that only joins the one under way loses news.* §4.5 said a second call joins the first. A write, a new day, or the panel opening during a refresh that did not know it was open, need data newer than what that refresh reads (the open point of step 3.4): they get one more refresh after it, one for all of them. The other triggers join.
- *The watchdog needs a state of its own*, `SyncStatus.stalled`: §3.1 gives orange only to "Error · retrying in…", which needs a next try that a stuck refresh does not have. Its words are step 3.7's.
- *The engine runs only while someone is signed in.* The plan did not say who starts it. `AppEnvironment` follows `AccountStore.isSignedIn` with `Observations` (macOS 26: the value now, then at each change) and calls `start()` or `stop()`.
- *Swift would not pass a stored `any Clock<Duration>` to a generic function* ("type 'any Clock<Duration>' cannot conform to 'Clock'"). The initializer is generic instead, and keeps the clock only inside a closure that makes the waits.

**Choices.**

- *A refresh succeeds at its first snapshot.* The provider throws only before it (step 3.4); the sweep that may follow takes seconds and does not hold "Syncing…".
- *Each wait is a deadline read on the actor when the wait is made*, not when its task starts. A task can start late; its wait must not move with it. The test clock relies on it: a test may move time before the waiting task has started.
- *`Retry-After` holds the triggers*: during the server's wait, opening the panel or waking the Mac asks nothing; the timer tries at the end of the wait. It wins over the backoff even when it is shorter (§4.5 "wins").
- *After an `.auth` failure the timer stops, the triggers still try.* Each try costs one token request, at an opening of the panel or a wake; it lets the app come back by itself if Microsoft's refusal was passing. Step 4.5 makes "Sign-in required" an account state.
- *A `.cancelled` failure keeps the timer going.* It comes from a sign-out (then `stop()` follows) or a cancelled request; stopping there would end polling for good.
- *"Offline" comes from the Mac (`NWPathMonitor`) or from four `URLError` codes that mean no connection* (`notConnectedToInternet`, `networkConnectionLost`, `dataNotAllowed`, `internationalRoamingOff`). A timeout or an unknown host is an error: the Mac may well be online. The watchdog applies only when the Mac says it is online, so that ten minutes of "no connection" from a VPN or a captive portal turn orange.
- *The watchdog is a flag set by a ten-minute timer and cleared by a success*, not a comparison of dates: the timer waits on the monotonic clock and the dates come from the wall clock, which can disagree by a hair at the exact moment.
- *A snapshot is shown only if the engine's session is the one it started with, and, on the main actor at that moment, `AccountStore.isSignedIn` is still true.* `signOut()` changes the state first, before the token is deleted and the cache forgotten, so a sign-out that has begun is always seen. The session alone was not enough: `forget()` runs on the main actor, `stop()` on the engine, and a snapshot could slip between them.
- *The day is read again at each refresh*, and the store's `today` moved if it changed: a missed `NSCalendarDayChanged` (asleep at midnight) or a change of time zone is caught at the next refresh. The calendar is `Calendar.autoupdatingCurrent`.
- *Writes close together make one refresh*, 1.5 s after the last: the 30 ticks in 30 seconds of step 6.6 must not make 30 refreshes.
- *`networkChanged(isOnline:)` starts its refresh and returns.* The network changes come in order from one loop; waiting there would delay the next change by the length of a refresh. Wake and day changes each start a task of their own: their order does not matter.
- *Logs*: a failure at error level with its kind and the count in a row, never a URL; the watchdog at error; "sign-in required" at notice; each success at debug level with the number of tasks, which macOS does not keep and a live `log stream --level debug` shows.
- *Three internal hooks for the tests*: `waiters` (how many calls wait for a refresh), `settled()` and `watchdogTripped`. They are read through `@testable` only.

**Considered and rejected.**

- *Every trigger starting its own refresh*: two feed reads and two sweeps at once break the serial rule and the limit of four requests (§4.5, G9).
- *A watchdog that cancels a stuck refresh and starts another*: the plan says there is nothing to repair, and a restart would hide the bug that made it stick.
- *`SyncEngine<C: Clock>`*: the clock's type would show in every type that holds the engine.
- *A second hook in `AccountStore` to start and stop the engine*: `Observations` follows the state without adding to `AccountStore`.

*For the next agent:* a test that holds a refresh (`FakeTodayProvider.Answer.hold`) must never wait for that refresh to end (`advance(_:untilCall:)`, `settled()`) before releasing it, and must release only once the provider holds it (`heldCount`): the status says "Syncing…" a moment before the provider is asked. Both mistakes made a test hang, half the time for the second. `make test` has no timeout: a run that hangs here is a test waiting for itself.

**Open points.**

- Step 3.7: call `setPanelVisible(true)` and `false` from the panel; the words for `stalled`; "Syncing…" lasts about 50 ms every 15 s while the panel is open, perhaps worth showing only when it lasts; the header date can follow `TodayStore.today`.
- Step 4.2: call `writeSucceeded()` after each write.
- Step 6.2: three structural failures of the feed switch to the fallback; a consent error of Substrate alone is classified `.auth`, which stops the timer here.
- Step 6.3: "Refresh" needs a reason (a manual refresh should not be held by a past failure's backoff, but should be by `Retry-After`); "Last sync: …" needs the last success while the status is an error, which only `synced` and `stalled` carry today.

## 2026-12-04 — Step 3.7, panel, read-only (Claude Code, Claude Opus 5.5)

**Done.** In the app: `Panel/TaskRow.swift`, `Panel/CompletedSection.swift`, `Panel/SyncIndicator.swift`, `Panel/EmptyStates.swift`, `Platform/ToDoAppLauncher.swift`, and `PanelView` rewritten around them; `AppConfig.interfaceLocale` (the open point of step 1.3: three views now need it); `AppEnvironment.setPanelVisible(_:)`, called from `onAppear` and `onDisappear` on the panel's content in `TodoMenuBarApp`, which also hands the panel the `TodayStore`. In `TodoCore`: `Models/TaskDetails.swift` (what a row's second line shows, as values), `Formatting/TimeText.swift` (a reminder's time, "12 sec. ago", "in 30 sec."), `LocalDay(validating:calendar:)` (a day that never traps, for a date read from Microsoft; `init(date:calendar:)` now uses it), public initializers on `TodoTask`, `TaskList` and `TodaySnapshot` (the open point of step 3.1), and a debug line when the panel opens or closes. Twelve new strings with their French: ten of §3.5 ("Due %@", "Flagged email", "Completed (%lld)", "My Day is empty.", "All done for today!", "Synced %@", "Syncing…", "Offline", "Error · retrying %@", "Sign-in required") and two new ones, "Not synced yet" and "Important", now in §3.5. "%lld remaining", entered by hand in step 1.5, is now used by the panel; "Last sync: %@" by the panel too. Tests: `TaskDetailsTests.swift` (9 tests), `TimeTextTests.swift` (5), one more in `LocalDayTests`; 237 tests in all, 15 of them new.

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged), with no compiler warnings. Thirteen bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: a completed task overdue; today overdue; a reminder of an earlier day shown; a reminder that is off shown; a reminder's day read in UTC; the default list named; the flagged-email list hidden; a later reminder hidden; the numeric presentation ("in 0 sec."); the anchor inverted; the time zone of the calendar ignored; wide units; no era check. The UTC one did not count at first: a new Gregorian calendar takes the Mac's own time zone, so the planted bug changed nothing; planted again with a UTC calendar, it failed two tests. A second `make build` leaves the catalog as it is.

The panel was drawn off-screen, as the settings were in step 1.4: a scratch package (deleted afterwards) compiled copies of the panel's files against `TodoCore`, drove the real `TodayStore` and `SyncEngine` with a fake provider and made-up tasks, and rendered PNGs with the built app's string tables, in English and French, light and dark: the mockup's rows, "all done", an empty My Day, sixteen tasks (the panel stops at 480 pt and scrolls), a snapshot of yesterday with an error, no snapshot with an error, and every state of the indicator.

**Where reality differed from the plan** (`PLAN.md` P7, M18, S12, §3.1, §3.5, §4.1, steps 3.7 and 4.3 corrected):

- *The bottom bar cut the French error* ("Erreur · nouvel essai dan…"). The stack's spacing (12 pt) also applies on both sides of each `Spacer`: four gaps, which left the indicator 144 pt, where its longest French texts measure 166 to 173 pt ("Dernière synchro : il y a 12 min", "Erreur · nouvel essai maintenant"; English at most 136). The gaps are now the spacers' minimum length: 176 pt. A text still too long is drawn up to 15 % smaller rather than cut (`minimumScaleFactor`).
- *`DisclosureGroup` indents and spaces out its content on macOS*: the completed rows did not line up with the open ones. The group keeps the title, with the system's triangle that VoiceOver reads as collapsed or expanded; the rows are drawn below it.
- *An empty `Group` takes its `frame` away with it*: "no snapshot yet, and an error" drew a list area 0 pt tall. It is now `Color.clear` with the spinner as an overlay.
- *The catalog's sync left "%lld remaining" as a manual key*, with the catalog's comment, once the code used it (the open point of step 1.5). The agent removed `"manual"` and the old comment: the next sync took the code's comment and kept the key as an extracted one, plural forms included. The generated `LocalizedStringResource.remaining(_:)` went away with it; nothing used it.
- *`MenuBarExtra` has no `isPresented` binding* in the macOS 27.2 SDK (read in SwiftUI's interface file), only `isInserted`. The panel's opening and closing are its content's `onAppear` and `onDisappear`, and they do run at each one (`PLAN.md` M18).
- *French writes the relative time with a no-break space* between number and unit ("il y a 12 s") and the short time without a leading zero ("8:00"). The first test expectations were wrong, not the code.

The owner checked by hand, comparing with To Do on the web: opening the panel refreshes it each time; tasks already in a list and added to My Day, and a task created in My Day, all appear in the panel in the web's order; a task ticked on the web is ticked in the panel. A live `log stream --level debug` of the app's subsystem showed "panel opened" and "panel closed" at each of seven openings, a refresh at each opening, a poll every 15 s while open and about every 60 s while closed, and a task added on the web reaching the app 14 s after the panel closed.

The owner then confirmed the rest of the step's checks: "Open To Do", the lid, the offline relaunch, both languages. The log shows the offline relaunch: a new process, three "no connection" failures (`URLError` -1009), one of them at the panel's opening, the next 5 s later as the backoff says, then a refresh that worked 7 s later, before the 15 s the backoff would have waited: the network's return started it. The log shows no sleep (polling never paused for more than 63 s). The owner closed the lid again afterwards: `pmset -g log` records a clamshell sleep from 01:26:10 to 01:26:15, but no live stream was running then, and macOS does not keep the debug-level "refresh ok" lines, so the refresh at wake rests on the owner's confirmation, not on a log. A greyed snapshot needs a cache of an earlier day: on the day of the step it was seen only in the off-screen render.

**Seen on the way.** The official Mac app, open at the same time, never showed in My Day the three existing tasks the owner added to it on the web, while it showed the task created in My Day there and its completion. The panel, the web and the server agreed. It completes `PLAN.md` S12: the staleness this project exists to escape, and the reason checks compare with the phone or the web, never with the Mac app.

**Choices.**

- *The watchdog's words* (`SyncStatus.stalled`, left to this step by step 3.6): "Last sync: 12 min. ago", the settings' own string, in orange; "Not synced yet" when nothing has worked since launch. It says how old the tasks on screen are, which is what ten minutes without a sync means to the person.
- *"Syncing…" waits a second after a success* (open point of step 3.6): with the panel open the feed is read every 15 s in about 50 ms, and the words would flash at each poll. After a failure, or before any success, it shows at once: then it is news. Done in the view (`.task(id:)` with a sleep that a new state cancels), because it is display, not sync logic; the engine's states and their tests stay as step 3.6 made them.
- *Times count every second* (`TimelineView`), as the mockup's "12 sec. ago". Within a second the text is "now" ("Synced now", "Error · retrying now"): the named presentation; the numeric one writes "in 0 sec.". A retry that is due reads "now", never "1 sec. ago".
- *A reminder shows its time when it rings today, its day when later, and nothing once it rang on an earlier day* (open point of step 3.1). Microsoft leaves a reminder on after it rings; a time alone would read as today's.
- *The rules of the second line are a `TodoCore` type*, `TaskDetails`, tested in Paris around midnight, with values only: the due day, whether it is overdue (open tasks only), the reminder, the list (none for the default list). The app writes the words and the colour.
- *A stale snapshot greys its count too* (open point of step 3.5): the count is of the tasks shown. *The header's date is `TodayStore.today`* while signed in (open point of step 3.6), so it follows midnight with the panel open; signed out, nothing moves `today`, so the clock's day.
- *"Add your first task below." waits for the add field*: before step 4.3 there is nothing below. Step 4.3 now says so.
- *Completed rows have no star*, as in the mockup, and keep their second line, never red.
- *The inert checkbox is an image*, hidden from VoiceOver (the section already says whether a task is done); step 4.2 makes it a control with a label. *The filled star has a VoiceOver label*, "Important" ("Importante", agreeing with "tâche"); the empty one is hidden.
- *Previews with made-up tasks* for the row, the indicator and the empty states, which is why the three models got public initializers. The whole panel has no preview with tasks: it needs a signed-in `AccountStore`.
- *The UI locale is read once, at launch* (`static let`), like the UI language itself.
- *"Open To Do"* asks Launch Services for the To Do app by its bundle identifier, and opens My Day on the web without it; both are allowed from the sandbox.
- *`setPanelVisible` goes through a `Task` made on the main actor*: a view's `onAppear` cannot wait, and such tasks start in the order they are made, so an opening and its closing reach the engine in that order.
- *The list area grows with its rows up to 380 pt* (about 480 pt for the panel, §3), measured with `onGeometryChange`, because a scroll view takes the height it is offered whatever its content; it bounces only once it scrolls.
- *A debug log line when the panel opens or closes*, like "refresh ok": the panel cannot be opened from a script (M6), so a live `log stream --level debug` is the way to see that the app noticed.

**Considered and rejected.**

- *`ViewThatFits` to shrink "Open To Do" to its icon when the indicator needs the room*: the indicator's width changes every second with its digits, and the button could flip between its two forms.
- *Shorter French* ("Erreur · réessai dans 30 s"): not needed once the spacing was fixed, and §3.5 has the owner's French.
- *A custom `DisclosureGroupStyle`*: more code to rebuild what VoiceOver gets from the system's triangle.
- *SwiftUI's own counter* (`Text(date, style: .relative)`): it writes "12 sec" without "ago", follows the environment's locale rather than the UI locale of §4.8, and cannot be tested in `TodoCore`.
- *A `List` for the rows*, which step 6.1 names for keyboard navigation: a list has no height of its own, and the panel must be as tall as its rows. Step 6.1 decides, with the keyboard in hand.

**Open points.**

- Step 4.2: the checkbox becomes a control; a task due today, once ticked, leaves the sweep (open point of step 3.4).
- Step 4.5: "Sign-in required" opens the settings.
- Step 6.3: "Show completed tasks" hides `CompletedSection`; "Last sync: %@" in the settings can use `TimeText.relative`.
- Step 6.5: `ToDoAppLauncher` gets the search for a title.

## 2026-12-04 — Step 3.7, the refresh at wake seen in the log (Claude Code, Claude Opus 5.5)

Corrects the entry of step 3.7, which said that the refresh at wake rested on the owner's confirmation only. With a live `log stream --level debug` running, the owner closed the lid again: `pmset -g log` records a clamshell sleep from 01:39:55 to 01:41:03, and the app logged "refresh ok" at 01:41:03, the second of the wake, 60 s after the refresh before it. All session the polls came 61 to 67 s apart, since the timer restarts only once a refresh's slow part has ended, so this one was not the timer: the wake started it, or the network coming back with it; the log does not say which.

## 2026-12-04 — Step 4.1, pending operations (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Sync/PendingOperation.swift` (`complete`, `uncomplete`, `create`, `addToMyDay`, each with an ID and the moment the person acted; `PendingOperation.create(title:at:)` makes the temporary ID), `Sync/Overlay.swift` (the snapshot with the operations applied, and which tasks are pending), and `TodoTask.isCompleted` and `isInMyDay` made `public internal(set) var`. Tests: `OverlayTests.swift` (13 tests); 250 tests in all. Nothing uses the overlay yet: step 4.2 wires it into `TodayStore`. The app target is untouched, so the catalog does not change. The step has no hand checks, and no request went to Microsoft.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (clean build of a scratch copy of the package, tests included). Fourteen bugs were put in one at a time, in that copy, and each made at least one test fail: a tick that flips instead of sets; an untick that flips (missed at first: a test now unticks a task already open); a created task at the bottom; the newest operation first; an operation on a missing task counted as pending; no split between open and completed tasks; a task added to My Day left in place; a task already in My Day moved; the same create shown twice; a temporary ID without its colon; a created task without date; a created task not in My Day; a created task not pending; no created task without a snapshot.

**Departures from the plan** (`PLAN.md` step 4.1, §4.1, §4.2, §4.6 corrected). The plan wrote `overlay(ops, snapshot) -> [TodoTask]` and asked for "a pending flag" on a created task, which `TodoTask` cannot hold well: it is what the APIs return and the cache keeps, where "pending" means nothing, and a field there would change the cache's format for nothing. `Overlay(operations, on: snapshot)` holds `tasks` and, beside them, `pendingIDs`.

**Choices.**

- *Each change sets a value, none flips one*: `complete` and `uncomplete`, no "toggle". An operation applied to a snapshot that already has it changes nothing, so a refresh may land before or after the server acts and the row shows the same. Ticking then unticking gives the snapshot back.
- *A ticked task keeps its place*: it becomes the first of the completed tasks, and an unticked one the last of the open tasks. The overlay does not sort: the order is the provider's (§4.4), and Mode B's (step 6.2) is not My Day's. The refresh after the write puts the task where Microsoft does. The 1.5 s a ticked task stays among the open ones (§3.1) is the panel's, step 4.2.
- *A created task goes to the top, the newer of two above*, where decision 27 asks the server to put it; so does a task added to My Day, unless it is there already, in which case the server's place stands.
- *An operation on a task that is not shown changes nothing and is not pending*: the task was deleted, moved to another list (G6), or is no longer today's. A create whose ID is already shown is skipped: SwiftUI needs each ID once.
- *Temporary IDs are `local:` and a UUID.* Microsoft's IDs are letters, digits, `-`, `_` and `=` (G17): with a colon, a temporary ID can never be one of them, which a test checks. An operation on a created task uses its temporary ID, so the overlay already lets a created task be ticked before the server has it.
- *A created task has no list yet*: `listID` is empty, which names no list, so the row shows none. Step 4.3 creates it in the default list, which `TodayStore` may not know (the snapshot holds only the lists of its tasks). Its creation date is the moment of the action.
- *Each operation has an ID and a date*, the caller's clock giving the date: the outbox removes the operation that succeeded even when two are alike, and gives one up after 24 hours (§4.6).
- *`isCompleted` and `isInMyDay` became `var`*, settable inside `TodoCore` only, so that the overlay changes a copy. The other way was to rebuild a task through its twelve-argument initializer for each field changed.
- *`addToMyDay` takes the task's list and ID*, like `complete`: both APIs address a task by both. In V1 it is only the second half of a create (§4.6).

**Considered and rejected.**

- *A pending flag in `TodoTask`*: see the departure above.
- *Sorting the result with the provider's order*, a created task getting a `myDayOrder` above the top one: it would force Mode A's order on every snapshot, and move a ticked task to "Completed" with no room for the delay of §3.1.
- *Dropping a tick and its untick from the queue here*: only the engine knows whether the tick has gone out.
- *`Codable` now*: step 4.4 writes `outbox.json`, as step 3.1 left `Codable` to step 3.5.

**Open points.**

- Step 4.2: `TodayStore` keeps the operations and shows `Overlay(operations, on: snapshot)`; `openTasks` and `completedTasks` split its `tasks`. A tick and its untick both still queued can be dropped together, unless the tick has gone out: two requests saved and, on a recurring task, no occurrence created by the server (G16). Where the phone puts a task unticked in My Day is not known (by `CommittedOrder`?): the check of step 4.2 can tell.
- Step 4.3: if the create leaves the queue at the 2xx of its second half, its row disappears until the refresh 1.5 s later. Keeping it until a snapshot holds the real ID needs that ID in the operation, and `Overlay` would then show the snapshot's task instead of the local one. Operations queued on a temporary ID need the real one before they are sent.
- Step 4.4: `PendingOperation` needs `Codable`.
- Step 6.2: in Mode B the created task gets today as due date (step 4.3); its local row has none.
- Step 6.3: if the list of a new task is chosen when it is typed, `create` carries it, and the row can name it.

## 2026-12-04 — Step 4.2, complete and uncomplete (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `GraphAPI.setCompleted(_:taskID:listID:)` (a `PATCH` of `status`, `completed` or `notStarted`); `Sync/TaskWriter.swift`, what the engine sends through (`GraphAPI` in the app, a fake in tests); in `TodayStore`, the pending operations (queued, the one being sent, those Microsoft has answered), the intent `setCompleted(_:for:)`, `openTasks(keeping:)` and `completedTasks(keeping:)` for the panel's 1.5 s, and `openTasks`, `completedTasks` and `remainingCount` now read through the overlay of step 4.1; in `SyncEngine`, the write loop and the result table of §4.6; `TodayProvider.apply(_:toTask:)` and `TaskUpdate`, implemented by `MyDayFeedProvider`. In the app: the checkbox is a button (`TaskRow`), `CompletedSection` unticks, `PanelView` keeps a ticked task in its place for 1.5 s, `AppEnvironment` hands `GraphAPI` to the engine. Two new strings with their French, now in §3.5: "Mark as completed" ("Marquer comme terminée") and "Mark as not completed" ("Marquer comme non terminée"), the checkbox's tooltip and VoiceOver label. Tests: 12 in `TodayStoreTests`, 12 in `SyncEngineTests` (with `FakeTaskWriter`, and tasks in `FakeTodayProvider`'s snapshots), 5 in `MyDayFeedProviderTests`, 2 in `GraphAPITests`; 281 tests in all.

Verified: `make build`, `make test`, `make check`, with no compiler warnings; a second `make build` leaves the catalog as it is; the whole package suite 50 times in a row without a failure, partly under the load of parallel builds. Thirty-eight bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: a tick that always ticks; no undo of a queued tick; an undo without the check of what it shows; a click that changes nothing queued; the operation being sent skipped; a retry put at the end of the queue; an answered operation dropped at once; the settled operations cleared one refresh early; `forget()` keeping the queue; the 1.5 s ignored, in the open list or in the completed one; the refresh threshold one too high, one too low; the snapshot shown without clearing; a 404 dropped like a 400; the refresh after a 404 1.5 s late; a 400 retried; a transient failure dropped; "offline" never noted; the network's return ignored by the writes; a refresh that works ignored by them; a refresh that works ending any wait; `Retry-After` ignored; failures not counted; a timer after a sign-in refusal; that refusal not shown; the queue watched itself; no watcher at start; two writes at once; the provider not told; no session check after a write; the kept sweep without the writes; the writes all forgotten at a sweep; never forgotten; a deleted task kept; untick sent as `open`; the task ID not encoded; `POST` for `PATCH`. One was missed at first, the network's return: the refresh it starts also sends the write when it works, so the test now makes that refresh fail. Two tests were racy at first, both moving the test clock before the engine had planned its wait: the engine now tells the tests when a write waits (`isWaitingToWrite`) and when the write loop has ended (`isWriting`).

The Debug app launched with the owner's account signed in and stayed up; a live log showed the usual polls ("refresh ok") and no error line. Nothing was ticked by the agent: writes are the owner's hand checks.

The owner checked by hand and reported that everything works: the seven checks given at the end of the session, that is a tick and an untick reaching the phone, a tick with the Wi-Fi off that stays ticked under "Offline" and reaches the phone once the Wi-Fi is back, a task deleted on the phone and ticked on the Mac that leaves quietly, a recurring task ticked then unticked, a task due today outside My Day ticked, and the tooltip in both languages, whose French wording the owner kept. The log shows the Wi-Fi check: two write failures for lack of a network (`URLError` -1009) at 14:19:39 and 14:19:42, 2 s apart as the first step of the backoff says, then no error line: the write went once the network was back. For the recurring task and the task due today, the owner did not say what the phone showed (see the open points).

**Where reality differed from the plan** (`PLAN.md` §3.5, §4.1, §4.2, §4.4, §4.5, §4.6 and step 4.2 corrected):

- *An operation cannot leave the screen at its 2xx.* The table said "remove the operation, schedule a refresh". The snapshot on screen still has the task open until that refresh, 1.5 s later: the row would untick, then tick again. The operation now stays applied until a refresh that **started after the answer** brings its snapshot. Not the first snapshot after the answer: a refresh already under way may have read the feed before the write. The engine numbers its refreshes; the store keeps, with each answered operation, the number of the last refresh started then, and drops it when a later one is shown, in the same turn of the main actor (`clearSettled(before:)`).
- *Tasks due today would have come back unticked for up to five minutes.* They come from the sweep, which runs every 5 minutes, and between sweeps each refresh shows the last sweep's tasks as they were read (step 3.4). The provider now learns each confirmed write (`apply(_:toTask:)`) and applies it over the tasks it keeps, until a sweep that started after the write. A ticked task due today thus goes to "Completed", then leaves with the next sweep, whose filter keeps open tasks only: what the open point of step 3.4 foresaw, now without a flicker. §4.4 says Mode B keeps "tasks completed during the session" from local knowledge: the same hook serves step 6.2.
- *The engine must not wake itself.* Watching the queue itself (`Observations`), the engine saw its own changes too: putting a refused write back in the queue woke it, and after a refusal that only a sign-in fixes, it would have asked for a token in a loop. It watches `operationsAdded`, a count that only the panel moves.

**Choices.**

- *`TodayStore` holds the operations, `SyncEngine` sends them.* A tick must show at once, on the main actor, and the store already computes what the panel shows; the engine takes the oldest operation from it, one at a time (`nextOperationToSend()`), and says what came of it (`settleSending`, `dropSending`, `requeueSending`). One owner on one actor, as for the snapshot in step 3.5: step 4.4 can write `outbox.json` from the store.
- *The engine watches the store with `Observations`*, as `AppEnvironment` watches the account: the store needs no reference to the engine, and the first value at `start()` sends what was queued before.
- *An operation being sent when the engine stops is sent again at the next start* (`nextOperationToSend()` returns it again). Each operation sets a value, so a second `PATCH` changes nothing. That happens only after a sign-out that failed, which stops then starts the engine; a sign-out that works forgets the queue with the tasks (`forget()`).
- *A change that undoes one still queued removes it* (the open point of step 4.1), so that a tick and its untick made offline send nothing, and no occurrence of a recurring task is created (G16). Not if the operation is being sent, and not if removing it would not show what the person asked for: when the phone ticked the task meanwhile, an untick on the Mac must reach the server.
- *A click that changes nothing queues nothing*: a second click before the redraw.
- *404 on a tick or an untick*: the task was deleted, or moved to another list, which changes its ID (G6). Treated like a success for the screen: the row stays as the person left it, the provider forgets the task, and a refresh comes at once rather than 1.5 s later; the task leaves with it, quietly, as the check asks. Dropping the operation at once would have shown the task open again for the length of a refresh.
- *Write failures have their own backoff count*, with the same steps as refreshes (2 s, 5 s, 15 s, 60 s, then every 5 minutes) and `Retry-After` winning. A write that failed for lack of a network goes at once when the network comes back (`networkChanged(isOnline:)`) or when a refresh works; a write that failed otherwise keeps its wait, which a new tick does not cut short.
- *A refusal that only a sign-in fixes* puts the indicator on "Sign-in required" and keeps the operation, with no timer: a refresh that works, or a new change, tries again, once each.
- *Another 4xx drops the operation*, and the row goes back to what the snapshot says, with a log line. The row's error and "Retry" are step 4.5.
- *Write failures do not change the indicator*, except a sign-in refusal. Offline, the refreshes fail too and the indicator says so; a 503 on a write while the feed works shows no orange. Step 4.5 shows errors on the row.
- *The 1.5 s belongs to the panel* (as step 4.1 said), and the order of the rows to `TodoCore`: the panel keeps the IDs of the tasks ticked in the last 1.5 s, and `openTasks(keeping:)` lists them where they were before their tick, computed from the overlay without those ticks. Each tick has its own token, so tick, untick and tick again stays the full 1.5 s. The count drops at the click.
- *The checkbox is a `Button` with an image*, not a `Toggle`: a custom toggle style may lose what VoiceOver says of a toggle, and the button's label says what a click does, in the English of To Do's own menu for the same action. It is a VoiceOver element of its own; the title, the details and the star stay one element after it.
- *Only the status is sent*, not `completedDateTime` (decision 33); untick is `notStarted`, the status of a task never started. Graph's answer, the whole task, is not read: the refresh reads the task as My Day has it.
- *`writeSucceeded()` is no longer public*: the engine calls it itself after each success.

**Considered and rejected.**

- *Dropping an answered operation at the first snapshot after the answer*, or when the snapshot's `fetchedAt` is later: a refresh sent before the write can answer after it.
- *Keeping an answered operation until a snapshot agrees with it*: if the phone changed the task back, the Mac would show the stale value for good.
- *Forcing a sweep after a write on a task due today*: a request per list for one tick, and the minute between two sweeps would block it anyway.
- *Taking the sweep's filter off `status ne 'completed'`*, so that ticked tasks due today stay in "Completed" all day: it changes what the panel mirrors, and what the official apps do with them is not known.
- *A pending mark on the row*: the plan shows none; step 4.5 decides with the errors.

**Open points.**

- Step 4.3: `TaskWriter` gets the creation, and the engine `MyDayService.setMyDay`; the `preconditionFailure` for `.create` and `.addToMyDay` in `SyncEngine.send(_:)` goes then. A tick on a created task waits for its real ID.
- Step 4.4: `outbox.json` from the store's `sending` and `queued` (not the answered ones); `PendingOperation` needs `Codable`; the 24 h limit.
- Step 4.5: the row's error and "Retry" for a dropped operation; whether a pending row looks different; `Overlay.pendingIDs` counts answered operations too, which are no longer pending.
- G16 and risk 13 stay open: what the phone shows after a recurring task is ticked, then unticked, from the panel was not recorded, nor whether the phone keeps a ticked task due today among My Day's completed ones. The next time the owner ticks a recurring task is the chance to note it.

## 2026-12-05 — Step 4.3, add a task (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `GraphAPI.createTask(title:listID:)` (a `POST` of the title, the answer read as a `TodoTask`) and `defaultListID()`; `TaskWriter.createTask(title:)`, which `GraphAPI` implements by reading the lists, then creating in the default one; `SubstrateAPI.setCommittedDay(_:order:taskID:listID:)` and its body `CommittedDayChange` (`Substrate/SubstrateDTO.swift`), the second and last call of the undocumented surface; `MyDayService.setMyDay(_:order:taskID:listID:)` and `SubstrateMyDayService`'s; `TaskAddress` and `Change.create(localID:title:created:)` (`Sync/PendingOperation.swift`); the overlay shows a created task under the server's ID once Graph has made it; `TodayStore.add(title:)`, `recordCreated(_:as:)`, `topMyDayOrder(on:)`, and `dropSending` drops the changes made to a task never created; `SyncEngine` sends a create in two steps and computes `CommittedOrder`, and takes a `MyDayService`. In the app: `Panel/AddTaskField.swift`, the field under the list while someone is signed in; `EmptyMyDay` gets its second line; `PanelView` shows a task added before the first snapshot; `AppEnvironment` hands the one `SubstrateMyDayService` to the provider and to the engine. Two strings with their French from §3.5: "Add a task" ("Ajouter une tâche") and "Add your first task below." ("Ajoutez votre première tâche ci-dessous."). Tests: 4 in `GraphAPITests`, 5 in `SubstrateAPITests`, 7 in `TodayStoreTests`, 1 in `OverlayTests`, 12 in `SyncEngineTests`; `FakeTaskWriter` creates, `FakeMyDayService` records its writes; 310 tests in all.

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged), with no compiler warnings; a second `make build` leaves the catalog as written; the whole package suite 30 times in a row. Twenty-four bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: the temporary ID kept after the creation; the created task without its list; the title not trimmed; a blank title added; the changes queued on a new task not sent to the server's ID; those of a task never created kept; the top of My Day read from another day's snapshot; the top without the completed tasks; no hour above the top; the last order written forgotten; the last order of another day used (missed at first: a test now adds a task on each side of midnight); a 404 to the create taken for a deletion; a retry that creates again; the store not told of the creation; no stop check between the two steps; the day of the add rather than of sending; no order sent; no `PostponedDay`; a removal without `CommittedDay: null`; the order with fractions of seconds; list and task swapped in the path; a create sent as `PATCH`; the first list taken for the default one; the created task's list lost. The Debug app launched with the owner's account signed in and stayed up. No task was created by the agent: writes are the owner's hand checks.

The owner checked by hand, comparing with To Do on the web, and reported that everything works: a task added with Return shows in the panel at once and on the web at once; several added in a row all went through; ticked right after, they were ticked on the web at once; a blank title does nothing; an empty My Day shows "Add your first task below.". The app's log of those two hours holds no error line (no write, no refresh failed), and the app ran the whole time without a restart. Asked what the keyboard does, the owner saw that the panel opens with the cursor in the add field, and that Esc there closes the panel (`PLAN.md` M15). The one `PATCH` with the day and the order is thus accepted (`PLAN.md` S7).

**Where reality differed from the plan** (`PLAN.md` §3.1, §4.2, §4.6, steps 4.3 and 6.2 corrected; S7 and M15 completed with the hand checks):

- *A create is one operation in two steps, not a create followed by an `addToMyDay`.* Between Graph's `POST` and Substrate's `PATCH`, the task exists in the default list and in no snapshot: an `addToMyDay` of its own would show nothing (the overlay applies it only to a task shown), and a create already answered would leave the screen at the next refresh, before the `PATCH` has worked. The create keeps the task Graph made (`created`), stays on screen until a refresh started after the `PATCH`, and a retry sends the `PATCH` only. `addToMyDay` stays a change the engine can send, which nothing queues in V1.
- *The row switches to the server's ID as soon as Graph answers* (the open point of step 4.1): the changes queued on the temporary ID (a tick) are retargeted then, so that they go to the server's task, and the snapshot that later brings the task takes the row over with the same ID.
- *"In Mode B, create with `dueDateTime` = today"* was written for the gate's Mode B, which was not taken. The fallback of step 6.2 shows due dates at run time, and creating with a due date belongs there; step 6.2 now says so.

**Choices.**

- *`CommittedOrder` is an hour above the largest order of the snapshot of the day of sending, completed tasks included, or above the last order the engine wrote that day*, or an hour from now when there is none (decision 27). The snapshot is not enough: two quick adds would get the same order, since the refresh that brings the first comes 1.5 s after it. The completed tasks count because a new task must go above every open one whatever their past; a snapshot of another day counts for nothing, nor does yesterday's last order.
- *The day and the order are computed when the `PATCH` is sent*, as the plan says ("today at send time"): an add made at 23:59 and sent at 00:01 goes to the new day, and an add sent hours late goes above what the phone added meanwhile.
- *The default list is read from Graph's lists at each create*: two Graph requests for an action of a few times a day, no cache to go stale. The provider keeps lists, but behind `TodayProvider`; step 6.3, which lets the person choose the list, reads them for the settings anyway.
- *A 404 to the `POST` is a refusal, a 404 to the `PATCH` a deletion* (`PendingOperation.changesExistingTask`). The first means Graph has no such list and nothing was created; dropping it quietly as "deleted elsewhere" would lose the person's task without a word. The second is a task deleted on another device in the seconds between the two steps.
- *A create refused before Graph made the task takes the changes queued on it along*; refused at its second step, the task exists in the default list, and a tick made on it still goes there. Until step 4.5, a task My Day refuses for good leaves the panel like any refused write, with a log line; step 4.5 keeps it with "Not in My Day".
- *A stop between the two steps* (a sign-out) leaves the create in the store with its server ID: the next start sends the `PATCH` only. A sign-out that works forgets it with the rest.
- *The `PATCH` body is encoded by hand* (`CommittedDayChange`), because the nulls must be written (`PostponedDay: null`, and `CommittedDay: null` to remove), and Swift's synthesized encoding leaves a `nil` out. The order is written as the feed returns it, UTC to the second.
- *The title is trimmed of spaces and line breaks at both ends*; nothing left, nothing added, and the field keeps its text. `add(title:)` returns whether it added, so that the field clears only then.
- *The add field's plus is drawn over an invisible copy of the checkbox's circle*, so that it takes the checkbox's width and the typed text lines up with the titles above, at any text size.
- *A task added before the first snapshot shows at once*, alone, instead of the spinner.
- *The answers of both writes are not read* beyond the new task's ID: the refresh 1.5 s later reads My Day as the server has it.

**Considered and rejected.**

- *Two operations, `create` then `addToMyDay`*: see the departure above.
- *Caching the default list's ID in an actor around `GraphAPI`*: a cache that can go stale, to save one request a few times a day.
- *Computing the order when the task is typed*, stored in the operation: an add sent late would go below what the phone added meanwhile.
- *Using `snapshot.lists` for the default list*: it holds only the lists of the tasks shown.
- *A Graph alias for the default list in the path*: none is documented for To Do, and the agent does not try Microsoft's API by hand.

**Open points.**

- Step 4.4: a timeout on the `POST` is the ambiguous case of §4.6; today it is retried and may create the task twice. `PendingOperation` with `created` needs `Codable` for `outbox.json`. A stop during the `POST` (cancelled request) is retried as well.
- Step 4.5: "Not in My Day" for a create whose second step was refused, instead of dropping the row.
- Step 6.1: the panel opens with the keyboard in the add field, where §3.1 wants it on the first task; Esc from the field already closes the panel.
- Step 6.2: in the fallback, create with today as due date instead of the `PATCH`.
- Step 6.3: the list of new tasks becomes a setting; `TaskWriter.createTask` then takes it, and the overlay's row can name it.

## 2026-12-05 — The Mac app and My Day changes made on the web (Claude Code, Claude Opus 5.5)

After the checks of step 4.3, the owner told what the official Mac app does, which completes `PLAN.md` S12. Tasks added to My Day on the web still do not reach My Day in the Mac app. A task added to My Day on the phone showed there within about 2 s, and left it as fast when the phone took it out of My Day. One try each way. So the Mac app is not stale for every change: what it misses, in what was seen, is a change of My Day made on the web. Why is not known: the web and the phone may write My Day differently; finding out would mean reading the web app's requests, which nothing in this project needs. It changes no decision: the panel reads the server, and checks keep comparing with the phone or the web (`CLAUDE.md`). Whether the Mac app shows a task the panel adds was not looked at.

## 2026-12-05 — Tasks added from the panel reach the Mac app (Claude Code, Claude Opus 5.5)

Corrects the last sentence of the entry above, which said that nobody had looked whether the Mac app shows a task the panel adds. The owner has: every task added from the panel shows correctly in My Day in the Mac app. What the Mac app misses, in all that was seen, is an existing task put into My Day on the web; tasks created in My Day, on the web or from the panel, reach it, and so did the change made on the phone (`PLAN.md` S12).

## 2026-12-05 — Step 4.4, outbox (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Sync/Outbox.swift` (`outbox.json`: load, save, delete; no file when nothing waits); `Codable` on `PendingOperation`, its `Change` and `TaskAddress`, and `PendingOperation.maybeCreatedSince`; `TodayStore` reads the outbox at launch, saves it at each change of the operations not answered yet, deletes it in `forget()`, and gains `recordCreateAttempt(_:at:)`, `expireSending(_:)`, `hasExpiredChanges` and `acknowledgeExpiredChanges()`; `SyncEngine` gives up an operation 24 hours old when its turn comes, and sends the first step of a create so that a lost answer never makes two tasks (`createTask(of:title:)`); `TaskWriter.findTask(title:createdSince:)`, which `GraphAPI` implements with the new `openTasks(listID:)`; `RetryPolicy.mayHaveBeenApplied(_:)`. In the app: `AppEnvironment` gives the store its outbox, in the folder of `snapshot.json`; `Panel/ExpiredChangesNotice.swift`, which `PanelView` shows above the tasks until the panel closes. One string with its French, from §3.5: "A change older than 24 hours could not be sent". Tests: `OutboxTests.swift` (4 tests, 7 cases), 4 in `TodayStoreTests` (and one more expectation in an old one), 8 in `SyncEngineTests`, 3 in `GraphAPITests`, 1 in `RetryPolicyTests` (25 cases); 330 tests in all. A harness of the engine tests can stand for the next launch (`relaunching:`: the same folder, the same Graph). `FakeTaskWriter` keeps the tasks its creates made, finds them by title, can carry a call out and then fail (`appliedThenFail`, a lost answer), and a held call now ends with any answer.

The rows of the §4.6 table and their tests: done (`tickSent`, `addSent`); no network, 429, 5xx, timeout (`offlineThenBack`, `offlineThenRefresh`, `writeBackoff`, `addToMyDayRetried`, `createRetried`); a create whose answer was lost (`lostAnswerFound`, `lostAnswerAbsent`, `lookupFails`, `quitDuringCreate`, `addOfflineThenQuit`); 401 (`writeNeedsSignIn`); 404 (`deletedTask`, `createdThenDeleted`); another 4xx (`refusedWrite`, `createRefused`, `addToMyDayRefused`); older than 24 h (`olderThanADay`, `failingForADay`). The restart: `outboxAcrossQuit`.

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged), with no compiler warnings (clean build of a scratch copy of the package, tests included); a second `make build` leaves the catalog as written; the whole package suite 30 times in a row without a failure. Twenty-eight bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: an empty outbox written instead of deleted; a corrupt outbox kept; the outbox not read at launch; a tick not saved; an add not saved; answered operations kept in the file; the operation being sent left out of it; `forget()` keeping the file (missed at first: the planted bug saved the queue, already empty, which deletes the file; planted again as no deletion at all); a created task keeping its mark; the mark not saved; a tick marked; the expiry not told; `forget()` keeping the notice; an expired create keeping the changes made to its task; exactly 24 hours not too old; no expiry; no minute of margin; never searching; the mark written after the request; the mark never cleared; the mark moved to a later request; a 5xx, a lost connection, a token refusal each classified the wrong way; the creation date ignored; a task without date matching; no filter on the status; the default list not read. The Debug app, relaunched on the new build with the owner's account signed in, stays up and has logged no error. No task was ticked or created by the agent: writes are the owner's hand checks.

The owner checked by hand, comparing with the web and the phone. The step's check: with the Wi-Fi off, a task added in the panel, the app quit, the Wi-Fi back on and the app launched again: the task reached My Day once, not twice. Its variant with a tick: the Wi-Fi off, a task ticked, the app quit and launched again still offline: the tick was still shown, and once the Wi-Fi was back it reached the web and the phone without a touch, after "a few seconds". The log shows the second launch: the tick read back from the outbox failed four times for lack of a network (`URLError` -1009) between 17:38:26 and 17:38:48, 2, 5 and 15 s apart as the backoff says, then no error line: it went once the network was back. The few seconds are the Wi-Fi coming back (macOS reports the network only once it is usable), then the web or the phone reading the change; the write itself is not logged on success, so the log cannot split them. The notice of the 24 h limit was not seen on screen: only the tests cover it.

**Where reality differed from the plan** (`PLAN.md` §3.1, §4.2, §4.3, §4.6, §8 and step 4.4 corrected):

- *The outbox belongs to `TodayStore`, not to `SyncEngine`.* §4.2 drew it under the engine. The store holds the operations (step 4.2) and owns `snapshot.json` (step 3.5); one owner on one actor writes them in order, as the entry of step 4.2 foresaw.
- *"Timeout after the request was sent" is wider than a timeout.* A `POST` may have made its task after a lost connection, a 5xx (a gateway that gave up), a 2xx whose body could not be read, a request cancelled by a stop, and, with no error at all, a quit while the request was out. Hence a mark written before the request leaves, rather than a reaction to one error.
- *The notice of the 24 h row had no step.* The table asks for "a visible notice", the string was in §3.5, and neither step 4.4 nor step 4.5 listed a view. It is done here, with the limit it reports.

**Choices.**

- *The moment of the `POST` is written in the outbox before the request leaves* (`maybeCreatedSince`), so that a quit during the request is covered, which no error reports. A failure that proves nothing was sent clears it, so that a create made offline needs no search later: the case of the step's hand check.
- *What rules a lost answer out* (`RetryPolicy.mayHaveBeenApplied`): an HTTP status below 500 (the API answered: a 4xx, 408, 429); no connection or no server found (six `URLError` codes); a token refused, or a host the token may not go to (nothing sent). Everything else is "maybe": a wrong "maybe" costs one read of the default list, a wrong "no" makes a second task.
- *The search reads every open task of the default list and compares here*, with Graph's filter on the status, the one M0 checked (G10, `graph_tasks_open.json`). A filter on the title or on `createdDateTime` was not tried against Graph, and the agent does not try Microsoft's API by hand (entry of step 4.3).
- *A task matches on its exact title and a creation date no earlier than a minute before the `POST`.* The minute covers a Mac clock a little ahead of Microsoft's. Counting from the request rather than from the moment of typing keeps a task added on the phone while the Mac was offline from being taken for this one. A task without a creation date never matches; of several, the first one Graph lists is taken.
- *Every search starts at the first request that may have made the task.* A search that finds nothing shows that the earlier requests made nothing, but the next `POST` may lose its answer too, and the older mark covers it.
- *24 hours count from the moment the person acted, checked when the operation's turn comes*, not at launch: an operation waiting for the network is given up at its next try (every 5 minutes by then). Exactly 24 hours is too old. A create given up after Graph made the task leaves it in the default list, out of My Day, like a refused second step (step 4.3); one given up before takes the changes made to its task along.
- *The notice stays until the panel closes*, so it needs neither a button nor a second string: one given up while the panel is closed shows at the next opening. It is not kept across a quit.
- *The outbox is written at each change of what it holds*, on the main actor, synchronously, like the snapshot. Not when the engine takes an operation or puts one back: the file keeps the one being sent first, then the queue, and that order does not change.
- *A file that cannot be decoded is deleted*, as `snapshot.json` is, with a log line that says changes were lost: the app can do nothing with it, and the next save would replace it anyway. No version number, as for the snapshot: a later change to `PendingOperation`'s shape loses the queue of that launch.
- *Changes not sent are dropped at sign-out, file included* (the open point of step 2.4, settled in memory by step 4.2): they belong to the account that left, and the file holds titles.
- *The French writes "24 h" with a no-break space*, as the system formatters write a number and its unit (P7).

**Considered and rejected.**

- *Marking a create only when it fails, and treating the operation being sent at a quit as maybe sent*: two paths for one fact, and the file would have to say which operation was being sent.
- *A marker made by the app on the task* (an ID in Graph's `linkedResources`) to recognise it for sure: it shows in To Do's task details, and it still needs a search.
- *A Graph filter on the title or on the creation date*: not checked against the server (above).
- *A close button on the notice*: a second string and a click, for a notice that should be rare.
- *Keeping answered operations in the file*: confirmed changes, which the first refresh after launch brings.
- *Asking the owner to lose an answer on purpose*: it needs a request cut while it is out (Network Link Conditioner, not installed); the tests cover it, the quit included.

**Open points.**

- A `POST` that the server carries out only after the app's search (a request held up in the network) is not caught (`PLAN.md` risk 7).
- The container's folder cannot be listed from the terminal (journal of step 3.5), so the hand check rests on what the panel and the phone show, not on the file.
- Step 4.5: the row's error and "Retry", "Not in My Day"; whether a pending row looks different.
- Step 6.6: "30 ticks in 30 seconds" now writes the outbox at each tick and each answer, well under a millisecond each.

## 2026-12-05 — Step 4.5, errors on screen (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `TodayStore` keeps the changes Microsoft refused for good (`refused`), says why for a row (`failure(of:)`, a `ChangeFailure`: `notSaved` or `notInMyDay`), sends one again (`retry(_:)`), and says whether a row can be ticked (`canChangeCompletion(of:)`); the engine's `dropSending` becomes `refuseSending`, and the 24 h expiry has its own path that leaves no row error; `AccountStore.signIn(using:)` also works while signed in, for the sign-in Microsoft asks for again. In the app: `TaskRow` shows "⚠ Could not save · Retry" or "⚠ Not in My Day · Retry" under the task, outside the element VoiceOver reads as one, and greys the checkbox of a new task Graph refused; `CompletedSection` and `PanelView` pass them on; `SyncIndicator`'s "Sign-in required" is a button that opens the settings, with a tooltip; `AccountRows` shows "Sign-in required" in red with Sign In… above Sign Out while Microsoft asks for it, and the settings window gets the `TodayStore` to know it. Four strings with their French: "Could not save", "Not in My Day" and "Retry" from §3.5, and the tooltip "Open the settings to sign in again" ("Ouvrir les réglages pour vous reconnecter"), now in §3.5; the comment of "Sign-in required" now says that the settings use it too. Tests: 4 new in `TodayStoreTests` and 2 rewritten, 3 rewritten in `SyncEngineTests` (each now retries too), 3 new in `AccountStoreTests`; 337 tests in all.

Verified: `make build`, `make test`, `make check`, with no compiler warnings (clean build of a scratch copy of the package, tests included); a second `make build` leaves the catalog as written. Nineteen bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: "not in My Day" reported as "not saved"; a new task Graph refused that can be ticked; a tick on it queued; a new tick that keeps the old refusal; refused creates not shown; refused ticks still applied; a retry dated from the first try; a retry that does not wake the engine; a retry that keeps the refusal; a retry not saved; refusals kept the next day; refusals kept at sign-out; an expired change shown as refused; a refusal not recorded; a failed sign-in again that signs out; another account that keeps the data; the same account that loses it; an account without name that keeps it; no sign-in while signed in. The rows were drawn off-screen (a scratch package compiling copies of `TaskRow` and `SyncIndicator` against `TodoCore`, with the built app's string tables, deleted afterwards), in English and French, light and dark: the error line sits under the title, red or orange, "Retry" in the link colour, the refused new task's checkbox greyed. The Debug app relaunched on the new build stays up.

The owner checked by hand, and everything worked. The app's access was removed at account.microsoft.com, then the app quit and launched again: the indicator turned red at once (log: `refresh refused, sign-in required: reauthenticationRequired` one second after the launch). The owner went further than the check: a new task added in the panel, then ticked, both stayed on screen while each try was refused (`write refused, sign-in required`, twice: the tick, a new change, tried the create again). In the settings, opened from the red indicator, the account said "Reconnexion requise" with Se connecter…; after the sign-in, the indicator turned green and the task reached the phone, ticked. The log shows the account check failing before the sign-in and working after it (`graph lists ok`, `substrate token ok`); the writes themselves are logged on failure only. Whether Microsoft refuses an access token already held as soon as the app is revoked was not tried: the check relaunched the app first.

**Seen on the way.** The copy of the app that ran before the check logged "watchdog: no refresh has worked for ten minutes" seven times between 19:38 and 21:13, each at the very second of a "DarkWake" in `pmset -g log`: the Mac was asleep, and woke for a few seconds now and then. The watchdog waits on a clock that counts sleep, so at each of those wakes its ten minutes had passed, before a refresh could work. Nobody sees the panel then, and a real wake refreshes at once; it is for step 6.6 ("Sleep overnight"), which may want the watchdog not to count sleep, or not to log at dark wakes.

**Where reality differed from the plan** (`PLAN.md` §3.1, §3.3, §3.5, §4.3, §4.6 and step 4.5 corrected):

- *The check needs a sign-in that keeps the queue.* "Sign in again → it goes through": signed in, the settings offered only Sign Out, which drops the changes not sent (step 4.2), the tick included. The settings now offer Sign In… while Microsoft asks for it, and `AccountStore` signs in again without forgetting, if the account is the same.
- *"Sign-in required" stays the engine's state*, not a state of `AccountStore` as the entries of steps 2.4 and 3.6 foresaw: the engine is the one that learns it, from any request, and it clears it at the first one that works. The settings read it from `TodayStore.status`, as the panel does; one source, no copy to keep in step.
- *A refused new task stays on screen.* §4.6 says "drop, roll back the row": for a new task Graph refused, rolling back would remove the row, and its error with it, and the typed title would be lost. Its row stays with "Could not save" and "Retry", and cannot be ticked, since no task exists to tick.
- *More files than the plan listed*: the completed section, the panel, the settings and their scene, `AccountStore` and the engine.

**Choices.**

- *A refusal lasts until "Retry", a new tick or untick of the task, the next day, or a sign-out*, in memory only. Until the panel closes, as the 24 h notice does, was considered: a refusal that arrives just before the panel closes would never be seen, and these rows have an action. Kept for a whole day, one that keeps failing stays until midnight, which is rare enough.
- *"Retry" queues the same change again as a new one, made now*: its 24 hours start again, and it goes behind what waits. On a new task My Day refused, it sends the `PATCH` only, since `create` keeps the task Graph made (step 4.3).
- *"Not in My Day" has a "Retry" too*: the plan calls it a flag, but one click to ask My Day again beats going to the phone.
- *A tick on a "Not in My Day" row is allowed and keeps the row*: the task exists in the default list. A tick or untick replaces only an earlier refused tick or untick, never the refusal of the create.
- *The same account is the same username as before*, so that the tasks and the queue stay: a username can change over time (`IDTokenClaims`), and the app keeps nothing else to compare. Another username, or none remembered, forgets them after the new token is stored, so that no change made for one account reaches another; a changed username costs the queue, a rare loss. The state is `signingIn` while Microsoft's page is open, so the engine stops and starts again after: the start sends what waits and refreshes at once. A failed or abandoned attempt puts back the state it had.
- *A change waiting to be sent looks like any other* (the open point of steps 4.2 to 4.4): most writes are answered in well under a second, and a look of their own would flash; offline or waiting for a sign-in, the indicator says why. `Overlay.pendingIDs` stays unused.
- *Red for "Could not save", orange for "Not in My Day"*: the second is half done (the task exists). The error line is outside the element VoiceOver reads as one, so that "Retry" stays a button it can press.
- *The indicator's button keeps the look of the other states* (plain style), with a tooltip and a VoiceOver hint saying what a click does.

**Considered and rejected.**

- *A state `signInRequired` in `AccountStore`*: a second copy of what the engine knows, to keep in step from the engine.
- *A dismiss button on the error line*: one more string, for a rare line that goes by itself at midnight.
- *Keeping refusals across a quit*, in the outbox: it holds what waits to be sent; a refusal waits for the person.
- *Comparing accounts by the ID token's `oid`*: one more claim to decode and to remember, for the case of a person signing in again as someone else.

**Open points.**

- Whether Microsoft refuses the access token the app already holds as soon as the app is revoked is not known: if not, the indicator turns red only when that token expires (an hour at most) or at the next launch, which mints a new one. The hand check relaunches the app after revoking.
- Step 6.6: "Refresh token revoked" in the resilience matrix is this step's check; the watchdog during sleep (above).

## 2026-12-05 — Step 5.1, shortcut and recorder (Claude Code, Claude Opus 5.5)

**Done.** `TodoMenuBar/QuickAdd/ShortcutNames.swift` (the name `quickAdd`, ⌃⌥T by default); `KeyboardShortcuts.Recorder` in the Shortcut section of `SettingsView`, in place of the text of step 1.4; in `AppEnvironment`, a handler that writes a debug line, `quick-add shortcut pressed` (category `QuickAdd`), which step 5.2 replaces with the panel. The owner added the package (§5B B11): KeyboardShortcuts 3.1.0, "Up to Next Major", pinned at commit `772133d` in `Package.resolved`, which is committed. No change to `TodoCore` (337 tests) and no new string in the catalog.

Before the manual step, the owner asked whether the package can be trusted, why it comes from GitHub and why Apple has nothing native. The answer: a well-known author whose App Store apps use it, MIT licence; Swift Package Manager has no central registry, a package is a git repository; Apple's only API for a global shortcut without a permission is Carbon's `RegisterEventHotKey`, which the library wraps, and it has no recorder, the expensive part (decision 11). Shown the plan's alternative (the Carbon wrapper with a fixed ⌃⌥T, the recorder in V2), the owner kept the library.

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged, no provisioning profile), with no compiler warning; the build that followed left the catalog as it was. The built app holds `KeyboardShortcuts_KeyboardShortcuts.bundle`, with 17 localizations, `fr` included. Before the owner touched the project, the library was built in a scratch package (deleted afterwards), so that the plan's Carbon fallback was ruled out first; its sources were searched for network or permission code (`URLSession`, event taps, `AXIsProcessTrusted`, global monitors): none, the hot keys go through `RegisterEventHotKey`.

The owner checked by hand: the settings showed ⌃⌥T; pressed in Safari, it wrote the log line; changed to ⌃⌥Y in the recorder, pressed in Safari, the line again; after a quit and a relaunch, ⌃⌥Y was still there; cleared with ✕, then a relaunch: the field stayed empty, without coming back to ⌃⌥T. No permission dialog: the log of `tccd`, the privacy daemon, holds no line naming the app over the half hour of the check.

**Where reality differed from the plan** (`PLAN.md` M9, P22, §4.1, §5B B11 and step 5.1 corrected):

- *In 3.x the default is `initial:`*; `default:` still compiles, with a deprecation warning. The new name says what it does: the shortcut is written to `UserDefaults` only when nothing is stored, so a cleared shortcut stays cleared, as the check showed.
- *The app target has `MemberImportVisibility` on* (P22): `.control` and `.option` needed `import AppKit` in a file that imported only the library.
- *One more file than listed*: `AppEnvironment.swift`, for the handler.

**Choices.**

- *A handler that only logs, in this step.* Without one the library registers no hot key: "no permission dialog" would prove nothing, and the shortcut would be seen working only in step 5.2, under the panel. It is set before the client ID check, since the popup exists signed out too (step 5.3), and on key down, as Spotlight opens; step 5.2 keeps or changes that for the panel.
- *The recorder inside the existing `LabeledContent`*, whose `Text` label keeps the translator comment of "Quick add", rather than the library's `Recorder("Quick add", name:)`, whose `LocalizedStringKey` takes no comment (P18).
- *The library's own words* (the recorder's placeholder, its alerts about conflicts) come from its bundle: they cannot go through `Localizable.xcstrings`, and their French exists. An exception to "every user-visible string goes through the catalog", like the system's own controls.

**Considered and rejected.**

- *The plan's Carbon fallback* (about 60 lines, ⌃⌥T fixed, the recorder in V2): only for a library that does not build; the owner chose the library knowing it.
- *`NSEvent.addGlobalMonitorForEvents`*, mentioned in the discussion: it needs a permission and sees the keystroke without being able to keep it from the app in front.

**Open points.**

- The shortcut was left cleared at the end of the check: record one again (⌃⌥T or another) before the check of step 5.2.
- On a system language the app has no translation for (German), the recorder speaks that language while the rest of the app falls back to English: the library picks from its own 17. Harmless.
- Step 5.2: the handler becomes the panel's toggle.

## 2026-12-05 — Step 5.2, floating panel (Claude Code, Claude Opus 5.5)

**Done.** `TodoMenuBar/QuickAdd/QuickAddPanel.swift` (the `NSPanel`: borderless, non-activating, clear, level `.floating`, on every Space and over full-screen apps; Esc calls `onCancel`), `QuickAddView.swift` (`QuickAddModel`, `@Observable`, holds the field's text and a count of focus requests; the view: a check mark and the field "New task for today…", under it "↩ Add to My Day" and "esc Cancel", in one Liquid Glass shape 560 pt wide), `QuickAddController.swift` (shows the popup centred on the screen under the mouse, gives it the keyboard once the modifier keys are up, closes it on Esc, on the shortcut, and when the panel loses the keyboard). `AppEnvironment` holds the controller, and the shortcut toggles it instead of writing step 5.1's log line. Three strings with their French from §3.5. Return does nothing yet (step 5.3): the field ends editing and selects its text, AppKit's default for a field without an action. No change to `TodoCore` (337 tests).

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged), with no compiler warning; a second build left the catalog as written. A harness in the session's scratch folder (copies of the three files compiled with the app target's settings, P22; deleted afterwards) did the rest. Run as a bare executable from a terminal, it became the active app, unlike the real one; with the screen locked, no window became key. Built into an agent app bundle and launched in the background (`open -g`), then with the SwiftUI life cycle and a `MenuBarExtra`, it showed that: the panel takes the keyboard while Ghostty stays the frontmost app; typed keys reach the field; Esc closes; the shortcut toggles; the field starts empty. It also reproduced the focus bug below, and checked its fix over twelve openings closed four ways (Esc, a click in another window, Return then Esc, the shortcut).

The owner checked by hand, three builds in a row. The first: from Safari and from Ghostty the menu bar kept their names; the shortcut opened and closed; Esc and a click elsewhere closed; but Ghostty stayed in its ⌃⌥ selection mode after the popup, and the cursor was not in the field. The second fixed Ghostty; the cursor came at the first openings only. With the third, many times, from full-screen apps and from other Spaces, closed by the shortcut, Esc and a click elsewhere: the cursor in the field at every opening, Ghostty fine, light and dark right, accents typed with the press-and-hold menu (the owner's keyboard is QWERTY), ⌘V pastes.

**Where reality differed from the plan** (`PLAN.md` M19, §3.2, §4.1, steps 5.2 and 5.3 corrected):

- *Not `makeKeyAndOrderFront` at once.* The panel took the keyboard while ⌃ and ⌥ were still down, so their release went to it: Ghostty, which had seen them go down, believed them held after the popup closed. The panel now shows at once (`orderFrontRegardless`) and becomes key once the modifiers are up, a second at most.
- *The cursor reached the field at the first opening only.* The first version made a new `NSHostingView` at each opening and set the focus in `onAppear`; from the second opening on, the window itself was first responder. Ending the editing at closing (`makeFirstResponder(nil)`) and `.defaultFocus` changed nothing. One hosting view for the app's life, emptied at each opening, with the focus asked for once the panel is key (`QuickAddModel.focusRequests`), gets it every time. The model is also where step 5.3 puts "Added" and the signed-out state.
- *The view is made at the first opening.* Made in the controller's `init`, it stopped the app at launch ("precondition failure: setting value during update", seen in the harness): `AppEnvironment` is built as the `App`'s `@State` initial value, while SwiftUI builds the scenes.
- *The hints are inside the glass*, under the field: the mockup drew them below it, where they would sit straight over another app's content.
- *More files than listed*: `AppEnvironment.swift` and the catalog.

**Choices.**

- *Collection behaviour `[.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary]`*: the plan's two, plus the one the macOS 13 SDK recommends "for floating windows and system overlays", to join the Space of an app in full screen. The owner's full-screen check passed; it was not tried without the third.
- *The modifiers are polled* (`NSEvent.modifierFlags`, every 10 ms, a second at most), since watching key events in another app needs a permission. The popup still appears on key down, as Spotlight does; only the keyboard waits, usually a tenth of a second.
- *Liquid Glass* (`glassEffect`), Spotlight's look on macOS 26 and later, rather than a material; the window's shadow is computed from the drawn shape (`invalidateShadow`).
- *Centred on the visible frame* (without the menu bar and the Dock), in whole points.
- *Closing goes through the controller only*: `hidesOnDeactivate` off, the panel ordered out and kept (`isReleasedWhenClosed` off).
- *The shortcut is registered in `AppEnvironment`*, so the controller does not know KeyboardShortcuts; the harness compiled it alone.
- *Three debug lines* ("quick add shown", "closed", "has the keyboard: …, field focused: …"): the system does not keep debug lines, only `log stream` shows them; they settled the focus question without a guess.
- *Return stays inert in this step*, as the controls of step 1.4 were: wiring it is step 5.3.

**Considered and rejected.**

- *Opening on key up*: the modifiers are usually still down when T comes up, so Ghostty would be stuck the same way.
- *A global monitor of `flagsChanged`*: monitoring another app's key events needs the Accessibility permission.
- *Finding the `NSTextField` inside SwiftUI's views and making it first responder*: it relies on how SwiftUI builds a text field; the focus request does the same with SwiftUI's own API.

**Open points.**

- Step 5.3: a pasted text keeps its line breaks in the field (the owner pasted ten lines: the field scrolled sideways, not up and down), and `TodayStore.add` trims only the ends of a title. Now in the plan's step 5.3, for both fields.
- ⌘V works through this app's own Edit menu, so ⌘Q pressed while the popup has the keyboard would quit this app, not the one in front. Not tried.
- Centring on the screen under the mouse was not checked with a second screen.

## 2026-12-05 — Step 5.3, wire the quick-add popup (Claude Code, Claude Opus 5.5)

**Done.** Return in the popup calls `TodayStore.add(title:)`, as the panel's field does; "Added" takes the field's place for 300 ms, its check mark turned green with a bounce, then the popup closes. Signed out, "Sign in from Settings" takes the field's place; without a client ID, the panel's "No client ID configured. See the README." (`NotConfiguredText`). `QuickAddModel` says which (`content`), reading `AccountStore`, so the popup follows a sign-in or a sign-out without being reopened; `QuickAddController` takes the stores, adds, and closes after "Added"; `QuickAddPanel` turns Esc into `cancelOperation(_:)` when no field has the keyboard; `AppEnvironment` builds the controller once the stores exist. In `TodoCore`, `TodayStore.add` makes the title one line (`taskTitle(from:)`), for both fields. Two strings with their French from §3.5: "Added" ("Ajouté"), "Sign in from Settings" ("Connectez-vous dans les réglages"). One parameterized test with seven cases in `TodayStoreTests`; 338 tests in all.

Verified: `make build` (no compiler warning; the build after the French left the catalog as written), `make test`, `make check`, `make check-signing` (entitlements unchanged, no profile). The new test fails with the old trimming (a scratch copy of the package). A harness in the session's scratch folder (deleted afterwards: the popup's three files and `NotConfiguredText` compiled with the app target's settings, P22, against `TodoCore`, in an agent app bundle launched in the background, keys sent to the panel in-process with `sendEvent`, so no permission and nothing typed into other apps) passed 26 checks, three runs in a row on the final code: the task is queued with its title, the popup stays while "Added" shows, a second Return adds nothing, it closes by itself; the next opening is empty with the cursor in the field, four openings in a row; a blank Return adds nothing and keeps the cursor; a pasted text with line breaks gives one title; Esc during "Added" closes at once; a draft dropped with Esc is gone at the next opening; the shortcut pressed twice during "Added" leaves the popup open; signed out and without a client ID, no field has the keyboard, Return adds nothing, Esc closes. Drawn off-screen in English and French, the popup is 130 pt high in all five states (field, typed, "Added", signed out, not configured), each message on one line. One earlier run lost the popup once in the "shortcut twice" check, and fourteen runs after it did not: most likely the panel lost the keyboard to something outside the harness.

The owner checked by hand, and everything worked. Shortcut, title, Return: "Added" with the green check mark and its bounce, under a second, then the popup closed, and the task reached the phone. With Wi-Fi off, the popup closed the same way; once Wi-Fi was back, the task reached the phone within 2 or 3 seconds without the panel being opened (the network's return wakes the engine, `SystemTriggers`). A title typed then dropped with Esc was gone at the next opening. The signed-out popup was not checked by hand (open points).

**Where reality differed from the plan** (`PLAN.md` M19, M20, §3.2 and step 5.3 corrected):

- *Without a field, Esc did nothing.* Signed out, the panel itself is first responder, and `NSWindow` only beeps at a key nobody takes (tried in a scratch program before writing the code). The panel's `keyDown(with:)` now asks the system's key bindings (`interpretKeyEvents`), which turn Esc and ⌘. into `cancelOperation(_:)`.
- *A title dropped with Esc came back.* The harness typed "draft", pressed Esc, and found "draft" in the field at the next opening, though `title` had been emptied at closing: a SwiftUI field being edited keeps its text when its binding changes while its window is ordered out. Closing now ends the editing first (`makeFirstResponder(nil)`); the focus request of step 5.2 still puts the cursor back at each opening.
- *Captures inside the glass miss colours* (M20): the green and grey check marks, and any text colour, cannot be checked off-screen. On a plain background they are right; on screen is the owner's check.
- *More files than listed*: the panel, `AppEnvironment`, the catalog, the comment of `AddTaskField`, and `TodayStore` with its test.

**Choices.**

- *The field stays in the layout, hidden, while a message takes its place* (`opacity` 0, disabled while signed out). The row, so the window, keeps its height in every state, and during "Added" the field keeps the keyboard, so the next opening is the path step 5.2 checked. Messages are one line and shrink rather than wrap.
- *The popup is emptied at closing*, after the editing ends, while it is off screen: emptied at opening, as step 5.2 did, it also passed the harness, but the reset then happens as the window comes on screen, and the last title or "Added" could show for a frame.
- *Signed out means not `.signedIn`*, a sign-in under way included: the same rule as the panel's field.
- *No client ID gets its own sentence*, the panel's, rather than "Sign in from Settings": the settings would then offer no way to sign in.
- *The line-break rule is in `TodoCore`*, in `TodayStore.add`, so it holds for both fields and is tested: each line break, with the spaces and tabs around it, becomes one space; blank lines go; spaces inside a line stay as typed.
- *A blank Return does nothing* and keeps the cursor, as in the panel. A second Return during "Added" adds nothing.
- *The check mark is green and bounces during "Added"* (`symbolEffect(.bounce)`): the "✓" of "Added ✓" in §3.2, without a second symbol. It is grey while signed out. The hints stay during "Added", so the row under the field does not move; signed out, only "esc Cancel" remains.

**Considered and rejected.**

- *Removing the field while a message shows* (`if`/`else`): the window would change size between states, and each sign-in or "Added" would give a new field whose focus step 5.2 never checked.
- *Matching Esc by key code in `keyDown`*: the key bindings are the system's own answer, and cover ⌘. as well.
- *"Sign in from Settings" as a button that opens the settings*: the plan asks for text, and opening the settings from a non-activating panel's hosting view (`openWindow`, the activation policy) is untried.

**Open points.**

- The colours inside the glass (green check mark, grey "Sign in from Settings") are checked by eye only (M20).
- The signed-out popup was checked in the harness only: by hand it costs a Sign Out, which drops the snapshot and the changes not sent, and a sign-in with the password.
- Still open from step 5.2: ⌘Q while the popup has the keyboard quits this app; a second screen.

## 2026-12-05 — The signed-out popup, the sign-in window, work accounts (Claude Code, Claude Opus 5.5)

**Context.** After step 5.3 the owner signed out to see the popup, then asked about the sign-in window and about publishing for work accounts.

**Seen.** Signed out, the shortcut showed "Connectez-vous dans les réglages" in place of the field, so the open point of step 5.3 is checked by hand. "Se connecter…" then opened a Chrome window (Chrome is the default browser) without the owner's extensions, so without Dashlane, the password manager: `PLAN.md` M21. The plan assumed Safari.

**Decided with the owner.**

- *The sign-in stays ephemeral* (`PLAN.md` §0, §4.3). The agent explained the three usual ways: the system's sign-in window (`ASWebAuthenticationSession`, Apple's way for native apps, which most apps run with the shared session), a tab in the usual browser with a return to the app (Slack, VS Code), and a web page inside the app (ruled out by RFC 8252: the app could read the password). The owner keeps the system window as it is: a sign-in is rare, since the refresh token renews itself at each use. The comment of `Platform/WebAuthentication.swift` no longer speaks of Safari.
- *Personal accounts only*, as `CLAUDE.md` says (`/consumers`). The owner asked whether a published app would leave out people who use To Do with a work address. The code would change in a day (the authority, the registration, the tenant check); the obstacles are elsewhere: their organisation decides which apps may reach the account, often only those of a verified publisher, which needs a company registered with Microsoft; a user usually cannot register an app in the company's directory, which decision 25 asks of everyone; My Day was tested with a personal account only; and the data would go through an undocumented endpoint. Now in `PLAN.md` §9, under "Not planned".

**Considered and rejected.**

- *The shared session*, which would use the Chrome profile and might bring Dashlane (not tried). It adds a macOS alert at each sign-in, and may offer a school account that Chrome holds, which the three other guards would refuse. To try if a sign-in ever becomes frequent: one word in `Platform/WebAuthentication.swift`.
- *A tab in the usual browser*: the app's scheme registered with macOS (a project change), Chrome asking "Open …?", the tab left open, and any app can register the same scheme.
- *Work accounts*, above. For them, the realistic path would be the official fallback of step 6.2 alone, in an app with a verified publisher and downloadable builds (§9, item 12): another product.

## 2026-12-06 — Step 6.1, keyboard navigation (Claude Code, Claude Opus 5.5)

**Done.** The panel's list takes the keyboard: ↑ and ↓ move a selection, Space ticks or unticks the selected task, or opens or closes "Completed" from its title, Tab and Shift-Tab go between the list and the add field, Esc closes the panel. In the app: `PanelView` (the selection, `@FocusState`, `.onKeyPress` on the list's scroll view, `ScrollViewReader`, `PanelRow`, a debug log line when the list gets or loses the keyboard), `TaskRow` (`isSelected`, `selectionHighlight`, the VoiceOver trait "selected"), `CompletedSection` (its title is a row of the selection). In `TodoCore`: `Store/RowSelection.swift`, two pure functions, `move` and `keep`, and 13 tests; 351 tests in all. No new string.

Verified: `make build` (no compiler warning, catalog unchanged), `make test`, `make check`, `make check-signing` (entitlements unchanged). Eight bugs were put in `RowSelection` one at a time, in a scratch copy of the package, and each made a test fail: wrapping at the bottom, at the top; ↑ from nothing giving the first row; the row above preferred to the one below; nothing selected when every row is new; any change resetting the selection; a selection made from nothing; the farthest row above instead of the nearest. A harness in the session's scratch folder (deleted afterwards) compiled copies of the panel's files with the app target's settings (P22) against `TodoCore`, with made-up tasks, in an agent app bundle launched in the background, and sent keys in-process with `sendEvent`: 24 checks, on the final code, of the opening, the arrows, the ends, Space, the row that takes a ticked task's place, the "Completed" title, Tab and Shift-Tab, Return in the field, Esc from the list and from the field, a second opening, twenty tasks that scroll, an empty My Day. Drawn off-screen in light and dark, the highlight leaves the red of an overdue day and the blue of the checkbox readable.

The owner checked by hand, in two rounds. First build: arrows, Space, the "Completed" section, Tab and Shift-Tab all worked; Esc closed the panel from the field but only beeped from the list; and the owner did not want the first task highlighted at opening. Second build: Esc closes from the list too, and nothing is highlighted at opening.

**Where reality differed from the plan** (`PLAN.md` §3.1, §4.1, M6, M15 and step 6.1 corrected):

- *Not `List(selection:)`.* Measured in a scratch program, a `List` has no height of its own (`fittingSize` 0 pt, 32 pt with a header and a footer around it), and the panel is as tall as its rows, the reason step 3.7 gave. The scroll view of step 3.7 stays; it takes the keyboard as a whole (`.focusable()`, no focus ring), and each row draws its highlight.
- *Esc from the list beeped.* The panel's window (`SwiftUI.AppKitPanel`, an `NSPanel`, found by listing SwiftUI's classes at run time) closes when the action `cancelOperation(_:)` reaches it; a text field turns Esc into that action, but a focusable SwiftUI view gets Esc as a plain key, which the window only beeps at. The list now sends the action itself on Esc (`NSApp.sendAction`), from the view that has the keyboard up to the window: the path the field already took. SwiftUI offers no way to close a `MenuBarExtra` from its content; the workarounds found online close the window behind AppKit's back or add a package (MenuBarExtraAccess).
- *The harness missed it.* Its stand-in window, an `NSPanel` of its own, got Esc both as a key and as `cancelOperation(_:)`, and its check only asked whether Esc reached the window "one way or the other". The real panel's window handles only the action. The check now asks for the action and no bare key; a check that accepts either of two paths proves nothing when the real window takes only one.
- *Focus does not start on the first task* (§3.1 said it did). The owner opens the panel with the mouse and mostly clicks, and found a highlight at each opening out of place: nothing is highlighted until an arrow key is pressed, and each opening starts with none. The list still has the keyboard at opening, so the arrows and Esc work at once; with no task, the keyboard stays in the add field, as AppKit puts it (M15).
- *The panel cannot be opened from code even in-process*: `performClick(nil)` on the status item's button, called by the app itself, opens nothing (M6). The harness hosted the panel's view in a window of its own; the opening of the real panel was the owner's check.
- *More files than listed*: `CompletedSection` and `TodoCore`.

**Choices.**

- *The selection logic is in `TodoCore`*, generic over the rows' identifiers, so that it is tested: the panel lists rows that are not tasks.
- *A task has two rows*, one among the open tasks and one among the completed (`PanelRow.open`, `.completed`). A ticked task that moves to "Completed" then leaves the selection on the row that takes its place, so Space ticks the next one, instead of taking the selection down with it. The same rule for any row that leaves: the next one still there, else the nearest above, else the first row (a new day at midnight).
- *The "Completed" title is a row*, and Space opens or closes the section: otherwise the keyboard could not reach a completed task to untick it.
- *The selection stops at both ends*; from nothing, ↓ selects the first row and ↑ the last, as in the Finder.
- *The highlight shows only while the list has the keyboard*: once Tab has put it in the add field, the list keeps the selection without drawing it. A light accent tint inset from the edges, not the system's solid selection colour, on which the red and the blue of a row would be hard to read.
- *Keys with ⌘, ⌥ or ⌃ are left alone*, for shortcuts; Space acts on key down only, so that holding it does not tick and untick in turn; Space with nothing selected does nothing, without a beep.
- *Tab needs no code*: with the system's default keyboard navigation (off on this Mac), Tab stops at text fields and at views that take the keyboard, not at buttons, so the list and the field are the only two stops. With keyboard navigation turned on in System Settings, the buttons would be stops too.
- *A debug log line* when the list gets or loses the keyboard, for the same reason as the panel's opening line: the panel cannot be opened from a script.

**Considered and rejected.**

- *`List(selection:)`*: above.
- *Closing the window by hand* (`NSApp.keyWindow?.close()`), `@Environment(\.dismiss)` (not documented for a `MenuBarExtra`, could only be tried by hand) and MenuBarExtraAccess (a second dependency, `CLAUDE.md`): sending the action the field sends leaves the closing to AppKit, which ends its session as it does for the field.
- *Highlighting the first task at opening*, as §3.1 said: the owner's choice above.
- *Letters typed on the list going to the add field*: offered, not asked for; a letter on the list does nothing.

**Open points.**

- Step 6.5: Return on the selected row opens the search for its title; today Return on the list does nothing.
- Untried: the selection with the system's keyboard navigation on, and with VoiceOver.

## 2026-12-06 — Step 6.2, official fallback (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Today/FallbackPolicy.swift` (three failures of the feed in a row that a retry will not fix switch the session to the official source; the feed is tried again every 30 minutes), `Today/DueDateProvider.swift` (the lists, then every list but the flagged emails, two at a time, for the open tasks due from 2000 to today; the tasks the app ticked stay among the completed ones for the day), `Store/Preferences.swift` (`TodaySource`, kept in `UserDefaults`), `TodaySnapshot.Source.dueDateFallback` and `isMyDay`, `GraphAPI.setDueDay(_:taskID:listID:)` and the same in `TaskWriter`. `SyncEngine` takes the official provider (`official:`) and the chosen source, reads one or both at each refresh, labels each snapshot with its source, reads the official source every 5 minutes while the panel is closed, gets `setSource(_:)`, and, while the panel lists tasks by due date, gives a new task today's due date in place of the My Day step (`makeTodays`). `Overlay` shows such a task due today; `TodayStore.failure(of:)` says "Could not save" when its second step was refused in that mode. In the app: `AppEnvironment` builds the preferences and the `DueDateProvider`, and hands each choice to the engine; the source picker of the settings works; `PanelView` titles "Today" and shows `Panel/MyDayUnavailableBanner.swift`; `EmptyMyDay` says "No tasks for today." in that mode. Three strings with their French: "Today" and the banner's from §3.5, and "No tasks for today." ("Aucune tâche pour aujourd’hui."), now in §3.5. Tests: `FallbackPolicyTests.swift` (9), `DueDateProviderTests.swift` (12), `PreferencesTests.swift` (2), 10 new in `SyncEngineTests` and one rewritten, 1 in `TodayStoreTests`, 1 in `GraphAPITests`, 1 in `OverlayTests`, one more source in a `SnapshotStoreTests` test; 387 tests in all. `FakeTaskWriter` records the due dates, `FakeGraph` holds undated tasks.

Verified: `make build`, `make test`, `make check`, `make check-signing` (entitlements unchanged, no profile), with no compiler warning; a second `make build` leaves the catalog as written; the whole package suite 11 times in a row without a failure. Forty-six bugs were put in one at a time, in a scratch copy of the package, and each made at least one test fail: in the policy, two failures switching, transient failures counting, a transient failure breaking the run, a success keeping the count, the probe a second late, a failed probe trying again at once, no probe; in the provider, undated, future and completed tasks kept, the flagged emails swept, the lower bound a day late, the upper bound a second short, ticked tasks not kept, a write during the read losing, the phone's untick ignored, yesterday's ticks kept, a tick of an unknown task kept, the order of due days, of creation and of ticks reversed, the lists read once; in the engine, no official read at the switch, the feed's refused sign-in asking for a sign-in, or not counting, a failed probe showing nothing, a probe that works keeping the fallback, a new choice keeping the policy, or refreshing nothing, a new session keeping the fallback, the official source polled every minute, the chosen source read as My Day, labelled as the fallback, the fallback labelled as chosen, a new task always put in My Day, the official source not told of writes, the due day in UTC; a new task in the fallback without due day, or due on the snapshot's day; "Not in My Day" in the fallback; the due date written at the start of the day where the Mac is (see below), or with the Mac's zone name; the choice not saved; the official source by default. Two were missed at first, so two tests were added: the store passing no day to the overlay (every test had a snapshot of today; a test now adds over yesterday's after midnight), and the start of a day computed from noon in UTC (the same day in every zone tested; Auckland, UTC+13, then among them; that function went with the fix below). After the fix, the old value, a zone name and the day before were planted again, and caught; so were three bugs of the ticks kept across a quit (below): the saved snapshot ignored, one of My Day taken, its ticks dated now. The Debug app, launched on the new build with the owner's account signed in, logged `refresh ok: 19 tasks from myDay` and no error line; the source was not changed by the agent, which is the owner's check.

The owner checked by hand, comparing with the phone, in three rounds. First build: with "Due today and overdue" chosen, every text of the panel changed ("Aujourd’hui"), and it listed the tasks whose due date has passed, those the phone shows in red; a tick showed completed in the panel and on the phone; after a quit and a relaunch the choice was kept; but every task added in that mode showed "Due today", then "Due yesterday" after the refresh (below, `PLAN.md` G18), and "Completed" lost the task ticked before the quit a second or two after the launch (the decision below). Second build: a task added in that mode stays "Due today", and the phone, whose My Day shows the tasks due today, has it; tasks ticked, then the app quit and launched again, are still under "Completed". Back to "My Day (To Do)", the panel showed My Day again: empty, while the phone and the Mac app showed in My Day's completed tasks the task created due today and ticked. That is not this step's: the due-today sweep of My Day asks Graph for open tasks only, a choice of step 4.2 that a new fact now undoes; the next entry corrects it. The banner was not seen on screen: blocking Substrate makes a network failure, which never counts (step 6.6); the tests cover it.

**Where reality differed from the plan** (`PLAN.md` §3.1, §3.3, §3.5, §4.1, §4.2, §4.4, §4.5, §4.6 and steps 6.2, 6.3 and 6.6 corrected):

- *A consent error is not a structural failure.* §4.4 counts "a consent error" toward the switch, but the token endpoint answers it with `consent_required` or `invalid_grant`, which the app reads as a refused sign-in (`.auth`): the indicator turns red, the timer stops (the open point of step 3.6), and three in a row would take three openings of the panel. When the feed's sign-in is refused, the engine now reads the official source in the same refresh: if Graph answers, only the undocumented API was refused, the tasks by due date show at once, with the banner, and the refusal counts toward the switch; if Graph refuses too, the account needs a sign-in, as before. A consent refused with `invalid_scope` or `unauthorized_client` was already structural.
- *"Consecutive" needed a meaning.* Only a read of the feed that works starts the count again; a failure a retry may fix neither counts nor breaks the run. Otherwise a network that comes and goes would keep a broken feed on screen for good.
- *The refresh that switches reads the official source at once*, and so does a probe that fails: the plan said when to switch, not when the tasks by due date show. Waiting for the next poll would leave the error on screen for a minute, or five.
- *"Created with today as due date" is the create's second step*, a Graph `PATCH` of `dueDateTime` in place of the Substrate one, decided at each try from the snapshot on screen. The likeliest moment for the fallback is when Substrate breaks, and with it the My Day step of a task just added: its "Retry" must then give the date, not ask My Day again. Its row says "Could not save" rather than "Not in My Day" in that mode.
- *The source picker needs a place to keep the choice*, which step 6.3 was to create (`Store/Preferences.swift`). It is made here with the one setting; step 6.3 adds the others.
- *The empty state said "My Day is empty."* under the title "Today". A new string, "No tasks for today.", with the same second line.
- *Step 6.6's row "Substrate host blocked in `/etc/hosts`" will not switch*: a host that cannot be reached is a network failure, which §4.4 never counts. Step 6.6 now says to decide there.
- *More files than listed*, as above.
- *The first due date written came back a day early* (the owner's check, `PLAN.md` G18). The first version sent the start of the day where the Mac is, in UTC (`2026-12-05T23:00:00`, `"timeZone": "UTC"`, for December 6 in Paris): the shape Graph returns for a date set on the phone (G12), which the app reads back as the right day. The panel showed "Due today", then, after the refresh, "Due yesterday", for every task added in that mode. Graph keeps the date of what it is sent and drops the time: it saved December 5. The app now sends noon in UTC (`2026-12-06T12:00:00`), the right day whether Graph keeps the date as written or reads the instant in any zone from UTC−11 to UTC+11; the Mac's time zone no longer enters the request, and `LocalDay.start(in:)` went with it. The tasks added during the first check keep the day before, on the server.

**Decided with the owner.** After a quit and a relaunch in that mode, "Completed" showed the task ticked before the quit for a second or two, from the cache, then lost it at the first refresh: the plan kept such tasks "during the session" only. Offered to keep them for the day, to leave it so, or to ask Graph for the tasks completed today (a request per list more, with a filter M0 did not try, and tasks ticked on the phone too), the owner chose to keep them for the day. `DueDateProvider` takes, at its creation, the snapshot the last session saved (`init(graph:remembering:now:)`): when it lists tasks by due date, its completed tasks were ticked on this Mac, and stay until midnight, unless a read finds one open again. Given at creation rather than by a call, so that it is known before the first refresh, whatever order the launch's tasks run in.

**Choices.**

- *Each snapshot says why it lists what it lists*: `TodaySnapshot.Source` is `myDay`, `dueDate` (chosen in the settings) or `dueDateFallback` (in place of My Day). The engine labels the snapshots, since a provider cannot know why it is read. The title and the banner follow the tasks on screen, the cache's at launch included: a launch after a session that ended in the fallback shows "Today" with its banner until a refresh says otherwise. Before any snapshot, the title follows the settings. Adding a case keeps old caches readable.
- *The engine decides which provider a refresh reads*, with `FallbackPolicy` as a pure value: the engine already sorts failures and owns the timers, and the create's second step and the poll interval both depend on the source.
- *The official source is read whole at each refresh*: it has no fast part, so one snapshot, after the sweep, and a failure of the lists or of any list fails the refresh, which then keeps its last snapshot like any failed refresh. The lists are read at each refresh too, one request beside one per list, so that a list made on the phone is swept at once.
- *While the panel is closed, the official source is read every 5 minutes*, decision 29's rhythm for a sweep, instead of every minute: a read is 35 requests here, about 2,100 an hour at one a minute. With the panel open, every 15 s as usual; each read takes seconds (G15), so "Syncing…" shows for a few seconds at each poll.
- *Order*: the most overdue first, then oldest first within a day, the rule of the tasks without order in My Day; the completed tasks of the session last, the latest ticked first, as the panel puts a task it just ticked.
- *A task ticked in the panel stays among the completed ones for the day* (§4.4 "from local knowledge"), unless a later read finds it open (unticked on the phone); a change confirmed while a read ran wins over what that read found, the rule of Mode A's sweep. A tick on a task this provider never showed is not kept. A new day forgets them.
- *The flagged emails are left out*, as in Mode A's sweep: one rule for both.
- *The due date written* is noon of the day in UTC, with `"timeZone": "UTC"` (above). A zone name in `timeZone` (`Europe/Paris`, or Windows's `Romance Standard Time`) was not tried: UTC needs neither, and a name Graph refused would fail every add.
- *The banner only for the automatic fallback*: chosen in the settings, "Today" is enough.
- *A choice in the settings starts a new policy* and refreshes at once, unless a `Retry-After` wait runs; so does each start of the engine: the fallback lasts for the session.
- *Logs*: the switch, and the feed's sign-in refused while Graph's works, at error level; a probe that fails, My Day back, and a choice of source at notice; "refresh ok" now names the source (debug).

**Considered and rejected.**

- *A provider that wraps the two and switches inside `TodayProvider`*: the engine would have to ask it which source it read, for the create's second step and the poll interval, and would no longer see which failure was the feed's.
- *A flag in `TodayStore` set by the engine for the banner*: not in the cache, so a launch in the fallback would show "Today" with no banner until the third failure.
- *The due date in the `POST`* (one request fewer): a task whose My Day step failed before the switch could never get its date; two steps let each try follow what the panel shows.
- *Counting any refused sign-in of the feed as structural*: with the timer stopped by `.auth`, three would take three openings of the panel, red meanwhile; and a revoked account would end in the fallback before asking for a sign-in.
- *Reading the official source only every 5 minutes with the panel open, or showing the last read without a request*: "Synced now" would then not be true.
- *Skipping a list that fails, in the official source*: a list that never answers would hide its tasks without a word; M0 saw every list answer.

**Open points.**

- After an account is revoked, a Graph token still in memory (the open point of step 4.5) makes the feed's refused sign-in look like a refusal of My Day alone: the panel lists tasks by due date, with the banner, until that token expires, an hour at most, then says "Sign-in required".
- A list that keeps failing (a list shared with the account answering 403) would fail every read of the official source.
- The quick-add popup still says "Add to My Day" while the panel lists tasks by due date; the task gets today's date all the same.
- "Include tasks due today" (step 6.3) means nothing when "Due today and overdue" is chosen.
- Step 6.6: the `/etc/hosts` row, above.

## 2026-12-06 — Ticked tasks due today stay in My Day (Claude Code, Claude Opus 5.5)

**Context.** At the end of the checks of step 6.2, back in "My Day (To Do)", the panel showed My Day empty, while the phone and the Mac app showed in My Day's completed tasks the task the owner had created due today, then ticked. Such a task is in My Day only because it is due today (S10): it comes from the due-today sweep, which asked Graph for open tasks only. Once ticked, the next sweep no longer returned it, and it left the panel. Step 4.2 had rejected taking the sweep's filter off `status ne 'completed'` because "what the official apps do with them is not known"; this check is that fact (`PLAN.md` S10). Asked when to correct it, the owner chose now, apart from step 6.2.

**Done.** The due-today sweep of My Day asks for open and completed tasks due that day (`GraphAPI.tasks(listID:dueFrom:dueTo:)`, with the filter on the due date alone, which M0 checked, G11), and keeps them all; the completed ones go to "Completed", after those of the feed. `DueTaskSweep` takes `includingCompleted`: the official source of step 6.2 keeps asking for open tasks only, since its window goes back to 2000. `GraphAPI`'s three task reads now share one private request. Three tests changed in `MyDayFeedProviderTests`: a completed task due today is added among the completed ones, the filter has no condition on the status, and a task ticked in the panel stays completed after the next sweep. 387 tests, as before.

Verified: `make build`, `make test`, `make check`, with no compiler warning. Four bugs were put in one at a time, in a scratch copy of the package, and each made a test fail: My Day's sweep asking for open tasks, My Day dropping the completed tasks it gets, the official source asking for completed tasks, the sweep ignoring its parameter.

The owner checked by hand: back in "My Day (To Do)", the task created due today and ticked shows under "Completed", as on the phone. The two other checks offered (another task due today ticked, still there after the next sweep; then unticked) were not reported; the tests cover them.

**Considered and rejected.**

- *Only the tasks completed today*, with a filter on `completedDateTime`: G13 says Graph records the UTC day as the completed day, wrong for part of the night in Paris, and the filter was not tried with the due date. A task due today and ticked on an earlier day therefore shows among the completed ones too; whether the phone does the same is not known, and the case is rare (ticked the day before its due date).
- *A second request per list for the completed tasks*: the one request without the condition on the status returns both, at no extra cost.

**Open points.**

- A task due today and ticked on an earlier day: compare with the phone the day it happens.

## 2026-12-06 — A refresh ends once its state is shown (Claude Code, Claude Opus 5.5)

**Context.** Run many more times than the 30 runs in a row of step 3.6, the engine tests failed about once in 40 to 80 runs, always on the indicator right after a refresh: `.syncing` where the refresh had left `.synced` or `.failing`. The race had been there since step 3.6. The owner asked for the fix as a commit of its own.

**Cause.** At its end, `SyncEngine.perform` set `current` to `nil`, set the next timer, then handed the indicator's state to the main actor (`publishStatus()`): an `await`, during which the actor runs other work. `settled()`, which the tests use to wait for the end of a refresh, could return in between, `current` already `nil` and the store still at `.syncing`. `refresh(reason:)` waits for the refresh's own task, which ends after the publication, so its callers were not concerned; in the app, the indicator only came a few milliseconds late.

**Done.** A refresh now publishes its state, then clears `current`, then sets the timer of the next one: it is over only once what it changed is on screen. `recordFailure` returns the delay of the next try instead of setting the timer itself.

Verified: `SyncEngineTests` 300 times in a row without a failure, where about four to seven were expected before; `make build`, `make test` (387 tests), `make check`.

**Choices.** A request that comes during the publication now joins the refresh that ends, instead of starting a new one: it gets the tasks read a moment before. One that needs a fresh read (a write, a new day, the panel opening during a refresh that did not know it) still gets one more refresh after it (§4.5). Set after the publication, the timer can no longer fire into the refresh that ends and join it.

**Considered and rejected.**

- *Fixing the tests instead* (a pause, polling the store until it changes, running a failed test again, or turning it off): the engine would still call a refresh over before its state is shown, and the tests have no real sleeps.

**Open points.**

- No test brings the race about on demand: it depends on the order in which the system runs the tasks. The 300 runs are the evidence.

## 2026-12-07 — Step 6.3, remaining settings (Claude Code, Claude Opus 5.5)

**Done.** Every control of the settings' Display section works and is kept across launches, and so do Refresh and the last sync. In `TodoCore`: `Preferences` holds the list for new tasks (with its name), "Include tasks due today", "Show completed tasks" and the count in the menu bar; `AccessCheck` keeps the lists it reads (the count of the account row comes from them); `TodayStore.add(title:)` records the list chosen at that moment, and `refresh()` is the intent of Refresh; `PendingOperation.Change.create` carries that list (`listID`, `nil` for the default list); `GraphAPI.newTaskListID(chosen:)` picks the list a create goes to, and `TaskWriter.createTask(title:inList:)` and `findTask(title:createdSince:inList:)` use it; `Overlay` shows a new task's chosen list before Graph creates it; `SyncEngine.Reason.requested`; `ReadUrgency` (routine, panel opened, requested) in place of the providers' "the panel opened" (below). In the app: `Settings/DisplayRows.swift` (the Display section, bound to `Preferences` with `@Bindable`), `SettingsView` (Refresh, "Last sync", counting every second), `PanelView` (no "Completed" when the setting is off), `TodoMenuBarApp` (`MenuBarLabel`: the icon and the count), `AppEnvironment` (the provider gets "Include tasks due today", each change of it and each Refresh refreshes), and the translator's comment of "Not in My Day", which said "created in the default list". No new string. 17 new tests: 404 in all.

Verified: `make build` (no compiler warning, the catalog changed only by that comment), `make test`, `make check`, `make check-signing` (entitlements unchanged, no profile); the engine suite 40 times in a row without a failure. Seventeen bugs were put in one at a time, in a scratch copy of the package, and each made a test fail: the store, the engine's create or its search ignoring the chosen list; a list gone, or the flagged emails, kept; Refresh not read as an opening panel, or joining a refresh for the panel; each default reversed; a switch or the list not saved, or not removed; a Boolean read with `bool(forKey:)`; the overlay ignoring the chosen list, or preferring it to Graph's; Refresh not counted; the access check keeping one list. One was missed at first, Refresh joining a refresh under way: the test's refresh was not for the panel, so Refresh, read as one, got a second refresh anyway. A test now asks during a refresh the person asked for. After the correction below, seven more: Refresh waiting the minute like the panel, or ignoring a failed sweep; the panel sweeping within the minute; the engine reading Refresh as the panel; the urgency of a queued refresh overwritten by a lower one; Refresh joining a refresh; a request more urgent than the refresh under way joining it. The last was missed: since step 3.6, the only test of it also had a write, which forces a refresh anyway; a test of the panel opening alone during a timer's refresh now catches it. The engine and provider suites 40 times in a row without a failure. The Debug app, launched with the count turned on for one run (`-showsCountInMenuBar '<true/>'`, which leaves the saved settings alone): its status item measured 51 pt wide through accessibility, 36 pt with the icon alone, so macOS draws the number next to the icon; the screen could not be captured from the agent's shell. No error in the app's log.

**Choices.**

- *A new task keeps the list chosen when it was added*, in the operation, rather than the list chosen when it is sent: a task added offline goes where the person asked, even if the choice changes before the network returns, and the search after a lost answer (§4.6) looks in the list the `POST` went to. An outbox written before has no `listID`, which decodes as `nil`, the default list it meant (checked in a scratch program, then by a test).
- *A chosen list the account no longer has gives way to the default list*, decided from Graph's lists, which a create already read for the default list's ID: two requests, as before. The flagged emails give way too. The task is never lost, and the log says so (no name, no ID).
- *The picker's lists are those of the account row's read* (`AccessCheck`, when the settings open): no second read. The person's lists by name, as the Finder sorts; not the flagged emails, where To Do adds no task; "Tasks" first, the app's own name for the default list (decision 32). Before the read, the choice made earlier shows alone, under the name kept with it, so the picker never shows a blank. A chosen list the read does not hold shows as "Tasks", where tasks then go; the choice itself is kept, not cleared by a read.
- *"Include tasks due today" is greyed while "Due today and overdue" is chosen*, which lists them anyway: the open point of step 6.2. The provider had `setIncludesDueTasks` since step 3.4; `AppEnvironment` hands it each change, then asks a refresh, so the panel drops the tasks at once or sweeps for them again.
- *Refresh is an intent of `TodayStore`*, as §4.2 draws it ("call intents (toggle, add, refresh)"): a count that `AppEnvironment` watches, like the source of step 6.2, and hands to the engine. The engine's `Reason.requested` reads everything again, the due-today sweep included (the owner's check, below), and, during a refresh, gets one more after it, since a setting may have changed what to read. During a `Retry-After` wait it does nothing, like every event.
- *"Last sync" is the time of the snapshot on screen* (`TodaySnapshot.fetchedAt`): the age of the tasks shown. It survives a relaunch (the cache's time until the first refresh) and matches the indicator's "Synced" to within the time of a read of the lists. A dash while signed out.
- *The count shows when the header shows its number*, 0 included, so that the two always agree. Digits of one width, so the icon does not move. A number formatted with `Text(_:format:)`, which makes no key in the catalog.
- *"Show completed tasks" off removes the section and its rows for the keyboard*; "All done for today!" stays when nothing is open.
- *A setting that starts on is read with `object(forKey:) as? Bool`*: `bool(forKey:)` reads a missing value as `false`.

**Considered and rejected.**

- *Sending the `POST` straight to the chosen list* (one request less): a deleted list answers 404, which a create refuses like a 400 (§4.6): "Could not save", and a "Retry" that fails again every time.
- *The list read at sending from the settings*: a change of the choice between a lost answer and its retry would search one list and create in another.
- *Clearing the choice when the lists lack it*, or at sign-out: the next create checks anyway, and a read that missed a list for a moment would lose the choice.
- *Publishing the engine's last success for "Last sync"*: a dash after each launch until a refresh works, while the panel shows tasks whose age is known. The watchdog's "Last sync" (§4.5) still counts from the launch, so after a relaunch it can say "Not synced yet" where the settings give the cache's age; both are true.
- *A closure in the environment for Refresh*, or SwiftUI's `refreshable`: the first bypasses the store §4.2 puts between the views and the engine; the second sets the same environment action, and what it adds to a macOS form was not known.
- *Greying the count of an earlier day's snapshot*, as the header greys: the status item's rendering of an opacity was not tried.

**The owner's check**, comparing with the phone and the Mac app. Two tasks added, from the panel and from the popup, went to the list chosen; "Include tasks due today" off hid a task due today; "Show completed tasks" off removed the completed ones; Refresh put "Last sync" back to "now"; every setting stayed after a quit. One fault: a task due today that is not in My Day, ticked then unticked in the Mac app, stayed ticked in the panel for about two minutes, through several openings of the panel and several Refreshes, while the two tasks of My Day, ticked then unticked on the phone, came back at the first Refresh.

Second build, after the correction below: two tasks of My Day and the task due today ticked on the phone, then the panel opened: the two ticked, the task due today not yet (its last sweep was less than a minute old); Refresh in the settings ticked it about three seconds later. The same for the untick. Step 6.3 is ticked.

**Where reality differed from the plan.**

- *Refresh did not read the tasks due today again.* They come from the sweep, not from the feed, and the sweep never ran within a minute of the last one, nor more often than every 5 minutes with the panel open (§4.4, decision 29); Refresh was read like an opening panel, so it inherited that minute, and the panel's openings found it too. The provider now learns why a refresh reads (`ReadUrgency`: routine, panel opened, requested), and Refresh sweeps at once, even seconds after a sweep that worked; it still waits the minute after a sweep that failed, which may have been a server asking to wait (`Retry-After`, capped at a minute). A refresh more urgent than the one under way gets one more after it, which keeps the rule of the panel opening (step 3.6). The rhythm of decision 29 for the panel's openings and the timer is unchanged: a task due today changed on another device still takes up to a minute to show at an opening, and up to five minutes with the panel left open, unless Refresh is pressed.

**Departures from the plan.** More files than listed, as above. "Include tasks due today" was not named in the step, but its switch was inert since step 1.4 and `AppEnvironment` pointed to this step for it. `PLAN.md` §3.1, §3.3, §3.4, §4.1, §4.5, §4.6, §8 (risk 7) and step 6.3 now say where a new task goes and what the settings show.

**Open points.**

- Whether the panel's openings should sweep each time, at 35 requests and a few seconds each (decision 29), is the owner's to say.
- A list shared with the account is offered in the picker; creating a task in it was not tried.
- The quick-add popup still says "Add to My Day" while the panel lists tasks by due date (open point of step 6.2).

## 2026-12-07 — The sweep for tasks due today at each opening of the panel (Claude Code, Claude Opus 5.5)

**Context.** Checking step 6.3, the owner ticked two tasks of My Day and a task due today on the phone, then opened the panel: the two were ticked, the task due today not, until Refresh. The same for the untick. Asked what everything is read and when, then what a sweep at each opening would cost, the owner chose a sweep at each opening.

**Done.** The panel's opening sweeps at once, as Refresh does since step 6.3; within a minute of a sweep that failed, neither sweeps (`MyDayFeedProvider.sweepIsDue`). `ReadUrgency` is down to two cases, `routine` and `now`, since the opening and Refresh now read alike. Tests: the sweep's timing seconds after a sweep that worked, and a minute after one that failed, for both; the engine's urgencies. 404 tests. Verified: `make build`, `make test`, `make check`; three bugs put in a scratch copy of the package, each caught: the opening not sweeping at once, a failed sweep tried again at once, the opening read as routine.

The owner checked by hand: two tasks of My Day and a task due today ticked on the phone, then the panel opened at once: the two ticked almost at once, the task due today 3 to 4 seconds later, without Refresh.

**Choices.**

- *What the opening costs*: about 35 Graph requests, two at a time, and 3 to 4 seconds the panel does not wait for: the tasks of My Day show at once, those due today as the last sweep left them, corrected when the sweep ends. Microsoft allows 10,000 requests per 10 minutes for the app and the mailbox (G9); the engine runs one refresh at a time, so opening and closing the panel without a pause still sweeps one after the other, under that limit. The undocumented API is not concerned.
- *The minute after a failed sweep stays*, whoever asks: a 429's `Retry-After` is capped at a minute (step 3.2).
- *The rhythm with the panel closed or left open is unchanged*: My Day every 60 s closed and 15 s open, the sweep every 5 minutes. What the owner described, a change made on the phone or in the Mac app and the panel opened later, was already right after a minute; only a task due today changed in the minute before an opening lagged.

**Considered and rejected.**

- *Keeping the minute at the opening* (what the agent advised first): the owner preferred the panel right at each opening, for a cost found to be small.
- *Waiting for the sweep before showing anything*: the whole panel would wait 3 to 4 seconds for tasks that rarely change.

## 2026-12-07 — The lists of the tasks due today on screen read first (Claude Code, Claude Opus 5.5)

**Context.** With a sweep at each opening of the panel, a task due today ticked on the phone showed 3 to 4 seconds after the opening, where the tasks of My Day showed at once. The owner asked whether that could be shorter. The agent offered three lists at a time instead of two (2.5 s in M0, G15; decision 29 chose two assuming the feed could be read during a sweep, which the app never does, but three plus a write is the mailbox's limit of four), and reading first the lists of the tasks due today on screen. The owner chose the second.

**Done.** When the panel opens or at Refresh (`ReadUrgency.now`), `MyDayFeedProvider` reads first the lists of the tasks due today that its first snapshot showed from the last sweep, not those also in My Day, and hands over a snapshot at once; the whole sweep follows, for a task that became due today in another list. `sweepAgain(_:on:)` keeps the tasks it read in the last sweep, in the order a whole sweep gives, without changing that sweep's time; a failure counts as a failed sweep and ends this one. A refresh now hands over one to three snapshots. Tests: the three snapshots and the list asked first; no first read with no task due today on screen, with only tasks of My Day, or for a timer's sweep; a failed first read ending the sweep for a minute; a change on the phone after a tick of the app winning; the lists read first kept when the whole sweep then fails. A test of step 3.4 that held two requests of a sweep, waiting five minutes for it, now reads as a timer does. 409 tests.

Verified: `make build`, `make test`, `make check`. Eight bugs put in a scratch copy of the package, each caught: no first read; a first read for the timer too; the lists of My Day's tasks read first; a failed first read going on to the whole sweep, or not holding the next try; the app's older tick winning over the phone; the first read not kept, or resetting the sweep's time. One of them, a first read for the timer too, was caught by a test that then waits forever for a second request: the run had to be stopped. That harness has no time limit.

The owner checked by hand: a task due today ticked on the phone, then the panel opened at once: it showed ticked almost together with the tasks of My Day. The owner also changed the order of My Day on the phone and in the To Do Mac app: the panel followed, and so did the other device.

**Choices.**

- *Only when someone is looking*: a timer's sweep has nobody waiting for it.
- *The writes of the app confirmed before the first read started give way to it on the tasks it found*: it read them after, so a change made on the phone since wins, as a whole sweep does (`updates`).
- *A failure of the first read ends the sweep*: a 429 there would likely meet the whole sweep too, with 34 more requests.

**Considered and rejected.**

- *Three lists at a time* (above): the owner chose the first read; it can still be added, at the limit of four requests at once.

**Open points.**

- A test that waits for requests (`FakeHTTPClient.waitForRequests`) hangs instead of failing when they never come.

## 2026-12-07 — Step 6.4, install and launch at login (Claude Code, Claude Opus 5.5)

**Done.** `TodoMenuBar/Platform/LoginItem.swift`: what macOS says of the login item (`SMAppService.mainApp.status`, read as on, off, or blocked in System Settings), whether this copy runs from /Applications, the switch (`register()`, `unregister()`), and System Settings opened on Login Items. In `SettingsView`, `LoginItemRows` in place of the constant switch of step 1.4. Three new strings, with their French (§3.5). In the `Makefile`: `install`; `check-signing` takes the copy to look at (`SIGNED_APP`, the Debug build by default), prints the kind of certificate and fails on an ad hoc signature; `build`, `run` and `install` share the build command, the check for `Local.xcconfig` and the quitting of the running copy. No change to `TodoCore` (409 tests).

Verified: `make build` (no compiler warning; the sync added the three keys and a comment for "Open at login", nothing else), `make test`, `make check`, `make check-signing`. `make install` from the agent's shell: a Release build signed "Apple Development", with the entitlements of the Debug build, no provisioning profile; the Debug copy that was running quit; the copy in /Applications passed `codesign --verify --strict` and opened. Its first answer from Microsoft came 1.7 s after launch, with no keychain dialog (no `SecurityAgent` process): the Release build read the token silently, as the Debug builds do (M17). The switch, the login and the screens are the owner's check.

**Choices.**

- *The app keeps no copy of the choice.* macOS holds the list of login items; the settings read it at each opening of the window and each time the app comes back to the front, so a change made in System Settings shows.
- *Only the copy in /Applications can switch it.* The Debug build has the same bundle identifier: registered from `build/`, it would ask macOS to open, at each login, a copy the next build replaces. The test compares the folder holding the bundle with the local Applications folder (`FileManager`, `.localDomainMask`): /Applications, not ~/Applications.
- *Blocked in System Settings (`requiresApproval`): the switch is greyed, with a line and a button* that opens Login Items (`SMAppService.openSystemSettingsLoginItems()`, which Apple's header describes for this case). `register()` would fail there.
- *A failure of `register()` or `unregister()` is only logged*: the switch reads the state again and shows what macOS kept.
- *`make install` runs `check-signing` on the Release build before replacing anything*, then `codesign --verify --strict` on the copy. `ditto` copies the bundle unchanged, so the check says the same of both, and a build that fails it never takes the place of a working copy.
- *`check-signing` prints only the kind of certificate* ("Apple Development"). The full name in `codesign -dvv`'s `Authority` line holds the Apple account's email address (checked without printing it): printed whole, it would land in terminal logs, or here.
- *It fails on an ad hoc signature* ("Sign to Run Locally"): the designated requirement would change with each build, and the keychain would ask again (M17).

**Considered and rejected.**

- *Running `check-signing` on the installed copy only, after the copy* (the plan's first wording): a failing build would already have replaced a working one.
- *A switch that opens System Settings itself when blocked*: a switch that opens another app surprises; a button says what it does.
- *Accepting ~/Applications*: the plan and `make install` use /Applications.
- *Removing `get-task-allow` from the Release build*: signing with the development certificate adds it; it only lets a debugger attach. Removing it is a project setting, a [MANUAL] step, for nothing here.

**Departures from the plan.** `Localizable.xcstrings` in addition to the files listed. The order of `make install`, above. The check quits the app before logging out: macOS can reopen at login the apps that were open at logout, which would hide a login item that does not work. `PLAN.md` M17, §3.3, §3.5 and step 6.4 now say so; `CLAUDE.md` describes the new `check-signing`.

**Open points.**

- Which copy macOS opens at login while the Debug build sits in `build/` with the same bundle identifier: the owner's check looks at the path of the running process. (Answered below: the copy in /Applications.)
- What the switch shows in the Debug copy once the installed copy has registered.
- `requiresApproval` was not seen: removing the app from the Open at Login list may read as "off" instead.

## 2026-12-07 — One copy of the app at a time, builds out of Spotlight (Claude Code, Claude Opus 5.5)

**Context.** After `make install`, the owner searched Spotlight for the app, found four copies, opened two, and got two icons in the menu bar. The four: the Debug build of `make run` and the Release build of `make install`, both in `build/`, the copy in /Applications, and an Xcode build in `~/Library/Developer/Xcode/DerivedData` from the manual steps of December 2 (M22). Told what two copies at once risk (the same token, cache and outbox; both polling; the same queued change sent twice, so a task created twice; only one gets ⌃⌥T), the owner agreed to keep one copy at a time, and to move the builds out of Spotlight with a `.noindex` folder.

**Done.** `TodoCore`: `Store/RunningCopy.swift`, which decides whether a copy quits, given those macOS lists as running; six tests. App: `Platform/SingleCopy.swift` asks macOS for the running copies with the app's bundle identifier (`NSRunningApplication`), and ends the process (`exit(0)`) when another one started first; `AppEnvironment.init` calls it before anything else. `Makefile`: everything builds into `build.noindex/` (`BUILD_DIR`); `.gitignore`, `CLAUDE.md`, `PLAN.md` follow. The old `build/` (603 MB) and the two `TodoMenuBar-…` folders of Xcode's `DerivedData` (about 100 MB each) were deleted; Xcode makes the latter again only when it builds the project. 415 tests.

Verified: `make build`, `make test`, `make check`; `make install`. The Debug copy, opened while the installed one ran, quit at once, with the log line `Another copy of the app is already running: this one quits` (category `SingleCopy`); both copies opened in the same instant: one stayed. Spotlight (`mdfind` on the bundle identifier, and on the name) finds only `/Applications/TodoMenuBar.app`. Five bugs put in a scratch copy of `RunningCopy`: four failed tests (dates reversed, process IDs reversed, equal dates not falling to the process ID, a missing date read as the earliest); the fifth, a copy not excluding itself by process ID, changed nothing, since a copy never started before itself: that check was removed.

**Choices.**

- *The copy already running stays; the new one quits.* It is what macOS does for one app, and the sandbox has no simple way to quit another app. `make run` and `make install` quit the running copy before opening the new one, so they still replace it.
- *The order: launch date, then process ID.* Two copies starting together (an open at login and macOS reopening the last session's apps) each see the other; the order is the same seen from both, so exactly one quits, which a test checks over every combination of dates.
- *The decision in `TodoCore`, tested; the call to macOS in the app.* As for everything else (`CLAUDE.md`).
- *The check at the top of `AppEnvironment.init`*, the first code the app runs: SwiftUI builds it as the `@State` of the `App`, before the `App`'s own `init` body would run. A second copy reads no token and registers no shortcut.
- *A quiet quit*: the copy that stays already shows its icon, and nothing can open its panel from outside (M6).
- *`build.noindex/` rather than an exclusion in System Settings → Spotlight*: it holds for anyone who clones the repository, and asks nothing by hand.

**Considered and rejected.**

- *The new copy quitting the old one* ("last opened wins"): it needs Apple events to another app, which the sandbox restricts; `make` already does it from outside.
- *A lock file in the container*: a crash would leave it behind; macOS's list of running apps cannot go stale.
- *`.metadata_never_index` in `build/`*: reported ignored by recent versions of macOS; not tried.

**The owner's check of step 6.4**, after the entry above: in the copy installed by `make install`, "Open at login" switched on; System Settings listed the app among the login items (§5C C2); the app quit from its settings, then the macOS session closed and opened again: the icon came back, still signed in, with no keychain dialog, and the running process was `/Applications/TodoMenuBar.app` (started at the new login). The Debug build opened from the Finder while the installed copy ran added no second icon. Step 6.4 and C2 are ticked.

## 2026-12-07 — The yearly renewal of the signing certificate, findable (Claude Code, Claude Opus 5.5)

**Context.** The owner asked whether the repository says what to do when the certificate expires (§5C C3), and whether a later Claude Code session would find it from "the app no longer starts". It was in `PLAN.md` (M3, C3, §8 risk 5, decision 14) and in the `Makefile`'s comment of `install`, but not in `CLAUDE.md`, the one file every session reads first, and C3 said only "run `make install`".

**Done.** Read from the keychain: the "Apple Development" certificate is valid from 2026-12-01 to 2027-12-01 (dates only printed). `CLAUDE.md` gets a line: symptom, cause, date, and C3 to read first. C3 now gives the date and the steps: a new certificate from Xcode first, then `make install`, the check of the new date, the keychain and the login item; §8 risk 5 points to it. Owner's agreement given in the conversation.

**Choices.**

- *A new certificate from Xcode first.* C3 used to say "run `make install`" in November: that signs again with the same certificate, whose end date does not move, and `xcodebuild` from the command line never makes a new one (M12). Xcode's Manage Certificates does, before the expiry; after it, automatic signing should too. Not tried, since the certificate is valid for another year.
- *Keychain*: the installed app's designated requirement names the leaf certificate's common name (`leaf[subject.CN]`, read on 2026-12-07 without printing it), not its hash; a renewed development certificate normally keeps that name, so no prompt is expected. C1 stays the answer if one comes.

**Considered and rejected.**

- *`-allowProvisioningUpdates` in `make install`*, which lets `xcodebuild` ask Apple for a certificate: it can also bring a provisioning profile, which this setup avoids (decision 1); Xcode, once a year, is simpler to reason about.


## 2026-12-07 — Step 6.5, open in To Do (Claude Code, Claude Opus 5.5)

**Done.** In `TodoCore`: `Models/ToDoSearchLink.swift`, the link `ms-to-do://search/…` for a title, and `ToDoSearchLinkTests.swift` (8 tests); 423 tests in all. In the app: `ToDoAppLauncher.search(for:)`; in `TaskRow`, the title and the line under it are a plain button, with the pointing hand of a link and a tooltip; in `PanelView`, Return on the selected row, and `closePanel()`, which closes the panel once it has opened To Do (a title, Return, "Open To Do") and on Esc. One new string with its French, "Search for this task in To Do" (§3.5).

Verified: `make build` (no compiler warning; the sync added only the new key), `make test`, `make check`. Bugs put in a scratch copy of `ToDoSearchLink`, one at a time, each made tests fail: the title encoded once, `%` kept by the second pass, `.urlPathAllowed` for the first, `+` left as is, no trimming, a link for a blank title (and, against the first version, `.urlQueryAllowed`, spaces only trimmed, spaces written `+`). `.alphanumerics` as the set of characters kept changed nothing: Apple documents that `addingPercentEncoding` ignores the characters of that set outside ASCII. The comment that said otherwise was corrected.

The owner checked by hand, with two tasks of My Day: a click on the title, and Return on the selected row, open the To Do app on a search for the title, with the task among the results, whether To Do was open or quit.

**Where reality differed from the plan** (`PLAN.md` M11 and step 6.5 corrected):

- *A title with a `/` opened To Do without a search.* The made-up task `Test é/a?b#c+d & e`, created in the Mac app, opened To Do on its home page with an empty search field. `WLCore`, the framework of the To Do app that handles links, uses `pathComponents`, and Foundation decodes `%2F` there into a separator: the link had one component too many. Three links the owner opened with `open` settled it: `a%2Fb` gave no search; the title with a space for the `/` gave `Test é a?b#c+d & e` and found the task; the title with `%252F` gave `Test é/a?b#c+d & e` and found it. So the app decodes the text a second time after splitting the path, and `? # + &` and accents were never the problem. The link is now encoded twice: after the first decoding there is no `/` left to split on and no bare `%` for the second to misread, and the second gives the title back. The tests read the link as To Do does (the components of the path, then one more decoding) and include the three links of the owner, with the answers To Do gave. With the fix, the owner checked from the panel: the made-up task searches for its exact title, also once renamed with a `%` at the end, and the plain titles still work.

**Choices.**

- *The title is percent-encoded twice*, all but ASCII letters, digits and `-._~` each time: above.
- *The link is built in `TodoCore`*, where it is tested; the app only hands it to macOS.
- *The title is searched as Microsoft has it, trimmed at its ends.* A blank title, which no search finds, opens the app as "Open To Do" does, without its web fallback.
- *The link goes to the To Do app by its bundle identifier* (`NSWorkspace.open(_:withApplicationAt:)`), not to whatever app claims the `ms-to-do` scheme: the same lookup as "Open To Do", and "not installed" is the same test. Without the app, nothing happens (decision 30: no browser).
- *The click target is the title and the line under it, the whole width up to the star*, not only the letters: a short title would be a small target, and in To Do itself a click on a task opens it. The checkbox, the star (a toggle in V2, §9) and "Retry" stay outside.
- *A pointing hand* (`pointerStyle(.link)`) *and a tooltip*: nothing else shows that a title can be clicked, and the click leaves the panel for another app.
- *VoiceOver*: the button trait, the hint and the action are set on the item that combines the title, the details and the star, rather than left to how `.combine` merges a child button. Not tried with VoiceOver.
- *Return on the title of "Completed" opens or closes it*, as Space does: Return acts on the selected row. With nothing selected, Return does nothing, without a beep; key down only, so that holding it does not open the search again and again.
- *A completed task and a new task not yet sent are searched too*: the second finds nothing until it is created; not worth a special case.
- *The panel closes when it opens To Do*, for a title, Return and "Open To Do" (owner's decision, below). Not when nothing opens: without the To Do app, a title does nothing and the panel stays (`ToDoAppLauncher.search(for:)` says whether the app is there).
- *Esc's action sent to the key window* (`NSApp.sendAction(_:to: NSApp.keyWindow, from:)`), not along the responder chain as step 6.1 sent it from the list: a click on a title may come while the add field has the keyboard, and what the field's editor does with the action on its way up is not known. While the panel is used, it is the key window, and its window is what handles the action. Esc goes the same way now, through the same function.
- *The async `open`, in a `Task`*: the completion-handler version calls back off the main actor, where the app target's default main-actor isolation forbids reading the logger. A failure is logged with the error's domain and code only: the link holds the title, and an error's description may quote it.

**Considered and rejected.**

- *A space in place of each `/`*: the owner's second link found the task that way too, but the search field would show a text that is not the title; encoded twice, it is the title.
- *The web link that opens the exact task*: decision 30.
- *`.urlPathAllowed`*: it keeps `/`, `+`, `&` and `=`.
- *Disabling the click when the To Do app is missing*: the plan has it do nothing, and asking Launch Services at each drawing of each row costs something for a case that does not arise on this Mac.

**Departures from the plan.** More files than listed: `PanelView` (Return, closing the panel), `CompletedSection` (passes the click on to the panel), `Localizable.xcstrings` (the tooltip), and `TodoCore`. "Open To Do" (step 3.7) now closes the panel too. The check got a made-up title with special characters, and a run with the To Do app quit (§3.1, §3.5, §4.1 and step 6.5).

**Decided with the owner: the panel closes when it opens To Do.** The first build left it open: To Do came to the front, and the panel stayed over its window until a click outside it, for a title as for "Open To Do". The owner noticed that another menu-bar app they use also leaves its panel open when it opens its settings, and asked which was better. The agent's answer: macOS's own transient panels (Control Center's "Wi-Fi Settings…", a Notification Center widget, Spotlight) close when they hand over to another app; the other app's panel probably stays because a `MenuBarExtra` has no API to close it (step 6.1), not by design; open, the panel covers part of To Do's window; reopening it is one click. The case for leaving it open, going through several tasks one after the other, weighs little: To Do shows one search at a time. The owner chose to close it, then confirmed on that build: a title, Return and "Open To Do" close the panel, also with the keyboard in the add field, and Esc still closes it from the list and from the field. Step 6.5 is ticked.

**Open points.**

- The settings' gear and "Sign In…" open the app's own window and leave the panel open; the same rule could apply to them, outside this step.
- VoiceOver untried on the title's action.

## 2026-12-07 — Step 6.6, resilience pass (Claude Code, Claude Opus 5.5)

**Done.** Each row of the matrix was read against the code, then played in unit tests with the fake clock; the log of the installed app (the build of step 6.5) was read for the hours it had run. Four faults came out, fixed below, and one decision, taken with the owner. Logging across `TodoCore`, so that the rows that last a night or three days can be read back afterwards. `docs/test-matrix.md`: how to run each row on the installed app, how to read the log (`/usr/bin/log`: in zsh, `log` is a built-in of the shell), the unit tests that play each row, and the results. Twelve new tests: `RetryPolicyTests.unreachableHost`; in `SyncEngineTests` (section "Resilience"), `tenMinutesOffline`, `backoffAfterReturn`, `refreshUnderWayAtReturn`, `writeBackoffAfterReturn`, `myDayOutOfReach` (three host errors), `outOfReachWithGraph`, `slowFeedAsksNothing`, `thirtyTicks`; in `AccessTokenProviderTests`, `refusedForOneForgetsAll`, `refusedForOneOtherWorks`, `offlineForOneKeepsOther`. 435 tests in all.

Verified: `make build` (no compiler warning; the catalog unchanged), `make test`, `make check`; `make install` (its `check-signing` passed on the Release build; the new copy logged `started`, 20 MB of footprint after 22 s). Twelve bugs were put in one at a time, in a scratch copy of the package, and each made a test fail: the backoff of refreshes, or of writes, not reset at the network's return; the watchdog not re-armed then; the return joining the refresh under way; an unreachable host never counting; counting while the Mac says it is offline; a timeout counted as unreachable; counting when Graph fails too; a refused refresh token keeping the other API's token; any failure forgetting it; a write ignoring `Retry-After`; a 429 refused like a 400. The engine and token-provider suites 30 times in a row without a failure.

**Found in the log of the installed app.** From 10:22 to 15:58, the app logged `watchdog: no refresh has worked for ten minutes` 22 times and nothing else at notice level. `pmset -g log` says the Mac slept from 10:03 to 16:10, waking in the dark (screen off, a few seconds, for macOS's maintenance) about every 15 minutes; each watchdog line falls on one of those wakes, to the second. The engine waited on a `ContinuousClock`, which counts sleep: at each dark wake, the watchdog's ten minutes had passed, so it tripped (an error in the log, orange in the indicator), and the poll fired too. The engine's default clock is now `SuspendingClock`, which stops during sleep; a full wake has its own refresh (`didWakeNotification`), as before.

**Found by reading, fixed** (`PLAN.md` §4.3, §4.5):

- *Back online after ten minutes, the backoff was at 5 minutes*: a refresh that failed just after the return (Wi-Fi up a moment before the Internet) waited 5 minutes; a write too. The return now starts both backoffs again from 2 s.
- *The watchdog, tripped while offline, turned the first refresh after the return orange* ("Last sync: 10 min. ago" instead of "Syncing…"). It now counts from the return: that time showed as "Offline".
- *A refresh still out at the return was joined*, and its "no connection" failure stayed on screen, grey, until the next try. The return now gets a refresh of its own after it.
- *A revoked account looked like My Day alone refused* (open point of step 6.2): when Substrate's access token expired first, its refresh was refused, Graph's token still in memory worked, and the panel listed tasks by due date with the banner, for up to an hour. `AccessTokenProvider` now forgets the access tokens of both APIs when Microsoft refuses the refresh token for one: Graph's next request asks Microsoft, which refuses it too, and the indicator says "Sign-in required". When only a consent of Substrate is missing, Graph's next request costs one token request more, and works.

**Decided with the owner: a feed out of reach while Graph answers counts toward the switch** (`PLAN.md` §4.4; step 6.2 left the row of `/etc/hosts` open). Offered to keep the rule of step 6.2 (a host that cannot be reached is the network, which never counts: the panel keeps its last snapshot with "Error", greyed after midnight, for as long as the block lasts) or to count it when Graph answers, the owner chose the second, as advised. The feed's failure must be a name that does not resolve or a refused connection (`RetryPolicy.isUnreachableHost`: `cannotFindHost`, `cannotConnectToHost`, `dnsLookupFailed`), on a Mac that says it is online; the engine then reads the official source in the same refresh, as for a refused sign-in of the feed since step 6.2 (one function, `standIn`, serves both). If Graph answers, its tasks show at once with the banner, and the failure counts as structural; if Graph fails too, it is the network, its error is the refresh's, and nothing counts. The question said the switch would come about 10 s after the block: wrong. The stand-in read works, so the next try comes at the poll's rhythm, not the backoff's: the banner shows from the first refresh, and the switch comes at the third, 30 s with the panel open, 2 minutes closed. The matrix says so.

**Logging** (`PLAN.md` §4.7). At notice level or above, which macOS keeps for days: the engine's start and stop, the network lost and back, a full wake, a new day, each refresh failure (as before) and the success that ends a run of them, each write done, dropped, failed or refused, by its kind only (`PendingOperation.Change.kind`: complete, uncomplete, create, add to My Day), the fallback (as before), the watchdog (as before); the retry after a 401 (`AuthorizedClient`); a refused refresh token (`AccessTokenProvider`); a sign-in, a sign-in again with the same account or another, a failed sign-in, a sign-out, a Keychain found empty (`AccountStore`). And a summary about once an hour: refreshes and writes since the last one, failed or not, and the age of the last success, so that a night or three days can be read afterwards. No title, ID, URL, username or token in any line.

**Choices.**

- *`SuspendingClock` rather than re-arming the watchdog at the wake*: the dark wakes are not wakes for `NSWorkspace` (no notification), so the watchdog would still have tripped at each; and the poll would still have fired then, while the network may not be back. A refresh during a dark wake can still happen, after 60 s of awake time in all: harmless.
- *The hourly summary rides on the outcomes* (a refresh or a write that ends), with no timer of its own: nothing to cancel, and a quiet engine shows as a gap between two lines, with the age of the last success in the next one.
- *Memory is measured from outside* (`footprint`, twice, three days apart) rather than logged: it is not the engine's business, and two figures tell a leak.

**Considered and rejected.**

- *Counting an unreachable host without asking Graph*: a DNS outage would switch to the official source, which fails too, then show the banner for up to 30 minutes after the outage, until the probe.
- *Counting a timeout or a lost connection*: a slow or unsteady network gives them for every host.
- *Resetting the backoff at each wake*: the network's return covers the case where it matters; a server that failed before the sleep keeps its backoff.
- *Ending any write's wait at the network's return*: a `Retry-After` wait would be cut short.
- *Each refresh at notice level*: 1,440 lines a day, which the hourly summary says in one.
- *Turning Wi-Fi off from the agent's shell*: it would cut this session's own connection for 10 minutes. The rows with the network, the sleep, the phone, `/etc/hosts` and the account page are the owner's.

**Departures from the plan.** More files than listed: the fixes, in `SyncEngine`, `AccessTokenProvider`, `RetryPolicy`, and their tests; `FallbackPolicy`'s description. `PLAN.md` §4.1, §4.3, §4.4, §4.5, §4.7, §7 and step 6.6 corrected.

**Open points.**

- The owner's runs of the nine rows (`docs/test-matrix.md`); row 9 runs until 2026-12-10 18:02 at the earliest, on the copy installed in this step.
- What Graph does when the same recurring task is ticked on both devices (row 5): one new occurrence or two.

## 2026-12-07 — Step 6.6, row 1 run, and the log's count of failures (Claude Code, Claude Opus 5.5)

**Context.** The owner ran row 1 of the matrix: Wi-Fi off for 15 minutes, the Mac sleeping for part of them, a task added offline; at the return, green at once, the task on the phone. The log agrees (`docs/test-matrix.md`, row 1), but lacks the `refresh works again` line: the network's return, which since this step sets the backoff's count back to zero, also emptied the count that line prints.

**Done.** `SyncEngine` keeps a second count, `failuresInARow`, for the log only: the network's return leaves it, a success ends it. `refresh failed (n in a row)` uses it too, which the return no longer starts again from 1. No test: the engine's logs are not tested. `make build`, `make test` (435), `make check`; `make install` again, at 17:22, which starts row 9 again from there. Rows 4, 5 and 6 of the matrix rewritten step by step, the owner having found them unclear, around ten made-up tasks the three rows share.

## 2026-12-07 — Step 6.6, rows 4 to 6 run, and an unticked task back in its place (Claude Code, Claude Opus 5.5)

**The owner's runs.** Row 5 passed: a made-up task ticked on the phone, then at once in the panel, no error, ticked on both. Row 6: a task moved to another list on the phone kept its row, with the name of its new list under its title, so Microsoft keeps a moved task in My Day; the tick after the move was not reported. Row 4: several rounds of ticks and unticks, fast, all on the phone, no error; but a task unticked under "Completed" went to the bottom of the open tasks, then up to its place one or two seconds later.

**Cause.** The overlay put an unticked task last among the open ones on purpose (step 4.1: "the overlay does not sort: the order is the provider's, and Mode B's is not My Day's"), and the refresh 1.5 s after the write put it where Microsoft does. The new fact is the jump itself, in the row whose expected result is "order kept". The reason of step 4.1 stands, and is kept: each provider now lends its rule to the overlay rather than the overlay having one of its own.

**Done.** `MyDayFeedProvider.comesFirst(_:_:)` and `DueDateProvider.comesFirst(_:_:)`: whether one open task comes before another in that source's order, `nil` for equal keys; each provider's `ordered` uses it, unchanged otherwise (their tests pass as before). `Overlay`: a task the snapshot shows completed, unticked, goes before the first open task it comes before, by the snapshot's source; never above a task created or added to My Day in the panel, which stays on top until the snapshot has it (decision 27). A task ticked by an operation of the same overlay has not moved, and only changes state when unticked: a tick still being sent and its untick leave the row where it was (`TodayStoreTests.tickUndoneAfterSending` caught the first version, which moved it after tasks of equal keys). Tests: `untickInMyDayOrder` (and the refresh's order is the same: no jump), `untickBelowCreated`, `untickByDueDate` (both sources by due date); one renamed. 438 tests. Six bugs put in a scratch copy, each caught: the task last as before; above a created task; My Day's order for every source; a task ticked here moved; a created task unticked leaving the top; My Day's order ascending. `make build`, `make test`, `make check`; `make install` at 17:35, from which row 9 counts.

**Choices.**

- *A completed task keeps its `CommittedOrder`*: not seen in M0, whose one completed task had none, and the app's container cannot be read from the agent's shell (macOS protects it). Inferred from the owner's run: unticked, the test tasks went back to the top at the refresh, so Microsoft kept their order through the tick. If one comes without, it goes among the tasks without order, oldest first, as the refresh will put it.
- *Equal keys*: the task goes after the tasks it ties with; where the feed puts it among them is not known.

**Open points.**

- Row 4 to run again for the unticks; row 6's tick after a move.

## 2026-12-07 — Step 6.6, rows 4 and 6 passed (Claude Code, Claude Opus 5.5)

The owner ran the unticks of row 4 again on the build of 17:35: of eleven made-up tasks in My Day, newest on top, two unticked under "Completed" went straight back between their neighbours of before, and stayed there. Row 6's tick after the move reached the phone. Rows 1, 4, 5 and 6 have passed; rows 2, 3, 7, 8 and 9 remain (`docs/test-matrix.md`).

## 2026-12-07 — Step 6.6, row 7 passed; the banner cut, IPv6 in `/etc/hosts` (Claude Code, Claude Opus 5.5)

**The owner's run.** First try, with the matrix's single line `127.0.0.1 substrate.office.com`: the panel stayed on My Day. `dscacheutil` gave `127.0.0.1` from `/etc/hosts` and four IPv6 addresses of Microsoft from the DNS: the network has IPv6, and a name that `/etc/hosts` gives in IPv4 only is still looked up in IPv6, which the app used. With `::1 substrate.office.com` added: "Today", the banner, the tasks due today and overdue, green; the log as expected (three `My Day out of reach`, the third switching, 20 s apart with the panel open). `/etc/hosts` put back, the app relaunched: My Day. `docs/test-matrix.md` now adds both lines.

**Fixed.** The banner's French text was cut after one line ("tâches affichées par é…"). The list and the messages of the panel have fixed heights, and a text can be squeezed to one line when its column is short of room, which a script reproduced (one line without `fixedSize(horizontal: false, vertical: true)`, two with it). Both notices above the list (`MyDayUnavailableBanner`, `ExpiredChangesNotice`) now keep the height their text needs. Not seen on screen yet. The log wrote `<private>` for the empty piece of `My Day out of reach, Graph is not…` (a string interpolated without `privacy: .public`, inherited from step 6.2); now public. `make build`, `make test` (438), `make check`; `make install` at 18:02, from which row 9 counts.

## 2026-12-08 — Step 6.6, rows 2 and 8 (Claude Code, Claude Opus 5.5)

**Row 2 passed**, read from the log and from `pmset -g log` (`docs/test-matrix.md`): the Mac slept from 18:17 to 00:58 but for a minute at 22:26, with about thirty dark wakes; no `watchdog` line, where the build of step 6.5 logged one at each dark wake; `new day` at a dark wake at 00:14; at the wake of 00:58, the new day's empty My Day. The suspending clock of this step is seen working: the hourly summaries count 2 to 6 refreshes an hour of sleep, made in the seconds of the dark wakes. Row 3 was not run: the Mac slept at midnight.

**Row 8, in part.** Red at once after the relaunch, both refresh tokens refused 0.35 s apart: the fix of this step holds on Microsoft's real answer. A tick waited. The owner then chose "Sign Out", which shows next to "Sign In…" while the sign-in is required (§3.3, step 4.5), and which dropped the tick as designed; the sign-in that keeps it remains to run. The owner found the two buttons at once puzzling: offered a line under "Sign-in required" saying what each does.

## 2026-12-08 — Step 6.6, row 8 passed (Claude Code, Claude Opus 5.5)

Access removed again, the app relaunched at 01:08:48: red at once. While red, the owner added a task and ticked one; both waited. "Sign In…" with the same account at 01:10:16 kept them (`signed in again, same account`), and both reached Microsoft within 2 s; the tick showed on the phone. The tick of the first run had been lost to "Sign Out", as designed (entry above). Rows 1, 2, 4, 5, 6, 7 and 8 have passed; row 3 was not run (the Mac slept at midnight); row 9 runs until 2026-12-10 18:02. Open: the line under "Sign-in required" offered to the owner, no answer yet.

## 2026-12-08 — The two buttons of "Sign-in required", settled (Claude Code, Claude Opus 5.5)

**Context.** In row 8, the owner pressed "Sign Out", shown next to "Sign In…" while the sign-in is required (§3.3, step 4.5), and lost the tick that waited. Offered a line under "Sign-in required" saying what each button does (the grey style of the hint under "Open at login"), the owner wondered whether text explaining every button looks professional or over-explained.

**Decided with the owner.** Nothing now. The agent's advice: a line always shown is the over-explained kind; the usual Mac way to guard a destructive action is a confirmation shown only when it would lose something. The case is rare (a refused sign-in, after 90 days unused, a new password or access removed, with a change waiting at that moment), and the owner now knows the difference. The confirmation goes to `PLAN.md` §9, item 14, to weigh after the week of use.

**Considered and rejected.** *The line under "Sign-in required"*: above. *"Sign In Again…" in place of "Sign In…" in that state*: not offered in detail; it would still sit next to "Sign Out" with nothing said about the changes.
