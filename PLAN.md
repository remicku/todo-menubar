# PLAN.md — macOS menu-bar app for Microsoft To Do

Planning date: 2026-11-14. Machine checked that day: macOS 27.2.1, Xcode 27.2, Swift 6.4.2, Apple Silicon.
Planner: Claude Fable 5.2. Implementer: Claude Fable 5.2 for M0, then Claude Opus, one step per session (see `CLAUDE.md`).
Corrected on 2026-11-15 with the results of M0 (`docs/spike-results.md`): Mode A. Corrected on 2026-12-02 in step 1.1 with how Xcode 27.2 really creates a project (P3, P15, §5B), in step 1.2 with how it links a local package (P17, B10), in step 1.3 with the icon's SVG (§3.4, M14) and what the panel does (M6, M15), in step 1.4 with how the settings window behaves and looks (M16, §3.3), in step 1.5 with what `xcodebuild` does to the string catalog (P6, P18, §4.8), in step 2.1 with Microsoft's rules for token requests (A8 to A10) and a compiler crash (P19), in step 2.2 with how the keychain treats the app (M17, C1), in step 2.4 with SwiftUI's sign-in sheet (§4.3), in step 3.1 with how Foundation reads Microsoft's dates (P20) and the fields of `TodoTask`, in step 3.2 with how it reads HTTP dates and header names (P21) and who waits after a `Retry-After` (§4.5), in step 3.3 with the error bodies of Substrate (S9), in step 3.4 with how a refresh hands over the tasks due today (§4.4), in step 3.5 with who keeps the snapshot cache and when it is deleted (§4.2, §4.3, §4.5), in step 3.6 with how the sync engine coalesces, waits and reports (§3.1, §4.5), in step 3.7 with what the panel shows (§3.1, §3.5), how the relative time reads (P7), how the app sees the panel open (M18) and what the Mac app misses (S12), in step 4.1 with what the overlay returns (§4.2, §4.6), in step 4.2 with when a confirmed write leaves the screen and what the provider keeps of it (§4.2, §4.4, §4.5, §4.6), and in step 4.3 with how a new task is sent and shown (§3.1, §4.2, §4.6, steps 4.3 and 6.2), the one call that writes the day and the order (S7) and where the panel puts the keyboard (M15), and in step 4.4 with who keeps the outbox (§4.2, §4.3), how a create whose answer was lost is found again and what happens to a change 24 hours old (§3.1, §4.6, §8), and in step 4.5 with how a refused change shows on its row and how a signed-in account signs in again (§3.1, §3.3, §3.5, §4.3, §4.6), and in step 5.1 with the version and the initializer of KeyboardShortcuts (M9, §5B B11) and the imports the app target asks for (P22), and in step 5.2 with how the quick-add popup takes the keyboard and keeps its field focused (M19, §3.2), and in step 5.3 with how the popup closes on Esc without a field, empties its field and shows "Added" (M19, M20, §3.2), and in step 6.1 with where the panel puts the keyboard, how Esc closes it from the list, and why the list is not a `List` (§3.1, §4.1, M6, M15, step 6.1), and in step 6.2 with what the official source reads and how often, what counts toward the switch, the panel's title, banner and empty state in that mode, and how a task added there gets its due date, and what Graph does with a due date it is sent (G18, §3.1, §3.3, §3.5, §4.1, §4.2, §4.4, §4.5, §4.6, steps 6.2, 6.3 and 6.6), and after step 6.2 with what the official apps do with a ticked task due today (S10, §4.4, §4.6), and in step 6.3 with where a new task goes and what the settings show (§3.1, §3.3, §3.4, §4.5, §4.6, §8, step 6.3), and after step 6.3 with a sweep for tasks due today at each opening of the panel, which reads first the lists of the tasks due today on screen (decision 29, §3.3, §4.4, §4.5), and in step 6.4 with what "Open at login" shows, what `make install` checks, the keychain seen from the installed copy, and one copy of the app at a time (M17, M22, §3.3, §3.5, §4.1, step 6.4), and in step 6.5 with what a click and Return open, the title's tooltip, how the To Do app decodes a search link, and the panel closing when it opens To Do (M11, §3.1, §3.5, §4.1, step 6.5), and in step 6.6 with where an unticked task goes, a feed out of reach while Graph answers, the backoff and the watchdog after the network's return, a clock that stops during sleep, a refused refresh token forgetting both access tokens, and what the app logs (§3.1, §4.1, §4.3, §4.4, §4.5, §4.7, §7, step 6.6). The icon was redrawn after step 1.3 on the To Do logo's proportions (§3.4).

How to use this file: read §2 (decisions), validate the mockups in §3, do the manual setup in §5, then run the milestones in §6 in order. Tick each `- [ ]` when its acceptance criteria pass. Anything marked **[MANUAL]** needs you to click in Xcode or a web portal; everything else is done by the implementing model from the command line.

Legend for facts: ✅ verified in official docs · 🟡 reported by third parties · 🔍 observed on this Mac, or in the M0 spike with your account · ❓ unknown until tested.

---

## 0. Summary

The app is a SwiftUI menu-bar extra that mirrors the **My Day** view of Microsoft To Do for one personal Microsoft account.

- **My Day is not in Microsoft Graph**, so the app reads and writes My Day membership through the undocumented To Do endpoint (`substrate.office.com/todob2`), isolated behind one protocol. Everything else (create, complete, lists) uses official Graph v1.0.
- **Milestone M0, a Python spike, proved on 2026-11-15 that the undocumented endpoint works with *your* account**, for reading and for writing (Mode A). The official-only definition of "today" (due today + overdue) stays as the automatic fallback.
- **Sync is stateless polling of a small snapshot**, not delta sync. One light request returns the whole of My Day, so there is no local mirror that can drift or get stuck.
- **No MSAL, no paid Apple account.** Sign-in is native OAuth 2.0 + PKCE; the app is signed with your free Personal Team.
- **English repository, localized UI.** Code, comments, docs and commit messages are English. The UI is English (base) plus French through a String Catalog, follows the system language, and formats dates with system formatters.
- **Ready to become public.** The client ID and the Apple team ID live in a git-ignored file, tokens only ever live in the Keychain (the spike keeps its token outside the repository), and `make check` plus a pre-commit hook scan for secrets and personal data.

Decisions taken with you on 2026-11-14:

| Topic | Decision |
| --- | --- |
| Sign-in | Native OAuth (ASWebAuthenticationSession + PKCE), not MSAL |
| Sign-in session | Ephemeral: the password is asked at each sign-in, which is rare. Kept on 2026-12-05, knowing that Chrome then opens a window without its extensions, so without the password manager (M21) |
| Entra tenant | Azure for Students, signed in with the personal account |
| Panel content | Exact mirror of My Day; overdue tasks outside My Day are V2 |
| Tasks due today | Your To Do setting "show tasks due today in My Day" is on, so the panel shows them too (§4.4, E12) |
| Task order | Same as the phone; overdue due dates in red |
| Quick-add shortcut | ⌃⌥T by default, customizable in settings |
| App name | `TodoMenuBar` for now. It is one build setting and may change (§4.8) |
| Identifier | Bundle ID `com.remibrenaut.todomenubar`. It never changes |
| Language | English everywhere in the repository; UI in English and French; the French says "vous" |
| Repository | May become public: see §4.8. Everything that only matters for publication waits in §5D |
| `PLAN_PROMPT.md` | Stays local, git-ignored. `PLAN.md` is the only plan in the repository |
| License | Chosen only if the repository goes public |
| Commit email | The global git address during development; rewritten in the whole history before any publication (§5D D2) |
| Apple team ID | Kept out of the project file, in git-ignored `Config/Local.xcconfig` (decision 20) |

Decisions taken with you on 2026-11-15, after the spike (§2, decisions 26 to 33):

| Topic | Decision |
| --- | --- |
| Mode | A: My Day through the undocumented endpoint |
| Tasks added by the app | At the top of My Day, as on the phone |
| Tasks due today | Added from Graph, one request per list, two at a time; no batching |
| Clickable titles | Open a search for the title in the To Do Mac app; no browser |

Decision log:

- [x] M0 gate: My Day via Substrate works with the personal account → **Mode A** (plan as written). Decided on 2026-11-15 from `docs/spike-results.md`.
- [ ] M0 gate: it does not → **Mode B**. Not taken. Mode B remains inside the app as the automatic fallback (§4.4, step 6.2).

---

## 1. Verified facts

### 1.1 Microsoft Graph To Do API

| # | Fact | Status | Source |
| --- | --- | --- | --- |
| G1 | `todoTask` has no My Day property in v1.0 or beta. Properties are: body, categories, completedDateTime, createdDateTime, dueDateTime, hasAttachments, id, importance, isReminderOn, lastModifiedDateTime, recurrence, reminderDateTime, startDateTime, status, title. | ✅ | [todoTask v1.0][g-task], [todoTask beta][g-task-beta] |
| G2 | All To Do operations support delegated `Tasks.ReadWrite` for **personal Microsoft accounts**. | ✅ | [update][g-update], [list tasks][g-list], [delta][g-delta] |
| G3 | Complete a task: `PATCH /me/todo/lists/{listId}/tasks/{taskId}` with `{"status":"completed"}`; returns 200 and the task. No `If-Match`/ETag header is documented, so there is no optimistic-concurrency check to rely on. | ✅ | [update][g-update] |
| G4 | There is no cross-list task query. Tasks are always read per list: `GET /me/todo/lists/{id}/tasks`. | ✅ | [list tasks][g-list] |
| G5 | Lists expose `wellknownListName`: `defaultList` (the built-in "Tasks"/"Tâches"), `flaggedEmails`, `none`. | ✅ | [todoTaskList][g-tasklist] |
| G6 | `task.id` changes when a task is moved to another list. | ✅ | [todoTask v1.0][g-task] |
| G7 | Delta queries exist per list (`/tasks/delta`) and for lists. | ✅ | [delta][g-delta] |
| G8 | Change notifications exist for `/me/todo/lists/{id}/tasks`, but delivery is only by webhook, Event Hubs or Event Grid. Average latency is under 2 minutes, maximum 15 minutes; subscriptions expire in under 3 days. | ✅ | [change notifications][g-notif] |
| G9 | Throttling (Outlook service, per app + mailbox): 10,000 requests per 10 minutes, **4 concurrent requests**. `429` responses carry `Retry-After`. | ✅ | [throttling limits][g-throttle] |
| G10 | `$filter=status ne 'completed'` works on list tasks. | 🔍 | M0 E9 |
| G11 | `$filter` works on `dueDateTime/dateTime` and on `completedDateTime/dateTime` (`ge`, `le`, `ne null`, combined with `and`). Trap: with `le` alone, tasks **without** a due date are returned too; a lower bound removes them. Results are paged with `@odata.nextLink`. | 🔍 | M0 E9 |
| G12 | A date-only due date comes back differently from the two APIs. Graph: local midnight converted to UTC (`2023-06-24T22:00:00.0000000` UTC for 25 June; `…T23:00:00` in winter). Substrate: the calendar day, as `DueDate: "2023-06-25"` and as UTC midnight in `DueDateTime`. Graph's `completedDateTime` follows a third rule: the day at UTC midnight. | 🔍 | M0 E13 |
| G13 | Completing a task through Graph without a date records the **UTC** day as the completed day: a task completed at 00:27 Paris time got the previous day. | 🔍 | M0 E7 |
| G14 | Graph names the default list in the account's language ("Tâches") and the flagged-email list in English ("Flagged Emails"). | 🔍 | M0 E14 |
| G15 | "Open tasks due today" over 34 lists takes 6.9 to 7.7 s with one request at a time, 3.9 s two at a time, 2.5 s three at a time, and gets slower again at four. JSON batching (`$batch`) does not help: a plain batch gets `429 activityLimitReached` on more than half its items (the limit of G9), and a batch chained with `dependsOn` takes 5.6 s. | 🔍 | M0 E12 |
| G16 | A recurring task is a chain of separate tasks: completed occurrences stay in the list, each with its own ID, and the open one is marked (`recurrence` in Graph, `Recurrence.CompletingWillTriggerAnotherRecurrence` in Substrate). What unchecking a completed occurrence does is not tested. | 🔍/❓ | M0; step 4.2 |
| G17 | List IDs are 104 characters long, task IDs 136, made of letters, digits, `-`, `_` and `=`. They must be percent-encoded in a URL path. | 🔍 | M0 |
| G18 | Graph does not take a due date it is sent as an instant. `PATCH` with `{"dueDateTime": {"dateTime": "2026-12-05T23:00:00", "timeZone": "UTC"}}`, the start of December 6 in Paris written the way Graph returns a due date (G12), gave the task December 5: the date of the text is kept and the time dropped. Noon in UTC (`2026-12-06T12:00:00`) is the same day whether Graph keeps the date as written or reads the instant in any zone from UTC−11 to UTC+11: written so, the task was due December 6 in the panel and on the phone. | 🔍 | step 6.2 |

### 1.2 My Day and the undocumented endpoint

| # | Fact | Status | Source |
| --- | --- | --- | --- |
| S1 | The To Do apps use `https://substrate.office.com/todob2/api/v1`. It works with the personal account, and list and task IDs are the same values Graph returns. Sources say `outlook.office.com/todob2/api/v1` answers too: not tested, and not in the host allow-list. | 🔍 | M0 E2, E3; [overexact][s-overexact], [dszp][s-dszp] |
| S2 | It needs a token for scope `https://outlook.office.com/Tasks.ReadWrite`, minted from the same refresh token as the Graph token; one sign-in asks consent for both. In the app registration this is the *Office 365 Exchange Online* delegated permission `Tasks.ReadWrite` (resource `00000002-0000-0ff1-ce00-000000000000`, scope id `6b49b74d-642f-4417-a6b4-820576845707`), added through the manifest. | 🔍 | M0 E1, E2; [dszp][s-dszp] |
| S3 | **Personal accounts work**, with your own app registration and the `/consumers` authority. | 🔍 | M0 E2 to E7 |
| S4 | My Day membership is the task field `CommittedDay`, a date-time string at UTC midnight of the calendar day (`"2026-11-15T00:00:00Z"`). Clients show the tasks whose `CommittedDay` equals their **local** today: the phone emptied My Day at local midnight, and nothing is reset on the server. `CommittedOrder` is the sort key of My Day: a **date-time string, not a number**, shown descending; tasks without one come after. The phone gives a new task the top value plus about 70 minutes, so new tasks go to the top, and a manual move rewrites one task with the midpoint of its two neighbours. `PostponedDay` was null on every task seen; its effect is not tested. | 🔍 | M0 E3, E5, E11 |
| S5 | Read path used by the app: `GET /myDayFeed/sections/tasks?date=YYYY-MM-DD` returns `{ "Value": [...] }`: the tasks whose `CommittedDay` is that day, already sorted, completed ones included (`Status: "Completed"`). Main fields: `Id, ParentFolderId, Subject, Status, Importance, CommittedDay, CommittedOrder, PostponedDay, OrderDateTime, DueDate, DueDateTime, CompletedDateTime, ReminderDateTime, IsReminderOn, Recurrence, UncommittedDue, CreatedDateTime, LastModifiedDateTime`; the full shape is in `spike/fixtures/myday_feed.json`. Without `date`, the server uses the **UTC** date. An empty day is `{"Value":[]}`. No paging seen (7 tasks). About 50 ms. | 🔍 | M0 E3, E11; [mstodo-go feed notes][s-go-feed] |
| S6 | Backup read path: `GET /tasks?$filter=CommittedDay eq 2026-11-14T00:00:00Z` (value not quoted) returns the same tasks in the same shape, in about 200 ms. Other filters tried on this endpoint fail (`DueDate eq …` → 500, `UncommittedDue eq true` → 400). | 🔍 | M0 E4, E12 |
| S7 | Write: `PATCH /taskfolders/{listId}/tasks/{taskId}` with `{"CommittedDay": "YYYY-MM-DD", "PostponedDay": null}` adds to My Day (the date-only form is accepted and stored as UTC midnight); `{"CommittedDay": null}` removes. `CommittedOrder` is written the same way. The answer is the whole task. The phone shows the change at once. Step 4.3 sends the day, `PostponedDay: null` and the order in one call: accepted, and the new task showed in My Day on the web at once. | 🔍 | M0 E5, E6; step 4.3 |
| S8 | `x-anchormailbox` is **not needed**: without it the phone already shows a write at once. For the record, the personal-account value would be `CID:` followed by 16 hexadecimal digits, found in the response header `X-Target-Resource-Metadata`. The app does not send it and never handles the CID. | 🔍 | M0 E5, E8 |
| S9 | Response shapes drift, according to third parties: collections as `value`, `Value` or a bare array; dates as an object, a bare string or null. Seen in M0: `Value` on both read paths; `DueDateTime` as an object or null, `DueDate` as a string or null. Errors are `{"error": {"code", "message"}}`, plus `innerError` on a 500; codes seen: `invalidRequest` (400: an unknown route, a refused filter) and `generalException` (500). The message can quote the request's path: an unknown route answers 400 "Endpoint not supported: v1/myDayFeed". Exchange throttles on concurrency (G15). | 🟡/🔍 | [dszp client][s-dszp-client]; M0, error bodies read again in step 3.3 |
| S10 | To Do has a setting that auto-shows tasks due today in My Day. **You have it on.** The feed does **not** return those tasks (checked before and after UTC midnight): the official apps add them themselves and show them last among the open tasks. Once ticked, such a task stays among My Day's completed tasks on the phone and in the Mac app (a task created with today's due date, then ticked, after step 6.2). Whether they also keep a task due today that was ticked on an earlier day is not known. `UncommittedDue` was false on every task seen; its purpose is unknown. | 🔍 | M0 E12; after step 6.2 |
| S11 | Microsoft can change or remove this endpoint without notice. | ✅ (by nature) | every source above |
| S12 | The official Mac app can show stale data: after a manual sync it still showed an old My Day order, and was right only after a relaunch. The phone and the web app always agreed with the server. In step 3.7, three existing tasks added to My Day on the web never reached My Day in the Mac app, while a task created in My Day there did, and so did its completion. After step 4.3 the same again: tasks added to My Day on the web did not reach the Mac app's My Day, while a task added to My Day on the phone showed there within about 2 s, and left it as fast when the phone took it out. Tasks added from the panel, which the app creates, then puts in My Day, show in the Mac app's My Day. | 🔍 | M0 E10, steps 3.7 and 4.3 |

### 1.3 Authentication

| # | Fact | Status | Source |
| --- | --- | --- | --- |
| A1 | An app registration can no longer be created by a personal account that has no directory: "The ability to create applications outside of a directory has been deprecated." A tenant is required first. | 🟡 | [Microsoft Q&A, Oct 2026][a-qa] |
| A2 | Azure for Students needs no credit card and verifies student status through the school email. | ✅/🟡 | [Azure for Students][a-students], [Q&A][a-qa] |
| A3 | Refresh tokens are bound to user + client, not to a resource: one refresh token can mint access tokens for Graph and for `outlook.office.com`. They last 90 days, are replaced on every use, and can be revoked (password change, user action). | ✅ | [refresh tokens][a-refresh] |
| A4 | Personal accounts always sign in to tenant `9188040d-6c67-4c5b-b112-36a304b66dad` (`tid` claim). | ✅ | [ID token claims][a-idtoken] |
| A5 | Native apps that implement OAuth directly register their redirect URI under the **Mobile and desktop applications** platform. Query parameters are not allowed in redirect URIs for apps that sign in personal accounts. | ✅ | [redirect URI rules][a-redirect] |
| A6 | MSAL for macOS stores tokens in keychain access group `com.microsoft.identity.universalstorage`, which requires the Keychain Sharing entitlement. "Disabling sharing" only swaps the group for the bundle ID; it still uses access groups. | ✅ | [MSAL keychain][a-msal-kc] |
| A7 | `keychain-access-groups` is a *restricted* entitlement on macOS: it must be authorized by a provisioning profile. | ✅ | [TN3125][x-tn3125] |
| A8 | The sign-in request (`/authorize`) can ask scopes of several APIs; a token request cannot. Redeeming a code takes the scopes of one resource plus the OpenID scopes; a refresh that names several resources gets a token for the first. `expires_in` is a number of seconds. `refresh_token` comes only when `offline_access` was asked, and replaces the old one, which is to be discarded. `response_mode` is recommended; `code_challenge_method` should be `S256`. | ✅ | [auth code flow][a-authcode] |
| A9 | Token endpoint errors are JSON: `error`, `error_description`, `error_codes`, `timestamp`, `trace_id`, `correlation_id`. `invalid_grant`: the code or the verifier is invalid or expired; `interaction_required` and `consent_required` (both non-standard): send the user back to `/authorize`; `temporarily_unavailable`: retry after a short delay; `invalid_request`, `invalid_client`, `unauthorized_client`, `invalid_scope` and the others need a fix in the request or the registration. On the sign-in redirect, `access_denied` means the user declined consent. An error redirect is documented with `error` and `error_description` only, not `state`. | ✅ | [auth code flow][a-authcode] |
| A10 | An ID token received straight from the token endpoint may have its issuer checked by the TLS server validation "in place of checking the token signature". | ✅ | [OpenID Connect Core §3.1.3.7][a-oidc] |

### 1.4 macOS: signing, menu bar, hotkey, login item

