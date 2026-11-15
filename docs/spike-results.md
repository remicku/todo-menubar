# Spike results (milestone M0, step 0.4)

Results of the experiments of `PLAN.md` §6, run with `spike/todo_spike.py` against the owner's personal Microsoft account. Titles, list names, IDs and account identifiers are replaced or left out: this file is committed.

**Verdict: Mode A works**, for reading and for writing. The personal account gets a token for the undocumented endpoint, both read paths return My Day, and adding, ordering and removing through `PATCH` are seen at once on the phone. One gap, confirmed: tasks due today that were not added to My Day are **not** in the feed (E12), so the app has to add them from Graph.

## Status

| ID | Experiment | Status | Answer |
| --- | --- | --- | --- |
| E1 | Graph token and `lists` | done | works |
| E2 | Token for `outlook.office.com` from the same refresh token | done | works |
| E3 | `myday` feed vs the phone | done | same tasks, same order: `CommittedOrder` descending, tasks without order last |
| E4 | `myday-filter` | done | works, same task, same shape |
| E5 | `add`, then the phone | done | on the phone at once; a date-only `CommittedDay` is accepted |
| E6 | `unmyday` | done | gone from My Day on the phone and in the feed, still in its list |
| E7 | `complete` through Graph | done | stays in the feed as `Completed`; the phone shows it in the completed part of My Day |
| E8 | `x-anchormailbox` variants | not needed | without the header the phone already updates at once |
| E9 | Graph `$filter` | done | all three fields filter; see the trap with undated tasks |
| E10 | Deep links | done | no link opens a task in the Mac app; `ms-to-do://search/{text}` opens a search there; the web link opens the task in a signed-in browser |
| E11 | Feed for yesterday, tomorrow, no date | done | strict equality on the day; no date means the UTC day |
| E12 | Task due today, not in My Day | done | on the phone, never in the feed: the app adds such tasks from Graph |
| E13 | Raw due date in both APIs | done for a past date | the two APIs differ |
| E14 | Names of the built-in lists | done | default list translated, flagged-email list not |

All fourteen experiments are done. Dates below are local time (Europe/Paris, UTC+1 in November).

---

## E1 — Graph token and lists

- Request: device-code sign-in on `/consumers` asking for both APIs at once (`openid profile offline_access`, Graph `Tasks.ReadWrite`, Outlook `Tasks.ReadWrite`), then `GET https://graph.microsoft.com/v1.0/me/todo/lists`.
- Status: sign-in succeeded with the two APIs in one request; `200`.
- Response, trimmed:

  ```json
  {
    "@odata.context": "<removed: contains a user segment>",
    "value": [
      { "@odata.etag": "W/\"…\"", "displayName": "Tâches", "isOwner": true, "isShared": false, "wellknownListName": "defaultList", "id": "<104 characters>" },
      { "@odata.etag": "W/\"…\"", "displayName": "List A", "isOwner": true, "isShared": false, "wellknownListName": "none", "id": "<104 characters>" },
      { "@odata.etag": "W/\"…\"", "displayName": "Flagged Emails", "isOwner": true, "isShared": false, "wellknownListName": "flaggedEmails", "id": "<104 characters>" }
    ]
  }
  ```

- Conclusion: the app registration works, and one consent covers both APIs, as §4.3 of the plan assumed. All lists came in one page (a few dozen), with no `@odata.nextLink`.

## E2 — Token for the undocumented endpoint

- Request: `POST …/consumers/oauth2/v2.0/token` with `grant_type=refresh_token` and `scope=https://outlook.office.com/Tasks.ReadWrite offline_access`.
- Status: `200`. Granted scope `https://outlook.office.com/Tasks.ReadWrite`, valid 3599 s.
- Conclusion: **the same refresh token mints a token for each API** (fact A3), and `substrate.office.com` accepts the Outlook token of a personal account (S3 confirmed).

## E3 — My Day feed

