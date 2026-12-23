# Design

How the app works, the facts it rests on, and the choices made with the options that were set aside.

Code comments point here: `S4` or `M19` is a fact of §1, "decision 27" is in §2, "§4.5" is a section. For a first read, take §2 and §4; §1 is the reference behind them.

- **My Day is not in Microsoft Graph.** The app reads and writes it through the endpoint the To Do apps use, which is undocumented: two calls behind one protocol. Everything else goes through Graph, and the panel falls back to Graph alone when My Day cannot be read.
- **Sync is polling, not a mirror.** One small request returns the whole of My Day, so the app reads it again instead of keeping a copy that could drift.
- **Changes show at once and survive a quit.** They are laid over the last snapshot, saved to disk and sent one at a time.
- **No Microsoft library and no paid Apple account.** Sign-in is OAuth 2.0 with PKCE, written in the app, and nothing in it needs a provisioning profile.

Before any Swift was written, a Python script ([`spike/`](../spike)) tried the undocumented endpoint on a real personal account. Comments call that stage M0. Its fourteen experiments, E1 to E14, are in [`spike-results.md`](spike-results.md), with requests, answers and timings.

## 1. Facts

The last column says where a fact comes from: a link to the documentation or to the people who reported it, an experiment of the spike (E1 to E14), or "observed", seen on macOS 27.2 with Xcode 27.2 while building the app.

### 1.1 Microsoft Graph, To Do API

| # | Fact | Source |
| --- | --- | --- |
| G1 | `todoTask` has no My Day property, in v1.0 or beta. | [v1.0][g-task], [beta][g-task-beta] |
| G2 | Every To Do operation accepts the delegated permission `Tasks.ReadWrite` for personal accounts. | [update][g-update], [list][g-list] |
| G3 | A task is completed with `PATCH /me/todo/lists/{listId}/tasks/{taskId}` and `{"status":"completed"}`. No `If-Match` header is documented, so there is no optimistic concurrency to rely on. | [update][g-update] |
| G4 | There is no query across lists: tasks are read one list at a time. | [list][g-list] |
| G5 | A list has a `wellknownListName`: `defaultList` (the built-in "Tasks"), `flaggedEmails` or `none`. | [todoTaskList][g-tasklist] |
| G6 | A task's `id` changes when the task moves to another list. | [v1.0][g-task] |
| G7 | Delta queries exist for the lists and for the tasks of one list. | [delta][g-delta] |
| G8 | Change notifications exist for the tasks of a list, delivered by webhook, Event Hubs or Event Grid only. Latency is under 2 minutes on average, 15 at most; a subscription lasts under 3 days. | [notifications][g-notif] |
| G9 | Limits per app and mailbox: 10,000 requests per 10 minutes and **4 requests at a time**. A `429` carries `Retry-After`. | [throttling][g-throttle] |
| G10 | `$filter=status ne 'completed'` works on the tasks of a list. | E9 |
| G11 | `$filter` works on `dueDateTime/dateTime` and `completedDateTime/dateTime`. With `le` alone, tasks **without** a due date come back too; a lower bound removes them. Results are paged with `@odata.nextLink`. | E9 |
| G12 | The two APIs write a due date differently. Graph gives local midnight converted to UTC (`2023-06-24T22:00:00` for June 25 in Paris), Substrate the calendar day (`"2023-06-25"`). Graph's `completedDateTime` follows a third rule: the day at UTC midnight. | E13 |
| G13 | A task completed through Graph without a date gets the **UTC** day: at 00:27 in Paris, the day before. | E7 |
| G14 | Graph names the default list in the account's language and the flagged-email list in English. | E14 |
| G15 | Reading the open tasks due today over 34 lists takes about 7 s one request at a time, 3.9 s two at a time, 2.5 s three at a time, and gets slower again at four. JSON batching does not help: a plain batch gets `429 activityLimitReached` on more than half its items, a chained one takes 5.6 s. | E12 |
| G16 | A recurring task is a chain of separate tasks: completing one makes the server create the next, with its own ID. What unticking a completed occurrence does to the next one is not known. | spike |
| G17 | List IDs are 104 characters long, task IDs 136, made of letters, digits, `-`, `_` and `=`. They have to be percent-encoded in a path. | spike |
| G18 | Graph keeps the date of the `dueDateTime` it is sent and drops the time. Local midnight written in UTC, the form it returns, gave the day before. Noon in UTC is the right day in any zone from UTC-11 to UTC+11. | observed |

### 1.2 My Day and the undocumented endpoint

