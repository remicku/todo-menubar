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
