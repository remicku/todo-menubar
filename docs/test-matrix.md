# Resilience test matrix

Step 6.6 of `PLAN.md`: how the app behaves on bad days, checked on the installed app, against the phone or the web app (never the To Do Mac app, which can show stale data: `PLAN.md` S12). Each scenario says how to run it, what to look at, and the unit tests that play it with a fake clock and a fake Microsoft. The **Result** column is filled from the owner's runs.

| # | Scenario | Expected | Unit tests (`make test`) | Result |
| --- | --- | --- | --- | --- |
| 1 | Wi-Fi off for 10 minutes, then on | indicator grey, then green within 5 s of the return; queued writes sent | `tenMinutesOffline`, `backoffAfterReturn`, `refreshUnderWayAtReturn`, `writeBackoffAfterReturn`, `offlineThenBack` | **passed** on 2026-12-07 (below) |
| 2 | Sleep overnight | at wake: a refresh, the new day, the empty My Day state | `dayChange`, `dayFromClock` (the clock that stops during sleep cannot be unit-tested) | **passed** on 2026-12-07/08 (below); the build before step 6.6 failed it |
| 3 | Panel open across midnight | header date and content switch without reopening | `dayChange`, `dayFromClock` | **passed** (below) |
| 4 | 30 ticks in 30 seconds | all applied, no 429 loop, order kept | `thirtyTicks`, `oneAtATime`, `writeBackoff`, `untickInMyDayOrder`, `untickBelowCreated`, `untickByDueDate` | **passed** on 2026-12-07, after a fix (below) |
| 5 | Same task ticked on phone and Mac | no error | (Graph's answer is the question: manual only) | **passed** on 2026-12-07 (below) |
| 6 | Task moved to another list on the phone | row updates, tick still works after the next refresh | `deletedTask` | **passed** on 2026-12-07 |
| 7 | Substrate host blocked in `/etc/hosts` | banner and fallback after three tries, mirror back after unblocking | `myDayOutOfReach`, `outOfReachWithGraph`, `slowFeedAsksNothing`, `unreachableHost` | **passed** on 2026-12-07; the banner's text was cut, fixed, not seen again (below) |
| 8 | Refresh token revoked | red indicator, re-login restores, nothing lost | `refusedForOneForgetsAll`, `refusedForOneOtherWorks`, `offlineForOneKeepsOther`, `signInRequired`, `writeNeedsSignIn` | **passed** on 2026-12-08 (below) |
| 9 | Installed app left running for 3 days | memory stable, last sync recent | (manual only) | **failed** on 2026-12-12: syncs fine, memory from 20 to 121 MB; fixed; the fixed copy **passed** after 4 days and 11 hours, on 2026-12-17 (below) |

Test names are the Swift functions in `Packages/TodoCore/Tests/TodoCoreTests/` (`SyncEngineTests`, `AccessTokenProviderTests`, `RetryPolicyTests`); `make test` runs them all.

## Before you start

1. `make install`, so that the copy in /Applications is this step's build. Scenario 9 starts then.
2. Keep a Terminal window with the app's log scrolling (below). Close it with ⌃C.
3. Use made-up tasks ("Test 1", "Test 2"…) where a scenario changes tasks, and delete them on the phone afterwards.

## Reading the app's log

macOS keeps every app's messages in one system log, the *unified log*. The app writes there under the subsystem `com.remibrenaut.todomenubar` (its bundle identifier). Messages hold no task title, no ID and no token.

In zsh, `log` is a built-in command of the shell: write `/usr/bin/log` to reach macOS's.

```sh
# While you test: every message as it comes, the per-refresh ones included.
/usr/bin/log stream --level debug --predicate 'subsystem == "com.remibrenaut.todomenubar"'

# Afterwards (overnight, 3 days): what macOS kept. Change --last as needed.
/usr/bin/log show --last 1d --predicate 'subsystem == "com.remibrenaut.todomenubar"'
```

Only the notice and error lines are kept for later; the debug lines (`refresh ok: 12 tasks from myDay`, `panel opened`) show only in `log stream`. Console.app shows the same messages, with a search field.

| Line (category) | Means |
| --- | --- |
| `started`, `stopped` (SyncEngine) | someone signed in (or the app launched signed in); signed out, or a sign-in page opened |
| `network lost`, `network back` | macOS says the Mac lost or got back a network |
| `woke from sleep: refreshing` | a full wake, not the dark wakes of the night |
| `new day: refreshing` | midnight, or a wake after midnight |
| `refresh failed (3 in a row): …` | the error's kind only: `URLError -1009` is "no Internet connection", `-1004` "could not connect to the host", `-1003` "host not found", `-1001` a timeout; `status(429, …)` is Microsoft throttling |
| `refresh works again, after 3 failures` | the end of a run of failures |
| `write done: complete` (also `uncomplete`, `create`) | a change made in the panel or the popup reached Microsoft |
| `write failed (1 in a row): complete, …` | it will be tried again |
| `write refused, shown on its row: …` | "Could not save" on its row |
| `write dropped, its task is gone: complete` | the task was deleted, or moved to another list, on another device |
| `My Day out of reach, Graph is not: listing tasks by due date (…)` | Substrate could not be reached while Graph answered; `, three times in a row` when the panel switches to the tasks by due date |
| `My Day refused its sign-in, Graph did not: …` | the same for a consent of the undocumented API alone |
| `My Day still unavailable`, `My Day works again: back to My Day` | the fallback's probe, every 30 minutes |
| `watchdog: no refresh has worked for ten minutes` | the indicator turned orange |
| `in 60 min: 58 refreshes, 0 failed; 2 writes, 0 failed; last success 31 s ago` | the summary, about once an hour of awake time: the engine still runs |
| `401 from graph: one more try with a new token` (AuthorizedClient) | an API refused an access token |
| `refresh token refused for substrate: …` (AccessTokenProvider) | Microsoft no longer accepts the sign-in |
| `signed in again, same account: the changes not sent are kept` (AccountStore) | a sign-in from the settings while signed in |

## Memory

`footprint` is a macOS tool that prints how much memory a process uses: the "Footprint" on its first line is the figure Activity Monitor shows as "Memory". `TodoMenuBar` stands for the app's name, as in `Config/App.xcconfig`.

```sh
footprint -p "$(pgrep -x TodoMenuBar)" | head -3
```

Before this step, the copy of step 6.5, 7 minutes after it started: 29 MB. The copy of this step, installed again on 2026-12-07 at 17:22 with the log's fix of row 1, one minute after it started: 20 MB. Installed again at 17:35 with the fix of row 4, and at 18:02 with those of row 7: row 9 counts from then.

## 1. Wi-Fi off for 10 minutes, then on

1. Open the panel: green "Synced".
2. Turn Wi-Fi off (Control Center). Within a second: grey "Offline"; the log says `network lost`.
3. Still offline: tick a made-up task in the panel, and add one with the popup (⌃⌥T). Both show at once.
4. Wait 10 minutes. Open the panel now and then: grey "Offline" each time, never orange. The log has `refresh failed … URLError -1009` lines, further and further apart; a `watchdog` line may come, without changing the indicator.
5. Turn Wi-Fi on, with the panel open. Within 5 s: green "Synced"; the log says `network back`, `refresh works again`, then `write done: complete` and `write done: create`.
6. On the phone: the task is ticked, and the new one is in My Day.

**Result, 2026-12-07, passed.** The owner turned Wi-Fi off for 15 minutes, the Mac sleeping for part of them, and added a task offline; at the return the indicator turned green at once, and the task was in My Day on the phone. The log: `network lost` at 17:03:14; ten `refresh failed … URLError -1009`, further and further apart; a `watchdog` line at 17:13:48, the indicator staying grey; `woke from sleep` at 17:17:45; three `write failed … create, URLError -1009`; `network back` at 17:18:12; `write done: create` at 17:18:14, 2.6 s later. One fault of the log itself: no `refresh works again` line, since the return set the count back to zero before the success. The log now keeps its own count; fixed after this run.

Found in step 6.6, fixed before any run (`PLAN.md` §4.5): after 10 minutes offline, the backoff had reached 5 minutes, and a refresh that failed just after the return (Wi-Fi up a moment before the Internet) waited those 5 minutes, grey or orange; so did a write. The watchdog, tripped during the 10 minutes, turned the indicator orange for the length of the first refresh after the return. A refresh still out when the network came back was joined instead of followed by a new one, so its "no connection" failure stayed on screen until the next try. Back online, the backoff now starts again from 2 s, the watchdog counts from the return, and the return gets a refresh of its own.

## 2. Sleep overnight

1. In the evening, panel closed, put the Mac to sleep (close the lid) before midnight. Do not quit the app.
2. The next morning, wake it and open the panel.
3. Expected: the header shows today's date; the list is today's (on a new day, "My Day is empty." unless the phone added tasks, plus the tasks due today); the indicator green. Yesterday's tasks, greyed, show at most for the seconds the Wi-Fi takes to come back.
4. Then the log since the evening (change the date): `/usr/bin/log show --start "2026-12-07 22:00" --predicate 'subsystem == "com.remibrenaut.todomenubar"'`. Expected: `woke from sleep: refreshing`, `new day: refreshing`, maybe a `refresh failed` then `refresh works again`; **no `watchdog` line at each dark wake** (below). One stays possible if the refreshes made during dark wakes failed for ten minutes of awake time in all.

Found in step 6.6, on the build of step 6.5, from the log of 2026-12-07 (`pmset -g log` gives the Mac's sleeps and wakes): the Mac slept for six hours, with a *dark wake* about every 15 minutes (macOS wakes for a few seconds, screen off, for its own maintenance), and the app logged `watchdog: no refresh has worked for ten minutes` at 22 of them, at the second. Its waits ran on a clock that counts sleep (`ContinuousClock`): at each dark wake the watchdog's ten minutes had passed, so it turned the indicator orange and logged an error, and the poll's timer fired too. The engine now waits on a clock that stops during sleep (`SuspendingClock`), and the wake has its refresh (`woke from sleep`).

**Result, 2026-12-07/08, passed.** The Mac went to sleep by itself in the evening (idle sleep), woke fully for a minute four hours later, and slept again until the owner woke it after midnight; `pmset -g log` lists about thirty dark wakes in between. The log: `in 86 min: 15 refreshes`, then 3, 3, 2 and 6 an hour, the refreshes made in the seconds of the dark wakes (the poll counts awake time only); `woke from sleep: refreshing` at both full wakes; `new day: refreshing` at the first dark wake after midnight, macOS posting the day's change when it wakes; and no `watchdog` line all evening, where the build of step 6.5 logged one at each dark wake. Opened after the wake, the panel was empty: the new day's My Day, as on the phone. Two `due-today sweep failed: URLError -1001` came at dark wakes, the Mac going back to sleep before the sweep's requests ended: harmless, the next sweep reads them. The summaries' "last success" counts wall-clock time, sleep included (`3302 s ago` in a summary about an hour after the full wake, which was the last success).

## 3. Panel open across midnight

1. At about 23:58, open the panel and leave it open: no click elsewhere, which would close it.
2. At midnight: the header's date turns to the new day at once, the list greys for an instant, then shows the new day's tasks; no reopening. The log says `new day: refreshing`.

**Result, passed.** Checked on screen only: the log of that run was not read.

Rows 4, 5 and 6 share ten made-up tasks. First, with the popup: ⌃⌥T, type `Test 1`, Return; again up to `Test 10`. They show at the top of the panel and of My Day on the phone. Row 5 uses `Test 1`, row 6 `Test 2`, row 4 the eight others; it is the easiest order. Delete the ten on the phone at the end.

## 4. 30 ticks in 30 seconds

What it checks: many changes in a burst all reach Microsoft, in the order made, with no row jumping back and no error.

1. Open the panel. Click the round box of `Test 3` to `Test 10`, one after the other, as fast as you can. Each is struck through at once, then moves under "Completed" 1.5 s later.
2. Open "Completed" (click its title), and click the same eight boxes again: they go back among the open tasks.
3. Click the eight boxes a third time.
4. Expected: each box changes at the click and never goes back by itself; no red "Could not save" line; the indicator never orange. A few seconds after the last click, the phone shows the eight completed.
5. Note the time: the log then says one `write done` per change sent (a tick and its untick still waiting to be sent cancel each other, so fewer than 24 is fine), and no repeated `write failed … status(429`.

**Result, 2026-12-07.** The owner ticked and unticked several made-up tasks fast, several rounds: every change reached the phone, no error, no orange. One fault: a task unticked under "Completed" went to the bottom of the open tasks, then up to its place one or two seconds later. The overlay put an unticked task last on purpose since step 4.1, leaving its place to the refresh after the write, which is what came a second or two later. It now goes back to its place at once, by the order of the snapshot's source; fixed after this run, installed at 17:35. Run again on the build of 17:35, **passed**: with eleven made-up tasks in My Day, the newest on top, the owner ticked a few, then unticked two of them under "Completed": each went straight back between its two neighbours of before, and stayed there.

## 5. Same task ticked on phone and Mac

What it checks: two devices ticking the same task almost together give no error. Microsoft keeps the last change; both say "completed".

1. Panel open on the Mac, To Do open on the phone on My Day, both showing `Test 1` not ticked.
2. Tick `Test 1` on the phone.
3. At once, within 5 seconds, click its box in the panel. The panel reads Microsoft every 15 s while open: if `Test 1` already shows ticked when you get there, untick it on the phone and start again, faster.
4. Expected: no red line under the row; 15 s later, ticked on both.
5. The other way: untick it on the phone, then at once in the panel (under "Completed").
6. If you have a recurring task you can spare: the same, then note on the phone whether one new occurrence was made, or two (`PLAN.md` G16).

**Result, 2026-12-07, passed.** `Test 1` ticked on the phone, then at once in the panel: no error, ticked on both.

## 6. Task moved to another list on the phone

What it checks: Microsoft gives a task a new identity when it moves to another list (`PLAN.md` G6); the panel must follow it, and a tick must still reach it.

1. On the phone, or on the web (<https://to-do.live.com>: right click on the task), move `Test 2` to another list.
2. Open the panel (open already: wait 15 s). `Test 2` is still there, with the name of its new list under its title. If the phone took it out of My Day too, that is Microsoft's rule for a moved task: note it; the panel rightly drops it as well.
3. Click its box in the panel: on the phone, it is completed.
4. Variant, if you like: panel open, move a task on the phone and click its box in the panel at once, before the panel's refresh. The tick goes to the task's old identity, which no longer exists: no error shows, the log says `write dropped, its task is gone: complete`, and the row comes back unticked a few seconds later, in its new list. A new click works.

**Result, 2026-12-07.** A task moved to another list on the phone: the panel showed the name of its new list under its title, so Microsoft keeps a moved task in My Day. The task, then ticked in the panel, was ticked on the phone too: **passed**.

## 7. Substrate host blocked in `/etc/hosts`

`/etc/hosts` maps host names to addresses before any DNS server is asked. Pointing `substrate.office.com` to this Mac makes every connection to it fail at once, as a filter of the network would. Both address families are needed: a network with IPv6 asks the DNS for the IPv6 addresses of a name that `/etc/hosts` gives only in IPv4, and the app connects through them (the first run, on 2026-12-07, did so). `sudo` asks for the Mac's password.

1. Block, then check that macOS answers only `127.0.0.1` and `::1` for the host:
   ```sh
   sudo cp /etc/hosts /etc/hosts.before-6.6
   printf '127.0.0.1 substrate.office.com\n::1 substrate.office.com\n' | sudo tee -a /etc/hosts
   sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
   dscacheutil -q host -a name substrate.office.com
   ```
2. Quit the app (Settings → Quit) and open it again from /Applications: a connection it already had open could otherwise keep working for a while.
3. Open the panel. At once, or within the few seconds Graph's read takes: the title "Today", the banner "My Day is unavailable: showing tasks by due date", the tasks due today and overdue, green. The log says `My Day out of reach, Graph is not: … (URLError -1004)` at each refresh, every 15 s with the panel open (60 s closed); the third adds `, three times in a row`: from then on, only Graph is read, every 15 s open and every 5 minutes closed.
4. Unblock:
   ```sh
   sudo cp /etc/hosts.before-6.6 /etc/hosts
   sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
   ```
5. My Day comes back by itself at the next probe, at most 30 minutes after the switch (`My Day works again: back to My Day`). At once: choose "Due today and overdue" in the settings, then "My Day (To Do)" again; or quit and open the app.

Decided with the owner in step 6.6 (`PLAN.md` §4.4): a feed whose host cannot be reached (name not found, connection refused) while the Mac is online counts toward the switch when Graph answers in the same refresh, as a refused consent does since step 6.2. Before, it was a network failure, which never counts: the panel kept its last snapshot with "Error", greyed after midnight, for as long as the block lasted. A timeout, a lost connection, or a Mac offline still never count.

**Result, 2026-12-07, passed.** First try: nothing happened, the panel stayed on My Day: the network has IPv6, and with the IPv4 line alone macOS asked the DNS for the host's IPv6 addresses, which the app used. The steps above now add both lines. Second try, the app relaunched at 17:57:56: "Today", the banner, the tasks due today and overdue, green, at once; the log has `My Day out of reach, Graph is not … (URLError -1004)` at 17:58:02 and 17:58:05, and `…, three times in a row` at 17:58:25. `/etc/hosts` put back and the app relaunched: My Day again. Two faults, fixed after the run: the banner's French text was cut after one line ("par é…"), the panel squeezing it when the banner appears (a script reproduced it: one line, 14.5 pt, without the fix; two lines, 30 pt, with it), and both notices above the list now keep their height (`fixedSize`); and the log wrote `<private>` for an empty piece of those lines, now public. The wrapped banner is not seen on screen yet: it needs the block again.

## 8. Refresh token revoked

1. At <https://account.microsoft.com/privacy/app-access>, signed in with the personal account, remove the access of the app registration (named in Entra as in `PLAN.md` §5A A3).
2. Quit the app and open it again. Microsoft does not revoke the access tokens already given, which work for up to an hour; the app keeps them in memory only.
3. Expected: within seconds, red "Sign-in required"; the tasks of the last session stay on screen. The log says `refresh token refused for …` and `refresh refused, sign-in required`.
4. Tick a made-up task: it shows ticked, and waits (`write refused, sign-in required: complete`).
5. Settings → Sign In…, with the same account; Microsoft asks for the consent again.
6. Expected: green; the tick reaches the phone; nothing was lost. The log says `signed in again, same account: the changes not sent are kept`, then `write done: complete`.

Variant, without the relaunch: the app goes red by itself when the first of its access tokens expires, within the hour.

In the settings, while the sign-in is required, the Account section shows both "Sign In…" and "Sign Out" (§3.3, step 4.5): "Sign In…" keeps the tasks and the changes not sent, for the same account; "Sign Out" forgets them. Step 5 is "Sign In…".

**Result, 2026-12-07, in part.** Access removed, the app relaunched at 18:05:17: red at once, the log saying `refresh token refused for substrate`, then `for graph` 0.35 s later, then `refresh refused, sign-in required`: the fix of this step worked (Graph's token, forgotten, did not stand in for an hour). A tick at 18:05:34 waited (`write refused, sign-in required: complete`). Then the owner, seeing both buttons, chose "Sign Out" (18:05:49), which dropped the waiting tick, as it is meant to, and signed in at 18:06:56. Steps 5 and 6, the sign-in that keeps the tick, remained.

**Result, 2026-12-08, passed.** Access removed again, the app relaunched at 01:08:48: red at once, both refresh tokens refused. While red, the owner added a task and ticked one: both waited (`write refused, sign-in required: create`). "Sign In…" with the same account at 01:10:16: `signed in again, same account: the changes not sent are kept`, then `write done: create` and `write done: complete` within 2 s; the tick showed on the phone. Nothing lost.

Found in step 6.6, fixed before any run (`PLAN.md` §4.3, open point of step 6.2): when Substrate's token expired first, its refresh was refused, while Graph's access token, minted before the revocation, still worked; the engine took that for a refusal of My Day alone and listed the tasks by due date, with the "My Day is unavailable" banner, until Graph's token expired too. A refresh token refused for one API now makes the app forget the access tokens of both: Graph's next request asks Microsoft, which refuses it too, and the indicator says "Sign-in required" at once.

## 9. Installed app left running for 3 days

1. Right after `make install`: `footprint -p "$(pgrep -x TodoMenuBar)" | head -3`, and note the date.
2. Use the Mac as usual for 3 days, sleep included. Do not quit the app.
3. Then, without opening the panel first (opening it refreshes): open the settings. "Last sync" should be less than a minute old (the poll runs every 60 s with the panel closed).
4. `footprint` again. Expected: about the same; a few MB more is normal, tens of MB more is a leak.
5. `/usr/bin/log show --last 3d --predicate 'subsystem == "com.remibrenaut.todomenubar"' | grep -E " in [0-9]+ min:"`: about one line per hour the Mac was awake, each with a small "last success".

| When | Footprint | Last sync in the settings |
| --- | --- | --- |
| 2026-12-07 17:23, one minute after the install of 17:22 | 20 MB | (not read) |
| 2026-12-12 16:20, the copy of 2026-12-07 18:02, running since its relaunch for row 8 on 2026-12-08 at 01:08 | 120 MB | (not read; the log shows a refresh every 60 s or so) |
| 2026-12-12 16:49, 20 s after the install of the fix | 19 MB | |
| 2026-12-14 03:17, the same copy, after about 1,230 refreshes, the settings opened and closed | 41 MB | (not read) |
| 2026-12-15 01:28, the same copy, after 1,615 refreshes | 42 MB (peak 45 MB) | (not read; the last summary of the log, a minute earlier: last success 4 s ago) |
| 2026-12-17 04:29, the same copy, after 2,603 refreshes | 43 MB (peak 45 MB) | (not read; the last summary of the log, at 04:29: last success 0 s ago) |

**Run of 2026-12-08 to 2026-12-12.** The syncs passed: 91 summaries in the log, about 1,290 refreshes, 4 failed (timeouts), each run of failures ended by the next tries. The memory failed. `heap -s` on the running app counted 16,607 observations (`ObservationTracking.State`), about 12 more at each refresh, the panel and the settings closed; `leaks` found nothing, since they were all still referenced, by the 11 rows of the settings' form. SwiftUI keeps the content of a closed window, and a grouped form observes its rows again at each update without ending the observation before (`PLAN.md` M23). So the growth starts at the first opening of the settings.

**Fixed**: the form leaves the window's content when the window closes (`SettingsWindowContent`). Measured on a copy of the app with made-up data, its settings opened and closed three times, 40 refreshes after each closing:

| | Never opened | After the 1st closing | After the 2nd | After the 3rd |
| --- | --- | --- | --- | --- |
| Before the fix | 5 | 53, then 96 | 108, then 168 | 178, then 230 |
| With the fix | 5 | 13, then 13 | 7, then 7 | 7, then 7 |

While the window is open the count still grows, and closing it frees everything (144, then 7).

**Confirmed on the installed app** on 2026-12-14: after the settings were opened and closed, 18 observations at each of seven counts over four minutes, where the copy before gained about 12 at each refresh. The live objects take 18 MB, against 94 MB in the copy before. The window opens again without a jump, where it was last moved. Of the 22 MB since the launch, about 15 are what opening the settings costs once (17 to 33 MB in the copy with made-up data).

**Passed** on 2026-12-17, after 4 days and 11 hours (read first on 2026-12-15, after 2 days and 8 hours): 17 observations at each of three counts over a minute and a half, as on 2026-12-15; 43 MB, against 42 then; 18 MB of live objects, as on 2026-12-14; no leak. 2,603 refreshes in 87 summaries, 32 failed: on 2026-12-13 on Microsoft's side (`503 serviceNotAvailable`) or by timeouts; after that, only in sleep or in the first minutes after a wake, before the network answered. Each run of failures ended by itself, within 3 minutes of the wake or 5 s after the network came back; none since 2026-12-16 00:52. The longest: the Mac asleep lid closed, on battery, from 2026-12-15 16:30 to 2026-12-16 00:52, its dark wakes without network.

To check it again: open the settings, close them, then run this twice, a few minutes apart. The count must not move.

```sh
heap -s "$(pgrep -x TodoMenuBar)" | grep "ObservationTracking.State>"
```