| # | Fact | Source |
| --- | --- | --- |
| S1 | The To Do apps use `https://substrate.office.com/todob2/api/v1`. List and task IDs are the ones Graph returns. | E2, E3; [overexact][s-overexact], [dszp][s-dszp] |
| S2 | It takes a token for the scope `https://outlook.office.com/Tasks.ReadWrite`, minted from the same refresh token as Graph's: one sign-in, one consent. In the app registration it is a permission of *Office 365 Exchange Online*, added through the manifest. | E1, E2; [dszp][s-dszp] |
| S3 | Personal accounts work, with an app registration of one's own and the `/consumers` authority. | E2 to E7 |
| S4 | A task is in My Day when its `CommittedDay` is the day, a date-time at UTC midnight. Clients compare it with their **local** day: My Day empties at local midnight and nothing changes on the server. `CommittedOrder` sorts My Day, descending; it is a **date-time, not a number**, and tasks without one come last. The phone gives a new task the top value plus about 70 minutes, and a moved task the midpoint of its two neighbours. | E3, E5, E11 |
| S5 | `GET /myDayFeed/sections/tasks?date=YYYY-MM-DD` returns the tasks of that day, sorted, completed ones included, in about 50 ms. Without `date` the server takes the **UTC** day. An empty day is `{"Value":[]}`. No paging was seen. | E3, E11; [mstodo-go][s-go-feed] |
| S6 | `GET /tasks?$filter=CommittedDay eq 2026-11-14T00:00:00Z` returns the same tasks in about 200 ms. The other filters tried there fail. | E4, E12 |
| S7 | `PATCH /taskfolders/{listId}/tasks/{taskId}` with `{"CommittedDay": "YYYY-MM-DD", "PostponedDay": null}` puts a task in My Day, and `{"CommittedDay": null}` takes it out. `CommittedOrder` can go in the same call. The phone shows the change at once. | E5, E6 |
| S8 | The `x-anchormailbox` header that other clients send is not needed. | E5, E8 |
| S9 | The shape of the answers drifts, according to other projects: a collection comes as `value`, `Value` or a bare array, a date as an object, a string or null. The spike saw `Value`, and errors as `{"error": {"code", "message"}}`. The message can quote the path of the request, IDs included. | [dszp client][s-dszp-client]; E3, E12 |
| S10 | With the To Do setting that shows tasks due today in My Day, the official apps add them **themselves**: the feed does not contain them. They show last among the open tasks, and stay among My Day's completed tasks once ticked. | E12; observed |
| S11 | Microsoft can change or remove this endpoint without notice. | by nature |
| S12 | The To Do Mac app can show stale data: an old My Day order until a relaunch, tasks added on the web that never arrive. The phone and the web app always agreed with the server, so they are what the app is checked against. | E10; observed |

### 1.3 Authentication

| # | Fact | Source |
| --- | --- | --- |
| A1 | A personal account without a directory can no longer register an app. | [Microsoft Q&A][a-qa] |
| A2 | Azure for Students gives a directory without a credit card. | [Azure for Students][a-students] |
| A3 | A refresh token belongs to a user and a client, not to an API: one mints access tokens for Graph and for `outlook.office.com`. It lasts 90 days, is replaced at each use, and can be revoked. | [refresh tokens][a-refresh] |
| A4 | Personal accounts always sign in to the tenant `9188040d-6c67-4c5b-b112-36a304b66dad` (claim `tid`). | [ID token claims][a-idtoken] |
| A5 | A native app registers its redirect URI under "Mobile and desktop applications", without query parameters. | [redirect URIs][a-redirect] |
| A6 | MSAL for macOS keeps its tokens in a keychain access group, which requires the Keychain Sharing entitlement. | [MSAL keychain][a-msal-kc] |
| A7 | On macOS, `keychain-access-groups` is a *restricted* entitlement: a provisioning profile has to authorize it. | [TN3125][x-tn3125] |
| A8 | `/authorize` can ask for scopes of several APIs, a token request for one API only. A refresh token comes only with `offline_access`, and the new one replaces the old. | [code flow][a-authcode] |
| A9 | Token errors are JSON with `error` and `error_description`. `invalid_grant`, `interaction_required` and `consent_required` need a new sign-in; `temporarily_unavailable` is worth a retry; the others need a fix in the request or the registration. On the redirect, `access_denied` means the user declined, and an error is documented without `state`. | [code flow][a-authcode] |
| A10 | An ID token received straight from the token endpoint may be trusted through the TLS connection instead of its signature. | [OpenID Connect §3.1.3.7][a-oidc] |

### 1.4 macOS