- Request: `GET https://substrate.office.com/todob2/api/v1/myDayFeed/sections/tasks?date=2026-11-14`, no `x-anchormailbox`.
- Status: `200`. Server action (response header `X-BEServerAction`): `GetMyDayTasks`. Latency 40 to 800 ms.
- Response when My Day is empty: exactly `{"Value":[]}`.
- Response with one task, added to My Day from another device a few seconds earlier:

  ```json
  {
    "Value": [
      {
        "Body": { "Content": "", "ContentType": "Text" },
        "BodyLastModifiedTime": null,
        "DueDate": "2023-06-25",
        "StartDateTime": null,
        "ChangeKey": "<32 characters>",
        "CommittedDay": "2026-11-14T00:00:00Z",
        "CommittedOrder": "2026-11-15T00:10:46Z",
        "CompletedDateTime": null,
        "CreatedDateTime": "2022-09-28T21:08:22.3567914Z",
        "CreatedWithLocalId": "<removed>",
        "DueDateTime": { "DateTime": "2023-06-25T00:00:00.0000000", "TimeZone": "UTC" },
        "Id": "<136 characters, the same value as the Graph task id>",
        "UncommittedDue": false,
        "IsIgnored": false,
        "IsImported": false,
        "IsReminderOn": false,
        "LastModifiedDateTime": "2026-11-14T22:58:37.5191253Z",
        "OrderDateTime": "2021-02-22T17:42:51.9565663Z",
        "ParentFolderId": "<104 characters, the same value as the Graph list id>",
        "PostponedDay": null,
        "Recurrence": { "RecurrenceType": "Weekly", "CompletingWillTriggerAnotherRecurrence": true },
        "ReminderDateTime": null,
        "Status": "NotStarted",
        "Subject": "Task 1",
        "Source": null,
        "CreatedByRequestId": "<removed>",
        "AllExtensions": null,
        "Importance": "Normal",
        "CreatedByUser": { "Id": "<the account's CID>", "PrincipalName": null, "DisplayName": null, "SmtpAddress": null },
        "CompletedByUser": null,
        "Categories": [],
        "Sensitivity": "Normal"
      }
    ]
  }
  ```

- Conclusions:
  - The read path works. The collection key is `Value`, capitalized.
  - `CommittedDay` is a date-time string at UTC midnight of the calendar day (`YYYY-MM-DDT00:00:00Z`), not a bare date.
  - `CommittedOrder` is a **date-time string, not a number**. Its value was about 72 minutes later than the moment the task was added (`LastModifiedDateTime`), so it is a sort key, not a timestamp to interpret. Whether My Day is sorted on it, descending, still needs several tasks and the phone.
  - A change made on another device was in the feed less than 45 seconds later (the two requests were 42 s apart).
  - Task and list IDs are the same in both APIs (S1 confirmed).

**Order, with four tasks added on the phone.** The feed returned them with `CommittedOrder` 03:59:24, 02:49:36, 01:40:53, 00:28:26 (all on 2026-11-15, `Z`). The owner then dragged the fourth task to second place on the phone. Only that task changed: its `CommittedOrder` became 03:24:30, exactly halfway between its new neighbours (03:59:24 and 02:49:36), and the feed returned it second.

- The sort key of My Day is `CommittedOrder`, **descending** (S4 confirmed), and the phone shows the same order as the feed.
- A manual move rewrites one task only, with the midpoint of its neighbours.
- Each task the phone adds gets a value about 70 minutes above the previous top, so new tasks go to the **top**. The values are not real times (they are hours in the future).
- A task whose `CommittedOrder` is null (see E5) comes after all ordered tasks, on the phone and in the feed. Completed tasks come last in the feed.
- The server already sorts the feed this way; the app should still sort by itself.

## E5 — Add to My Day

- Requests, sent by `add "test spike"` with no `x-anchormailbox`:
  1. `POST https://graph.microsoft.com/v1.0/me/todo/lists/{default list}/tasks` with `{"title": "test spike"}` → `201`.
  2. `PATCH https://substrate.office.com/todob2/api/v1/taskfolders/{listId}/tasks/{taskId}` with `{"CommittedDay": "2026-11-15", "PostponedDay": null}` → `200`, server action `UpdateTask`. The response is the whole task, with the same fields as in the feed.
- Result: `CommittedDay` came back as `"2026-11-15T00:00:00Z"`, `CommittedOrder` as `null`. The task appeared in My Day on the phone **at once**, at the bottom of the list.
- Conclusions:
  - The write path works. A date-only `CommittedDay` is accepted and stored as UTC midnight.
  - A task added this way has no order and sits at the bottom, unlike a task added on the phone, which goes to the top.
  - **`CommittedOrder` can be written.** `PATCH` with `{"CommittedOrder": "2026-11-15T05:09:24Z"}` (the top value plus 70 minutes) → `200`, and the feed then returned that task first. So the app can put a new task at the top like the phone does: one more field in the same call, not a new endpoint. The phone showed that task first in My Day. Whether the app does this is a design choice for the gate (step 0.6).

