# Spike (milestone M0)

`todo_spike.py` is a throwaway command-line tool. It answers one question before any Swift is written: does the undocumented To Do endpoint that holds **My Day** work with this personal Microsoft account? It also collects real responses, from which the test fixtures are made. The experiments to run are listed in `PLAN.md` §6 (step 0.4); their results go to `docs/spike-results.md`.

Python 3.9, standard library only. Nothing to install.

## Before the first run

- The app registration exists (`PLAN.md` §5A, A1 to A6).
- `Config/Local.xcconfig` holds its client ID (A7). The script has no default client ID.

## Commands

Run them from the repository root: `python3 spike/todo_spike.py <command>`. Add `--help` after a command to see its options.

| Command | API | What it does |
| --- | --- | --- |
| `login [--scopes both\|graph\|outlook]` | sign-in | Shows a code to type at a Microsoft page (device-code flow), then saves the refresh token. |
| `logout` | none | Deletes the saved refresh token. |
| `lists` | Graph | Prints the task lists. |
| `myday [--date D]` | undocumented | Prints the My Day feed of one day (default: today, local time). |
| `myday-filter [--date D] [--filter E]` | undocumented | Same question asked through `/tasks?$filter=…`. |
| `task <listId> <taskId>` | both | Prints one task as each API returns it. |
| `add "<title>" [--date D] [--committed-day V]` | both | Creates a task in the default list (Graph), then puts it in My Day (undocumented). |
| `unmyday <listId> <taskId>` | undocumented | Removes a task from My Day. |
| `complete <listId> <taskId>` | Graph | Marks a task completed. |
| `raw <METHOD> <url> [json] [--header "N: V"] [--scope S]` | either | Any request to `graph.microsoft.com` or `substrate.office.com`. |
| `sanitize <file> [-o FILE] [--envelope]` | none | Turns a raw response into a fixture without personal data. |

Commands that call the undocumented endpoint accept `--anchor VALUE`, which sends the `x-anchormailbox` header (experiment E8). API commands accept `--body` to print the whole response body.

Every API command prints the request, the status and the response headers, and saves the raw exchange in `out/` (see below). List and task IDs are printed so they can be pasted into the next command; quote them, they contain `=`.

## Where the state lives

Outside the repository, so that no `.gitignore` mistake can publish it:

```
~/Library/Application Support/com.remibrenaut.todomenubar.spike/     mode 700
├── token.json          the refresh token, and nothing else         mode 600
├── out/                one JSON file per request: raw response      mode 600
└── sanitize_map.json   real value → fake value, used by sanitize    mode 600
```

`out/` and `sanitize_map.json` hold real task titles, list names and IDs. Never copy a file from there into the repository: go through `sanitize`.

## What the script guarantees

- It never prints a token or an `Authorization` header, and never writes one in `out/`.
- It never saves a response of the sign-in endpoints. Access tokens live in memory, for one command.
- It sends a bearer token only to `graph.microsoft.com` and `substrate.office.com`, over https, and does not follow redirects.
- It refuses to run if its state folder is inside a git working tree.
- `login` accepts the personal-account tenant only: with any other tenant it saves nothing.

## From raw responses to fixtures (step 0.5)

```sh
python3 spike/todo_spike.py sanitize "<file from out/>" -o spike/fixtures/myday_feed.json
```

`sanitize` removes everything it does not know to be harmless:

- IDs, titles and list names are replaced by stable fakes (`fake-id-0001`, `Task 1`, `List A`). The same real value gets the same fake in every fixture, so a task still points to its list.
- Dates, numbers and booleans are kept. A text value is kept only when its key is a known enum (`status`, `importance`, `wellknownListName`…).
- The names of the two built-in lists are kept (`Tâches`, `Flagged Emails`): Microsoft chose them, not the owner.
- A next-page link keeps its shape, with fake IDs in it.
- Note bodies are emptied, `@odata.context` is deleted (Graph writes the account's address in it), and every other text value becomes `<removed>`.
- With `--envelope`, the status and the header names are kept around the body; header values are removed.

It prints, on the error stream, which keys were replaced, kept or removed. Read the fixture once yourself before committing it, then run `make check`.

## Fixtures

`fixtures/` holds real responses of 14 and 15 November 2026, sanitized. Each file is one response body, exactly as the API returned it apart from the replaced values. The same task or list has the same fake ID in every file: for instance `fake-id-0001` is the default list everywhere.

| File | Request | What it shows |
| --- | --- | --- |
| `myday_feed.json` | `GET …/todob2/api/v1/myDayFeed/sections/tasks?date=2026-11-15` | Seven tasks in the order of the official apps: five with a `CommittedOrder` (descending), one open task without order, one completed task. Two lists. Two tasks with a reminder. |
| `myday_feed_empty.json` | same, on a day with nothing in My Day | `{"Value": []}` |
| `myday_feed_due_recurring.json` | same, `date=2026-11-14` | One task with a due date (`DueDate`, `DueDateTime`) and a weekly recurrence. |
| `graph_lists.json` | `GET …/v1.0/me/todo/lists` | 35 lists: the default list first, the flagged-email list last, and the two built-in names in different languages. |
| `graph_tasks.json` | `GET …/lists/{id}/tasks?$filter=dueDateTime/dateTime ge … and … le …&$top=20` | 20 dated tasks, open and completed, all recurring; `dueDateTime` at local midnight in UTC (`T22:00` in summer, `T23:00` in winter); `completedDateTime`; a next-page link. |
| `graph_tasks_open.json` | `GET …/lists/{id}/tasks?$filter=status ne 'completed'&$top=5` | Five open tasks without a due date (the key is absent), two with `reminderDateTime`; a next-page link. Three of them are also in `myday_feed.json`. |
| `graph_task_created.json` | `POST …/lists/{id}/tasks` with a title | The `201` answer. Its `id` is the completed task of `myday_feed.json`. |

To regenerate one: find the raw file in `out/` and run `sanitize` on it again. The fake values do not change, because the table of replacements is kept in the state folder.

The Swift tests read identical copies of these files from `Packages/TodoCore/Tests/TodoCoreTests/Fixtures/` (steps 2.5 and 3.1). A regenerated fixture is copied there too.