| # | Fact | Source |
| --- | --- | --- |
| M1 | A Mac app without a restricted entitlement needs no provisioning profile. App Sandbox and Hardened Runtime are not restricted. | [TN3125][x-tn3125] |
| M2 | The provisioning profiles of a free Apple account expire after **7 days**. | [memberships][x-memberships] |
| M3 | Without a profile, only the signing certificate expires, after about a year; the app then stops launching. | [forum 705932][x-forum-free] |
| M4 | `MenuBarExtra` with the `.window` style shows a panel. It has no API for a right-click menu, nor to open it from code. | [MenuBarExtra][x-mbe] |
| M5 | On macOS 27, AppKit decides when a status item's panel opens and closes, and handles its keyboard focus. `MenuBarExtra` does that work for the app. | [WWDC26, 289][x-wwdc289] |
| M6 | Nothing in the app or in a script can open that panel: the accessibility action and `performClick(nil)` return and open nothing. Only a real click, or a mouse event posted at the icon's position, does. | [report][x-ssm]; observed |
| M7 | macOS 27 has open bugs in `NSStatusItem`, which hurt hand-made status items more than `MenuBarExtra`. | [forum 836113][x-forum-27] |
| M8 | `SettingsLink` and `openSettings` are unreliable from a menu-bar app. What works: switch to `.regular`, activate, show the window, switch back to `.accessory` when it closes. | [steipete][x-steipete] |
| M9 | KeyboardShortcuts registers global shortcuts as Carbon hot keys: no permission prompt, compatible with the sandbox. The default shortcut is written only when nothing is stored, so a cleared shortcut stays cleared. A sandboxed app cannot use ⌥ without ⌘ or ⌃. | [KeyboardShortcuts][x-ks]; observed |
| M10 | `SMAppService.mainApp` registers the app to open at login and gives its status. | [SMAppService][x-smapp] |
| M11 | The To Do Mac app declares the scheme `ms-to-do`. `ms-to-do://tasks/{id}` opens the app but not the task; `ms-to-do://search/{text}` opens a search. The text is decoded twice and must be one path component: a `/` encoded once loses the search, encoded twice it survives. Microsoft documents none of this. | E10; observed |
| M14 | The asset compiler ignores `stroke-opacity` in an SVG when the stroke colour is inherited, without a warning. `opacity` works. | observed |
| M15 | The panel closes on Esc and on a click outside without any code. Esc works by sending `cancelOperation(_:)`, which a text field does and a focusable SwiftUI view does not. The panel opens with the keyboard in its first text field unless a `@FocusState` set in `onAppear` takes it. VoiceOver reads the image's asset name unless the label has one. | observed |
| M16 | `NSApp.activate()` works only from a user action, such as a click on the panel's gear. The content of a `Window` scene gets `onDisappear` when the window closes. | observed |
| M17 | A sandboxed app signed by a Personal Team reads and writes the login keychain **without a prompt**. The item's access list holds the bundle identifier and the certificate, not the binary, so a rebuild reads it too. | observed |
| M18 | The panel's content gets `onAppear` at each opening and `onDisappear` at each closing. | observed |
| M19 | A borderless `.nonactivatingPanel` at level `.floating`, made key after `orderFrontRegardless()`, takes the keyboard while the app in front stays in front, full-screen apps included. Made key while the shortcut's modifiers are down, it keeps their release from that app. The focus of a SwiftUI field holds at every opening only with one hosting view for the app's life, asked for once the panel is key. That view cannot be made while SwiftUI evaluates the `App`'s initial state. A field being edited ignores a change of its text made while its window is hidden, unless the editing is ended first. Without a field, Esc needs `interpretKeyEvents`. | observed |
| M20 | An off-screen capture of a view inside a `glassEffect` loses most colours: they can only be checked on screen. | observed |
| M21 | `ASWebAuthenticationSession` runs in the default browser. With an ephemeral session, Chrome opens a window without extensions, so a password manager that lives in one cannot fill the password. | observed |
| M22 | macOS runs every copy of an app opened from another path, even with the same bundle identifier: two copies, two icons. Spotlight does not index a folder whose name ends in `.noindex`. | observed |
| M23 | SwiftUI keeps the content of a closed `Window` and goes on updating it. With a grouped `Form`, each update observes the rows again without ending the observation before: about 80 KB per refresh, 121 MB after four and a half days. Taking the form out of the window when it closes frees all of it. | observed |

### 1.5 Tools and formats

| # | Fact | Source |
| --- | --- | --- |
| P2 | A value typed in the target's Build Settings wins over the `.xcconfig` file. | [configuration files][x-xcconfig] |
| P4 | The Finder shows the file name of the `.app`, which is `PRODUCT_NAME`, unless it matches `CFBundleDisplayName`. | [Info.plist keys][x-plistkeys] |
| P6 | `xcodebuild` compiles the string catalog as it is and does not add the strings found in the code, as Xcode does. `xcrun xcstringstool sync` does it, from the `.stringsdata` files of the build. | observed |
| P7 | The system formatters give the right words in English and French, relative days included ("yesterday", "avant-hier"). Three traps: the `.narrow` relative style prints "-12 s" in French; `AnchoredRelativeFormatStyle` describes its anchor, not the date it formats; `.numeric` writes "in 0 sec." where `.named` writes "now". | observed |
| P8 | A private redirect scheme must be a domain name the developer controls, reversed. | [RFC 8252 §7.1][a-rfc8252] |
| P12 | Answers identify the account outside the task fields: the email address in Graph's `@odata.context`, the account's ID in the headers and the `CreatedByUser` of Substrate. The spike's sanitizer removes them. | spike |
| P15 | Xcode 27 writes the project as `project.xcproj`, a readable text file, instead of `project.pbxproj`. | observed |
| P18 | French plurals have the categories `one` (0 and 1), `many` and `other`. `Button`, `Toggle` or `Section` take a translator's comment only through a `Text` label. | observed |
| P19 | Swift 6.4.2 crashes on an `async` Objective-C delegate method when `NonisolatedNonsendingByDefault` is on. `@concurrent` avoids it. | observed |
| P20 | A date style without a time zone reads a time in the zone it was given and **ignores what follows the seconds**, a `Z` or an offset included. `Date.ISO8601FormatStyle` reads both, and refuses a time without a zone. | observed |
| P21 | `Date.HTTPFormatStyle` reads the usual form of an HTTP date, not the two obsolete ones. URLSession keeps the case of the header names it receives, and HTTP/2 sends them in lower case. | observed |
| P22 | With the upcoming feature `MemberImportVisibility`, a member is visible only in a file that imports its module. | observed |
| P23 | An Icon Composer document in the source folder joins the target by itself. Without a value for the dark appearance, the system draws it on black. | observed |
| P25 | A build never changes the date of the `.app` folder. With the version unchanged too, the Dock and Spotlight keep the icon they cached; a `touch` of the bundle renews the Dock's. | observed |

## 2. Decisions

The numbers are the order in which the decisions were taken; the groups are by subject. Decisions 26 to 33 come from the results of the spike.

### My Day and sync