## E6 — Remove from My Day

- Request: `PATCH …/taskfolders/{listId}/tasks/{taskId}` with `{"CommittedDay": null}` → `200`.
- Result: `CommittedDay` is null in the response, the task is no longer in the feed, and Graph still returns it from the default list, open.
- On the phone: the task is no longer in My Day, neither among the open tasks nor among the completed ones, and it is in the default list.
- Conclusion: removal works as S7 says.

## E7 — Complete through Graph

- Request: `PATCH https://graph.microsoft.com/v1.0/me/todo/lists/{listId}/tasks/{taskId}` with `{"status": "completed"}` → `200`.
- Result: the feed still returns the task, with `Status: "Completed"`, the same `CommittedDay`, and `CompletedDateTime` `{"DateTime": "2026-11-14T00:00:00.0000000", "TimeZone": "UTC"}`. Graph shows the same completed day.
- Conclusions:
  - Tasks completed today stay in the feed (S5 confirmed): the "Completed" section of the panel needs no other request.
  - On the phone the task is in the completed part of My Day.
  - **The completed day was the UTC day.** The request was sent at 00:27 local time on the 15th, and the server wrote the 14th. When Graph is not told, it takes its own date. If the completed day ever matters to the app, the request must carry `completedDateTime` with the local day; to test before relying on it.

## E8 — `x-anchormailbox`

- Not run as planned: with no header at all, the phone showed the new task at once (E5), so there is nothing to gain.
- Conclusion: **send no `x-anchormailbox`.** This also means the app never has to handle the account's CID. To revisit only if other clients turn out to lag.

## E4 — Read through `$filter`

- Request: `GET …/todob2/api/v1/tasks?$filter=CommittedDay eq 2026-11-14T00:00:00Z` (value not quoted).
- Status: `200`. Server action `GetTasks`. Latency 200 ms, against about 50 ms for the feed.
- Response: `{"Value":[…]}` with the same task and the same fields, byte for byte the same length.
- Conclusion: this is a working backup read path. The feed stays the first choice: it is the call the official web app makes, and it is faster.

## E9 — Graph `$filter`

Requests on `GET /me/todo/lists/{default list}/tasks`, all `200`:

| `$filter` | Result |
| --- | --- |
| `status ne 'completed'` | only open tasks |
| `dueDateTime/dateTime ge '2026-11-01T00:00:00Z'` | filters (no task matched) |
| `dueDateTime/dateTime le '2026-11-15T23:59:59Z'` | **also returns tasks with no due date** |
| `dueDateTime/dateTime ge '2000-01-01T00:00:00Z' and dueDateTime/dateTime le '2026-11-15T23:59:59Z'` | only dated tasks in the range |
| `dueDateTime/dateTime ne null` | only dated tasks |
| `completedDateTime/dateTime ge '2026-11-01T00:00:00Z'` | only tasks completed since that date |
| `status ne 'completed' and dueDateTime/dateTime ge '2000-01-01T00:00:00Z' and dueDateTime/dateTime le '…'` | open tasks due up to that moment |

- Conclusion: G10 and G11 are answered, the filters work. The trap: with `le` alone, a task without a due date counts as earlier than any date. The fallback provider (Mode B, and the "due today" merge of §4.4) can ask the server for open tasks due up to the end of the local day, **if it adds a lower bound**. Results are paged (`@odata.nextLink`).

## E10 — Deep links into the To Do Mac app