| # | Fact | Status | Source |
| --- | --- | --- | --- |
| M1 | A Mac app that uses no restricted entitlement needs **no provisioning profile**. App Sandbox and Hardened Runtime entitlements are unrestricted. | ✅ | [TN3125][x-tn3125] |
| M2 | Free-account provisioning profiles expire **7 days** after issuance. | ✅ | [Apple memberships][x-memberships] |
| M3 | Without a profile, the only thing that expires is the Personal Team signing certificate (about 1 year). A forum case shows an app crashing with `Code Signature Invalid` at that point; a rebuild fixes it. Gatekeeper only applies to code moved between machines. | 🟡 (Apple DTS engineer) | [forum 705932][x-forum-free] |
| M4 | `MenuBarExtra` with `.menuBarExtraStyle(.window)` shows a popover-like window; `LSUIElement` hides the Dock icon. There is no API for a right-click menu or for opening it from code. | ✅ | [MenuBarExtra][x-mbe] |
| M5 | macOS 27 adds `NSStatusItem.expandedInterfaceDelegate` / `expandedInterfaceSession`. AppKit, not the app, decides when a status item's custom window opens, and it handles keyboard focus. "SwiftUI menu bar extras do a lot of this work for you." Dismiss with `expandedInterfaceSession?.cancel()`; the session also ends by itself when focus moves away. | ✅ | [WWDC26 session 289][x-wwdc289] |
| M6 | On macOS 27 a `.window` MenuBarExtra can no longer be opened by simulating a click; there is no public API to begin a session. Seen in step 1.3: the accessibility action `AXPress` on the status item returns success and opens nothing. Seen in step 6.1: `performClick(nil)` on the status item's button, called by the app itself, opens nothing either. | 🟡/🔍 | [SimpleSimulatorManager PR 127][x-ssm]; steps 1.3, 6.1 |
| M7 | macOS 27 still has open `NSStatusItem` bugs (programmatic highlight, occlusion state). They affect hand-rolled status items more than `MenuBarExtra`. | 🟡 | [forum 836113][x-forum-27] |
| M8 | `SettingsLink` / `openSettings` are unreliable from a menu-bar-only app, and reported broken on macOS 26. The working pattern is: switch to `.regular`, activate, show the window, switch back to `.accessory` on close. | 🟡 | [steipete, 2025][x-steipete] |
| M9 | [KeyboardShortcuts][x-ks] registers global shortcuts through Carbon hot keys (`RegisterEventHotKey`): no permission prompt, sandbox-compatible, SwiftUI recorder, stores in UserDefaults (`KeyboardShortcuts_<name>`). 3.1.0, the latest release on 2026-12-05, builds with Swift 6.4.2 without a warning. In 3.x the default shortcut is given with `Name(_:initial:)` (`default:` is deprecated): it is written only when nothing is stored, so a shortcut changed or cleared in the recorder stays so across restarts. A sandboxed app on macOS 15 or later cannot use ⌥ without ⌘ or ⌃. The recorder's own words come from the library's bundle (17 languages, French included), not from the app's catalog. | ✅ (README, sources) / 🔍 | [KeyboardShortcuts][x-ks]; step 5.1 |
| M10 | `SMAppService.mainApp.register()` / `unregister()` / `status` manage launch at login on macOS 13+. | ✅ | [SMAppService][x-smapp] |
| M11 | The To Do Mac app is installed here: bundle ID `com.microsoft.to-do-mac`, version 2.177, URL scheme `ms-to-do`. `ms-to-do://tasks/{id}` (with or without `/details`) opens the app but not the task. `ms-to-do://search/{text}` opens the app's search with that text. The app decodes `{text}` twice: it splits the path into components, decoded once, and shows no search unless there is exactly one; it then decodes that component again. A `/` encoded once (`%2F`) therefore splits it and loses the search; encoded twice (`%252F`) it shows as `/`; `? # + &` and accents encoded once came through (version 2.183, step 6.5). `https://to-do.live.com/tasks/id/{id}/details` opens the exact task in a browser that is already signed in. No AppleScript dictionary; Microsoft documents no deep links. | 🔍 | `Info.plist`, `strings`, M0 E10 |
| M12 | No code-signing identity existed on this Mac at planning time (`security find-identity` returned 0). Xcode created an "Apple Development" certificate during the project setup of step 1.1, before any build, so `xcodebuild` signs from the command line without `-allowProvisioningUpdates`. | 🔍 | this Mac, step 1.1 |
| M13 | The project folder is **not a git repository** yet, despite the brief. | 🔍 | this Mac |
| M14 | Asset catalogs draw SVG with CoreSVG, which **ignores `stroke-opacity` when the stroke colour is inherited** from the `<svg>` element: the stroke comes out opaque, without any warning. `opacity` on the path works, and so does `stroke-opacity` next to the path's own `stroke`. An image set with "preserve vector data" and the template intent compiles to 18 and 36 px grey rasters plus the vector. | 🔍 | step 1.3 |
| M15 | The `.window` panel of `MenuBarExtra` closes on Esc and on a click outside with no code in the app, Esc included while the cursor is in a text field of the panel. Its window is a `SwiftUI.AppKitPanel` (an `NSPanel`), and Esc closes it when the action `cancelOperation(_:)` reaches the window, which a text field sends on Esc. A SwiftUI view that takes the keyboard (`.focusable()`) gets Esc as a plain key instead, and the window only beeps: such a view has to send the action itself (step 6.1). The panel opens with the keyboard in its first text field (the add field, from step 4.3) unless its content asks for it: a `@FocusState` set in the content's `onAppear` takes it, at every opening (step 6.1). The status item's accessibility name is the image's asset name ("MenuBarIcon") unless the label sets one. | 🔍 | steps 1.3, 4.3, 6.1 |
| M16 | A switch of activation policy shows at once in `lsappinfo info -app <bundle id>`: `type="UIElement"` for `.accessory`, `type="Foreground"` for `.regular`. `NSApp.activate()` called outside a user action (a timer at launch) leaves the other app in front, while `openWindow` still shows the window: activation is granted only to the app the user is acting in. From the panel's gear it is granted: the window opens in front and the panel closes by itself. A `Window` scene opened twice keeps one window, `onDisappear` on its content runs when it closes, and with `.windowResizability(.contentSize)` and a fixed-size view the zoom button is disabled and the size cannot be set. | 🔍 | step 1.4 |
| M17 | The sandboxed app, signed by the Personal Team with no keychain entitlement, writes and reads a generic password in the login keychain (the file-based one) **without any prompt**: the app that creates an item is on its access list, and a rebuild with `make run` and a relaunch read it silently. The access list records the code signature's designated requirement (bundle identifier and certificate), not the exact binary. The Release build that `make install` copies into /Applications, signed with the same "Apple Development" certificate, read it silently too: its first answer from Microsoft came 1.7 s after launch. | 🔍 | steps 2.2, 6.4 |
| M18 | The content of a `.window` `MenuBarExtra` gets `onAppear` at each opening of the panel and `onDisappear` at each closing: seven openings and seven closings in a live log in step 3.7. The macOS 27.2 SDK gives `MenuBarExtra` no `isPresented` binding, only `isInserted`. | 🔍 | step 3.7 |
| M19 | A borderless `.nonactivatingPanel` of the agent app, level `.floating`, collection behaviour `[.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary]`, shown with `orderFrontRegardless()` then made key, takes the keyboard while the app in front stays in front (its name in the menu bar, `NSWorkspace.frontmostApplication`), over full-screen apps and on every Space; `NSApp.isActive` then reads true. Esc in its SwiftUI text field reaches the panel's `cancelOperation(_:)`, a click elsewhere calls `windowDidResignKey`, and ⌘V and the press-and-hold accent menu work. Made key while the shortcut's modifiers are still down, it keeps their release from the app in front: Ghostty stayed in its ⌃⌥ selection mode. `NSEvent.modifierFlags` reads the keyboard whichever app has it, without a permission. With a new `NSHostingView` at each opening, a `@FocusState` set in `onAppear` held at the first opening only, then the window stayed first responder; `.defaultFocus` and `makeFirstResponder(nil)` at closing changed nothing. One hosting view for the app's life, with the focus asked for once the panel is key, gets it every time. An `NSHostingView` made while SwiftUI evaluates the `App`'s `@State` initial values stops the app: "precondition failure: setting value during update". With no text field to type in, the panel itself is first responder and Esc only beeps: `NSWindow` does not turn it into `cancelOperation(_:)`; a `keyDown(with:)` that calls `interpretKeyEvents` does, for ⌘. too. A SwiftUI text field being edited ignores a change of its binding made while its window is ordered out, and shows its old text at the next opening; ending the editing first (`makeFirstResponder(nil)`) lets the change through, and the focus request still puts the cursor in the field at each opening. | 🔍 | steps 5.2, 5.3 |
| M20 | An off-screen capture of a SwiftUI view (`cacheDisplay(in:to:)`) inside a `glassEffect` draws only what is in the tint colour: a symbol in `.primary`, `.secondary` or a plain colour such as `.green` is missing, and text comes out black. The same views on a plain background are drawn right. Colours inside the glass can only be checked on screen. | 🔍 | step 5.3 |
| M21 | `ASWebAuthenticationSession` runs in the default browser, Google Chrome on this Mac, not necessarily Safari. With the ephemeral session, Chrome opens a window of its own without the profile's extensions: a password manager that lives in an extension (Dashlane here) cannot fill the password there. Whether the shared session would load them is not tested. | 🔍 | after step 5.3 |
| M22 | macOS runs every copy of an app that is opened from another path, even with the same bundle identifier: two copies opened from Spotlight, the Debug build and the one in /Applications, put two icons in the menu bar. Spotlight listed four copies: those two, the Release build of `make install`, and a build of Xcode in `~/Library/Developer/Xcode/DerivedData`. Spotlight does not index a folder whose name ends in `.noindex`: the builds of `make` in `build.noindex/` do not show. `NSRunningApplication.runningApplications(withBundleIdentifier:)` lists the running copies from the sandbox, with their launch date; two copies opened in the same instant got consecutive process IDs. | 🔍 | step 6.4 |

### 1.5 Project configuration, localization, publishing