- **2. My Day through the undocumented endpoint, with an official fallback.**

  | Option | Verdict |
  | --- | --- |
  | The endpoint of the To Do apps | **Chosen**: the only way to see the real My Day. Kept to two calls behind `MyDayService`. |
  | Official API only: tasks due today and overdue | **Fallback**, automatic when the first fails, and a choice in the settings. As the only source, it would change a habit: a due date on every task, instead of "Add to My Day". |
  | A marker of the app's own, such as a category | Rejected: invisible in My Day on the other devices, so a second system. |
  | The local database of the To Do Mac app, or driving that app | Rejected: it depends on the sync that gets stuck (S12), and the app has no scripting interface. |

- **3. No delta queries.** They maintain a full local mirror, and a mirror is what can drift or get stuck. The feed returns the whole view in one small request. Worth another look if the panel ever shows whole lists.
- **4. No change notifications.** They need a public HTTPS endpoint or an Azure resource, and are slower than polling (G8).
- **5. Polling:** when the panel opens, every 15 s while it is open, every 60 s while it is closed, and at once at a wake, a network return, a new day and after a write. That is about one request a minute, against a limit of a thousand (G9).
- **6. Latency, stated plainly.** A change made here reaches Microsoft at once. One made on the phone shows when the panel opens, or within a minute for the count in the menu bar. Better than that needs push (decision 4).
- **12. The order is the phone's**, with overdue dates in red. Putting overdue tasks first was rejected: the panel would no longer be the same view.
- **24. Tasks due today are part of My Day**, as the official apps show them. The feed leaves them out (S10), so the app adds them.
- **26. The endpoint is the app's normal mode.** The spike showed that it works with a personal account, for reading and for writing.
- **27. A new task goes to the top of My Day**, as on the phone: its `CommittedOrder` is one hour above the highest. Without one it would sit at the bottom (S4).
- **28. No `x-anchormailbox` header** (S8). The app never handles the account's ID.
- **29. Tasks due today come from Graph, one request per list, two at a time.** Batching was measured and rejected (G15). Two rather than three: a refresh and a write can run at the same moment, and 2 + 2 stays within the mailbox's limit (G9). It is the one exception to serial requests. This sweep runs at each opening of the panel and every 5 minutes, since it costs a request per list.
- **31. The due day is read differently from each API** (G12). From Substrate, `DueDate` as it is. From Graph, the UTC day of `dueDateTime` plus 12 hours, which undoes the conversion for any zone between UTC-11 and UTC+12 without knowing where the date was set. The text is never cut at the tenth character. Only dates set in Paris were seen in the spike.
- **33. The completed day is not used**, so the quirk of G13 has no effect: "Completed" is what the feed returns for the day.

### Sign-in and signing

- **1. No MSAL.** It needs a restricted entitlement (A6, A7), so a provisioning profile, which lasts 7 days with a free account (M2). `ASWebAuthenticationSession` with PKCE needs neither; the price is to write the token handling in the app.
- **13. The sandbox stays on**, with outgoing network as its only entitlement.
- **14. No paid Apple account.** The price is to renew the certificate and rebuild once a year (M3).
- **23. The redirect URI is `com.remibrenaut.todomenubar://auth`**: the bundle identifier as the scheme, as RFC 8252 asks (P8).

### Interface

- **7. `MenuBarExtra` for the panel**, the path Apple maintains on macOS 27 for focus and closing (M5). The alternative, an `NSStatusItem` with a panel of its own, would redo that work and meet the bugs of M7.
- **8. No right-click menu on the icon**: `MenuBarExtra` has none (M4). Quit and Refresh are in the settings.
- **9. The settings are a plain `Window`**, not the `Settings` scene, because of M8.
- **10. Quick add is a floating panel of its own**, which does not activate the app: the app in front stays in front. The menu-bar panel cannot be opened by a shortcut (M6).
- **11. KeyboardShortcuts for the global shortcut**, the only third-party dependency. The hot key alone would be short to write; the control that records a shortcut would not.
- **17. Quick add takes a title only.** A syntax for importance and dates was left out of the first version.
- **30. A click on a title opens a search for it in the To Do Mac app.** No link opens a task there (M11). The web link does, but would add the browser to the panel and the Mac app.
- **32. The app names the two built-in lists itself**, in the language of the interface (G14).
- **34. The app icon is a sun whose disc is a ticked checkbox, blue on white, in flat colours**, the same in the light and dark appearances. It takes To Do's colours, not its mark.

  | Option set aside | Why |
  | --- | --- |
  | The menu-bar check alone on a coloured background | It is the construction of To Do's logo in another colour |
  | A drawing of the menu bar and its panel | A generic list app once small |
  | Gradients, and the glass effect of macOS 27 | Flat colours were preferred, and the effect shades them |
  | Black or graphite with a colour, orange, one hue tone on tone | Did not hold up in the previews |
  | The two-tone blue check on a pale disc | To Do's check as it is, and blurred at 16 pt |

### Code and repository