- What the app declares: one URL scheme, `ms-to-do`. Its binaries contain the formats `ms-to-do://tasks/%@` and `ms-to-do://search/%@`, and the route words `tasks`, `lists`, `myday`, `inbox`, `Planned`, `search`, `details`. Internally the app refers to tasks by a "local ID", which may not be the ID the APIs return.
- `open "ms-to-do://tasks/{Graph task id}"`: the app launches and shows My Day, with no task selected and no detail pane.
- `open "ms-to-do://tasks/{Graph task id}/details"`: same result, no task opened.
- `open "ms-to-do://search/test%20spike"`: **works.** The app shows its search view with that text and the matching tasks, each with its list and a My Day mark.
- `https://to-do.live.com/tasks/id/{Graph task id}/details` in a browser that was not signed in: the To Do landing page, and after sign-in the home page; the task was lost on the way. Opened again once signed in: **works**, the web app shows My Day with the detail pane of that task.
- Not tried: `ms-to-do://myday` (the app opens on My Day anyway, so the test would show nothing).
- Conclusion: a title cannot link to its task in the Mac app with the API's ID. Two partial answers exist: a search for the title in the Mac app (the task appears among any others with similar words), or the exact task in the web app, which needs a browser already signed in to To Do. Opening the app itself (step 3.7) needs no link.
- Also seen in the web app: My Day in the same order as the feed, with the task that is only due today last among the open tasks.

**Seen on the way: the Mac app and the phone disagree on the order.** After the order test of E5, the phone and the feed both put that task first. The Mac app, after a manual sync, still showed it last among the open tasks, where it was before the change, while it did show the completion made 8 seconds earlier. The four tasks ordered on the phone are in the same order everywhere. Compared field by field, the task ordered by the spike and a task ordered by the phone have the same fields set. After the owner quit and relaunched the Mac app, it showed that task first, like the phone. So the Mac app was **stale**: its manual sync did not pick up the new order, a relaunch did. The order written through the API is honoured by both official apps. (This staleness of the Mac app is the reason this project exists.)

## E11 — Feed for other days

Run at 00:11 local time on 2026-11-15, which is 23:11 UTC on 2026-11-14: the one hour of the day when the local day and the UTC day differ. The only My Day task had `CommittedDay` 2026-11-14.

| Request | Result |
| --- | --- |
| `?date=2026-11-15` (local today) | empty |
| `?date=2026-11-14` (yesterday) | the task |
| no `date` | the task: the server used the **UTC** day |
| `?date=2026-11-16` (tomorrow) | empty |

- Conclusion: the feed returns the tasks whose `CommittedDay` equals the day asked for, nothing more. Nothing rolls over: a task left in My Day yesterday is not in today's feed. Without `date` the server takes the UTC day (S5 confirmed), so the app must always send the local day.
- Cross-checked on the phone: after midnight My Day was empty there too. The phone applies the same rule with its local day (S4 confirmed).

## E12 — A task due today that was not added to My Day

- Setup: the owner created a task on the phone, due today (2026-11-15), without adding it to My Day. The phone announced that tasks due today appear in My Day, and showed it there, below the four ordered tasks.
- Requests and results, at 00:22 and 00:26 local time (23:22 and 23:26 UTC on the 14th):
  - `GET …/myDayFeed/sections/tasks?date=2026-11-15` → `200`, **without** that task. Every task in the feed has `UncommittedDue: false`.
  - Graph, default list, `dueDateTime/dateTime` between the 14th and the 16th → the task, with `dueDateTime` `2026-11-14T23:00:00.0000000` UTC (local midnight of the 15th).
  - Substrate `/tasks?$filter=DueDate eq 2026-11-15` → `500`; `DueDateTime/DateTime eq …` → `400`; `UncommittedDue eq true` → `400` (not a property that can be filtered).
  - `GET …/myDayFeed` and `…/myDayFeed/sections` → `400`, "Endpoint not supported": there is no list of sections to discover.
- Conclusion: **the feed does not contain tasks that are only due today.** The phone adds them by itself. The app must do the same, through Graph, as §4.4 planned for this case. The filter of E9 with a lower bound does it on the server side.
- Checked again at 01:00:16 local time, when the UTC day had become the 15th too: the task is still not in the feed. So the absence is not a matter of which day the server takes. What `UncommittedDue` is for stays unknown; it was `false` on every task seen.
- Cost, measured. Graph has no cross-list query (G4), so "open tasks due today" is asked list by list, with the filter of E9 bounded to the local day. On this account (34 lists besides the flagged-email one):

  | Way | Calls | Time | Result |
  | --- | --- | --- | --- |
  | One request per list, one after another | 34 | 7.7 s | all `200` |
  | Graph JSON batching (`POST /$batch`, 20 requests per call) | 2 | 3.6 s | **19 of 34 answers were `429 activityLimitReached`**, with `Retry-After` from 2 to 10 s |
  | The same, each request chained to the previous one with `dependsOn` | 2 | 5.6 s | all `200` |

  A second measurement, plain requests sent a few at a time from the client (all `200`, no throttling):

  | At a time | 1 | 2 | 3 | 4 |
  | --- | --- | --- | --- | --- |
  | Time | 6.9 s | 3.9 s | 2.5 s (twice) | 3.8 s |

  Sending 2 or 3 at a time beats both forms of batching, with less code. At 4, the mailbox's limit, it gets slower again. The owner chose **two at a time** for this sweep: with a feed refresh and a write running at the same moment, that stays within the limit of 4. The rule "requests are serial" gets this one exception (corrected in `PLAN.md` and `CLAUDE.md` at step 0.6).

  Batching does not help much: the mailbox accepts 4 requests at a time (G9), so a plain batch is throttled and a chained batch runs one request at a time on the server. One plain request per list stays the choice: it is the simplest, it reuses the code of the fallback provider, and each request lasts about 0.2 s, so a write can pass between two of them. Two consequences for the design: the panel shows the last known "due today" tasks at once and refreshes them in the background, and this sweep must give way to writes and to the My Day feed.