| # | Fact | Status | Source |
| --- | --- | --- | --- |
| P1 | A build configuration file (`.xcconfig`) is a text file of build settings, attached in Project → Info → Configurations. It can pull in another file with `#include`; `#include?` stays silent when that file is missing. `//` starts a comment, so a value cannot contain `//`. | ✅ | [build configuration files][x-xcconfig] |
| P2 | Precedence: "Xcode applies the project settings, then the build configuration settings, then the target settings." A value typed in the target's Build Settings therefore **beats** the file. New, custom settings have no such conflict. | ✅ | [build configuration files][x-xcconfig] |
| P3 | In Xcode 27, File → New → Project → **App** opens at once an *untitled* project in `~/Library/Developer/Xcode/UntitledProjects/`, with no name, team or location asked, from a multiplatform template (iOS, macOS, visionOS, target `MyApp`); it is named when saved. The classic assistant (product name, team, organization identifier, location, "create Git repository", which is ticked by default) is behind **Choose Template** in the same menu. The macOS App template sets at target level: `PRODUCT_NAME = $(TARGET_NAME)`, a literal `PRODUCT_BUNDLE_IDENTIFIER`, `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`, the sandbox as build settings (`ENABLE_APP_SANDBOX = YES`, `ENABLE_USER_SELECTED_FILES = readonly`), `ENABLE_HARDENED_RUNTIME = YES`, and `DEVELOPMENT_TEAM`, which it also writes at project level. The project sets `LOCALIZATION_PREFERS_STRING_CATALOGS = YES`. The source folder is a synchronized folder: files added to it on disk join the target. "Application is agent" is stored as the build setting `INFOPLIST_KEY_LSUIElement`; a custom key such as `MSClientID` makes Xcode create `Info.plist`. | 🔍 | Xcode 27.2 on this Mac, step 1.1; [creating a project][x-newproject] |
| P4 | On macOS the Finder shows a bundle's file-system name unless it matches `CFBundleDisplayName`. The name people see is therefore the `.app` file name, which is `PRODUCT_NAME`. | 🟡 (archived Apple reference) | [Info.plist key reference][x-plistkeys] |
| P5 | A String Catalog (`Localizable.xcstrings`) is updated by Xcode on each build with the strings found in code. Languages are added in the catalog editor or in Project → Info → Localizations. Plural variants are defined per language. | ✅ | [string catalogs][x-xcstrings] |
| P6 | `xcrun xcstringstool` is installed, with subcommands `sync`, `extract`, `print`, `compile`, `generate-symbols` and `installloc`. The catalog file is JSON. **A plain `xcodebuild` build does not write new strings into the catalog**: it compiles the catalog as it is. `xcstringstool sync <catalog> --stringsdata <files>`, given the `.stringsdata` files the compiler writes during the build (`SWIFT_EMIT_LOC_STRINGS`), does what Xcode does after a build: it adds new keys with no translation; takes comments from `comment:` in the code, and keeps a comment written in the catalog when the code has none; marks a translated key the code no longer uses `"extractionState": "stale"` and deletes an untranslated one; keeps keys entered by hand (`"manual"`); and leaves the file untouched, date included, when nothing changed. When a source file is deleted, the build deletes its `.stringsdata`. | 🔍 | this Mac, step 1.5 |
| P7 | System formatters give the right text in both languages (run on this Mac). `Date.FormatStyle` with weekday, day, month: "Saturday, November 14" and "samedi 14 novembre" ("Samedi…" with `capitalizationContext = .beginningOfSentence`). `Date.RelativeFormatStyle(allowedFields: [.day], presentation: .named)`: "yesterday, today, tomorrow" and "hier, aujourd’hui, demain", plus "avant-hier" for two days ago. Hour and minute: "2:00 PM" and "14:00". Trap: the `.narrow` relative style prints "-12 s" in French, while `.abbreviated` prints "il y a 1 min". Second trap, found in step 1.2: `Date.AnchoredRelativeFormatStyle(anchor:)` describes its **anchor** as seen from the date it formats, so with the anchor on tomorrow, `format(today)` gives "tomorrow"; the reverse gives "yesterday". With noon of each day, it stays right across both summer-time changes in Paris. Found in step 3.7: with `presentation: .named` and `.abbreviated` units, a time within a second of now reads "now" and "maintenant", where `.numeric` writes "in 0 sec."; otherwise "12 sec. ago", "in 30 sec.", "il y a 12 s", "dans 30 s". French puts a no-break space (U+00A0) between the number and the unit, and writes the short time "8:00", without a leading zero. | 🔍 | this Mac |
| P8 | RFC 8252 §7.1: for a private-use redirect scheme, native apps "MUST use a URI scheme based on a domain name under their control, expressed in reverse order", for example `com.example.app:/oauth2redirect/example-provider`. | ✅ | [RFC 8252][a-rfc8252] |
| P9 | GitHub "user push protection" is on by default and stops pushes of *supported* secret types to public repositories. It does not know every token format and does not look for personal data, so it is a second net, not the guard. | ✅ | [push protection][x-ghpush] |
| P10 | Git history is published with the repository: a file committed once and deleted later stays readable. | ✅ (by nature) | |
| P11 | The global git email on this Mac is not a GitHub `noreply` address, so commits carry a personal address. You keep it during development and rewrite it before publication (§5D D2). | 🔍 | this Mac |
| P13 | `git filter-repo --mailmap` rewrites "author, committer, and tagger names and emails"; "commits get rewritten meaning they will have new hashes". It is a separate tool, not part of git. Its manual does not say that dates are kept: check on a copy. | ✅/❓ | [git-filter-repo manual][x-filterrepo] |
| P14 | After a history rewrite and a force push, old commits "may still be accessible" on GitHub: in clones and forks, "directly via their SHA-1 hashes in cached views", and through pull requests. | ✅ | [GitHub, removing sensitive data][x-ghremove] |
| P12 | API responses carry account identifiers outside the task fields. Graph: `@odata.context` contains the account's **email address**, written with `%40` instead of `@`. Substrate: the account's CID is in the response header `X-Target-Resource-Metadata` and in `CreatedByUser.Id` / `CompletedByUser.Id` of every task; the headers `x-ms-appId` and `Report-To` identify the app registration and part of the client's IP address. | 🔍 | M0 step 0.5; the sanitizer removes all of it, and `check_repo.py` also looks for addresses written with `%40` |
| P15 | Xcode 27 writes the project as `TodoMenuBar.xcodeproj/project.xcproj`, a readable text file in a JSON-like syntax (trailing commas allowed), instead of `project.pbxproj`. `xcodebuild` reads it. Build-configuration files appear in it as `"configurations": [{ "name": "Debug", "file": … }]`. No shared scheme is written: Xcode and `xcodebuild` create the `TodoMenuBar` scheme by themselves, and each `xcodebuild` run logs a harmless `IDERunDestination: Supported platforms for the buildables in the current scheme is empty`. | 🔍 | Xcode 27.2 on this Mac, step 1.1 |
| P16 | "Add Files to …" can **copy** the file into the project folder instead of referencing it. A copy of `Config/App.xcconfig` at the repository root broke `#include? "Local.xcconfig"` without any message: the include is resolved next to the including file, and `?` hides the miss. The team then resolved to nothing and Xcode fell back to "Sign to Run Locally". Xcode also stages in git the files it adds (`git add`). | 🔍 | step 1.1 |
| P17 | A local package appears in `project.xcproj` as `"packages": [{ "kind": "local", "path": "Packages/TodoCore" }]`, and its library in the target as `"package-product-members"`. Adding the same package a second time and answering "Replace package" left **two** `TodoCore` entries in the target, while the General tab showed one row. The build linked it once, without a warning. Removing the row and adding it again with **+** left one entry, plus an empty group named `Frameworks`. Xcode also creates `Packages/TodoCore/.swiftpm/xcode/xcuserdata/`, which `.gitignore` already covers. | 🔍 | step 1.2 |
| P18 | The catalog compiles to `fr.lproj/Localizable.strings`, plus `Localizable.stringsdict` for the plurals, and to an `en.lproj` that holds only the key entered by hand. French plural categories are `one` (0 and 1: "0 restante", "1 restante"), `many` (1 000 000) and `other`. With `STRING_CATALOG_GENERATE_SYMBOLS = YES`, set by the template, each key entered by hand also becomes a Swift symbol: `"%lld remaining"` gives `LocalizedStringResource.remaining(_:)`. The built app switches language with `-AppleLanguages (fr)`: its status item is named "Ma journée". SwiftUI controls (`Button`, `Toggle`, `Picker`, `Section`, `LabeledContent`) take a translator comment only through a `Text` label: their string forms have no `comment:` parameter, and their `LocalizedStringResource` forms, which can carry one, are marked `@_disfavoredOverload`, so a literal never picks them. | 🔍 | step 1.5 |
| P19 | Swift 6.4.2 crashes (in SILGen, `emitNativeToForeignThunk`) while compiling an `async` Objective-C delegate method, such as `URLSessionTaskDelegate`'s `urlSession(_:task:willPerformHTTPRedirection:newRequest:) async`, when the upcoming feature `NonisolatedNonsendingByDefault` is on. It is part of approachable concurrency, which `TodoCore` and the app target both enable. The same method compiles without the feature, with `@concurrent`, or in its completion-handler form. | 🔍 | step 2.1, reduced in a scratch package |
| P20 | `Date.ISO8601FormatStyle()` reads Microsoft's date-times with a `Z` or an offset and with 0, 6 or 7 fractional digits (`.807298`, `.8330981`), and refuses a time without a zone. A style built **without** a time-zone component (`.year().month().day().dateTimeSeparator(.standard).time(includingFractionalSeconds: true)`) reads a time without a zone in the style's `timeZone`, and **ignores whatever follows the seconds** without failing: `Z`, `+05:00`, even `junk`. Both give the same instant to the last digit as `Date(_:strategy: .iso8601)`. `TimeZone(identifier:)` knows `UTC`, not `utc` nor Windows names such as `Romance Standard Time`. | 🔍 | this Mac, step 3.1 |
| P21 | `Date.HTTPFormatStyle` reads an HTTP date in its usual form (`Fri, 15 Jan 2027 08:00:30 GMT`) and refuses the two obsolete forms that RFC 9110 also asks a recipient to accept (`Friday, 15-Jan-27 08:00:30 GMT`, `Fri Jan 15 08:00:30 2027`), as well as a one-digit day, an offset instead of `GMT`, lower case, and spaces around the value. Like the style of P20, it **ignores whatever follows the zone** (`… GMT junk`), and it does not check the weekday. URLSession keeps each response header name in the case the server sent it: from a local HTTP/1.1 server, `allHeaderFields` held `retry-after` and `X-Mixed-CASE`. HTTP/2 sends every name in lower case, so a lookup in a Swift dictionary of headers must ignore case. `URL` keeps the case of its scheme and host (`HTTPS`, `Graph.Microsoft.COM`). | 🔍 | this Mac, step 3.2 |
| P22 | The app target compiles with default isolation `MainActor` and the upcoming features `MemberImportVisibility`, `InferIsolatedConformances` and `NonisolatedNonsendingByDefault` (read from the compiler command of `make build`). With the first, a member is visible only in a file that imports the module declaring it: `.control` and `.option` (AppKit's `NSEvent.ModifierFlags`) do not compile in a file that imports only KeyboardShortcuts, even though its API takes them. | 🔍 | step 5.1 |

---

## 2. Decisions and where this plan departs from the brief

Each choice is justified in a sentence or two. Items marked ⚠ change something you asked for.

1. ⚠ **No MSAL.** MSAL needs a restricted keychain entitlement (A6, A7), which needs a provisioning profile, which lasts 7 days on a free account (M2). Native OAuth with `ASWebAuthenticationSession` + PKCE needs no entitlement, has no dependency, and is the same code you would write on iOS. Cost: about 250 lines you own, including refresh.
2. **My Day through the undocumented endpoint, with an official fallback.** Compared options:

   | Option | Verdict |
   | --- | --- |
   | 1. Undocumented `todob2` endpoint | **Chosen.** Only way to see the real My Day. Surface kept to two calls (read feed, patch `CommittedDay`) behind `MyDayService`. |
   | 2. Official only: due today + overdue | **Fallback**, automatic when option 1 fails. Habit change: each morning you would set "due today" instead of "add to My Day", and tasks without a date would need one. |
   | 3a. Own marker through official API (a category such as "Aujourd'hui") | Rejected: invisible in the My Day view of your other devices, so it is a second system. |
   | 3b. Read the official Mac app's local database or drive the app | Rejected: depends on the official app's own sync, which is the thing that got stuck. No AppleScript dictionary either (M11). |

3. ⚠ **No delta queries in V1.** Delta maintains a full local mirror, and a mirror is exactly what can drift or get stuck. The My Day feed returns the whole view in one small request, so the app just re-fetches it. The cache is only a last-known snapshot for instant display, never a source of truth. Delta stays in the V2 list for the day the panel shows whole lists.
4. **No change notifications.** They need a public HTTPS endpoint or an Azure resource (G8), and are slower than polling anyway.
5. **Polling cadence:** on panel open, every 15 s while the panel is visible, every 60 s in the background, and at once on wake, network return, day change and after each local write. That is about 1 request per minute against a limit of 10,000 per 10 minutes. The sweep for tasks due today has its own, slower rhythm (decision 29).
6. ⚠ **Honest latency.** Mac → phone: the write reaches Microsoft immediately; the phone shows it on its next sync (seconds when the app is open). Phone → Mac: instantly when you open the panel, otherwise within 60 s for the badge. "Within seconds" both ways without opening the panel is not achievable without push.
7. **`MenuBarExtra(.window)` for the panel.** On macOS 27 it is the path Apple maintains for expanded-interface sessions, focus and dismissal (M5). Plan B, if step 1.3 or 6.1 hits a blocking focus bug: `NSStatusItem` + `NSPanel` + `expandedInterfaceDelegate`, confined to one file because all content is SwiftUI.
8. ⚠ **No right-click menu on the icon.** `MenuBarExtra` has no API for it (M4). Quit and manual refresh live in the settings window; ⌘Q also works while the panel has focus.
9. **Settings is a plain `Window` scene**, not the `Settings` scene, because of M8. Activation policy is switched around it, as you described.
10. **Quick-add is a separate floating `NSPanel`**, not the menu-bar panel. It is non-activating, so the app you were in stays frontmost. This also sidesteps M6.
11. **KeyboardShortcuts library for the hotkey.** The native alternative is ~60 lines of Carbon plus a hand-made recorder control; the recorder is the expensive part. It is the only third-party dependency.
12. **Task order mirrors the phone**: tasks with a `CommittedOrder` first, descending, then the others (S4, §4.4), with overdue due dates shown in red, instead of grouping overdue tasks first. A different order from the phone would break the "same view" idea. Confirmed by you; grouping would be a one-line sort.
13. **Sandbox stays on**, with only the outgoing-network entitlement. It is the Xcode default, it is unrestricted (M1), and iOS is always sandboxed. Escape hatch if the keychain misbehaves in step 2.2: turn the sandbox off.
14. **No paid Apple account is needed for anything here.** The one cost of the free route is rebuilding once a year when the certificate expires (M3).
15. **Logic lives in a local Swift package (`TodoCore`)**, the app target stays thin. `swift test` then runs all logic tests in seconds without Xcode, and the same package can back the iOS app later.
16. **Cache is one JSON file**, not SwiftData. The dataset is a few dozen tasks; a file is trivially testable and has no migrations.
17. **V1 quick-add takes a title only.** Syntax for importance and dates is V2.

Added on 2026-11-14 with your answers and the "public repository" requirement:

18. ⚠ **English repository, UI in English and French.** This replaces the French-only UI of the first version of this plan. English is the development language, French is a translation in a String Catalog, and macOS picks the language from the system settings (any other system language gets English). `TodoCore` contains no user-visible string: it returns values (enums, dates, counts) and the app target turns them into text. Every string then sits in one catalog, and the package stays testable without a bundle.
19. **Dates, times and counts go through system formatters only.** No hard-coded locale, no format string such as `"dd MMMM"`, no hand-made "yesterday". Locale and calendar are parameters, so tests run the same code in `en_US` and `fr_FR` (P7).
20. **Per-developer values live in a git-ignored `Config/Local.xcconfig`**, next to a committed `Config/Local.example.xcconfig`. It holds the Entra client ID and, my addition, your Apple team ID. The team ID is a 10-character code Apple gave your Apple account when you signed in to Xcode (your "Personal Team"); Xcode uses it to sign the app, and by default writes it into the project file, which is committed. Left there, it would be published with the repository and every fork would have to edit the project file to put its own. A client ID is not a secret: it ships inside every native app. The reason to keep it out is that each clone must use its own registration, so that nobody else's requests count against yours. Settled in step 1.1: once Development Team is deleted at both the project and the target level (§5B B9), Xcode leaves it out and takes it from `Local.xcconfig`. `make check` refuses it in the project file, like any value of `Local.xcconfig`; if Xcode ever writes it back, delete it again the same way.
21. **Tokens never touch the repository.** The app keeps the refresh token in the Keychain and nowhere else. The spike keeps its token and its raw API responses in `~/Library/Application Support/`, outside the working tree, so no `.gitignore` mistake can publish them. Only sanitized fixtures are committed. A scan (`make check`, also a pre-commit hook) blocks token-shaped strings, the values of `Local.xcconfig` and email addresses (§4.8).
22. **One name, one identifier.** The display name is the build setting `APP_DISPLAY_NAME` in `Config/App.xcconfig` and is written nowhere else: the Makefile reads it from there, the UI reads it from the bundle. The bundle identifier `com.remibrenaut.todomenubar` is the permanent technical identity; the keychain item, the logger subsystem and the OAuth redirect scheme derive from it. `TodoMenuBar` stays as the internal codename of the Xcode project, target, scheme and source folder: no user ever sees it, so it never has to change (§4.8).
23. ⚠ **The redirect URI becomes `com.remibrenaut.todomenubar://auth`** (it was `todomenubar://auth`). It is the bundle identifier used as scheme, which is what RFC 8252 asks for (P8), and it removes a second hand-picked name. If you already created the app registration, replace the redirect URI there.
24. **Tasks due today are part of the mirror.** Your To Do shows them in My Day automatically. E12 showed that the My Day feed does not contain them, so the provider adds them from Graph (decision 29, §4.4).
25. **A public repository that uses the undocumented endpoint.** What gets published is source code. No built app is distributed (it could not be notarized without a paid account anyway), nobody shares a client ID, and the README says the project is unofficial, not affiliated with Microsoft, and relies on an endpoint Microsoft may change or close. The projects in §10 are public on the same terms.

Added on 2026-11-15 with the results of M0 (`docs/spike-results.md`) and your answers:

26. **Mode A.** The undocumented endpoint works with your account, for reading and for writing. The plan goes ahead as written, with the corrections below.
27. **A task added by the app goes to the top of My Day**, as on the phone. The app writes `CommittedOrder` in the same call as `CommittedDay`: the current top value plus one hour, or the current time plus one hour when My Day has no ordered task. Your reason: the same behaviour everywhere. Without it the task would sit at the bottom (S4).
28. **No `x-anchormailbox` header.** The phone refreshes at once without it (S8), so the app never touches the account's CID.
29. **Tasks due today come from Graph, one request per list, two at a time.** The feed leaves them out (S10) and Graph has no cross-list query (G4). Batching was measured and rejected (G15). Two at a time, not three: a feed refresh and a write can run at the same moment, and 2 + 2 stays within the mailbox limit of 4 (G9). This is the one exception to "requests are serial". My addition: the sweep runs when the panel opens and every 5 minutes, not every minute, because due dates change rarely and it costs one request per list. Tell me if you want it more often. Changed with you on 2026-12-07: the panel's openings sweep each time, no longer only once a minute (§4.4).
30. **A clickable title opens a search for that title in the To Do Mac app** (`ms-to-do://search/…`). No link opens a task directly there (M11). The web link does, but you do not want the browser as a third place next to the panel and the Mac app.
31. **The due day is read differently from each API** (G12). From Substrate: `DueDate`, as is. From Graph: the UTC day of `dueDateTime` plus 12 hours. That undoes "local midnight converted to UTC" for any time zone between UTC−11 and UTC+12, without knowing where the date was set, so it survives travel. The Graph string is never cut at the tenth character. My addition; only Paris values (`T22:00`, `T23:00`) were seen in M0.
32. **The app names the two built-in lists itself**, from `wellknownListName`, in the UI language (G14).
33. **The completed day is not used by the app.** The "Completed" section is what the feed returns for the day, so the UTC-day quirk of G13 has no effect, and the app sends no `completedDateTime`.

---

## 3. UI mockups

The mockups show the English (base) text. §3.5 lists every string with its French translation: with the Mac in French you get the same screens in French. Dates and times are whatever the system formatters produce for the current locale (P7). Panel width is fixed at 340 pt, height grows to about 480 pt then scrolls.

### 3.1 Panel

```
┌────────────────────────────────────────────┐
│  My Day                       3 remaining  │
│  Saturday, November 14                     │
├────────────────────────────────────────────┤
│ ○  Hand in the compilers assignment     ☆  │
│    Due yesterday · School                  │  ← red when overdue
│ ○  Email the internship supervisor      ★  │
│    Due today · 🔔 2:00 PM                  │
│ ○  Book a doctor's appointment          ☆  │
│ ○  Clean the flat                       ☆  │
│                                            │
│ ⌄ Completed (2)                            │  ← collapsed by default
│ ◉  B̶u̶y̶ ̶c̶o̶f̶f̶e̶e̶                              │
│ ◉  C̶a̶l̶l̶ ̶t̶h̶e̶ ̶b̶a̶n̶k̶                           │
├────────────────────────────────────────────┤
│ ＋  Add a task                             │
├────────────────────────────────────────────┤
│ ↗ Open To Do    ● Synced 12 sec. ago    ⚙  │
└────────────────────────────────────────────┘
```

- Order: as in the official apps. Tasks ordered in My Day first; tasks that are only due today come last among the open tasks (§4.4). A task added from the panel appears at the top (decision 27).
- While the panel lists the tasks due today and overdue instead of My Day (§4.4: chosen in the settings, or the automatic fallback), its title is "Today", the most overdue tasks come first, and a task added there shows "Due today" at the top until the refresh puts it among the others (step 6.2).
- Second line of a row appears only when there is something to show: due date (if set), reminder (if on), list name (if not the default list). The reminder shows its time when it rings today, its day ("tomorrow", "Fri, Nov 20") when it rings later, and nothing once it has rung on an earlier day: Microsoft leaves a reminder on after it rings, and the reminders of the M0 feed rang months before (step 3.7). Completed rows have no star.
- The due date reads "Due yesterday", "Due today" or "Due tomorrow" for those three days, otherwise a short date ("Due Fri, Nov 20", in French "Échéance : ven. 20 nov.").
- The star is display-only in V1.
- A snapshot of an earlier day (the cache at launch, or the tasks on screen at midnight) is greyed, the "remaining" count with it, until a refresh brings today's. The header's date is today's.
- Checking a task strikes it through at once, leaves it in place for 1.5 s, then moves it to "Completed". Unchecking there brings it back at once to its place among the open tasks, by the order of the list (My Day's, or the due dates'), below the tasks just added in the panel; until step 6.6 it went last, then jumped to its place a second or two later, at the refresh.
- Clicking a title, or the line under it, opens the To Do app on a search for that title (decision 30): M0 found no link that opens a task directly. The pointer turns into a pointing hand there, and the tooltip says "Search for this task in To Do". The panel closes as To Do opens, as it does after "Open To Do" (your choice in step 6.5). Without the To Do app, nothing happens, and the panel stays.
- A change Microsoft refused for good (§4.6) adds a line under its row: "⚠ Could not save · Retry" (red), or "⚠ Not in My Day · Retry" (orange) for a new task created in its list that My Day refused. A refused tick shows the task as the snapshot has it; a refused new task stays on top with its title, and cannot be ticked until "Retry" has sent it. The line goes with "Retry", with a new tick or untick of the task, at the next day, or at sign-out; it is not kept across a quit (step 4.5). A change waiting to be sent looks like any other: most are answered in well under a second, and the indicator says why one waits longer.

Other states of the list area:

```
  My Day is empty                         Everything done
┌────────────────────────────────┐      ┌────────────────────────────────┐
│                                │      │              ✓                 │
│   My Day is empty.             │      │   All done for today!          │
│   Add your first task below.   │      │                                │
│                                │      │ ⌄ Completed (4)                │
└────────────────────────────────┘      └────────────────────────────────┘

  Signed out                              Fallback active (banner above the list)
┌────────────────────────────────┐      ┌────────────────────────────────┐
│   Sign in with your personal   │      │ ⚠ My Day is unavailable:       │
│   Microsoft account.           │      │   showing tasks by due date    │
│                                │      ├────────────────────────────────┤
│         [ Sign In… ]           │      │ ○ …                            │
└────────────────────────────────┘      └────────────────────────────────┘
```

The banner shows only while the tasks stand in for My Day because its feed failed (the automatic fallback of §4.4), not when the person chose them in the settings; in both cases the title is "Today". With no task due, the list area says "No tasks for today." instead of "My Day is empty." (step 6.2).

"Add your first task below." points to the add field, which is there whenever someone is signed in. Before the first snapshot after a sign-in, the area shows a spinner while the indicator says "Syncing…", unless a task was added meanwhile: it shows at once, alone.

When the app gave up changes that could not reach Microsoft within 24 hours (§4.6), a line above the list says "⚠ A change older than 24 hours could not be sent" until the panel closes (step 4.4).

One more state, seen only on a fresh clone: when no client ID is configured, the panel shows "No client ID configured. See the README." instead of the sign-in button.

Sync indicator states (bottom bar): `● Synced 12 sec. ago` (green) · `◌ Syncing…` · `● Offline` (grey) · `● Error · retrying in 30 sec.` (orange) · `● Sign-in required` (red; a click opens the settings, where the account says "Sign-in required" next to a Sign In… button, step 4.5). The watchdog of §4.5 (`SyncStatus.stalled`) is orange too: `● Last sync: 12 min. ago`, the words of the settings, or `● Not synced yet` when nothing has worked since launch (chosen in step 3.7). The times count every second; a time within a second reads "now" ("Synced now", "Error · retrying now"). After a success, "Syncing…" shows only once a refresh has lasted a second: the poll every 15 s takes about 50 ms and would make it flash.

Keyboard: the panel opens with the keyboard on the list and no task highlighted. You open the panel with the mouse and mostly click, so the highlight shows only once an arrow key is pressed: ↓ highlights the first task, ↑ the last, and the next opening starts with none again (your choice in step 6.1). ↑/↓ move the selection, which stops at both ends, and the list scrolls to show it. Space checks or unchecks the selected task, or opens or closes "Completed" from its title, which is how the keyboard reaches a completed task. A ticked task that moves to "Completed" leaves the selection on the row that takes its place, so Space can tick the next one. Return searches for the task in the To Do app, or opens or closes "Completed" from its title (step 6.5), Tab and Shift-Tab go between the list and the add field, Esc closes. With no task, the keyboard is in the add field.

### 3.2 Quick-add popup

```
        ╭──────────────────────────────────────────────────────╮
        │  ✓   New task for today…                             │
        ├──────────────────────────────────────────────────────┤
        │  ↩ Add to My Day                          esc Cancel │
        ╰──────────────────────────────────────────────────────╯
```

Centered on the screen that has the mouse, about 560 pt wide, above all windows and full-screen apps, in Liquid Glass. The hints sit inside the glass, under the field: printed straight over another app they would be unreadable (step 5.2). It appears on the shortcut's key down and takes the keyboard once its keys are released; the app you were in stays the active one (M19). Return adds the task: "Added" takes the field's place for 300 ms, its check mark turned green, then the popup closes. Return on a blank field does nothing. Esc, the shortcut again, or clicking elsewhere closes, and the next opening starts empty. Offline, it still closes and the task is sent when the network returns. Signed out, "Sign in from Settings" takes the field's place and the Return hint goes; without a client ID, "No client ID configured. See the README." A text pasted with line breaks gives one title: each line break, with the spaces around it, becomes one space, in the panel's field too (step 5.3). The popup keeps one size in every state.

### 3.3 Settings window

```
┌─ Settings ────────────────────────────────────────────────┐
│  Account                                                  │
│    Microsoft account     name@example.com                 │
│                                           [ Sign Out ]    │
│                                                           │
│  Display                                                  │
│    Today's tasks         (•) My Day (To Do)               │
│                          ( ) Due today and overdue        │
│    New tasks go to       [ Tasks                    ⌄ ]   │
│    [✓] Include tasks due today                            │
│    [✓] Show completed tasks                               │
│    [ ] Show the remaining count in the menu bar           │
│                                                           │
│  Shortcut                                                 │
│    Quick add             [  ⌃⌥T   ✕ ]                     │
│                                                           │
│  General                                                  │
│    [✓] Open at login                                      │
│    Last sync: 12 sec. ago                  [ Refresh ]    │
│                                   [ Quit TodoMenuBar ]    │
└───────────────────────────────────────────────────────────┘
```

One pane, no tabs. Not resizable. While Microsoft asks for the sign-in again (the indicator's "Sign-in required"), the Account section shows that line in red with a Sign In… button above Sign Out: signing in again keeps the changes waiting to be sent, where Sign Out drops them (§4.3, step 4.5). The Quit button shows the app's name, read from the bundle (§4.8). Drawn as a grouped form (`.formStyle(.grouped)`, the look of System Settings), so the on/off settings are switches rather than the checkboxes of the sketch, and the two sources of "Today's tasks" sit side by side when they fit, one above the other when they do not (the French labels do not). "Include tasks due today" is on by default: the My Day feed leaves those tasks out, and the app adds them as the official apps do (E12, §4.4). "Today's tasks" works from step 6.2 and is kept across launches: "My Day (To Do)" keeps the automatic fallback of §4.4, "Due today and overdue" never asks the feed.

The other display settings work from step 6.3, are kept across launches, and show in the panel at once. "New tasks go to" offers "Tasks", the default list under the app's name for it (decision 32), then the lists the person made, by name; not the flagged emails, where To Do adds no task. The lists are those the settings read when they open (the account row's list count); before that read, the choice made earlier shows alone, under the name it had then. A task takes the list chosen when it is added, from the panel or the popup, and keeps it if the choice changes before it is sent; a list deleted since gives way to "Tasks" (§4.6), and the picker then shows "Tasks". "Include tasks due today" is greyed while "Due today and overdue" is chosen, which lists them anyway; turned off, the panel drops them at once, and turned on, they come back with the sweep the change starts. "Show completed tasks" off removes the "Completed" section: a ticked task leaves the list after its 1.5 s. The count in the menu bar is the header's "remaining" number, shown when the header shows it. "Refresh" reads everything at once, the sweep for tasks due today included, as the panel's opening does, unless that sweep failed less than a minute ago (§4.4, §4.5); "Last sync" is the time the tasks on screen were read, the abbreviated relative style of the indicator (P7), counting every second, so at launch that of the snapshot the last session saved, and a dash while signed out.

"Open at login" works from step 6.4. It shows what macOS says (`SMAppService.mainApp.status`, M10), read at each opening of the window and each time the app comes back to the front; the app keeps no copy of it, so a change made in System Settings shows too. Only the copy in /Applications, where `make install` puts it, can switch it: elsewhere (the Debug build of `make run`, which has the same bundle identifier) it is greyed, with "Available only to the copy in the Applications folder." under it. Switched off in System Settings, it is greyed with "Switched off in System Settings." under it and an "Open System Settings" button, which opens Login Items, the only place it can be switched on again.

### 3.4 Menu-bar icon

The check of the To Do logo, in one colour: two bars with nearly square corners, no background, template image. Its proportions were measured on the To Do app's icon after step 1.3, at your request: both bars have the same thickness t, the short one is 2t long, the long one 3t, their outer sides meet at the bottom corner, and the corners are rounded by 0.18t. The long bar is drawn over the end of the short one. Source (18 × 18 pt, t = 4.4 pt), in `TodoMenuBar/Assets.xcassets/MenuBarIcon.imageset/`:

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18" fill="#000">
  <g transform="translate(7.44 15.22) rotate(-45)">
    <rect x="0" y="-8.8" width="4.4" height="8.8" rx="0.8" opacity="0.5"/>
    <rect x="0" y="-4.4" width="13.2" height="4.4" rx="0.8"/>
  </g>
</svg>
```

A template image keeps only the alpha channel, so the two opacities become two shades in light, dark and highlighted menu bars. The short bar is the lighter one, the reverse of the logo on a white background, where it is the darker blue: in one colour, the long bar must stay fully opaque to cover the end of the short one; a lighter long bar would let the short one show through where they overlap. Opacity is set with `opacity`, which the asset compiler honours (M14). The optional count is a `Text` next to the image, in the label of the `MenuBarExtra`; macOS draws both (step 6.3: the status item is 36 pt wide with the icon alone, 51 pt with the count).

### 3.5 Strings (English base → French)

The String Catalog key is the English text. `%@` is filled by a system formatter or by data, `%lld` is a count and uses plural variants in the catalog. This table is the seed of the catalog; the catalog is the reference once it exists.

| Where | English (key) | French |
| --- | --- | --- |
| Panel header | My Day | Ma journée |
| Panel header, fallback source | Today | Aujourd’hui |
| Panel header | %lld remaining | %lld restante · %lld restantes |
| Task row | Due %@ | Échéance : %@ |
| Task row | Not in My Day | Pas dans Ma journée |
| Task row, VoiceOver label of the star | Important | Importante |
| Task row, tooltip and VoiceOver label of the checkbox | Mark as completed | Marquer comme terminée |
| Task row, the same on a completed task | Mark as not completed | Marquer comme non terminée |
| Task row, tooltip and VoiceOver hint of the title | Search for this task in To Do | Rechercher cette tâche dans To Do |
| Task row | Could not save | Échec de l’enregistrement |
| Task row | Retry | Réessayer |
| Built-in list names | Tasks | Tâches |
| Built-in list names | Flagged email | Courrier signalé |
| Section | Completed (%lld) | Terminées (%lld) |
| Add field | Add a task | Ajouter une tâche |
| Empty state | My Day is empty. | Ma journée est vide. |
| Empty state | Add your first task below. | Ajoutez votre première tâche ci-dessous. |
| Empty state | All done for today! | Tout est fait pour aujourd’hui ! |
| Empty state, tasks by due date | No tasks for today. | Aucune tâche pour aujourd’hui. |
| Signed out | Sign in with your personal Microsoft account. | Connectez-vous à votre compte Microsoft personnel. |
| Signed out, settings | Sign In… | Se connecter… |
| Sign-in failed | Microsoft could not be reached. Check your connection. | Impossible de joindre Microsoft. Vérifiez votre connexion. |
| Sign-in failed | Only a personal Microsoft account can sign in. | Seul un compte Microsoft personnel peut se connecter. |
| Sign-in failed | Sign-in failed. Try again. | Échec de la connexion. Réessayez. |
| Sign-out failed | Sign-out failed. Try again. | Échec de la déconnexion. Réessayez. |
| Not configured | No client ID configured. See the README. | Aucun identifiant client configuré. Voir le README. |
| Banner | My Day is unavailable: showing tasks by due date | Ma journée indisponible : tâches affichées par échéance |
| Bottom bar | Open To Do | Ouvrir To Do |
| Bottom bar | Synced %@ | Synchronisé %@ |
| Bottom bar | Syncing… | Synchronisation… |
| Bottom bar | Offline | Hors ligne |
| Bottom bar | Error · retrying %@ | Erreur · nouvel essai %@ |
| Bottom bar | Sign-in required | Reconnexion requise |
| Bottom bar, tooltip of "Sign-in required" | Open the settings to sign in again | Ouvrir les réglages pour vous reconnecter |
| Bottom bar, watchdog | Last sync: %@ | Dernière synchro : %@ |
| Bottom bar, watchdog | Not synced yet | Pas encore synchronisé |
| Notice | A change older than 24 hours could not be sent | Une modification de plus de 24 h n’a pas pu être envoyée |
| Quick add | New task for today… | Nouvelle tâche pour aujourd’hui… |
| Quick add | Add to My Day | Ajouter à Ma journée |
| Quick add | Cancel | Annuler |
| Quick add | Added | Ajouté |
| Quick add, signed out | Sign in from Settings | Connectez-vous dans les réglages |
| Settings | Settings | Réglages |
| Settings | Account | Compte |
| Settings | Microsoft account | Compte Microsoft |
| Settings | Sign Out | Se déconnecter |
| Settings | Display | Affichage |
| Settings | Today's tasks | Tâches du jour |
| Settings | My Day (To Do) | Ma journée (To Do) |
| Settings | Due today and overdue | Échéances : aujourd’hui et en retard |
| Settings | New tasks go to | Nouvelles tâches dans |
| Settings | Include tasks due today | Inclure les tâches à échéance aujourd’hui |
| Settings | Show completed tasks | Afficher les tâches terminées |
| Settings | Show the remaining count in the menu bar | Afficher le nombre restant dans la barre des menus |
| Settings | Shortcut | Raccourci |
| Settings | Quick add | Ajout rapide |
| Settings | General | Général |
| Settings | Open at login | Ouvrir à la connexion |
| Settings, under "Open at login" outside /Applications | Available only to the copy in the Applications folder. | Disponible seulement pour la copie du dossier Applications. |
| Settings, under "Open at login" blocked by the system | Switched off in System Settings. | Désactivé dans Réglages Système. |
| Settings | Open System Settings | Ouvrir Réglages Système |
| Settings | Last sync: %@ | Dernière synchro : %@ |
| Settings | Refresh | Actualiser |
| Settings | Quit %@ | Quitter %@ |

The French addresses the user as "vous" (your choice), and uses the infinitive for buttons and menu items, as macOS does. It puts a no-break space (U+00A0) before ":", "!" and "?", so that a line never starts with one of them; in the catalog it looks like a plain space. Task titles and list names are shown as Microsoft returns them; only the two built-in list names above are translated by the app (E14 showed it is needed: Graph names the default list in the account's language and the flagged-email list in English).

---

## 4. Architecture

### 4.1 Layout

```
<repo>/                             the folder name is free: nothing refers to it
├── PLAN.md  CLAUDE.md  README.md  LICENSE  Makefile  .gitignore
├── Config/
│   ├── App.xcconfig                committed: display name, includes Local.xcconfig
│   ├── Local.example.xcconfig      committed: template for the file below
│   └── Local.xcconfig              git-ignored: client ID, Apple team ID
├── scripts/                        check_repo.py, check_strings.py (Python 3.9, standard library)
├── .githooks/pre-commit            runs check_repo.py on the staged files
├── TodoMenuBar.xcodeproj
├── TodoMenuBar/                    app target: scenes, views, AppKit glue only
│   ├── TodoMenuBarApp.swift        @main, MenuBarExtra + Window scenes
│   ├── AppEnvironment.swift        builds and wires the TodoCore objects
│   ├── AppConfig.swift             reads client ID, app name and bundle ID from the bundle
│   ├── Panel/                      PanelView, TaskRow, AddTaskField, SyncIndicator, MyDayUnavailableBanner
│   ├── QuickAdd/                   ShortcutNames, QuickAddPanel (NSPanel), QuickAddView, QuickAddController
│   ├── Settings/                   SettingsView, AccountRows, DisplayRows, SettingsWindowBehavior
│   ├── Platform/                   WebAuthentication, SystemTriggers, LoginItem, SingleCopy, ToDoAppLauncher
│   ├── Assets.xcassets             MenuBarIcon (SVG, template)
│   ├── Info.plist                  created by Xcode for the one custom key (§5B B5)
│   └── Localizable.xcstrings       every user-visible string, English + French
├── Packages/TodoCore/              pure logic: no SwiftUI, no AppKit, no user-visible string
│   ├── Sources/TodoCore/
│   │   ├── Models/                 TodoTask, TaskList, LocalDay, TodaySnapshot, SyncStatus, TaskDetails, ToDoSearchLink
│   │   ├── Formatting/             DayText, TimeText: system formatters with an injected locale; InterfaceLocale
│   │   ├── Auth/                   PKCE, OAuthClient, OAuthModels, TokenStore, AccessTokenProvider
│   │   ├── Net/                    HTTPClient, AuthorizedClient, RetryPolicy, GraphAPI, GraphDTO, WireValues
│   │   ├── Substrate/              SubstrateAPI, SubstrateDTO   ← all undocumented code
│   │   ├── Today/                  MyDayService and SubstrateMyDayService, TodayProvider and its two
│   │   │                           implementations, DueTaskSweep (the due-today sweep, two lists at a time),
│   │   │                           FallbackPolicy (when My Day gives way to due dates, when it is tried again)
│   │   ├── Sync/                   SyncEngine, PendingOperation, Overlay, Outbox, SnapshotStore, TaskWriter
│   │   └── Store/                  AccountStore, TodayStore (@Observable, @MainActor), RowSelection, Preferences, RunningCopy
│   └── Tests/TodoCoreTests/        Swift Testing + Fixtures/*.json
├── spike/                          M0 Python script and sanitized fixtures
└── docs/                           journal.md (what each session did, chose and rejected), spike-results.md,
                                    test-matrix.md (the resilience checks of step 6.6, and how to read the log)

Outside the repository: ~/Library/Application Support/com.remibrenaut.todomenubar.spike/
                        (the spike's token and raw API responses)
Local only, git-ignored: PLAN_PROMPT.md (the private brief), Config/Local.xcconfig, build.noindex/
```

### 4.2 Data flow

```
 PanelView / QuickAddView / SettingsView          (SwiftUI, app target)
        │ read state, call intents (toggle, add, refresh)
        ▼
 TodayStore   @MainActor @Observable
        │ visible = Overlay(pendingOps, on: snapshot): the tasks, and which are pending
        ├─ SnapshotStore (snapshot.json): read at launch, written at each snapshot
        ├─ Outbox (outbox.json): the operations not answered, read at launch, written at each change
        ▼ the engine watches the queue of pending operations, takes them one by one
 SyncEngine   actor: one refresh at a time, one write at a time
   ├─ FallbackPolicy: which of the two providers a refresh reads (§4.4)
   ├─ TodayProvider ──► MyDayFeedProvider ─► MyDayService ─► SubstrateAPI   (undocumented)
   │                │                   └──► lists, DueTaskSweep ─► GraphAPI (official)
   │                └► DueDateProvider ─────► lists, DueTaskSweep ► GraphAPI (official)
   ├─ writes: complete / create / due date ────────────────► GraphAPI        (official)
   │          add to My Day ───────────► MyDayService ─────► SubstrateAPI   (undocumented)
   └─ AccessTokenProvider (actor) ─► OAuthClient ─► TokenStore (Keychain)
        ▼
 AuthorizedClient: bearer per API, host allow-list, one retry on 401 ─► RetryPolicy (classify, Retry-After)
        ▼
 HTTPClient: URLSession, 15 s timeout, no redirects
```

The undocumented surface is exactly two calls, both behind this protocol:

```swift
public protocol MyDayService: Sendable {
    func tasks(for day: LocalDay) async throws -> [TodoTask]
    /// `day: nil` removes the task from My Day. `order` is `CommittedOrder`: set when adding (decision 27).
    func setMyDay(_ day: LocalDay?, order: Date?, taskID: String, listID: String) async throws
}
```

If Microsoft breaks it, either write another `MyDayService` or let the app fall back to `DueDateProvider`. No view and no other module imports anything from `Substrate/`. Step 3.4 wrote the read (`tasks(for:)`), step 4.3 the write (`setMyDay`).

### 4.3 Authentication

- Authority: `https://login.microsoftonline.com/consumers/oauth2/v2.0` (`/authorize`, `/token`).
- Public client, authorization code + PKCE (S256), `state` checked, redirect URI `<bundle identifier>://auth`, which is `com.remibrenaut.todomenubar://auth` (decision 23).
- The client ID comes from the build: `Config/Local.xcconfig` → build setting `MS_CLIENT_ID` → `Info.plist` key `MSClientID` → `AppConfig`. When it is empty or still the placeholder, the app shows "No client ID configured" and sends nothing.
- Scopes at sign-in: `openid profile offline_access https://graph.microsoft.com/Tasks.ReadWrite https://outlook.office.com/Tasks.ReadWrite`. One consent covers both APIs; access tokens are then requested per API with the refresh token (A3). Confirmed in M0 (E1, E2).
- `ASWebAuthenticationSession` through SwiftUI's `WebAuthenticationSession` (the `webAuthenticationSession` environment action), with `.customScheme(<bundle identifier>)` and the `.ephemeral` browser session, presented over the settings window. No URL scheme entry is needed in `Info.plist`.
- Storage: only the refresh token is persisted, as a generic-password item in the login keychain whose service is the bundle identifier (no access group, no data-protection keychain, so no entitlement). Access tokens live in memory. No token is ever written to a file, to `UserDefaults` or to a log. The account's username (`preferred_username`), shown in the settings, is kept in `UserDefaults` while signed in: it is not a secret, and the keychain item holds the token only. The tasks of the snapshot cache (§4.5) exist only while someone is signed in too: Sign Out deletes `snapshot.json` and `outbox.json` once the token is deleted, and so does a launch that finds no token (steps 3.5, 4.4): changes not sent yet are dropped with the tasks.
- `AccessTokenProvider` is an actor: it caches one access token per resource, refreshes 5 minutes before expiry, serializes refreshes, and always saves the rotated refresh token before returning.
- **The school account can never be used**, by four independent guards:
  1. the app registration accepts personal accounts only;
  2. the `/consumers` authority rejects work and school accounts server-side;
  3. the ephemeral browser session ignores any school-account session the default browser already holds (Chrome on this Mac, M21);
  4. after sign-in the app checks `tid == 9188040d-6c67-4c5b-b112-36a304b66dad` and discards the tokens otherwise.
- `invalid_grant` on refresh (90 days unused, password change, revoked) puts the app in the "Sign-in required" state; queued writes are kept. The refresh token is not deleted then: a consent error can concern Substrate alone, and Graph then still works (the fallback of §4.4). The access tokens of both APIs are forgotten, though (step 6.6): one minted before a revocation works for up to an hour, and a Graph token still in memory made a revoked account look like My Day alone refused, the panel listing tasks by due date instead of saying "Sign-in required". Forgotten, the other API's next request asks Microsoft, which answers for it too: one token request more when only a consent of Substrate is missing. Only a new sign-in replaces it, and Sign Out deletes it. That sign-in is offered in the settings while still signed in (step 4.5): the engine stops while Microsoft's page is open and starts again after it, and the tasks and the changes not sent stay if the account is the same one (the same username as before), so that they go through; another account, or one whose name the app does not know, gets them forgotten. A failed or abandoned attempt leaves the account signed in as it was.

### 4.4 "Today" providers

`TodayProvider` returns a `TodaySnapshot` (day, tasks, source, fetchedAt).

- **MyDayFeedProvider (Mode A, default).** One Substrate request for the local day, with `date` always explicit; maps the tasks. Order of the open tasks, as in the official apps (S4, S10): tasks with a `CommittedOrder`, descending; then the tasks without one, tasks due today included, oldest first. That last rule fits the single case seen in M0 and is not settled. A task whose creation date is unknown comes after the dated ones. Completed tasks go to their own section, after the open ones, in the feed's order. List names come from Graph `GET /me/todo/lists`, cached for 6 hours and refreshed when an unknown list ID appears, once: an ID that the new read lacks too (a list shared with the account, or deleted) waits for the 6-hour read. A failed read leaves the names out, never the tasks. The snapshot carries the lists of its tasks (`TodaySnapshot.lists`), so that the cache has the names at launch; the two built-in lists get the app's own names (decision 32).
- **Tasks due today (decisions 24 and 29).** The feed does not contain them (E12). When "Include tasks due today" is on (the default), the provider also asks Graph, for each list except `flaggedEmails`: `GET /tasks?$filter=dueDateTime/dateTime ge '<day − 1>T12:00:00Z' and dueDateTime/dateTime le '<day>T11:59:59Z'`, following `@odata.nextLink`: open and completed tasks, since the official apps keep a ticked task due today among My Day's completed ones (S10; the sweep asked for open tasks only until the check of step 6.2 found it). The window is the one of decision 31, and its lower bound also keeps undated tasks out (G11). The provider drops the tasks already in the feed and appends the rest. Two requests at a time; the sweep gives way to writes and to the feed. It runs every 5 minutes, and at once when the panel opens or at the settings' Refresh; within 60 s of a sweep that failed, which may have been a server asking to wait, none runs. When the panel opens or at Refresh, the lists that hold the tasks due today on screen, a request or a few, are read before the others, and their snapshot shows at once: a task due today ticked or unticked on the phone shows in well under a second instead of 3 to 4 (the owner's choice on 2026-12-07). Not the lists of tasks that are also in My Day, which the feed reads anyway. A failure of that first read counts as a failed sweep. The lists read keep their new tasks for the next refreshes, but not the sweep's time, which goes by whole sweeps. Until step 6.3 the panel's openings, and at first Refresh, swept only once the last sweep was 60 s old: a task due today ticked or unticked on another device just before took that minute to show. The owner chose a sweep at each opening on 2026-12-07: about 35 Graph requests, which the panel does not wait for, against a limit of 10,000 per 10 minutes (G9). Between sweeps the last result is kept, in the snapshot too, so the panel is complete at once, with the app's confirmed writes applied over it until a sweep that started after them (`apply(_:toTask:)`, step 4.2). A refresh therefore hands over one to three snapshots (`TodayProvider.snapshots(for:urgency:)`): the first as soon as the feed has answered, with the last sweep's tasks; when someone is looking (the panel opening, Refresh), one once the lists of the tasks due today on screen are read again; and the last once the whole sweep has run, so the feed never waits for the sweep. A failed sweep does not fail the refresh: its last result stays, and the next sweep starts a minute later at the earliest, which is also the longest `Retry-After` the app honours. The provider reads the due day of what Graph returns with the rule of decision 31 and keeps only the tasks due that day, whatever the server's filter does at the edges of the window; the completed ones go to "Completed". Turning the setting off forgets the last sweep. It stays on the official API, so the undocumented surface does not grow. Whether the official apps also show flagged emails due today is not known.
- **DueDateProvider (Mode B, fallback).** The same sweep with the window opened downwards: `status ne 'completed' and dueDateTime/dateTime ge '2000-01-01T00:00:00Z' and dueDateTime/dateTime le '<day>T11:59:59Z'`. The server then returns the open tasks due today or earlier (G11). Tasks completed during the session stay visible from local knowledge. Done in step 6.2: it reads the lists, then sweeps them all but the flagged emails, at each refresh: one snapshot, after the sweep, since nothing faster defines the day, and a failure of the lists or of any list fails the refresh. It keeps the open tasks whose due day (decision 31) is today or earlier, most overdue first, then oldest first. A task the app ticked stays among the completed ones, the latest first, for the rest of the day, unless a later read finds it open again (unticked on the phone); a change confirmed while a read ran wins over what that read found, as in Mode A. A quit does not lose them, your choice in step 6.2: the provider takes them back from the snapshot the last session saved. Tasks ticked on another device do not show: asking Graph for them would cost a request per list more, with a filter on the completed date M0 did not try.
- **Automatic fallback.** Three consecutive *structural* failures of the feed (HTTP 400, 403, 404, 410, a decoding failure, or a consent error) switch the session to `DueDateProvider` and show the banner. The feed is probed again every 30 minutes. Transient failures (network, timeout, 429, 5xx) never trigger the switch; the last snapshot stays on screen. Settled in step 6.2 (`FallbackPolicy`, `SyncEngine`): "consecutive" means with no read of the feed that works in between; a transient failure neither counts nor breaks the run, so a network that comes and goes cannot hold a broken feed in place. The refresh that makes the third failure reads the official source at once, as does a probe that fails; the first probe that works brings My Day back. A consent error comes as a refused sign-in of the feed (`.auth`), which alone would ask for a sign-in: the engine then reads the official source in the same refresh, and if Graph answers, only the undocumented API was refused, the tasks by due date show at once, and the refusal counts toward the switch; if Graph refuses too, the account needs a sign-in, as before. Decided with you in step 6.6: a feed whose host cannot be reached at all (name not found, connection refused: `RetryPolicy.isUnreachableHost`), on a Mac that says it is online, is handled the same way: a host blocked on the Mac or on its network, or taken away, while Graph answers, is My Day unavailable, and the panel had better list something true than yesterday's tasks, greyed. If Graph fails too, it is the network, and nothing counts; a timeout, a lost connection, or a Mac offline never ask Graph. The fallback lasts for the session: a sign-out, a launch, or a choice in the settings starts again from My Day.
- **The settings' choice** ("Today's tasks", §3.3, `Preferences`, kept in `UserDefaults`): "My Day (To Do)" is My Day with the automatic fallback; "Due today and overdue" reads `DueDateProvider` only and never asks the feed. Each snapshot says which it is (`TodaySnapshot.Source`: `myDay`, `dueDate` chosen, `dueDateFallback`), so the panel's title and banner follow the tasks on screen, the cache's included.

`LocalDay` is a year-month-day value built from `Calendar.current`, never from a UTC date (S5: the server's default day is UTC, which is wrong between midnight and 01:00 or 02:00 in Paris).

### 4.5 Sync

- `SyncEngine.refresh(reason:)` coalesces: a second call while one is running joins it. Four need newer data than the running refresh reads, and get one more refresh after it instead, shared by all of them: a write, a new day, the person's request (step 6.3), and a request more urgent than the running refresh for the sweep (`ReadUrgency.now`: the panel opening, or the person asking, sweeps at once, where a timer keeps its rhythm, §4.4). A refresh is a success as soon as its first snapshot is shown; the sweep that may follow does not hold "Syncing…" (step 3.6).
- The engine runs exactly while someone is signed in (`start()` and `stop()`, from `AccountStore.isSignedIn`). `stop()` cancels the refresh under way; a snapshot that still comes back is not shown, because the engine checks its session and, on the main actor at the moment of showing, that the account is still signed in. Showing it would save the cache again after the sign-out deleted it.
- Timers wait on a clock that stops while the Mac sleeps (`SuspendingClock`, step 6.6): the build of step 6.5, on a `ContinuousClock`, found every wait over at each *dark wake* of the night (macOS waking for a few seconds, screen off, about every 15 minutes), logged the watchdog each time and fired its poll then. The wake itself refreshes.
- Triggers: launch, panel appears, timer (15 s visible, 60 s hidden; 5 minutes hidden while reading the official source of §4.4, whose read costs a request per list, the rhythm of decision 29), `NSWorkspace.didWakeNotification`, `NWPathMonitor` becoming satisfied, `NSCalendarDayChanged`, 1.5 s after any successful write, at once after a write that finds its task deleted (§4.6), and at once when the person asks: the settings' Refresh, or "Include tasks due today" switched (step 6.3, the sweep included, with a refresh after one under way).
- Every request has a 15 s timeout. Requests are serial, with one exception: the due-today sweep sends two at a time (decision 29). Even with a refresh and a write running at the same moment, that is 4 at most, the mailbox limit (G9, G15).
- Backoff on failure: 2 s, 5 s, 15 s, 60 s, then every 5 minutes; `Retry-After` wins when present, shorter or longer. `AuthorizedClient` reads it on 429 and 503, caps it at 60 s and hands it on with the error; it does not wait itself (step 3.2). During that wait the engine ignores the triggers, and its timer tries again when the wait ends. After a refusal that only a sign-in fixes (`.auth`), the timer stops; the triggers still try. A refresh dropped without a sign-out (`.cancelled`) is no failure: the timer goes on. The indicator says "Offline" for a failure that means no connection at all (`RetryPolicy.isOffline`), "Error" for the others. When `NWPathMonitor` says the network is back, the backoff of refreshes and of writes starts again from 2 s, and the return gets a refresh of its own after one still out (step 6.6): after ten minutes offline the backoff was at 5 minutes, and a failure right after the return (Wi-Fi up a moment before the Internet) waited that long.
- Watchdog: if the machine is online and the last success (or the start, or the network's return) is older than 10 minutes of awake time, the indicator turns orange, and stays so until a success. Time offline showed as "Offline", and time asleep is not counted (step 6.6). It catches what the other states cannot show: a refresh that never ends, a "no connection" error on a Mac that says it is online, a timer that stopped. A failure is orange already and keeps its "retrying in…". With no persistent sync state there is nothing to repair: the next successful request is a full resync.
- Launch: `snapshot.json` is loaded synchronously so the panel has content on first open, then a refresh starts. A snapshot from another day is shown greyed until the first refresh. `TodayStore` owns the file: it reads it at launch and writes each snapshot it is given, on the main actor (0.3 ms for 45 tasks, step 3.5), so one writer can never save an older snapshot over a newer one. A file that cannot be decoded is deleted.

### 4.6 Writes, optimistic UI, offline, conflicts

- Every user action becomes a `PendingOperation` (`complete`, `uncomplete`, `create`, `addToMyDay`) in the outbox, and the UI applies it at once through `Overlay(ops, on: snapshot)`, a pure function that also says which rows are pending. A refresh that lands while an operation is in flight cannot make the row flicker, because the overlay is re-applied on the new snapshot.
- The outbox is `outbox.json`, next to `snapshot.json`, and `TodayStore` owns it as it owns the snapshot (step 4.4): the operations not answered yet, the one being sent first, saved on the main actor at each change and read back at launch, so a quit or a crash loses none. No file means nothing waits.
- `TodayStore` holds the operations: queued, the one being sent, and those Microsoft has answered for good. An answered one stays applied until a refresh that **started after the answer** brings its snapshot: a refresh already under way may have read before the write, and dropping the operation at the answer would flicker the row back until the next refresh (step 4.2).
- A change that undoes one still queued removes it instead of joining the queue: a tick and its untick made offline send nothing, and the server creates no occurrence of a recurring task (G16). Unless the snapshot changed meanwhile, so that removing it would not show what the person asked for: then both go.
- Operations run one at a time, oldest first. The engine watches a count of the operations the panel added, not the queue itself: its own changes to the queue (taking one, putting one back) must not wake it again, or a refusal would retry in a loop.
- A confirmed write is also handed to the provider (`TodayProvider.apply(_:toTask:)`), which applies it to what it keeps of earlier reads: the tasks due today of the last sweep (§4.4).
- `create` is one operation in two steps: Graph `POST` into its list (official, so the task can never be lost), then, through `MyDayService.setMyDay`, one Substrate `PATCH` with `CommittedDay` (the local day at sending, `YYYY-MM-DD`), `PostponedDay: null` and `CommittedOrder` (decision 27). M0 wrote the day and the order in separate calls; step 4.3 sends them together, and its check confirms it on the phone. Its list is the one chosen in the settings when the person added it (step 6.3), kept in the operation (`Change.create`'s `listID`, `nil` for the default list; an outbox written before has none, which reads as the default list). Graph's lists are read at each create: two Graph requests, for an action of a few times a day; a chosen list the account no longer has, or the flagged emails, gives way to the default list rather than failing every add. Once Graph has made the task, the operation keeps its ID and list (`Change.create(…, created:)`): a retry sends only the `PATCH`, and never creates the task twice; the row shows the server's ID from then on, and the changes queued on the temporary ID (a tick) go to it. `CommittedOrder` is one hour above the largest order of the snapshot of that day, completed tasks included, or of the last order the engine wrote that day if larger (a second add before the refresh brings the first), or one hour from now when there is none. If Graph refuses the create, it is dropped with the changes queued on it. If the second step fails for good, the task exists in the default list, and the row says "Not in My Day", with "Retry", which sends the `PATCH` only (step 4.5). A 404 to the `PATCH` is a task deleted in between (quiet, refresh at once); a 404 to the `POST` concerns the list and is refused like a 400. While the panel lists tasks by due date (§4.4), the second step is instead a Graph `PATCH` of `dueDateTime`: noon of today in UTC, `"timeZone": "UTC"` (G18; the shape Graph returns, local midnight in UTC, gave the day before). Which second step goes is decided at each try, from the snapshot on screen (before any, from the source the engine reads), so a task whose My Day step failed gets the due date at its retry once the fallback shows; its row then says "Could not save", since "Retry" no longer asks My Day (step 6.2).
- Result handling:

  | Result | Action |
  | --- | --- |
  | 2xx | keep it on screen until a refresh started after the answer; schedule that refresh 1.5 s later |
  | no network, timeout, 408, 429, 5xx | keep, retry with the backoff of §4.5 counted apart, or `Retry-After`; a write that failed for lack of a network goes at once on network return or when a refresh works |
  | a create whose answer was lost: a timeout, a lost connection, a 5xx, an unreadable 2xx, the app quit or stopped while it was out (whatever `RetryPolicy.mayHaveBeenApplied` cannot rule out) | the outbox records the moment the `POST` leaves, before it leaves; the next try reads the open tasks of its list, by the same rule (the filter of G10) and takes one with the same title created since a minute before that moment; it creates a task only if there is none (step 4.4) |
  | 401 | refresh the token once and retry; then "Sign-in required", operation kept; no timer: an event that refreshes, or a new change, tries again |
  | 404 on complete or uncomplete | task was deleted elsewhere, or moved to another list (G6): drop silently, refresh at once; the row stays as left until that refresh removes it |
  | other 4xx | out of the queue and of the outbox; the row goes back to what the snapshot says and shows "Could not save" with "Retry", which queues the same change again as a new one (§3.1, step 4.5); a new task Graph refused stays on screen with its title, a new task My Day refused says "Not in My Day" |
  | older than 24 h when its turn comes | drop unsent, with the changes queued on a task never created; a notice above the list until the panel closes (§3.1) |

- Conflicts: writes are single-field patches (`status`, `CommittedDay`), so two devices editing different fields never clash and the same field is last-writer-wins on the server. There is no local merge because there is no local mirror.
- Recurring tasks: completing one makes the server create the next occurrence as a new task (G16). The completed one stays in the feed; the new one is not in My Day unless it is due today. What unchecking does afterwards is observed in step 4.2.
- A task due today that is not in My Day comes from the sweep, which runs every 5 minutes (§4.4). Ticked in the panel, it moves to "Completed" at once, and the next sweep, which reads completed tasks too, keeps it there, as the official apps do (S10). Until a check after step 6.2, the sweep read open tasks only, and the task left the panel at the next sweep (step 4.2).

### 4.7 Other choices

| Choice | Why |
| --- | --- |
| Swift 6 language mode, strict concurrency | Data races become compile errors; actors make the "one refresh, one write" rule explicit. |
| `@Observable` store, not `ObservableObject` | Current Observation model; views re-render only for properties they read. |
| Swift Testing (`@Test`, `#expect`) | Current default, runs with `swift test`. |
| `os.Logger`, titles and tokens marked private | Readable in Console.app without leaking task content. No line holds a title, an ID, a URL or a token: an error is logged by its kind. What happens on bad days (network, wake, new day, failures and the success that ends them, each write, the fallback, a refused token, a sign-in) is at notice level or above, which macOS keeps, plus a summary about once an hour; each refresh is at debug level, seen only live (step 6.6, `docs/test-matrix.md`). |
| Host allow-list in `AuthorizedClient`: each API's token goes to that API's host only, over HTTPS (`graph.microsoft.com`, `substrate.office.com`); `login.microsoftonline.com` is a fixed URL of `OAuthClient` | A bearer token is never attached to a URL taken from a response (`NextLink`) unless the host matches. |
| Client ID in git-ignored `Config/Local.xcconfig` | Not a secret, but yours: each clone uses its own registration (decision 20). |
| String Catalog, English base + French | One file for every string, plural rules per language, language chosen by the system (decision 18). |
| System formatters with an injected locale | Correct text in any locale, and testable in two (decision 19, P7). |

### 4.8 Configuration, naming, localization, publishing

**Configuration files.** Draft contents:

```
// Config/App.xcconfig (committed)
// The app's display name. This is the only place it is written.
APP_DISPLAY_NAME = TodoMenuBar

// Per-developer values: empty here, filled in by Local.xcconfig (git-ignored).
MS_CLIENT_ID =
DEVELOPMENT_TEAM =
#include? "Local.xcconfig"
```

```
// Config/Local.example.xcconfig (committed). Copy to Local.xcconfig and fill in.
// Application (client) ID of your own Entra app registration (PLAN.md §5A).
MS_CLIENT_ID = 00000000-0000-0000-0000-000000000000
// Your Apple team ID, 10 characters. A free Personal Team works.
DEVELOPMENT_TEAM = XXXXXXXXXX
```

`App.xcconfig` is attached to the project once (§5B B8). The target's Product Name is `$(APP_DISPLAY_NAME)` and its `Info.plist` has `MSClientID = $(MS_CLIENT_ID)`; both are target-level values, which is why they are set in Xcode and not in the file (P2). The spike reads `MS_CLIENT_ID` from the same `Local.xcconfig`, so the client ID is typed in one place.

**Naming.**

| What | Value | Where it lives | On a rename |
| --- | --- | --- | --- |
| Display name (Finder, Dock, ⌘Tab, Login Items, "Quit …") | `TodoMenuBar` | `APP_DISPLAY_NAME` in `Config/App.xcconfig` | change this one line |
| Bundle identifier | `com.remibrenaut.todomenubar` | target setting (§5B B3) | never changes |
| Keychain service, logger subsystem, redirect URI `<bundle id>://auth` | derived | code reads `Bundle.main.bundleIdentifier` | never changes |
| Internal codename | `TodoMenuBar` (project, target, scheme, folder), `TodoCore` (package) | file names | no need: never shown to a user |
| Entra registration name | `TodoMenuBar` | Entra portal → Branding & properties | optional, portal only |
| Repository and folder name | free | nothing refers to it | free |

Rules: no string literal contains the app's name. UI strings that need it use `%@` filled from `AppConfig.displayName` (read from the bundle). The Makefile computes `APP_NAME` from `Config/App.xcconfig` and uses it for the `.app` path and for quitting the running copy. To rename later: change `APP_DISPLAY_NAME`, run `make install`, delete the old `.app` from /Applications, switch "Open at login" on again. Settings and sign-in survive because they are keyed by the bundle identifier; expect at most one new keychain prompt.

**Localization.**

- One catalog, `TodoMenuBar/Localizable.xcstrings`: source language English, plus French. The key is the English text. `Text("…")` literals are localized by SwiftUI; elsewhere use `String(localized:)`. Add a `comment:` when the meaning is not obvious from the text; a control such as `Button`, `Toggle` or `Section` takes one only through a `Text` label (P18).
- Counts use plural variants in the catalog (`%lld remaining`), never `count == 1 ? … : …` in code.
- Dates are formatted in the UI language, not the system language: `Locale(interfaceLanguage:regionalSettings:)` (in `TodoCore`), given `Bundle.main.preferredLocalizations.first` and `.current`, keeps the user's region and preferences. On a system language the app has no translation for, the UI falls back to English and `Locale.current` would write "Due gestern".
- `scripts/check_strings.py` (run by `make check`) fails when a key has no French translation, is in state new or needs-review, is stale, or has French placeholders that differ from the English ones.
- Xcode updates the catalog on build (P5); `xcodebuild` does not (P6), so `make build` runs `xcrun xcstringstool sync` on the build's `.stringsdata` files after the build. A new string then appears in the catalog without French, and `make check` fails until it has one; a string the code no longer uses becomes stale, and `make check` fails until it is deleted from the catalog.
- To see a language without changing the system: `make run L=fr` or `make run L=en` (passes `-AppleLanguages`).
- Text that comes from Microsoft (task titles, list names) is shown as is.

**Never in the repository.**

| Item | Where it lives instead |
| --- | --- |
| Refresh token (app) | login Keychain |
| Access tokens | memory only |
| Refresh token and raw API responses (spike) | `~/Library/Application Support/com.remibrenaut.todomenubar.spike/` (`token.json` with mode 600, `out/`, and `sanitize_map.json`, the real-to-fake table of `sanitize`) |
| Client ID, Apple team ID | `Config/Local.xcconfig`, git-ignored |
| Your address, real task titles, list names, real IDs | nowhere: fixtures and docs hold sanitized data only |
| `PLAN_PROMPT.md` | stays local, git-ignored: it is a private brief, and `PLAN.md` replaces it |

`scripts/check_repo.py` scans every file git would commit: tracked files, plus new files that are not git-ignored (`--staged` for the staged content of a commit, `--history` for every past file version and commit message). It fails on: a JWT, a `Bearer` value, a `refresh_token`, `access_token` or `id_token` field with a real value (32 characters or more, so short fake tokens in tests pass), any value found in `Config/Local.xcconfig` other than the placeholders of the example file, any email address outside an allow-list (`example.com`, `noreply` addresses), and the two files that must never be committed (`Config/Local.xcconfig`, `PLAN_PROMPT.md`), even when added by force. Findings are printed cut short, so the scan itself leaks nothing into a terminal or a log. `.githooks/pre-commit` runs it on every commit; `make check` runs it with `check_strings.py`. GitHub's push protection is the second net (P9).

---

## 5. One-time manual setup

### 5A. Entra tenant and app registration (before M0)

- [x] **A1.** Open <https://azure.microsoft.com/free/students> in a private browser window. Sign in with the **personal** Microsoft account (the one used by To Do). When asked to prove student status, enter your school email address and confirm the email it sends. Do not sign in *with* the school account.
- [x] **A2.** Open <https://entra.microsoft.com> with the personal account. Top right, check the directory is your own ("Default Directory" or similar), not your school's.
  - If A1 or A2 forces the school account or refuses the domain: use a regular Azure free account with the personal account instead (asks for a card to verify identity, no charge). Tell the implementing session which route you took.
- [x] **A3.** Applications → App registrations → New registration.
  - Name: `TodoMenuBar` (shown on Microsoft's consent screen; can be changed later in Branding & properties)
  - Supported account types: **Personal Microsoft accounts only**
  - Redirect URI: platform **Public client/native (mobile & desktop)**, value `com.remibrenaut.todomenubar://auth`
- [x] **A4.** Authentication → Advanced settings → **Allow public client flows: Yes** (needed by the M0 device-code script). Save.
- [x] **A5.** API permissions → Add a permission → Microsoft Graph → Delegated → `Tasks.ReadWrite`. Remove `User.Read` if present. No admin consent needed.
- [x] **A6.** Manifest → in `requiredResourceAccess`, add this entry next to the existing one, then Save:
  ```json
  {
    "resourceAppId": "00000002-0000-0ff1-ce00-000000000000",
    "resourceAccess": [
      { "id": "6b49b74d-642f-4417-a6b4-820576845707", "type": "Scope" }
    ]
  }
  ```
  API permissions should now also list `Tasks.ReadWrite` under "Office 365 Exchange Online".
- [x] **A7.** (step 0.2, once the file exists) Overview → copy the **Application (client) ID** into `Config/Local.xcconfig` (`MS_CLIENT_ID = …`), never into a committed file. No client secret is ever created.

If M0 experiment E2 is refused with this audience, create a second registration with "Accounts in any organizational directory and personal Microsoft accounts" and the same settings. The `/consumers` authority still blocks the school account.

### 5B. Xcode project (start of M1)

- [x] **B1.** Xcode → Settings → Accounts: your Apple Account is listed with a team named "(Personal Team)".
- [x] **B2.** File → New → Project → **Choose Template** → macOS → App. Not the "App" item of that menu: in Xcode 27 it opens an untitled multiplatform project without asking any of the values below (P3).
  - Product Name `TodoMenuBar` · Team: your Personal Team · Organization Identifier `com.remibrenaut` (the bundle ID is corrected in B3)
  - Interface SwiftUI · Language Swift · Testing System None · Storage None
  - Save into the repository folder, **uncheck** "Create Git repository" (it is ticked by default; if a `TodoMenuBar/.git` folder appears, delete it). Then quit Xcode. (Step 1.1 flattens the folder Xcode creates.)
- [x] **B3.** Target → General → Minimum Deployments: macOS 27.0. App Category: Productivity. Bundle Identifier: type `com.remibrenaut.todomenubar` (all lowercase). It never changes afterwards.
- [x] **B4.** Target → Signing & Capabilities: "Automatically manage signing" on, Team = Personal Team. Under App Sandbox tick **Outgoing Connections (Client)**, set User Selected File to **None** (the template sets it to Read Only, P3), and leave the rest off. It must read **Provisioning Profile: None Required**.
- [x] **B5.** Target → Info → add key **Application is agent (UIElement)** = YES. Add a second key `MSClientID`, type String, value `$(MS_CLIENT_ID)`. Xcode creates `Info.plist` for it: let Xcode do it, do not create that file by hand.
- [x] **B6.** Target → Build Settings → Swift Language Version: Swift 6.
- [x] **B7.** Project → Info → Localizations: keep English as the development language and add **French**.
- [x] **B8.** (step 1.1, after the model has written `Config/App.xcconfig` and put your team ID in `Config/Local.xcconfig`) File → Add Files to "TodoMenuBar"… → select `Config/App.xcconfig`, no target ticked, and the action that **references the file in place**: a copy at the repository root silently loses `Local.xcconfig` (P16). Then Project → Info → Configurations → expand Debug and Release → on the **project** row choose `App` for both.
- [x] **B9.** (step 1.1) Target → Build Settings (All): set **Product Name** to `$(APP_DISPLAY_NAME)`. Then search "Development Team", select the row and press Delete, once in the **target**'s Build Settings and once in the **project**'s: Xcode writes it at both levels (P3), and either one hides the value of `Local.xcconfig`. Signing & Capabilities must still show your Personal Team, a certificate other than "Sign to Run Locally", and "None Required". If Xcode writes the team back later, delete it again (decision 20).
- [x] **B10.** (step 1.2) File → Add Package Dependencies → Add Local… → select the `Packages/TodoCore` **folder** → Add Package → add library `TodoCore` to target `TodoMenuBar`. Do it once: a second add with "Replace package" leaves a duplicate that the General tab hides (P17); if that happens, remove `TodoCore` from *Frameworks, Libraries, and Embedded Content* and add it again with **+**.
- [x] **B11.** (step 5.1) File → Add Package Dependencies → `https://github.com/sindresorhus/KeyboardShortcuts` → Up to Next Major from the latest release (3.1.0 in step 5.1) → add to target `TodoMenuBar`. Xcode writes a `"kind": "remote"` package in `project.xcproj` and pins the exact commit in `TodoMenuBar.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`, which is committed.

### 5C. Later manual actions

- [x] **C1.** (step 2.2) Keychain prompt: none appeared, neither at the first save nor after a rebuild and a relaunch (M17). If one ever does, for instance after the certificate renewal of C3, enter the Mac password and choose "Always Allow".
- [x] **C2.** (step 6.4) System Settings → General → Login Items: confirm the app is allowed.
- [ ] **C3.** Calendar reminder for the end of November 2027, and each year after: renew the signing certificate (M3). The one Xcode made on 2026-12-01 expires on **2027-12-01**; once it has, the installed app no longer launches (`Code Signature Invalid`). A `make install` alone does not renew anything: it signs again with the same certificate, which keeps its end date, and `xcodebuild` from the command line never makes a new one (M12). Written on 2026-12-07, a year ahead: not tried.
  1. In Xcode: Settings → Accounts → the Personal Team → Manage Certificates → + → Apple Development. After the expiry, opening the project's Target → Signing & Capabilities, with automatic signing on, should make one too. Quit Xcode; delete the `TodoMenuBar-…` folders it may leave in `~/Library/Developer/Xcode/DerivedData` (M22).
  2. `make install`, then `make check-signing SIGNED_APP=/Applications/TodoMenuBar.app` (the app's name as in `Config/App.xcconfig`).
  3. Check the new end date: an agent reads it with `security find-certificate -a -c "Apple Development" -p`, then `openssl x509 -noout -enddate` on each certificate. Print the dates only: the certificate's name holds the account's email address.
  4. A keychain prompt may appear once at the next launch (C1): enter the Mac password and choose "Always Allow". Unlikely: the app's designated requirement names the certificate's common name, which a renewed certificate normally keeps (checked on 2026-12-07, M17).
  5. The login item of step 6.4 should survive the renewal: check that the icon comes back at the next login, and switch "Open at login" on again otherwise.

### 5D. Only if the repository becomes public

Nothing here is needed while the repository stays private. Do these in order, at the very end.

- [ ] **D1.** `make check` passes, and `python3 scripts/check_repo.py --history` passes (P10).
- [ ] **D2.** Replace the commit email in the whole history. Work on a copy of the repository first. `git filter-repo --mailmap` (install it with Homebrew) rewrites the author and committer address of every commit; every commit hash changes (P13). Compare `git log --format='%h %ad %cd'` before and after to confirm the dates did not move. Then set `git config user.email` to the new address, so that later commits match.
- [ ] **D3.** Publish the rewritten history as a **new** GitHub repository. Do not switch a repository that already holds the old commits to public: GitHub can keep them reachable (P14).
- [ ] **D4.** Choose a license and add `LICENSE` (MIT is the usual choice for a small tool). Check that `README.md` is complete: what it is, the unofficial notice, setup with your own registration.
- [ ] **D5.** On GitHub: check that push protection is on for your account. README screenshots show made-up tasks.

---

## 6. Implementation plan

Rules for every step are in `CLAUDE.md`. "Tests" means automated tests added in that step; "Check" means what you verify by hand.

### M0 — Spike: does My Day work with this account? (no Swift)

Outcome: a yes/no on Mode A, real JSON samples, and answers to the ❓ rows of §1.

- [x] **0.1 [MANUAL]** Do §5A A1 to A6. Keep the registration's Overview page open: the client ID is pasted in step 0.2.
- [x] **0.2 Repository scaffolding.** Nothing is committed before this step is done.
  - [MANUAL] §5A A7 once `Config/Local.xcconfig` exists.
  - Files: `.gitignore`, `Config/Local.example.xcconfig`, `Config/Local.xcconfig` (a copy, git-ignored), `scripts/check_repo.py`, `.githooks/pre-commit`, `Makefile` (target `check` only for now), `README.md` (stub: one paragraph, the unofficial notice of decision 25, "setup: see PLAN.md §5").
  - `git init`, then `git config core.hooksPath .githooks`. `.gitignore`: `Config/Local.xcconfig`, `PLAN_PROMPT.md`, `.DS_Store`, `__pycache__/`, `build/` (`build.noindex/` since step 6.4), `.build/`, `DerivedData/`, `xcuserdata/`.
  - `check_repo.py` as described in §4.8, with `--staged`, `--history` and `--self-test`. The self-test builds its sample secrets at run time, so the script does not flag itself.
  - Check: `make check` passes. `git status` lists neither `Config/Local.xcconfig` nor `PLAN_PROMPT.md`. Copy your client ID into a scratch file, `git add` it, try to commit: the hook refuses. Delete the scratch file.
- [x] **0.3 Spike script.**
  - Files: `spike/todo_spike.py`, `spike/README.md`.
  - Python 3.9 standard library only. Reads `MS_CLIENT_ID` from `Config/Local.xcconfig`; the script contains no default client ID. Device-code flow against `/consumers` with the scopes of §4.3; mints one access token per API from the refresh token.
  - State lives outside the repository, in `~/Library/Application Support/com.remibrenaut.todomenubar.spike/` (folder mode 700): `token.json` holds only the refresh token (mode 600), `out/` holds raw responses. The script never prints a token or an `Authorization` header, never saves a token-endpoint response, and refuses to run if its state folder is inside a git working tree.
  - Commands: `login`, `logout` (deletes the token file), `lists`, `myday [--date]`, `myday-filter [--date]`, `task <listId> <taskId>` (prints Graph and Substrate versions), `add "<title>"` (Graph create, then Substrate `CommittedDay`), `unmyday <listId> <taskId>`, `complete <listId> <taskId>`, `raw <METHOD> <url> [json]`, `sanitize <file>` (see 0.5). Each API command writes the raw response to `out/` and prints the status and the response headers.
  - Options added for the experiments: `login --scopes both|graph|outlook` (in case one sign-in cannot cover two APIs), `--anchor VALUE` on the Substrate commands (`x-anchormailbox`, E8), `add --committed-day VALUE` and `myday-filter --filter EXPRESSION` (sources disagree on both formats), `raw --header` and `raw --scope`, `sanitize -o FILE` and `--envelope`. `raw` only accepts `graph.microsoft.com` and `substrate.office.com`; redirects are not followed.
  - Check: `python3 spike/todo_spike.py login` shows a code, you approve with the personal account, `lists` prints your list names. `git status` shows nothing new besides the script and its README.
- [x] **0.4 Run the experiments** with the model, and write the results in `docs/spike-results.md` (one section per experiment: request, status, trimmed response, conclusion). That file is committed, so it follows the rules of 0.5: no token, no address, no real title, list name or ID.

  | ID | Experiment | Decides |
  | --- | --- | --- |
  | E1 | Graph token and `lists` with your own client ID | registration works |
  | E2 | `outlook.office.com` token from the same refresh token | **Mode A possible** |
  | E3 | `myday` feed for today vs My Day on the phone: same tasks, same order? | read path, sort key |
  | E4 | `myday-filter` returns the same set? | backup read path |
  | E5 | `add "test spike"`: in My Day on the phone? how fast? exact `CommittedDay` format on an existing task | write path, date format |
  | E6 | `unmyday` on it: gone from My Day, still in the default list? | removal |
  | E7 | `complete` through Graph: feed shows `Completed`, phone shows it done? | completed section |
  | E8 | Repeat E5 with no `x-anchormailbox`, with the email, with a `CID:` value from response headers; compare phone latency | header to send |
  | E9 | Graph `$filter` on `status`, `dueDateTime/dateTime`, `completedDateTime/dateTime` | fallback queries |
  | E10 | `open "ms-to-do://tasks/<id>"` and variants; `https://to-do.live.com/tasks/id/<id>/details` | clickable titles |
  | E11 | Feed with `date` = yesterday and tomorrow | day rollover behaviour |
  | E12 | A task due today but not added to My Day (your "due today in My Day" setting is on): is it in the feed? In the `$filter` read? With which `CommittedDay`, and where does the phone place it in the order? | whether the provider must add due-today tasks itself (§4.4) |
  | E13 | A task due today: raw `dueDateTime` from Graph and `DueDateTime` from Substrate | date mapping |
  | E14 | `displayName` of the default list and of the flagged-email list from Graph: English, or your language? | whether the app translates the two built-in list names |

- [x] **0.5 Fixtures.** Produce `spike/fixtures/` from the raw responses with `sanitize`, never by copying by hand: `myday_feed.json`, `myday_feed_empty.json`, `graph_lists.json`, `graph_tasks.json`, `graph_task_created.json`. Two more were added because no single response had every shape: `myday_feed_due_recurring.json` (a due date and a recurrence in the feed) and `graph_tasks_open.json` (tasks without a due date). `spike/README.md` describes each file.
  - `sanitize` replaces titles and list names with neutral English text ("Task 1", "List A"), replaces every ID with a stable fake one (the same real ID always maps to the same fake ID, so cross-references survive), and removes `@odata.context`, note bodies, email addresses and every header value.
  - Check: search the raw responses for your address and your account ID to learn where they appear (P12), then confirm none of it is in `spike/fixtures/` or `docs/`. `make check` passes. Read the fixtures once yourself before they are committed.
- [x] **0.6 Gate.** Tick the decision log in §0, and correct §1.2 and §4.4 of this file where the spike contradicts them (endpoint, date format, sort key, header, tasks due today).
  - Check: you can read in `docs/spike-results.md` a clear "Mode A" or "Mode B".

### M1 — Skeleton: an icon, an empty panel, a settings window

Outcome: the app builds from the command line, lives in the menu bar only, and opens its two windows.

Learning notes: `App`/`Scene`, `MenuBarExtra`, asset catalogs, activation policy.

- [x] **1.1 Project and tooling.**
  - [MANUAL] §5B B1 to B7.
  - Then: flatten so `TodoMenuBar.xcodeproj` and `TodoMenuBar/` sit at the repo root (move both together, the relative path between them must not change). Write `Config/App.xcconfig` (§4.8). Read the team ID Xcode chose (`xcodebuild -showBuildSettings`) and put it in `Config/Local.xcconfig`.
  - [MANUAL] §5B B8 and B9.
  - `Makefile`: `APP_NAME` is read from `APP_DISPLAY_NAME` in `Config/App.xcconfig`; `TodoMenuBar` appears only as the project and scheme name. Targets:
    - `build`: fails with a clear message if `Config/Local.xcconfig` is missing, then `xcodebuild -project TodoMenuBar.xcodeproj -scheme TodoMenuBar -configuration Debug -destination 'platform=macOS' -derivedDataPath build -quiet build`
    - `test`: `swift test --package-path Packages/TodoCore`; until step 1.2 creates the package it says "nothing to test" and succeeds
    - `run`: build, `pkill -x "$(APP_NAME)"` (ignore failure), open `build/Build/Products/Debug/$(APP_NAME).app` (`build.noindex/…` since step 6.4); `make run L=fr` adds `--args -AppleLanguages "(fr)"`
    - `check`: `scripts/check_repo.py` (from 0.2), later also `scripts/check_strings.py` (1.5)
    - `check-signing`: print the bundle name, the bundle ID and `codesign -d --entitlements -`; fail if `Contents/embedded.provisionprofile` exists or if `MSClientID` is empty in the built `Info.plist` (print "set" or "empty", never the value)
  - Check: `make build` succeeds; `make check-signing` passes and shows `com.remibrenaut.todomenubar` with only the sandbox and network-client entitlements. Change `APP_DISPLAY_NAME` to `Renamed`, `make build`: the product is `Renamed.app`; change it back. `grep DEVELOPMENT_TEAM TodoMenuBar.xcodeproj/project.xcproj` prints nothing (if it does, see decision 20). Debug builds also carry `com.apple.security.get-task-allow`, added by Xcode so that the debugger can attach; it is unrestricted.
- [x] **1.2 `TodoCore` package.**
  - Files: `Packages/TodoCore/Package.swift` (macOS 27 platform, Swift 6 mode), `Models/LocalDay.swift`, `Formatting/DayText.swift`, `Tests/TodoCoreTests/LocalDayTests.swift`, `Tests/TodoCoreTests/DayTextTests.swift`.
  - `LocalDay`: year/month/day, `Comparable`, `Codable`, `init(date:calendar:)`, `init?(isoPrefix:)` that reads the first 10 characters of a date string.
  - `DayText`: the header date (weekday, day, month) and the relative day (yesterday, today, tomorrow, otherwise a short date), both from system formatters with `locale` and `calendar` parameters (P7). No word of any language is written in the code.
  - [MANUAL] §5B B10.
  - `Makefile`: `test` now always runs the package; drop the "nothing to test" branch of step 1.1.
  - Tests: Paris at 00:30 gives the local day, not the UTC day; DST change days; parsing `2026-11-14`, `2026-11-14T00:00:00Z`, garbage. `DayText` in `en_US` and `fr_FR`: the header contains that language's month name, and −1, 0, +1 days give "yesterday, today, tomorrow" and "hier, aujourd’hui, demain".
  - Check: `make test` passes; `make build` still passes with the package linked.
- [x] **1.3 Menu-bar icon and empty panel.**
  - Files: `Assets.xcassets/MenuBarIcon.imageset/` (SVG from §3.4, template, preserve vector data), `TodoMenuBarApp.swift`, `Panel/PanelView.swift`; `ContentView.swift` of the template deleted. Added: `TodoCore/Formatting/InterfaceLocale.swift` and its tests, for the locale of the header date (§4.8).
  - `MenuBarExtra { PanelView() } label: { Image(.menuBarIcon) }` (asset symbol generated by Xcode) with an accessibility label (M15) and `.menuBarExtraStyle(.window)`. `PanelView` shows the header with today's date and the bottom bar with dead buttons.
  - Check: no Dock icon, no app in ⌘Tab; the icon shows two shades in a light and a dark menu bar and when highlighted; a click opens the panel; a click outside and Esc both close it. Esc closes it with no extra code (M15); the panel cannot be opened from a script (M6), so these checks are by hand.
- [x] **1.4 Settings window and Dock behaviour.**
  - Files: `Settings/SettingsView.swift`, `Settings/SettingsWindowBehavior.swift`, `AppConfig.swift` (`displayName`, read from the bundle), `TodoMenuBarApp.swift`.
  - `Window("Settings", id: "settings")` with `.defaultLaunchBehavior(.suppressed)`, `.restorationBehavior(.disabled)`, `.windowResizability(.contentSize)`. The gear button sets `.regular`, activates the app, calls `openWindow(id:)`. On window close, back to `.accessory`. Layout of §3.3 with inert controls; the Quit button works and shows the app's name through `AppConfig.displayName`.
  - If `openWindow` is unreliable from the panel on macOS 27, replace the scene with an `NSWindow` + `NSHostingController` owned by `SettingsWindowBehavior`.
  - Check: the gear opens the window in front; the Dock icon appears and the app is in ⌘Tab while it is open; both disappear when it closes; opening it twice does not create two windows; nothing opens at launch.
- [x] **1.5 Localization: English base, French.**
  - Files: `TodoMenuBar/Localizable.xcstrings` (source language `en`, plus `fr`), `scripts/check_strings.py`, `Makefile` (`check` runs it; `build` syncs the catalog), `PanelView.swift`, `SettingsView.swift`, `TodoMenuBarApp.swift` (translator comments).
  - Enter the strings used so far with their French from §3.5, including the plural variants of "%lld remaining", entered by hand because the panel uses it only from step 3.7. `make build` does not add new strings to the catalog by itself (P6), so it now ends with `xcrun xcstringstool sync` on the build's `.stringsdata` files, documented in `CLAUDE.md`. A separate `make strings` was not needed: the sync needs a fresh build anyway.
  - `check_strings.py`: fails on a key without a French translation, in state new or needs-review, stale, or whose French placeholders differ from the English ones; has a `--self-test`, like `check_repo.py`.
  - Check: `make run L=en` shows English with "Saturday, November 14"; `make run L=fr` shows French with "Samedi 14 novembre"; plain `make run` follows your system language. The built app contains `en.lproj` and `fr.lproj`. Delete one French translation: `make check` fails; restore it.

### M2 — Sign-in

Outcome: you sign in once with the personal account and stay signed in across restarts.

Learning notes: `async`/`await`, actors, `Codable`, Keychain Services, protocols for testing.

- [x] **2.1 OAuth building blocks (pure).**
  - Files: `Auth/PKCE.swift`, `Auth/OAuthClient.swift`, `Auth/OAuthModels.swift`, `Net/HTTPClient.swift` (protocol + `URLSessionHTTPClient`), tests with a fake `HTTPClient`.
  - `PKCE` (verifier, S256 challenge, state). `OAuthClient`: `authorizationURL(for:)`, `authorizationCode(from:for:)` (reads the redirect, checks `state`), `redeem(code:verifier:)`, `refresh(refreshToken:for:)` for one `APIResource` (`.graph` or `.substrate`: a token request names one API, A8), error mapping (`invalid_grant`, `interaction_required`, `consent_required` → `.reauthenticationRequired`, A9). ID-token payload decoding for `tid` and `preferred_username`; `redeem` itself refuses any tenant but the personal one.
  - `URLSessionHTTPClient`: ephemeral session without cookies or response cache, 15 s timeout (§4.5), never follows a redirect. Its `async` delegate method needs `@concurrent` (P19).
  - Tests: known PKCE vector; authorize URL has every parameter and no query in `redirect_uri`; form-encoded token requests; `tid` check accepts the consumer tenant and rejects any other; error mapping.
- [x] **2.2 Token storage.**
  - Files: `Auth/TokenStore.swift` (protocol + `InMemoryTokenStore`), `Auth/KeychainTokenStore.swift`, `AppConfig.swift` (client ID from the `MSClientID` key of `Info.plist`, the bundle identifier as redirect scheme for `OAuthConfiguration`, which builds the redirect URI, "not configured" when the ID is empty or still the placeholder). The scopes are constants in `TodoCore` since step 2.1. The "not configured" rule is `OAuthConfiguration(configuredClientID:redirectScheme:)` in `TodoCore`, so that it is tested: it accepts a GUID other than the placeholder and nothing else. `Settings/KeychainCheckSection.swift` holds the debug buttons of the check, in Debug builds only.
  - Generic password, service = bundle ID, account = `refresh-token`. Do not set `kSecUseDataProtectionKeychain` or an access group. The store's methods are `async`, and the Keychain calls run off the caller's actor (`@concurrent`): Apple documents that the SecItem functions block the calling thread.
  - Tests: the in-memory store; the keychain item's attributes, exactly three (class, service, account); the client IDs that count as configured. The Keychain itself is not touched by `make test`.
  - Check [C1]: a debug button in settings saves and reads back a dummy value; it survives quitting; after a second `make run` there is no new keychain prompt.
- [x] **2.3 `AccessTokenProvider`.**
  - Files: `Auth/AccessTokenProvider.swift`, `OAuthError.notSignedIn` in `Auth/OAuthModels.swift`, tests (`FakeHTTPClient` can hold requests back).
  - Actor with `token(for: .graph | .substrate)`, `forceRefresh(_:)`, `signOut()`. Serializes refreshes, saves the rotated refresh token before returning, 5-minute expiry margin. Callers of the same API share the refresh under way. Every operation on the store (a refresh of either API, the sign-out) waits for the one before, so the second refresh sends the refresh token the first saved. A sign-out forgets the access tokens at once; a refresh that comes back after it writes nothing and throws `CancellationError`. With no refresh token stored: `OAuthError.notSignedIn`, nothing sent. On `.reauthenticationRequired` the refresh token stays (§4.3).
  - Tests: ten concurrent callers cause one refresh; rotation is persisted; an expired token triggers a refresh; `invalid_grant` surfaces as `.reauthenticationRequired` and keeps nothing stale (the refused access token is not handed out again, and the failure is not remembered); refreshes of the two APIs in order; a sign-out during a refresh.
- [x] **2.4 Sign-in and sign-out UI.**
  - Files: `Platform/WebAuthentication.swift`, `Settings/SettingsView.swift`, `Settings/AccountRows.swift`, `Settings/NotConfiguredText.swift`, `Panel/PanelView.swift`, `AppEnvironment.swift`, `TodoMenuBarApp.swift`; in `TodoCore`, `Store/AccountStore.swift` (`@MainActor @Observable`, tested with a fake sign-in page) and `AccessTokenProvider.signIn(with:)`.
  - The sheet is SwiftUI's `WebAuthenticationSession`, read from the environment of the settings view: it opens over that view's window, so no presentation anchor is written by hand (the planned `WebAuthPresenter`). `Platform/WebAuthentication.swift` asks for the ephemeral session and turns "the person closed the sheet" into `CancellationError`. Without a usable client ID, `AppEnvironment` builds no `AccountStore`, no `OAuthClient` and no HTTP client.
  - "Sign In…" runs `ASWebAuthenticationSession` (ephemeral, anchored on the settings window), reads the redirect and redeems the code (`redeem` checks `tid`, step 2.1), stores the token, shows the account email. The token is stored through `AccessTokenProvider.signIn(with:)`, added here: it goes through the provider's queue, after any refresh still under way, and replaces the previous session's access tokens, so the provider stays the only writer of the store. `OAuthError.accessDenied`, a refusal on Microsoft's own page, leaves the app signed out without an error, like a cancelled sheet. "Sign Out" deletes the keychain item and local caches. The panel shows the signed-out state of §3.1 with a button that opens settings, or the "No client ID configured" state. The debug section of step 2.2 (`Settings/KeychainCheckSection.swift`) is deleted: from here on the keychain item holds a real refresh token.
  - Tests: at launch, the state comes from the remembered username, then from the Keychain (a Keychain that cannot be read changes nothing); a sign-in goes from the page to the stored token and the name; a closed or declined page leaves no problem to show; a school account, no network and a refused request each give their problem and store nothing; sign-out, and a sign-out whose deletion fails. For `signIn(with:)`: it stores and keeps the tokens, forgets the previous session's, and a refresh of that session coming back late writes nothing.
  - Check: sign in with the personal account → the email appears. Quit and relaunch → still signed in, no prompt. Try the school account → Microsoft refuses it, the app stays signed out. Cancel the sheet → no error state. Sign out → the email disappears and the keychain item is gone. Empty `MS_CLIENT_ID` in `Local.xcconfig` and rebuild → "No client ID configured", no request sent; restore it.
- [x] **2.5 Prove both tokens work.**
  - Files: `Net/GraphAPI.swift` (`lists()` with paging), `Net/GraphDTO.swift`, `Store/AccessCheck.swift` (in `TodoCore`: runs both checks and logs them), `Settings/AccountRows.swift`, `Settings/SettingsView.swift`, `AppEnvironment.swift`, tests with `graph_lists.json`. The fixture is copied into `Tests/TodoCoreTests/Fixtures/`, a resource of the test target (`Package.swift`); step 3.1 adds the others there.
  - Settings shows "12 lists" under the account, and logs whether a Substrate token could be obtained. The check runs when the account row appears: settings opened while signed in, or right after a sign-in. The log lines are `graph lists ok` and `substrate token ok`, or `… failed:` with the error's case, never a token or a URL. `GraphAPI` refuses a next-page link outside `https://graph.microsoft.com` before sending the token there; step 3.2 moves that check into `AuthorizedClient`.
  - Check: the list count matches To Do; Console.app shows "substrate token ok" (Mode A) with no token text in the log.

### M3 — Read-only My Day

Outcome: the panel shows your real My Day, instantly from cache, and follows changes made on the phone.

Learning notes: `Codable` with messy JSON, `@Observable`, `List`, structured concurrency.

- [x] **3.1 Models and mapping.**
  - Files: `Models/TodoTask.swift`, `Models/TaskList.swift`, `Models/TodaySnapshot.swift`, `Substrate/SubstrateDTO.swift`, `Net/GraphDTO.swift`, `Net/WireValues.swift` (the date and enum rules both APIs share), tests with the M0 fixtures (copied from `spike/fixtures/` into `Tests/TodoCoreTests/Fixtures/`, where step 2.5 put `graph_lists.json`; `spike/README.md` describes each one).
  - `TodoTask`: id, listID, title, isCompleted, importance, dueDay, reminder (date and on/off), createdAt (for the "oldest first" of §4.4), myDayOrder (a date read from `CommittedOrder`, nil when absent), isRecurring, and `isInMyDay` (in My Day, or only due today). No completed date: Microsoft records only a UTC day (G12, G13), and the app does not use it (decision 33). DTOs tolerate S9: `value`/`Value`/bare array, date as object/string/null, unknown enum strings. The ID, the list and the title are required: a task without them makes the whole answer a decoding failure, which counts toward the fallback (§4.4). Due day: decision 31; a date-time with an offset is read with the zone it carries (P20). `TaskList` keeps `wellknownListName` as `wellKnown`; the app target shows its own localized name for the two built-in lists (decision 32). `TodaySnapshot`: day, tasks, source, fetchedAt.
  - Tests: every fixture decodes; Graph due dates ending in `T22:00:00` and `T23:00:00` map to the next calendar day, and a Substrate `DueDate` maps as is; an unknown status does not crash; a missing optional field is fine (`graph_tasks_open.json` has no `dueDateTime`); `myday_feed.json` gives seven tasks, one completed, two without order. Also: a task read from both APIs gives the same values, My Day aside; a due date outside the years `LocalDay` covers gives no day instead of a crash; the three collection shapes and the three date shapes of S9.
- [x] **3.2 HTTP rules.**
  - Files: `Net/RetryPolicy.swift`, `Net/AuthorizedClient.swift`, `Net/HTTPClient.swift` (header names without case), `Net/GraphAPI.swift` (goes through `AuthorizedClient`; `GraphError` becomes `APIError`, shared with Substrate from step 3.3), `AppEnvironment.swift`, tests.
  - `AuthorizedClient.send(_:to:)` adds the bearer for the right resource and sends each API's token to that API's host only, over HTTPS, checked before a token is even asked for (the 15 s timeout and the refusal of redirects already belong to `URLSessionHTTPClient`, step 2.1); one retry after `forceRefresh` on 401; any other status than 2xx is thrown as `APIError.status`. On 429 and 503 it reads `Retry-After` (seconds or HTTP date, capped at 60 s; P21) into that error, and does not wait itself: the sync engine (3.6) and the outbox (4.4) wait, `Retry-After` winning over their backoff (§4.5). `RetryPolicy.classify` sorts any error as transient, structural or auth, or as cancelled: a sign-out during a refresh or a cancelled task, dropped without a word.
  - Tests: each status code lands in the right class; `Retry-After` parsing; a `NextLink` to another host is rejected; 401 then 200 succeeds with one refresh.
- [x] **3.3 Substrate client.** (Mode A)
  - Files: `Substrate/SubstrateAPI.swift`, `Substrate/SubstrateDTO.swift` (the next-page link), `Net/AuthorizedClient.swift` (the error code), `Net/RetryPolicy.swift`, tests.
  - `myDayFeed(day:)`: `GET /myDayFeed/sections/tasks?date=…` with the explicit local day (S5), mapped to `TodoTask` for that day. Internal, like all of `Substrate/`: only `SubstrateMyDayService` (step 3.4) uses it. No paging was seen in M0: follow a next-page link if one ever appears (any key that ends in `nextLink`, whatever its case), through the host allow-list. No `x-anchormailbox` (decision 28). Errors: `AuthorizedClient` reads the `code` of `{"error": {"code", "message"}}`, which Graph and Substrate both send, into `APIError.status(_:retryAfter:code:)`; the message is not kept, since it can quote the request's path and so its IDs (S9).
  - Tests: request URL carries the explicit local date; fixtures decode; an empty feed is an empty array, not an error. Also: pages are followed and a link elsewhere is refused; the error code of both APIs; an unreadable answer is structural.
- [x] **3.4 Providers.** (Mode A)
  - Files: `Today/MyDayService.swift`, `Today/SubstrateMyDayService.swift`, `Today/TodayProvider.swift`, `Today/MyDayFeedProvider.swift`, `Today/DueTaskSweep.swift` (the sweep, which step 6.2 reuses), `Models/TodaySnapshot.swift` (`lists`), `Net/GraphAPI.swift` (`openTasks`), `AppEnvironment.swift` (builds the provider; nothing uses it before step 3.6), tests with a fake service and a fake Graph.
  - `MyDayService` holds the read only; step 4.3 added `setMyDay`. A refresh gives one or two snapshots (§4.4); one to three after step 6.3.
  - Order: §4.4 (ordered tasks descending, then the others, oldest first). Attach list names from the cached lists; refresh lists when an unknown list ID appears.
  - Tasks due today: the sweep of §4.4 (needs `GraphAPI.openTasks(listID:dueFrom:dueTo:)`, reused by step 6.2), two requests at a time, behind the "Include tasks due today" preference, on by default.
  - Tests: order matches the fixture's expected order; completed tasks are kept and flagged; unknown list triggers one list refresh; a task due today that is absent from the feed is added once, and one present in both is not duplicated.
- [x] **3.5 Snapshot cache and store.**
  - Files: `Sync/SnapshotStore.swift`, `Store/TodayStore.swift`, `Models/` (`Codable` on `TodoTask`, `TaskList`, `TodaySnapshot`), `Store/AccountStore.swift` (forgets local data), `Store/AccessCheck.swift` (file errors in the log), `AppEnvironment.swift` (builds the store; nothing fills it before step 3.6), tests using a temporary directory.
  - `snapshot.json` in Application Support, in a folder named after the bundle identifier, written atomically. `TodayStore` loads it at launch, saves each snapshot given to `show(_:)`, and exposes `snapshot`, `openTasks`, `completedTasks`, `remainingCount`, `isStale` (snapshot of another day than `today`, which the engine moves on at midnight). `status` moved to step 3.6, which defines `SyncStatus`. Sign Out deletes the file (`TodayStore.forget()`, called by `AccountStore`), and so does a launch that finds no refresh token.
  - Tests: round trip; a corrupt file is ignored and deleted; a snapshot from yesterday is marked stale. Also: a snapshot of tomorrow is stale too; midnight makes the snapshot on screen stale; a snapshot that cannot be saved is still shown; forgetting clears the screen and the file; sign-out forgets, a failed sign-out does not.
- [x] **3.6 `SyncEngine`.**
  - Files: `Sync/SyncEngine.swift`, `Models/SyncStatus.swift`, `Store/TodayStore.swift` (`status`, moved from step 3.5), `Net/RetryPolicy.swift` (the backoff, "offline"), `Store/AccountStore.swift` (`isSignedIn`), `Platform/SystemTriggers.swift` (wake, network, day change), `AppEnvironment.swift` (builds the engine, starts and stops it with the account), tests with a fake provider and a clock moved by hand (`FakeSync.swift`).
  - Everything in §4.5. The engine hands each snapshot to `TodayStore.show(_:)` and sets `TodayStore.today` when the day changes, and at each refresh. A snapshot that arrives after a sign-out is neither shown nor saved. The 1.5 s refresh after a write is `writeSucceeded()`, which step 4.2 calls. The panel's opening and closing (`setPanelVisible(_:)`) are wired in step 3.7.
  - Tests: two overlapping refreshes make one provider call; backoff sequence; status transitions (ok → syncing → ok, → offline, → error); the watchdog fires after 10 minutes; a day change forces a refresh. Also: the follow-up refresh for a write, a day or the panel; the intervals with the panel open and closed; `Retry-After`; "Sign-in required"; stop and sign-out; each snapshot shown; the day read again at each refresh.
- [x] **3.7 Panel, read-only.**
  - Files: `Panel/PanelView.swift`, `Panel/TaskRow.swift`, `Panel/CompletedSection.swift`, `Panel/SyncIndicator.swift`, `Panel/EmptyStates.swift`, `Platform/ToDoAppLauncher.swift`, `AppConfig.swift` (the UI locale, moved from the panel), `AppEnvironment.swift`, `TodoMenuBarApp.swift`. In `TodoCore`: `Models/TaskDetails.swift` (what a row's second line shows, as values), `Formatting/TimeText.swift` (the reminder's time, "12 sec. ago"), `LocalDay(validating:calendar:)` (a day that cannot trap), public initializers on `TodoTask`, `TaskList` and `TodaySnapshot` for SwiftUI previews, and a debug log line when the panel opens or closes; their tests.
  - §3.1 without interaction: checkboxes inert, no add field yet. "Open To Do" opens `com.microsoft.to-do-mac`, or `https://to-do.live.com/tasks/myday` if the app is absent. Opening the panel triggers a refresh: `SyncEngine.setPanelVisible(true)`, and `false` when it closes. The indicator shows `TodayStore.status`, the watchdog's `stalled` included.
  - Check: the panel lists the same tasks in the same order as My Day on the phone, tasks due today included. Compare with the phone or the web app, never with the official Mac app (S12). Quit, go offline, relaunch: yesterday's content appears at once, marked stale, indicator "Offline". Add a task to My Day on the phone, open the panel: it is there within 2 s. Leave the panel closed, complete a task on the phone: the count updates within about a minute (visible once 6.3 adds the badge; until then check the log). Close the lid for a minute and reopen: a refresh runs.

### M4 — Check and add

Outcome: the app is usable for the day: tick tasks, add tasks, with instant feedback and no lost input.

Learning notes: pure reducers, optimistic UI, state machines.

- [x] **4.1 Pending operations.**
  - Files: `Sync/PendingOperation.swift`, `Sync/Overlay.swift`, `Models/TodoTask.swift` (`isCompleted` and `isInMyDay` settable inside `TodoCore`), tests.
  - `Overlay(ops, on: snapshot)` as a pure function: the tasks to show (`tasks`) and which of them are pending (`pendingIDs`), next to the tasks rather than in `TodoTask`, which holds what the APIs and the cache hold. Each operation sets a value (`complete`, `uncomplete`), never flips one. Temporary IDs for created tasks: `local:` and a UUID, a colon that Microsoft's IDs never have (G17). Nothing uses the overlay before step 4.2.
  - Tests: complete then refresh with the old server state keeps the row completed; complete then uncomplete cancels out; a created task appears at the top with a pending flag; an operation on a task missing from the snapshot is ignored. Also: an operation the server already applied changes nothing; a ticked task becomes the first completed one; two creates put the newer on top; a task added to My Day goes to the top; created tasks show without a snapshot; temporary IDs are unique.
- [x] **4.2 Complete and uncomplete.**
  - Files: `Net/GraphAPI.swift` (`setCompleted`), `Sync/SyncEngine.swift` (the write loop), `Sync/TaskWriter.swift` (what the engine sends through, `GraphAPI` in the app), `Store/TodayStore.swift` (the operations, `setCompleted(_:for:)`, `openTasks(keeping:)`), `Today/TodayProvider.swift` and `Today/MyDayFeedProvider.swift` (`apply(_:toTask:)`), `Panel/TaskRow.swift`, `Panel/CompletedSection.swift`, `Panel/PanelView.swift` (the 1.5 s), `AppEnvironment.swift`, tests.
  - Behaviour of §3.1 (strike, 1.5 s, move) and the result table of §4.6, without the 24 h limit, the row's error and the outbox file, which are steps 4.4 and 4.5.
  - Check: tick a task → struck through at once, done on the phone within 10 s. Untick it in "Completed" → back in the list and open on the phone. Tick with Wi-Fi off → stays ticked, indicator "Offline"; Wi-Fi on → done on the phone without touching anything. Delete a task on the phone, tick it on the Mac before the next refresh → it disappears quietly. Tick a recurring task → note what the phone shows (the server creates the next occurrence, G16), untick it, and write what happened in `docs/journal.md`.
- [x] **4.3 Add a task.**
  - Files: `Net/GraphAPI.swift` (`createTask`, `defaultListID`), `Substrate/SubstrateAPI.swift` (`setCommittedDay`), `Substrate/SubstrateDTO.swift` (its body), `Today/MyDayService.swift` (`setMyDay`), `Today/SubstrateMyDayService.swift`, `Sync/TaskWriter.swift` (`createTask(title:)`), `Sync/PendingOperation.swift` (`TaskAddress`, the created task in `create`), `Sync/Overlay.swift`, `Sync/SyncEngine.swift` (the two steps, the order), `Store/TodayStore.swift` (`add(title:)`), `Panel/AddTaskField.swift`, `Panel/PanelView.swift`, `AppEnvironment.swift` (the engine gets the `MyDayService`), tests.
  - The empty state of §3.1 gets its second line, "Add your first task below." (`Panel/EmptyStates.swift`): the field it points to exists from this step.
  - a. Graph create in the default list. b. (Mode A) one Substrate `PATCH`: `CommittedDay` = today at send time, `PostponedDay` = null, `CommittedOrder` = top of My Day plus one hour (decision 27). §4.6 says how a retry, a refusal and a tick on the new task go. ("In Mode B, create with `dueDateTime` = today" was for the gate's Mode B, not taken; the fallback of step 6.2 does it at run time.)
  - Check: type a title, Return → row appears at once, field clears and keeps focus; the task is at the top of My Day on the phone within 10 s and in your default list. An empty or whitespace title does nothing. Two quick adds keep their order.
- [x] **4.4 Outbox.**
  - Files: `Sync/Outbox.swift`, `Sync/PendingOperation.swift` (`Codable`, `maybeCreatedSince`), `Store/TodayStore.swift` (owns the file, like `snapshot.json`; the notice), `Sync/SyncEngine.swift`, `Sync/TaskWriter.swift` (`findTask`), `Net/GraphAPI.swift` (`openTasks(listID:)`), `Net/RetryPolicy.swift` (`mayHaveBeenApplied`), `Panel/ExpiredChangesNotice.swift`, `Panel/PanelView.swift`, `AppEnvironment.swift`, tests with a temporary directory and a fake API.
  - `outbox.json`, the retry table of §4.6, the duplicate check for ambiguous creates, the 24 h limit and its notice (the rest of the table came with step 4.2).
  - Tests: every row of the §4.6 table; the outbox survives a restart; an ambiguous create that did reach the server is not sent twice.
  - Check: Wi-Fi off, add "offline test", quit the app, Wi-Fi on, relaunch → the task reaches the phone once, not twice.
- [x] **4.5 Errors on screen.**
  - Files: `Panel/TaskRow.swift`, `Panel/CompletedSection.swift`, `Panel/PanelView.swift`, `Panel/SyncIndicator.swift`, `Settings/AccountRows.swift`, `Settings/SettingsView.swift`, `TodoMenuBarApp.swift` (the settings read the store); in `TodoCore`, `Store/TodayStore.swift` (the refused changes, `failure(of:)`, `retry(_:)`, `ChangeFailure`), `Store/AccountStore.swift` (signing in again while signed in), `Sync/SyncEngine.swift` (`refuseSending`).
  - Row-level error with "Retry", "Not in My Day" flag, "Sign-in required" indicator that opens settings. The settings offer the sign-in again without signing out, which the check needs: Sign Out drops the tick that waits.
  - Check: revoke the app at <https://account.microsoft.com/privacy/app-access>, tick a task → within a minute the indicator turns red, the tick stays pending; sign in again → it goes through.

### M5 — Global quick-add

Outcome: one shortcut from any app, type, Return, done.

Learning notes: bridging SwiftUI into AppKit (`NSPanel`, `NSHostingView`), key window vs active app.

- [x] **5.1 Shortcut and recorder.**
  - [MANUAL] §5B B11.
  - Files: `QuickAdd/ShortcutNames.swift`, `Settings/SettingsView.swift`, `AppEnvironment.swift` (a debug log line when the shortcut is pressed, which step 5.2 replaces with the panel).
  - Name `quickAdd`, default ⌃⌥T (`initial:`, M9), `KeyboardShortcuts.Recorder` in settings.
  - If the library does not build with this toolchain: a ~60-line Carbon `RegisterEventHotKey` wrapper with the fixed default, and the recorder moves to V2.
  - Check: the recorder shows ⌃⌥T, accepts a new combination, and keeps it after a restart. No permission dialog appears.
- [x] **5.2 Floating panel.**
  - Files: `QuickAdd/QuickAddPanel.swift`, `QuickAdd/QuickAddView.swift` (with `QuickAddModel`), `QuickAdd/QuickAddController.swift`, `AppEnvironment.swift` (the shortcut toggles the popup), `Localizable.xcstrings` (three strings of §3.5).
  - `NSPanel` subclass: borderless, `.nonactivatingPanel`, `canBecomeKey = true`, level `.floating`, joins all spaces, works over full-screen apps, centered on the screen under the mouse. Shown at once with `orderFrontRegardless`, made key once the shortcut's modifiers are released, not with `makeKeyAndOrderFront` (M19); one SwiftUI view for the app's life, whose field takes the focus once the panel is key; Esc and losing key status close it; the shortcut toggles it. Return does nothing until step 5.3.
  - Check: from Safari, from a full-screen app and from another Space, the shortcut shows the field with the cursor in it; typing goes to the field at once; Safari stays the active app in the menu bar; Esc closes and typing returns to Safari.
- [x] **5.3 Wire it.**
  - Files: `QuickAdd/QuickAddView.swift`, `QuickAdd/QuickAddController.swift`, `QuickAdd/QuickAddPanel.swift` (Esc without a field, M19), `AppEnvironment.swift` (the controller gets the stores), `Panel/AddTaskField.swift` (comment), `Localizable.xcstrings`; in `TodoCore`, `Store/TodayStore.swift` (`taskTitle(from:)`) and its tests.
  - Return calls the same `TodayStore.add` as the panel, shows "Added ✓" for 300 ms, closes. Signed out: the field is replaced by "Sign in from Settings". `QuickAddModel` (step 5.2) holds what the view shows.
  - Found in step 5.2: a pasted text keeps its line breaks in the field, and `TodayStore.add` trims only the ends of a title. Line breaks inside a title become spaces, for both fields.
  - Found in step 5.3: without a field, Esc did not reach the panel; a title dropped with Esc came back at the next opening (M19).
  - Check: shortcut, type, Return → the task is in My Day on the phone within 10 s and in the panel when you open it. Offline → it closes normally and the task arrives when the network returns.

### M6 — Daily driver

Outcome: installed in /Applications, starts at login, survives bad days.

- [x] **6.1 Keyboard navigation.**
  - Files: `Panel/PanelView.swift`, `Panel/TaskRow.swift`, `Panel/CompletedSection.swift`; in `TodoCore`, `Store/RowSelection.swift` (moving the selection, and keeping it in place when the rows change) and its tests.
  - §3.1 keyboard rules with `@FocusState` and `.onKeyPress` on the list's scroll view, which takes the keyboard as a whole (`.focusable()`); each row draws its own highlight, and `ScrollViewReader` scrolls to it. Not `List(selection:)`: a `List` has no height of its own (0 pt measured in step 6.1), and the panel is as tall as its rows (step 3.7). Esc from the list sends `cancelOperation(_:)` itself (M15).
  - Check: open the panel and, without the mouse, move with the arrows, tick with Space, Tab to the field, add a task, Esc to close.
- [x] **6.2 Official fallback.** (In Mode B: do this right after 3.2 instead.)
  - Files: `Today/DueDateProvider.swift`, `Today/FallbackPolicy.swift`, `Sync/SyncEngine.swift`, `Panel/PanelView.swift` (title), `Panel/MyDayUnavailableBanner.swift`, `Panel/EmptyStates.swift`, `Settings/SettingsView.swift` (source picker), `AppEnvironment.swift`, `TodoMenuBarApp.swift`, `Localizable.xcstrings`; in `TodoCore` also `Store/Preferences.swift` (the choice, kept in `UserDefaults`), `TodaySnapshot.Source.dueDateFallback`, `GraphAPI.setDueDay` and `TaskWriter`, `Overlay`, `TodayStore`; tests.
  - §4.4. The settings picker forces either source. While the fallback shows, a task added in the panel is created with today as due date instead of being put in My Day, which the fallback does not show (left by step 4.3); the overlay's row for it has no due day yet (open point of step 4.1). Done as the create's second step: a Graph `PATCH` of `dueDateTime` in place of the Substrate one (§4.6).
  - Tests: three structural failures switch; transient failures never do; the probe restores the feed; the due-date filter keeps today and overdue, drops future and undated tasks.
  - Check: choose "Due today and overdue" in settings → the panel lists tasks due today and overdue, the header says "Today". Back to "My Day (To Do)" → the mirror returns.
- [x] **6.3 Remaining settings.**
  - Files: `Settings/SettingsView.swift`, `Settings/DisplayRows.swift` (the Display section, bound to `Preferences`), `Panel/PanelView.swift` ("Completed"), `Panel/TaskRow.swift` (a translator's comment), `AppEnvironment.swift` (each setting and Refresh to the engine), `TodoMenuBarApp.swift` (the count), `Localizable.xcstrings`; in `TodoCore`, `Store/Preferences.swift` (made by step 6.2 for the source; this step adds the other settings), `Store/AccessCheck.swift` (keeps the lists it reads), `Store/TodayStore.swift` (`refresh()`, the list of a new task), `Sync/PendingOperation.swift` (`Change.create`'s `listID`), `Sync/Overlay.swift`, `Sync/TaskWriter.swift` and `Net/GraphAPI.swift` (`newTaskListID(chosen:)`), `Sync/SyncEngine.swift` (`Reason.requested`), `Today/TodayProvider.swift` (`ReadUrgency`, in place of "the panel opened"), `Today/MyDayFeedProvider.swift` and `Today/DueDateProvider.swift`, tests.
  - List picker for new tasks (default: `defaultList`), "Include tasks due today", "Show completed tasks", count next to the icon, "Refresh", last-sync text (relative time from the system formatter, `.abbreviated` style, see the trap in P7). §3.3 says how each behaves.
  - Tests: each setting's default and its value after a relaunch; a new task keeps the list chosen when it was added, is created there and looked for there after a lost answer; a list gone gives way to the default list; an outbox of step 4.4 still reads; Refresh during a refresh gets one more after it; Refresh sweeps even a few seconds after a sweep that worked, not within a minute of one that failed.
  - Check: each control changes the panel immediately and keeps its value after a restart; the count matches the "remaining" number in the panel header.
- [x] **6.4 Install and launch at login.**
  - Files: `Platform/LoginItem.swift`, `Settings/SettingsView.swift` (`LoginItemRows`), `Localizable.xcstrings` (three strings of §3.5), `Platform/SingleCopy.swift` and `AppEnvironment.swift` (one copy at a time), in `TodoCore` `Store/RunningCopy.swift` and its tests, `.gitignore`, `Makefile` (builds in `build.noindex/`; `install`: Release build, `make check-signing` on it, quit the running app, replace `/Applications/$(APP_NAME).app` with `ditto`, verify the copy's signature, open it; `check-signing` takes the copy to look at, `SIGNED_APP`, and fails on an ad hoc signature).
  - The toggle reflects `SMAppService.mainApp.status` and calls `register()` / `unregister()`; it is disabled with a hint when the app is not running from /Applications, and when System Settings blocks it, with a button that opens them (§3.3).
  - Found in step 6.4: macOS runs every copy of the app that is opened (M22), and two copies would share the token, the cache and the outbox, and could send the same queued change twice. The copy that started first stays, and a later one quits before it reads anything (`SingleCopy` in the app, `RunningCopy` in `TodoCore`, with tests). `make` builds into `build.noindex/`, which Spotlight leaves out, so only the copy in /Applications shows there.
  - Found in step 6.4: `make check-signing` runs on the Release build before anything is replaced, so a build that fails it never takes the place of a working copy; the copy is then checked with `codesign --verify`. The check quits the app before logging out: macOS can reopen at login the apps open at logout, which would hide a login item that does not work.
  - Check [C2]: `make install`, enable the toggle, quit the app, log out and in → the icon is there, the app runs from /Applications, and you are still signed in with no keychain prompt. The Debug build opened from the Finder while the installed copy runs adds no second icon.
- [x] **6.5 Open in To Do.**
  - Files: `Platform/ToDoAppLauncher.swift`, `Panel/TaskRow.swift`, `Panel/CompletedSection.swift`, `Panel/PanelView.swift` (Return, closing the panel), `Localizable.xcstrings` (the title's tooltip, §3.5); in `TodoCore`, `Models/ToDoSearchLink.swift` (the link) and its tests.
  - Clicking a title, or Return on a selected row, opens `ms-to-do://search/<title, percent-encoded>` (decision 30), sent to the To Do app by its bundle identifier. It does nothing when the To Do app is not installed. The title is trimmed at its ends and percent-encoded twice, everything but ASCII letters, digits and `-._~` each time, because the To Do app decodes it twice (M11).
  - Decided with you in step 6.5: the panel closes when it opens To Do (a title, Return, "Open To Do"), as macOS's own panels close when they open another app; left open, it stayed over To Do's window until a click outside it. It sends Esc's action, `cancelOperation(_:)`, to the key window, which is the panel while it is used; Esc now goes the same way (step 6.1).
  - Found in step 6.5: a title with a `/` opened To Do without a search. The app splits the link at each `/` once decoded, then decodes the text again (M11); encoded twice, `/` and `%` survive both.
  - Check: clicking a title, or Return on a selected row, opens the To Do app on a search for that title, with the task among the results, once with the To Do app already open and once with it quit; also for a made-up task whose title holds an accent and `/ ? # + &` (how the To Do app reads an encoded link, and whether it keeps the search when the link launches it, is not known before this check). Each of these, and "Open To Do", closes the panel, also after Tab has put the keyboard in the add field; Esc still closes it from the list and from the field.
- [ ] **6.6 Resilience pass.**
  - Files: logging across `TodoCore` (`SyncEngine`, `AccessTokenProvider`, `AuthorizedClient`, `AccountStore`, `PendingOperation.Change.kind`), `docs/test-matrix.md`; fixes in `SyncEngine`, `AccessTokenProvider`, `RetryPolicy` (`isUnreachableHost`), and their tests.
  - Run and record this matrix; fix what fails. `docs/test-matrix.md` says how to run each row on the installed app, how to read the log, the unit tests that play each row, and the results:

    | Scenario | Expected |
    | --- | --- |
    | Wi-Fi off for 10 minutes, then on | indicator grey then green within 5 s of return, queued writes sent |
    | Sleep overnight | at wake: refresh, new day, empty My Day state |
    | Panel open across midnight | header date and content switch without reopening |
    | 30 ticks in 30 seconds | all applied, no 429 loop, order kept |
    | Same task ticked on phone and Mac | no error |
    | Task moved to another list on the phone | row updates, tick still works after the next refresh |
    | Substrate host blocked in `/etc/hosts` | banner and fallback after three tries, mirror back after unblocking (decided with you in step 6.6: a host that cannot be reached while Graph answers counts toward the switch, §4.4; the banner shows from the first try, the switch comes at the third, at the poll's rhythm) |
    | Refresh token revoked | red indicator, re-login restores, nothing lost |
    | Installed app left running for 3 days | memory stable, last sync recent |

  - Found in step 6.6, before any run, and fixed: back online after ten minutes, the backoff was at 5 minutes and the watchdog had tripped, so a failure right after the return waited 5 minutes and the first refresh showed orange; a refresh still out at the return kept its "no connection" failure on screen (§4.5). A refresh token refused for Substrate left Graph's access token in memory, and a revoked account looked like My Day alone refused, with the banner, for up to an hour (§4.3, open point of step 6.2).
  - Found in step 6.6 by your run of row 4: a task unticked under "Completed" went to the bottom of the open tasks, then up to its place a second or two later, when the refresh after the write came. The overlay now puts it back in its place at once, by the order of the snapshot's source (§3.1); it reasoned in step 4.1 that the order is the provider's, and each provider now lends it its rule (`comesFirst`).
  - Found in step 6.6 in the log of the installed build of step 6.5: the Mac asleep from 10:03 to 16:10 woke in the dark about every 15 minutes, and at 22 of those wakes the app logged the watchdog, its waits running on a clock that counts sleep. The engine's clock now stops during sleep (§4.5).

- [ ] **6.7 README, and publication if you want it.**
  - Files: `README.md`, `CLAUDE.md`; `LICENSE` only if the repository goes public.
  - README in English: what the app does, a screenshot with made-up tasks, the unofficial notice (decision 25), requirements, setup (your own Entra registration as in §5A, `Config/Local.xcconfig`, `git config core.hooksPath .githooks`, `make install`), where tokens are stored, how to sign out and revoke access, known limits.
  - Check: clone the repository into a temporary folder and follow only the README: it leads to a running app. `python3 scripts/check_repo.py --history` passes.
  - [MANUAL] Only if you decide to publish: §5D, in order.

### After V1

- [ ] Use it for a week. Note what you reached for and could not do; reorder §9 accordingly.

---

## 7. Testing strategy

**Unit tests (Swift Testing, `make test`, no network, no Xcode):** everything in `TodoCore`.

- Mapping: every fixture from M0, both APIs, every date shape, time zones and DST.
- Formatting: `DayText` in `en_US` and `fr_FR`, with the locale and the calendar injected.
- Auth: PKCE, URL building, token rotation, concurrent refresh, tenant check.
- HTTP rules: status classification, `Retry-After`, host allow-list.
- Sync: coalescing, backoff, status transitions, watchdog, fallback policy, with an injected clock and fake providers. No test sleeps for real.
- Writes: overlay reducer, every row of the result table, outbox persistence, duplicate guard.

**Repository checks (`make check`, and the pre-commit hook for the first one):** `check_repo.py` looks for tokens, the values of `Local.xcconfig` and email addresses in what git tracks, and has a `--self-test`; `check_strings.py` fails when a string has no French translation.

**Not unit-tested, checked by hand with the step's "Check" list:** the sign-in sheet, the keychain, panel focus and keyboard, the global shortcut, the floating panel, launch at login, all cross-device timing, each screen in both languages (`make run L=en`, `make run L=fr`), and the resilience matrix of step 6.6 on the installed app (`docs/test-matrix.md`, which also names the unit tests that play each scenario). UI automation of a menu-bar extra is brittle and not worth it for one user.

**Never in automated tests:** your real account. Tests only use sanitized fixtures. The spike script is the only tool that talks to Microsoft outside the app.

---

## 8. Risks and open questions

Ranked by impact.

| # | Risk | Likelihood | Mitigation |
| --- | --- | --- | --- |
| 1 | The undocumented endpoint changes or closes (it works today with your account and your own client ID: M0) | certain eventually | two calls behind `MyDayService`; automatic official fallback; fixtures make a format change a 1-file fix |
| 2 | Azure for Students cannot be opened with the personal account, or the school address is not accepted | medium | Azure free account with a card. To run M0 without waiting, the spike can borrow the public "Microsoft Graph Command Line Tools" client ID (`14d82eec-204b-4c2f-b7e8-296a70dab67e`), as [mstodo-mcp][s-burnedikt] does. Spike only, typed into `Local.xcconfig` like any client ID (the script has no built-in default): the app needs its own registration for the redirect URI |
| 3 | A token, the client ID or personal data (address, task titles) is committed and published; git history keeps it for good | low, but hard to undo | nothing sensitive is ever written inside the working tree (§4.8); `sanitize` for fixtures; `make check` and the pre-commit hook from the first commit; `--history` scan before going public. If it happens anyway: first revoke the app at <https://account.microsoft.com/privacy/app-access>, which kills the refresh token, then clean the history |
| 4 | `MenuBarExtra` focus or keyboard bugs on macOS 27 | medium | Plan B in decision 7, one file |
| 5 | The Personal Team certificate expires after a year and the app stops launching | certain | renewal at the end of November each year, the first before 2027-12-01 (C3: a new certificate from Xcode, then `make install`); `CLAUDE.md` points there; `make check-signing` guards against an embedded profile |
| 6 | A date mapping error puts a task on the wrong day near midnight or after travel | medium | `LocalDay` everywhere, explicit `date` on the feed, the due-day rules of decision 31 tested on the M0 fixtures |
| 7 | A task is created twice after an ambiguous timeout | low | the moment of the `POST` is saved before it leaves, and the task's list is searched before any retry (steps 4.4, 6.3); a task the server makes after that search, from a request it got late, is not caught |
| 8 | Exchange throttles requests | low | serial requests, two at a time for the due-today sweep only (decision 29), `Retry-After`, 60 s background cadence for the feed and 5 minutes for the sweep |
| 9 | KeyboardShortcuts lags behind Swift 6.4 or macOS 27 | low | Carbon fallback in 5.1 |
| 10 | The sandbox blocks the auth sheet (the keychain works with it: M17) | low | turn the sandbox off (decision 13) |
| 11 | The school account gets used | none by construction | four guards in §4.3 |
| 12 | The due-today sweep costs one request per list (34 today) and grows with the number of lists | certain, small | two at a time, every 5 minutes, last result kept in the snapshot; the "Include tasks due today" preference turns it off |
| 13 | Recurring tasks behave unexpectedly when ticked then unticked (the server creates the next occurrence, G16) | medium | observed in step 4.2 before relying on it; the feed is read again after every write |

Note on risk 1: the endpoint is unsupported. Each user reads and writes their own data with a token they consented to, through their own app registration; keep the request rate low. Publishing the source does not change that, but it makes the project visible: do not distribute built copies or a shared client ID, and keep the notice of decision 25 at the top of the README.

Answered on 2026-11-14: the order mirrors the phone, ⌃⌥T is the default shortcut, the app is named TodoMenuBar, the ephemeral sign-in is fine, and "show tasks due today in My Day" is on (§0, decisions 12, 22 and 24).

Second round, same day: `PLAN_PROMPT.md` stays local and `PLAN.md` is the only plan in the repository; the license is chosen only if the repository goes public; commits keep the global git address for now and the history is rewritten before any publication (§5D D2); the French strings say "vous".

The Apple team ID stays out of the project file, in `Config/Local.xcconfig` (decision 20 says what it is; confirmed by you). It costs the second half of step B9.

Answered by M0 on 2026-11-15: Mode A; new tasks at the top of My Day; no `x-anchormailbox`; tasks due today through Graph, two requests at a time; titles open a search in the To Do app (decisions 26 to 33).

No open question is left. Nothing blocks M1.

---

## 9. V2+ backlog

In rough order of value per effort:

1. Toggle the star (one Graph patch).
2. "Remove from My Day" in a row context menu (one Substrate patch).
3. Section "Overdue" for overdue tasks outside My Day, and "Suggestions" like the official app.
4. Quick-add syntax: `!` for important, `#list`, and day words ("tomorrow", "monday"), which then have to be recognised in both languages.
5. Edit a title in place; delete with undo.
6. App icon for the Dock and the login-items list.
7. Steps (checklist items) read-only under a task.
8. Recorder for the shortcut if 5.1 fell back to Carbon.
9. (Dropped.) `$batch` for the due-today sweep and the fallback provider: measured in M0, it does not help (G15).
10. Delta sync and a full list view. Only if the panel ever shows whole lists; it reverses decision 3.
11. More languages: one more column in the String Catalog.
12. Downloadable builds. They need a paid Apple Developer account for notarization and a decision about sharing a client ID; it reverses decision 25.
13. Reorder My Day by dragging: one Substrate patch, `CommittedOrder` = midpoint of the two neighbours, as the phone does (S4).
14. A confirmation before "Sign Out" when changes wait to be sent, which it deletes: "2 changes have not been sent to Microsoft yet. Signing out deletes them.", with Cancel and Sign Out. Only then; otherwise Sign Out stays as it is. From step 6.6: while the sign-in was required, the owner chose "Sign Out" next to "Sign In…" and lost a tick. A line of explanation always shown under "Sign-in required" was rejected with the owner: text that explains every button makes an app look over-explained, where a confirmation shows only when something would be lost.

Not planned: notes, reminders and notifications, recurrence editing, list management, search. The official app does these. Not planned either: work and school accounts. Their organisation decides which apps may reach them, often only those of a verified publisher, a user usually cannot register an app in its directory (decision 25), and My Day was tested with a personal account only (journal, 2026-12-05).

---

## 10. Sources

Microsoft Graph and identity (official):

- [todoTask resource, v1.0][g-task] · [beta][g-task-beta]
- [todoTaskList resource][g-tasklist]
- [Update todoTask][g-update] · [List tasks][g-list] · [todoTask: delta][g-delta]
- [Change notifications overview][g-notif] · [Throttling limits][g-throttle]
- [Refresh tokens][a-refresh] · [ID token claims][a-idtoken] · [Redirect URI rules][a-redirect]
- [MSAL keychain configuration][a-msal-kc]
- [Azure for Students][a-students]
- [RFC 8252, OAuth 2.0 for Native Apps][a-rfc8252] (IETF, redirect URI scheme)
- [Authorization code flow][a-authcode] (parameters, token errors) · [OpenID Connect Core 1.0][a-oidc] (ID token validation)

Undocumented endpoint (third party):

- [dszp.dev, "Setting 'My Day' in Microsoft To Do from your own Entra app", 2026-05-25][s-dszp] and its [Substrate client source][s-dszp-client]
- [overexact.com, "Microsoft To Do API"][s-overexact]
- [burnedikt/mstodo-mcp][s-burnedikt] (personal accounts, `/consumers`)
- [qaq112233/mstodo-go, My Day feed verification][s-go-feed]
- [Microsoft Q&A, app registration without a directory, 2026-10-19][a-qa]

Apple and macOS:

- [TN3125: Inside Code Signing: Provisioning Profiles][x-tn3125]
- [Apple Developer memberships comparison][x-memberships]
- [Forum 705932, macOS development without a paid account][x-forum-free]
- [MenuBarExtra][x-mbe] · [SMAppService][x-smapp]
- [WWDC26 session 289, "Modernize your AppKit app"][x-wwdc289]
- [Forum 836113, NSStatusItem issues on macOS 27][x-forum-27]
- [SimpleSimulatorManager PR 127][x-ssm]
- [steipete, "Showing Settings from macOS Menu Bar Items", 2025][x-steipete]
- [sindresorhus/KeyboardShortcuts][x-ks]
- [Adding a build configuration file to your project][x-xcconfig]
- [Localizing and varying text with a string catalog][x-xcstrings]
- [Information Property List Key Reference, Core Foundation keys (archived)][x-plistkeys]

Publishing:

- [GitHub Docs, About push protection][x-ghpush]
- [GitHub Docs, Removing sensitive data from a repository][x-ghremove]
- [git-filter-repo manual][x-filterrepo]

[g-task]: https://learn.microsoft.com/en-us/graph/api/resources/todotask?view=graph-rest-1.0
[g-task-beta]: https://learn.microsoft.com/en-us/graph/api/resources/todotask?view=graph-rest-beta
[g-tasklist]: https://learn.microsoft.com/en-us/graph/api/resources/todotasklist?view=graph-rest-1.0
[g-update]: https://learn.microsoft.com/en-us/graph/api/todotask-update?view=graph-rest-1.0
[g-list]: https://learn.microsoft.com/en-us/graph/api/todotasklist-list-tasks?view=graph-rest-1.0
[g-delta]: https://learn.microsoft.com/en-us/graph/api/todotask-delta?view=graph-rest-1.0
[g-notif]: https://learn.microsoft.com/en-us/graph/change-notifications-overview
[g-throttle]: https://learn.microsoft.com/en-us/graph/throttling-limits
[a-refresh]: https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens
[a-idtoken]: https://learn.microsoft.com/en-us/entra/identity-platform/id-token-claims-reference
[a-redirect]: https://learn.microsoft.com/en-us/entra/identity-platform/reply-url
[a-msal-kc]: https://learn.microsoft.com/en-us/entra/msal/objc/howto-v2-keychain-objc
[a-students]: https://azure.microsoft.com/free/students
[a-qa]: https://learn.microsoft.com/en-us/answers/questions/6042112/no-path-for-a-solo-developer-to-get-an-entra-clien
[s-dszp]: https://dszp.dev/2026/05/25/my-day-microsoft-to-do-entra-app/
[s-dszp-client]: https://github.com/dszp/mstodo-mcp-cloudflare/blob/main/src/core/graph/substrate-client.ts
[s-overexact]: https://overexact.com/microsoft-to-do/
[s-burnedikt]: https://github.com/burnedikt/mstodo-mcp
[s-go-feed]: https://github.com/qaq112233/mstodo-go/blob/main/docs/myday-feed-verification.zh-CN.md
[x-tn3125]: https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles
[x-memberships]: https://developer.apple.com/support/compare-memberships/
[x-forum-free]: https://developer.apple.com/forums/thread/705932
[x-mbe]: https://developer.apple.com/documentation/swiftui/menubarextra
[x-smapp]: https://developer.apple.com/documentation/servicemanagement/smappservice
[x-wwdc289]: https://developer.apple.com/videos/play/wwdc2026/289/
[x-forum-27]: https://developer.apple.com/forums/thread/836113
[x-ssm]: https://github.com/Heckscheibe/SimpleSimulatorManager/pull/127
[x-steipete]: https://steipete.me/posts/2025/showing-settings-from-macos-menu-bar-items/
[x-ks]: https://github.com/sindresorhus/KeyboardShortcuts
[x-xcconfig]: https://developer.apple.com/documentation/xcode/adding-a-build-configuration-file-to-your-project
[x-newproject]: https://developer.apple.com/documentation/xcode/creating-an-xcode-project-for-an-app
[x-xcstrings]: https://developer.apple.com/documentation/xcode/localizing-and-varying-text-with-a-string-catalog
[x-plistkeys]: https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html
[x-ghpush]: https://docs.github.com/en/code-security/secret-scanning/introduction/about-push-protection
[a-rfc8252]: https://www.rfc-editor.org/rfc/rfc8252.html
[a-authcode]: https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow
[a-oidc]: https://openid.net/specs/openid-connect-core-1_0.html#IDTokenValidation
[x-ghremove]: https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository
[x-filterrepo]: https://github.com/newren/git-filter-repo/blob/main/Documentation/git-filter-repo.txt