- **15. The logic is a local Swift package, `TodoCore`**, and the app target stays thin. `swift test` runs every logic test without Xcode.
- **16. The cache is one JSON file**, not SwiftData: a few dozen tasks, easy to test, no migration.
- **18. English repository, interface in English and French.** Every string is in one String Catalog and macOS picks the language. `TodoCore` contains no text for the user: it returns values, and the app turns them into words.
- **19. Dates, times and counts go through the system formatters**, with the locale and the calendar given as parameters, so that the tests run in both languages.
- **20. Each developer's values stay in `Config/Local.xcconfig`**, which git ignores: the client ID and the Apple team ID. A client ID is not a secret, but each copy must use its own registration.
- **21. Tokens never touch the repository.** The app keeps its refresh token in the keychain, the spike outside the working tree, and a scan refuses a commit that holds one (§4.8).
- **22. One name, one identifier.** The display name is a build setting written in one place. The bundle identifier never changes; the keychain item, the log subsystem and the redirect URI derive from it.
- **25. Source code only.** No built app is distributed and no client ID is shared. The README says that the project is unofficial and that Microsoft may close the endpoint.

## 3. Interface

### 3.1 Panel

![The panel, with made-up tasks](images/panel.png)

The panel is 340 pt wide and grows to about 480 pt, then the list scrolls.

- **Order.** The tasks ordered in My Day, then those that are only due today, then "Completed", folded at first (§4.4). A task added in the panel shows on top.
- **Rows.** The second line shows what there is to show: the due date, red when overdue; the reminder, with its time today or its day later; the list, unless it is the default one. A reminder of an earlier day is left out, since Microsoft leaves it on after it rang. The star is display-only.
- **Ticking.** The task is struck through at once, keeps its place for 1.5 s, then moves to "Completed". Unticked, it goes back at once to its place among the open tasks.
- **Titles.** A click on a title, or on the line under it, opens a search for it in the To Do Mac app (decision 30) and closes the panel. Without that app, nothing happens.
- **An earlier day.** Tasks read on another day, from the cache at launch or at midnight, are greyed until a refresh brings today's.
- **A refused change** (§4.6) adds a line under its row, with "Retry": "Could not save", or "Not in My Day" for a new task that reached its list only. It goes with "Retry", a new tick, the next day or a sign-out.

The list area has other states:

- "My Day is empty.", or "No tasks for today." while the panel lists tasks by due date;
- "All done for today!", above the completed tasks;
- "Signed out": a sentence and "Sign In…", which opens the settings;
- no client ID: "No client ID configured. See the README.";
- a spinner, before the first answer after a sign-in.

Two notices can stand above the list. A banner says that My Day is unavailable while the tasks due today and overdue stand in for it (§4.4); the title is then "Today". Another says that a change older than 24 hours could not be sent, until the panel closes.

**Sync indicator.**

| Indicator | Colour | Means |
| --- | --- | --- |
| Synced 12 sec. ago | green | the last refresh worked |
| Syncing… | | a refresh has lasted more than a second |
| Offline | grey | no network |
| Error · retrying in 30 sec. | orange | a refresh failed |
| Last sync: 12 min. ago | orange | nothing has worked for ten minutes (§4.5) |
| Sign-in required | red | Microsoft refuses the sign-in; a click opens the settings |

**Keyboard.** The panel opens with the keyboard on the list and nothing highlighted, since it is mostly used with the mouse. ↑ and ↓ move the selection, Space ticks the task or folds "Completed", Return searches for the task in To Do, Tab goes to the add field and back, Esc closes. When a ticked task leaves, the selection goes to the row that takes its place.

### 3.2 Quick-add popup

It opens on the screen that has the pointer, above every window and full-screen app, when the shortcut's keys go down (⌃⌥T by default). The app in front stays in front (M19). Return adds the task, "Added" shows for 300 ms, and the popup closes. Esc, the shortcut again or a click elsewhere closes it, and the next opening starts empty. Line breaks in a pasted text become spaces, in the panel's field too. Signed out, a sentence takes the place of the field.

### 3.3 Settings window

One pane, drawn as a grouped form.

- **Account.** The address, and "Sign Out". When a sign-in is required, "Sign In…" shows above it: signing in again with the same account keeps the changes not sent, where "Sign Out" drops them (§4.3).
- **Display.** The source of today's tasks: "My Day (To Do)", with the automatic fallback, or "Due today and overdue", which never asks the undocumented endpoint. The list new tasks go to, chosen when the task is added. Whether to include the tasks due today, to show the completed ones, and to show the count in the menu bar.
- **Shortcut.** The recorder of KeyboardShortcuts (decision 11).
- **General.** "Open at login" shows what macOS says each time (M10) and works only for the copy in /Applications. "Last sync" is the time the tasks on screen were read. "Refresh" reads everything again.

### 3.4 Menu-bar icon

A check in one colour, with the proportions of To Do's: two bars of the same thickness t, 2t and 3t long, that meet at the bottom corner. It is a template image, so macOS tints it. The short bar is at half opacity, which gives two shades in one colour. The source is an SVG in `TodoMenuBar/Assets.xcassets/MenuBarIcon.imageset/`; its opacity is set with `opacity` (M14).

### 3.5 Text

`TodoMenuBar/Localizable.xcstrings` is the reference for every string. The key is the English text. The French says "vous", uses the infinitive for buttons as macOS does, and puts a no-break space (U+00A0) before ":", "!" and "?". Task titles and list names show as Microsoft returns them, except the two built-in lists (decision 32).

### 3.6 App icon

The Finder, Spotlight and Login Items show it, and so does the Dock while the settings are open. The source is `TodoMenuBar/AppIcon.icon`, an Icon Composer document: four SVG layers of 1024 × 1024 pt, drawn in white and coloured in `icon.json`.