- Position on the phone: **last among the open tasks**, below every task that has a `CommittedOrder`. Earlier, when two tasks without order were also in My Day, it was shown above them; all three had been created within five minutes, the due one first, so the rule among tasks without order is not settled (oldest first would fit).

## E13 — Due date in both APIs

Same task, a date-only due date of 25 June 2023, read through both APIs:

| API | Value |
| --- | --- |
| Graph `dueDateTime` | `{ "dateTime": "2023-06-24T22:00:00.0000000", "timeZone": "UTC" }` |
| Substrate `DueDateTime` | `{ "DateTime": "2023-06-25T00:00:00.0000000", "TimeZone": "UTC" }` |
| Substrate `DueDate` | `"2023-06-25"` |

Other Graph values seen: winter due dates end in `T23:00:00`, summer ones in `T22:00:00`. A Graph `completedDateTime` was `2026-11-14T00:00:00.0000000` UTC.

- Conclusion (answers G12): **the two APIs differ.**
  - Graph gives the due day as local midnight converted to UTC. The day is found by converting back to the account's time zone, never by cutting the string.
  - Substrate gives the calendar day directly, in `DueDate` and as UTC midnight in `DueDateTime`. Mode A should read `DueDate`.
  - Graph's `completedDateTime` is a day at UTC midnight, with no conversion: not the same rule as its own due date.
- Still to do: the same reading for a task due today.

## E14 — Names of the built-in lists

- From E1: the default list is named `Tâches`, in the account's language; the flagged-email list is named `Flagged Emails`, in English.
- Conclusion: Graph does not translate consistently. The app should show its own localized names for both built-in lists, chosen from `wellknownListName`, as step 3.1 anticipated.

---

## Other findings

**Account identifiers (fact P12).** Where the account can be recognized in responses:

- Substrate, response header `X-Target-Resource-Metadata`: `CID:<16 hexadecimal digits>@<a GUID>`. The part before `@` is the candidate value for `x-anchormailbox` (E8).
- Substrate, body: `CreatedByUser.Id` is that same CID. `CreatedByUser` also has `PrincipalName`, `DisplayName` and `SmtpAddress`, null here.
- Substrate, response headers: `x-ms-appId` (an identifier of the app registration) and `Report-To` (contains part of the client's IP address).
- Graph, body: `@odata.context` contains a user segment.

The sanitizer removes all of these: every header value, `@odata.context`, and any key ending in `Id`.

**IDs.** List IDs are 104 characters, task IDs 136. They use letters, digits, `-`, `_` and `=`: no `/` and no `+` seen. They still have to be percent-encoded in a URL path because of `=`.

**Recurring tasks.** The sample task repeats weekly. Substrate says so with `Recurrence.CompletingWillTriggerAnotherRecurrence: true`; Graph returns the full `recurrence` pattern. The default list holds the earlier, completed occurrences as separate tasks. So completing a recurring task leaves a completed task and creates a new one with another ID, which is presumably not in My Day. To watch in E7 if a recurring task is at hand, and in step 4.x for the optimistic UI.

**Notes for step 0.5 (sanitizer).** Seen in real responses and not yet in the keep-list of `sanitize`: `RecurrenceType` (an enum, safe to keep). `CreatedWithLocalId` and `CreatedByRequestId` end in `Id` and are replaced by fakes, which is right.
