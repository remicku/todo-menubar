<div align="center">

<img src="docs/images/icon.png" width="128" alt="The app icon, a blue sun whose disc is a ticked checkbox">

# TodoMenuBar

**Microsoft To Do's My Day, one click away in the macOS menu bar.**<br>
Tick, untick and add today's tasks without opening an app.

[Features](#features) · [Build it yourself](#build-it-yourself) · [Privacy](#private-by-default) · [Limits](#known-limits) · [How it works](#how-it-works)

[![CI](https://img.shields.io/github/actions/workflow/status/remicku/todo-menubar/ci.yml?branch=main&label=CI)](https://github.com/remicku/todo-menubar/actions/workflows/ci.yml) ![macOS 27+](https://img.shields.io/badge/macOS-27%2B-0A84FF) ![Swift 6](https://img.shields.io/badge/Swift-6-F05138) ![English and French](https://img.shields.io/badge/languages-English%20%C2%B7%20French-555555) [![MIT license](https://img.shields.io/badge/license-MIT-3DA639)](LICENSE)

</div>

TodoMenuBar mirrors the **My Day** view of Microsoft To Do for one personal Microsoft account. Click the check mark in the menu bar and today's tasks are there, in the order your phone shows them. Press ⌃⌥T from any app and a small popup adds a task to My Day without leaving what you were doing.

I built it because I wanted my tasks for the day at hand without keeping Microsoft To Do in my Dock.

<p align="center">
  <img src="docs/images/demo.gif" alt="A click on the check mark in the menu bar opens today's tasks and one is ticked; then ⌃⌥T opens a popup that adds a task, which shows at the top of My Day">
</p>

> [!IMPORTANT]
> **Unofficial.** This project is not affiliated with, endorsed by or supported by Microsoft. Microsoft Graph, the official API, does not expose My Day, so the app reads and writes My Day membership through an undocumented To Do endpoint that Microsoft may change or close at any time; everything else goes through Microsoft Graph. No built app is distributed. Each person builds their own copy, with their own Microsoft app registration and their own Apple signing.

## Features

<p align="center">
  <img src="docs/images/panel.png" width="386" alt="The panel, with today's tasks, their due dates, a reminder, their lists and a star, the completed tasks folded, and the field that adds a task">
</p>

- **Your My Day, as on your phone.** The tasks of My Day in their order, then the tasks due today, then "Completed". A row shows the due date (red when overdue), today's reminder and the task's list.
- **Tick, untick, add.** Changes show at once and are sent in the background. A new task goes to the top of My Day, as the phone puts it.
- **Quick add from anywhere.** ⌃⌥T opens a popup over any app, full-screen ones included. Type, press Return, done. The shortcut can be changed.
- **Offline, nothing is lost.** Changes wait and go when the network comes back, even after a quit. A dot at the bottom of the panel says whether the tasks are up to date, and why not.
- **Still useful when My Day is not.** If My Day cannot be read, the panel lists the tasks due today and overdue from the official API, says so in a banner, and tries My Day again every 30 minutes. You can also choose that list for good.
- **Keyboard-friendly.** ↑ ↓ to move, Space to tick, Return to find the task in the To Do app, Tab to the add field, Esc to close.
- **A few settings.** Where today's tasks come from, the list new tasks go to, whether to show the tasks due today and the completed ones, a count next to the icon, open at login.
- **English and French**, following the language of macOS, with dates and counts written the way each language writes them.

## Build it yourself

There is no download. The app signs in to Microsoft through an app registration of your own, and macOS runs it because it is signed with your own Apple Account, so you build your copy. Count about twenty minutes the first time.

You need:

- macOS 27 and Xcode 27.2 or later;
- an Apple Account signed in to Xcode. A free one is enough (Xcode calls it a Personal Team), without a paid developer membership;
- a **personal** Microsoft account (Outlook.com, Hotmail, Live). Work and school accounts are not supported;
- a Microsoft Entra directory where you can register an app. A personal account without one can no longer register apps. You can create one with a free Azure account (it asks for a card to check your identity and charges nothing) or Azure for Students (no card).

### 1. Register the app with Microsoft

1. Open <https://entra.microsoft.com> with an account of your directory. Top right, check that the directory is yours.
2. **Entra ID → App registrations → New registration.**
   - Name: anything; Microsoft shows it on the consent page when you sign in.
   - Supported account types: **Personal Microsoft accounts only**.
   - Redirect URI: platform **Public client/native (mobile & desktop)**, value `com.remibrenaut.todomenubar://auth`.
3. **Authentication → Advanced settings → Allow public client flows: Yes**, then save. The app runs on your Mac and holds no secret, which Microsoft calls a public client.
4. **API permissions → Add a permission → Microsoft Graph → Delegated permissions → `Tasks.ReadWrite`.** Remove `User.Read` if it is listed. No admin consent is needed, since you consent when you sign in.
5. In **Manifest**, under `requiredResourceAccess`, add this entry next to the one already there, then save. It is the permission of the endpoint that holds My Day (*Office 365 Exchange Online*, `Tasks.ReadWrite`), which the portal's menus do not offer.
   ```json
   {
     "resourceAppId": "00000002-0000-0ff1-ce00-000000000000",
     "resourceAccess": [
       { "id": "6b49b74d-642f-4417-a6b4-820576845707", "type": "Scope" }
     ]
   }
   ```
   **API permissions** should now list `Tasks.ReadWrite` twice, under Microsoft Graph and under Office 365 Exchange Online.
6. In **Overview**, copy the **Application (client) ID**. Never create a client secret, since the app does not use one.

### 2. Prepare Apple signing

With a free Apple Account the app is signed with a development certificate, and no provisioning profile is involved.

1. Open Xcode once, accept its license and let it install its components. If the Command Line Tools were already on your Mac, point the terminal to Xcode, with the name your copy has in /Applications:
   ```sh
   sudo xcode-select -s /Applications/Xcode.app
   ```
2. In **Xcode → Settings → Accounts → +**, add your Apple Account. A team named "… (Personal Team)" appears.
3. Select that team → **Manage Certificates… → + → Apple Development**, unless one is listed already.
4. Read your team ID, the 10 characters after `organizationalUnitName`:
   ```sh
   security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | grep organizationalUnitName
   ```

### 3. Configure your copy

```sh
git clone https://github.com/remicku/todo-menubar.git && cd todo-menubar
cp Config/Local.example.xcconfig Config/Local.xcconfig
git config core.hooksPath .githooks
```

Then edit `Config/Local.xcconfig`. The client ID of step 1 goes in `MS_CLIENT_ID`, the team ID of step 2 in `DEVELOPMENT_TEAM`. The file is git-ignored, so your values stay on your Mac. The hook scans each commit for tokens, for the values of that file and for email addresses.

### 4. Build, install, sign in

```sh
make install
```

This builds the Release version, checks its signature, puts it in `/Applications` and opens it. The check mark appears in the menu bar. Click it, then **Sign In…**. The settings open, and their own **Sign In…** opens Microsoft's page in your browser. Sign in with your personal account and accept the permissions; the panel fills within seconds. In the same settings, turn on **Open at login**. macOS may ask you to allow it in System Settings → General → Login Items.

If macOS asks for your Mac password to let the app use its keychain item, choose **Always Allow**.

## Private by default

- **The sign-in** is kept as a refresh token in your login keychain, in an item named `com.remibrenaut.todomenubar` (Keychain Access shows it), and nowhere else. Access tokens stay in memory. No token is ever written to a file or a log.
- **Today's tasks and the changes not sent yet** live in two small files in `~/Library/Containers/com.remibrenaut.todomenubar/Data/Library/Application Support/com.remibrenaut.todomenubar/`, so that the panel has content at launch and a quit loses nothing. Signing out deletes them.
- **The settings**, with the account's address they show, are in the app's preferences in the same container.
- **The app talks to three hosts only**, `login.microsoftonline.com`, `graph.microsoft.com` and `substrate.office.com`, and sends each access token only to its own API's host. No analytics, no telemetry.
- **The logs** (the macOS unified log, subsystem `com.remibrenaut.todomenubar`) say what happened, such as a refresh that failed or a change sent, never a task title, an ID or a token.

**Sign out** in the settings to delete the refresh token, the cached tasks and the changes not sent yet. **Revoke access** from any device at <https://account.microsoft.com/privacy/app-access>, by removing the app registration (the name you gave it); the app then shows "Sign-in required", at once if it is restarted, otherwise within the hour, when the access token it holds expires. To **uninstall**, sign out, quit (settings → Quit), and delete the app from `/Applications` and, if you like, the folder `~/Library/Containers/com.remibrenaut.todomenubar`.

## Known limits

- **My Day may stop working.** It relies on an undocumented endpoint. If it fails, the panel falls back to the tasks due today and overdue, which use the official API only.
- **One personal account.** Work and school accounts are not supported, because their organisation decides which apps may reach them, and My Day was only tested with a personal account.
- **Not instant from other devices.** A change made on the phone shows when you open the panel, or within a minute for the count next to the icon. The tasks due today cost one request per list, read at each opening of the panel and every five minutes.
- **A small feature set.** Tick, untick, add. The star is display-only. Editing, deleting, notes, steps, reminders, recurrence and lists are left to the To Do apps; a title opens a search for it in the To Do Mac app, which can itself show older data than the phone or the web.
- **The panel has no keyboard shortcut.** macOS 27 lets no app open a menu-bar panel by itself, so the shortcut opens the quick-add popup.
- **Renew the signing certificate once a year.** A free Apple Account's certificate lasts a year; once it expires, the app no longer launches. Before then, go to Xcode → Settings → Accounts → your team → Manage Certificates… → + → Apple Development, and run `make install` again. Your sign-in and settings are kept.

## How it works

The decisions below, and the facts they rest on, are written up in [`docs/design.md`](docs/design.md).

- **Two APIs, one of them undocumented.** My Day is not in Microsoft Graph. Before any Swift was written, a Python spike ([`spike/`](spike), results in [`docs/spike-results.md`](docs/spike-results.md)) checked that the endpoint the To Do apps use answers for a personal account and an app registration of one's own, and measured what it returns. In the app, the undocumented surface is two calls behind one protocol (`MyDayService`); everything else is official Graph.
- **Native OAuth instead of Microsoft's library.** MSAL needs a keychain access group, a restricted entitlement, which needs a provisioning profile, which lasts seven days with a free Apple Account. The app runs the authorization code flow with PKCE itself, in `ASWebAuthenticationSession`. One refresh token mints access tokens for both APIs; an actor serializes its rotations, and personal accounts are the only ones that can get through, by four separate guards.
- **No local mirror.** The panel re-reads a small snapshot (one request for My Day) when it opens, every 15 s while open, every minute while closed, and at each wake, network return and new day. The last snapshot is cached for launch, never treated as the truth, so there is no state that can drift. The timers stop while the Mac sleeps.
- **Optimistic writes that survive anything.** A tick shows at once through a pure function that lays the pending changes over the last snapshot. The changes are saved to disk, sent one at a time, and set values rather than toggling them, so sending one twice is harmless. A new task is created in two steps, Graph then My Day, and if the answer of the first step is lost, the app looks for the task before trying again, so a lost connection never creates a duplicate.
- **Failures sorted, not just retried.** Each error is classified as one to retry later (offline, timeout, 429, 5xx, honouring `Retry-After`), a refusal for good (shown on the task's row with Retry) or a sign-in to redo. Three failures of My Day that a retry will not fix switch to the official source; a watchdog turns the indicator orange if nothing has worked for ten minutes.
- **Swift 6, strict concurrency.** The sync engine and the token provider are actors, the store the UI reads is `@MainActor @Observable`, and there is no `@unchecked Sendable` anywhere.
- **Tested without a network.** All logic lives in a local Swift package, `TodoCore`, with more than 400 Swift Testing tests on an injected clock and a fake HTTP client, against fixtures made from real, sanitized responses. Bugs were planted on purpose, one at a time, to check that the tests catch them; the bad days (Wi-Fi off, sleep, a blocked host, revoked access) were also played on the installed app ([`docs/test-matrix.md`](docs/test-matrix.md)).
- **A repository safe to publish.** A scanner, run by a pre-commit hook and by CI, refuses tokens, personal values and email addresses in anything committed; another refuses a user-visible string without its French translation.

## Development

| Command | What it does |
| --- | --- |
| `make build` | Debug build into `build.noindex/`, then syncs the string catalog with the code |
| `make run` | builds, quits the running copy, launches the Debug build; `make run L=fr` or `L=en` forces a language |
| `make test` | the tests of `TodoCore`, without a network or the Xcode project |
| `make check` | the secret and personal-data scan, and the French translations; run it before each commit |
| `make check-signing` | the bundle ID, the certificate, the entitlements, the client ID, no provisioning profile |
| `make install` | Release build into `/Applications` |

The app target holds the views and the macOS glue; `TodoCore` holds the logic and no UI.

## License

[MIT](LICENSE).

<div align="center">
<sub>Microsoft, Microsoft To Do and Outlook are trademarks of the Microsoft group of companies. This project is not affiliated with Microsoft.</sub>
</div>