| Group, top first | Layers | Shape | Colour |
| --- | --- | --- | --- |
| 1 | `check-long`, `check-short` | the check of §3.4, t = 92 pt | white, the short bar at opacity 0.55 |
| 2 | `disc` | a circle of radius 236 | #2B6FDE |
| 3 | `rays` | eight bars of 36 × 70 pt, from radius 300 | #2B6FDE |

The glass effect is off on every layer, so that the colours stay flat (decision 34). Each colour is given again for the dark appearance (P23). To see a change without a build:

```sh
"$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool" TodoMenuBar/AppIcon.icon \
  --export-image --output-file /tmp/AppIcon.png --platform macOS --rendition Default \
  --width 512 --height 512 --scale 2 --design-generation 27
```

The README shows `docs/images/icon.png`, the icon at 256 px as the Finder draws it: its shadow gives the white icon an edge on a white page. It has to be made again when the icon changes.

## 4. Architecture

### 4.1 Layout

```
├── Config/                     App.xcconfig (name), Local.example.xcconfig, Local.xcconfig (git-ignored)
├── TodoMenuBar/                app target: scenes, views and AppKit glue only
│   ├── AppEnvironment.swift    builds the objects of TodoCore and wires them together
│   ├── Panel/                  the panel, its rows, the sync indicator
│   ├── QuickAdd/               the shortcut and the floating popup
│   ├── Settings/               the settings window
│   └── Platform/               sign-in sheet, wake and network events, login item, single copy, To Do links
├── Packages/TodoCore/          the logic: no SwiftUI, no AppKit, no text for the user
│   ├── Sources/TodoCore/
│   │   ├── Models/             tasks, lists, LocalDay, snapshots, sync status
│   │   ├── Formatting/         days and times, with an injected locale
│   │   ├── Auth/               PKCE, OAuth client, token store, access tokens
│   │   ├── Net/                HTTP client, authorized client, retry rules, Graph
│   │   ├── Substrate/          the undocumented endpoint, and nothing else
│   │   ├── Today/              the two sources of today's tasks, the sweep, the fallback
│   │   ├── Sync/               the engine, the pending changes, the overlay, the files on disk
│   │   └── Store/              the observable objects the views read
│   └── Tests/
├── spike/                      the Python script of M0 and its sanitized answers
├── scripts/                    the checks of `make check`
└── docs/                       this file, spike-results.md, test-matrix.md
```

### 4.2 Data flow

```mermaid
flowchart TD
    views["Views<br/>panel, quick add, settings"] <--> store["TodayStore<br/>@MainActor @Observable"]
    store <--> files[("snapshot.json<br/>outbox.json")]
    store <--> engine["SyncEngine<br/>actor"]
    engine --> feed["MyDayFeedProvider"]
    engine --> due["DueDateProvider<br/>fallback"]
    engine -->|new task into My Day| service["MyDayService"]
    feed --> service
    service --> substrate["SubstrateAPI<br/>undocumented"]
    engine -->|tick, create| graphapi["GraphAPI<br/>official"]
    feed -->|lists, tasks due today| graphapi
    due --> graphapi
    substrate --> client["AuthorizedClient<br/>token per API, host check, one retry on 401"]
    graphapi --> client
    client --> tokens["AccessTokenProvider<br/>actor"]
    tokens --> keychain[("Keychain")]
    client --> http["HTTPClient<br/>15 s timeout, no redirects"]
```

What the panel shows is `Overlay(pending changes, on: snapshot)`, a pure function. The engine runs one refresh and one write at a time.

The undocumented surface is two calls, behind one protocol:

```swift
public protocol MyDayService: Sendable {
    func tasks(for day: LocalDay) async throws -> [TodoTask]
    func setMyDay(_ day: LocalDay?, order: Date?, taskID: String, listID: String) async throws
}
```

If Microsoft changes the endpoint, one type has to be written again, and meanwhile the app falls back to due dates. No view and no other module sees anything of `Substrate/`.

### 4.3 Authentication

- Authorization code flow with PKCE (S256) and a checked `state`, on `https://login.microsoftonline.com/consumers/oauth2/v2.0`, in an ephemeral `ASWebAuthenticationSession`.
- One consent covers both APIs; access tokens are then asked for one API at a time with the same refresh token (A3, A8).
- The refresh token is the only one stored, as a generic password in the login keychain whose service is the bundle identifier. Access tokens stay in memory. The account's address, shown in the settings, is in `UserDefaults`.
- `AccessTokenProvider` is an actor. It keeps one access token per API, renews it 5 minutes before it expires, runs the renewals one at a time, and saves the new refresh token before it returns.
- **Work and school accounts cannot get in**, by four independent guards:
  1. the app registration accepts personal accounts only;
  2. the `/consumers` authority refuses the others on Microsoft's side;
  3. the ephemeral session ignores any session the browser holds;
  4. the app checks the tenant of the ID token (A4) and drops the tokens otherwise.
- **A refused refresh token** leads to "Sign-in required" and keeps the changes not sent. The access tokens of both APIs are forgotten: one minted before a revocation works for up to an hour, and would make a revoked account look like My Day alone refused. The refresh token is kept until the next sign-in, because the refusal may concern one API only.
- **Signing in again** with the same account keeps the tasks and the changes not sent; another account gets them forgotten. Signing out deletes the token, then both files.

### 4.4 The sources of today's tasks

A `TodayProvider` returns snapshots: the day, the tasks, the source and the time. `LocalDay` is a year, a month and a day from the user's calendar, never from a UTC date (S5).

**My Day (`MyDayFeedProvider`).** One request for the local day, always with an explicit `date`. Tasks with a `CommittedOrder` come first, descending, then the others, oldest first; that last rule fits the one case seen in the spike. List names come from Graph and are cached for 6 hours; a failed read leaves the names out, never the tasks.

**Tasks due today.** The feed leaves them out (S10), so the provider asks Graph for them, one request per list, two at a time (decision 29). The list of flagged emails is left out: whether the official apps show those in My Day is not known. How the sweep works:

- The filter covers noon to noon in UTC around the day, the window of decision 31, and its lower bound keeps undated tasks out (G11). Completed tasks are read too, since the official apps keep them in My Day.
- The sweep runs every 5 minutes, and at once when the panel opens or at Refresh, unless one failed less than 60 s ago. The lists of the tasks due today on screen are read first, so that a tick made on the phone shows in under a second.
- It never holds the feed. A refresh gives up to three snapshots: the feed with the last sweep's tasks, then the lists read first, then the whole sweep. A failed sweep keeps its last result and does not fail the refresh.

**Tasks due today and overdue (`DueDateProvider`).** The same sweep over the open tasks, with every earlier date let in: most overdue first. A task ticked in the app stays in "Completed" for the day, across a quit too. One ticked on another device does not show, which would cost one more request per list.

**The automatic fallback (`FallbackPolicy`).** Three failures of the feed that a retry will not fix, with no success in between, switch the session to the due dates and show the banner. The feed is tried again every 30 minutes, and My Day comes back at the first answer.

- What counts: a 400, 403, 404 or 410, an answer that cannot be read, a refused consent, or a host that cannot be reached at all while the Mac is online. For the last two, Graph is read in the same refresh. If it answers, only My Day is out, and the tasks by due date show at once. If it fails too, the account or the network is the cause, and nothing counts.
- What does not count: a timeout, a lost connection, a 429, a 5xx. The last snapshot stays on screen.

### 4.5 Sync

- **One refresh at a time.** A request made while one runs joins it. Four need newer data and get one more refresh after it: a write, a new day, the user's Refresh, and the opening of the panel when the running refresh does not sweep.
- **When.** At launch; when the panel opens; every 15 s while it is open and every 60 s while it is closed (5 minutes when reading by due date); at a wake, a network return and a new day; 1.5 s after a write.
- **Backoff.** 2 s, 5 s, 15 s, 60 s, then every 5 minutes. A `Retry-After` wins, up to 60 s, and nothing is sent before it ends. When the network comes back, the backoff starts again from 2 s. After a refusal that only a sign-in can fix, the timer stops.
- **Watchdog.** With the Mac online, ten minutes without a success turn the indicator orange. It catches what the other states cannot show, such as a refresh that never ends.
- **Sleep.** The waits run on a clock that stops while the Mac sleeps. On one that counts sleep, every wait was over at each short wake of the night, and the watchdog went off for nothing.
- **Launch.** `snapshot.json` is read synchronously, so that the panel has content at its first opening, then a refresh starts. A file that cannot be read is deleted.
- **Sign-out.** The engine runs only while someone is signed in. An answer that arrives after a sign-out is never shown: the engine checks its session, then the account on the main actor at the moment of showing.

### 4.6 Writes

- **Pending changes.** Each action becomes a `PendingOperation`, saved in `outbox.json` at each change and read back at launch. The operations go one at a time, oldest first.
- **No flicker.** `Overlay` applies the pending changes over each new snapshot. An answered change stays applied until a refresh that **started after the answer** brings its snapshot, since a refresh already under way may have read before the write.
- **A change that undoes one still waiting** removes it: a tick and its untick made offline send nothing, and create no occurrence of a recurring task (G16).
- **A new task takes two steps**: Graph creates it in its list, then My Day gets it, on top (decision 27). The operation remembers the first step, so a retry sends only the second. While the panel lists tasks by due date, the second step gives the task today's date instead (G18).
- **No duplicate.** The time of the creation request is saved before it leaves. If its answer is lost, the next try first looks for an open task with the same title, created since that time.
- **Conflicts.** A write sets one field to a value, so two devices that change different fields never clash, and for the same field the last one wins on the server.

| Answer | What the app does |
| --- | --- |
| 2xx | keeps the change on screen until a refresh started after the answer, 1.5 s later |
| No network, timeout, 408, 429, 5xx | keeps it and tries again with the backoff of §4.5, counted apart, or at once when the network returns |
| A creation whose answer was lost | looks for the task before creating it again |
| 401 | renews the token and tries once more, then "Sign-in required"; the change is kept |
| 404 on a tick | the task was deleted or moved to another list (G6): drops the change and refreshes at once |
| Another 4xx | takes it out of the queue and shows "Could not save" with "Retry"; "Not in My Day" for a new task that My Day refused |
| Not sent within 24 hours | drops it unsent, with a notice in the panel |

### 4.7 Other choices

| Choice | Why |
| --- | --- |
| Swift 6, strict concurrency | Data races become compile errors, and actors make "one refresh, one write" explicit. |
| A token goes to its own API's host only, over HTTPS | A link taken from an answer, such as a next page, never gets a token unless its host matches. |
| No redirects, a 15 s timeout | A token never follows a redirect, and no request holds the queue. |
| Logs without content | A line never holds a title, an ID, a URL or a token: an error is logged by its kind. Failures, writes, the fallback and an hourly summary are kept by macOS; each refresh shows only in a live log. |

### 4.8 Configuration, names, localization, secrets

**Configuration.** `Config/App.xcconfig` is attached to the Xcode project and includes `Local.xcconfig`, which git ignores. The client ID goes from there to the build setting `MS_CLIENT_ID`, then to the key `MSClientID` of `Info.plist`, where the app reads it. Without a usable value, the app says so and sends nothing. The target's settings win over the file (P2), so the team ID is left out of the project.

**Names.**

| What | Value | Written in |
| --- | --- | --- |
| Display name | `TodoMenuBar` | `APP_DISPLAY_NAME` in `Config/App.xcconfig`, and the README |
| Bundle identifier | `com.remibrenaut.todomenubar` | the target; never changes |
| Keychain service, log subsystem, redirect scheme | the bundle identifier | read from the bundle |
| Project, target, scheme, source folder | `TodoMenuBar` | never shown to a user |

To rename the app: change the setting and the README, run `make install`, and delete the old copy from /Applications. The sign-in and the settings survive, since they belong to the bundle identifier.

**Localization.** `make build` adds the new strings of the code to the catalog (P6), and `make check` fails while one has no French, is stale, or has placeholders that differ. Dates follow the language of the interface, not the system's: on a German Mac the app is in English, and so are its dates.

**Secrets.** `scripts/check_repo.py` scans every file git would commit, and with `--history` every past version and commit message. It refuses tokens, the values of `Local.xcconfig`, email addresses outside an allow-list, and the files that must stay local. The pre-commit hook and CI run it. Fixtures and documents hold sanitized data only.

### 4.9 Tests

On every push, CI runs `make check` and `make test`, and compiles the app without signing it.

`make test` runs the tests of `TodoCore`, without a network or Xcode: the mapping of both APIs from the spike's sanitized answers, dates across time zones and summer time, the OAuth flow and the rotation of tokens, the retry rules, the engine, the overlay and the outbox. The clock, the HTTP client and the files are injected, and no test sleeps for real.

What needs a real Mac is checked by hand: the sign-in sheet, the keychain, focus and keyboard, the shortcut, opening at login, and the bad days of [`test-matrix.md`](test-matrix.md), played on the installed app. Automating a menu-bar panel was left out: nothing can open it from a script (M6). No automated test touches a real account.

[g-task]: https://learn.microsoft.com/en-us/graph/api/resources/todotask?view=graph-rest-1.0
[g-task-beta]: https://learn.microsoft.com/en-us/graph/api/resources/todotask?view=graph-rest-beta
[g-update]: https://learn.microsoft.com/en-us/graph/api/todotask-update?view=graph-rest-1.0
[g-list]: https://learn.microsoft.com/en-us/graph/api/todotasklist-list-tasks?view=graph-rest-1.0
[g-tasklist]: https://learn.microsoft.com/en-us/graph/api/resources/todotasklist?view=graph-rest-1.0
[g-delta]: https://learn.microsoft.com/en-us/graph/api/todotask-delta?view=graph-rest-1.0
[g-notif]: https://learn.microsoft.com/en-us/graph/change-notifications-overview
[g-throttle]: https://learn.microsoft.com/en-us/graph/throttling-limits
[s-overexact]: https://overexact.com/microsoft-to-do/
[s-dszp]: https://dszp.dev/2026/05/25/my-day-microsoft-to-do-entra-app/
[s-go-feed]: https://github.com/qaq112233/mstodo-go/blob/main/docs/myday-feed-verification.zh-CN.md
[s-dszp-client]: https://github.com/dszp/mstodo-mcp-cloudflare/blob/main/src/core/graph/substrate-client.ts
[a-qa]: https://learn.microsoft.com/en-us/answers/questions/6042112/no-path-for-a-solo-developer-to-get-an-entra-clien
[a-students]: https://azure.microsoft.com/free/students
[a-refresh]: https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens
[a-idtoken]: https://learn.microsoft.com/en-us/entra/identity-platform/id-token-claims-reference
[a-redirect]: https://learn.microsoft.com/en-us/entra/identity-platform/reply-url
[a-msal-kc]: https://learn.microsoft.com/en-us/entra/msal/objc/howto-v2-keychain-objc
[x-tn3125]: https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles
[a-authcode]: https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow
[a-oidc]: https://openid.net/specs/openid-connect-core-1_0.html#IDTokenValidation
[x-memberships]: https://developer.apple.com/support/compare-memberships/
[x-forum-free]: https://developer.apple.com/forums/thread/705932
[x-mbe]: https://developer.apple.com/documentation/swiftui/menubarextra
[x-wwdc289]: https://developer.apple.com/videos/play/wwdc2026/289/
[x-ssm]: https://github.com/Heckscheibe/SimpleSimulatorManager/pull/127
[x-forum-27]: https://developer.apple.com/forums/thread/836113
[x-steipete]: https://steipete.me/posts/2025/showing-settings-from-macos-menu-bar-items/
[x-ks]: https://github.com/sindresorhus/KeyboardShortcuts
[x-smapp]: https://developer.apple.com/documentation/servicemanagement/smappservice
[x-xcconfig]: https://developer.apple.com/documentation/xcode/adding-a-build-configuration-file-to-your-project
[x-plistkeys]: https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html
[a-rfc8252]: https://www.rfc-editor.org/rfc/rfc8252.html
