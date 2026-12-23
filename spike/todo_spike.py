#!/usr/bin/env python3
"""M0 spike: does My Day work with this personal Microsoft account?

A throwaway command-line tool that signs in with the device-code flow and calls
the two APIs the app will use: official Microsoft Graph, and the undocumented
To Do endpoint ("Substrate") that holds My Day membership.

    python3 spike/todo_spike.py --help
    python3 spike/todo_spike.py login

Safety rules, which the code below enforces:
    - The client ID is read from Config/Local.xcconfig. There is no default.
    - State lives outside the repository, in
      ~/Library/Application Support/com.remibrenaut.todomenubar.spike/
      (token.json: the refresh token only; out/: raw API responses).
      The script refuses to run if that folder is inside a git working tree.
    - A token or an Authorization header is never printed and never saved in out/.
      Responses of the sign-in endpoints are never saved.
    - A bearer token is only sent to graph.microsoft.com and substrate.office.com,
      over https, and redirects are not followed.

Python 3.9, standard library only.
"""

from __future__ import annotations  # lets Python 3.9 accept the "str | None" style of type hints

import argparse
import base64
import datetime
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, NamedTuple

REPO_ROOT = Path(__file__).resolve().parent.parent
LOCAL_CONFIG = REPO_ROOT / "Config" / "Local.xcconfig"

DEFAULT_STATE_DIR = Path.home() / "Library" / "Application Support" / "com.remibrenaut.todomenubar.spike"
# For tests of this script only: lets the state folder be somewhere else.
STATE_DIR_VARIABLE = "TODO_SPIKE_STATE_DIR"

# "/consumers" accepts personal Microsoft accounts only: a work or school
# account is rejected by Microsoft itself (design.md §4.3).
AUTHORITY = "https://login.microsoftonline.com/consumers/oauth2/v2.0"
DEVICE_CODE_URL = AUTHORITY + "/devicecode"
TOKEN_URL = AUTHORITY + "/token"
DEVICE_CODE_GRANT = "urn:ietf:params:oauth:grant-type:device_code"

# Every personal account signs in to this one tenant (`tid` claim).
PERSONAL_TENANT_ID = "9188040d-6c67-4c5b-b112-36a304b66dad"

GRAPH_BASE = "https://graph.microsoft.com/v1.0"
SUBSTRATE_BASE = "https://substrate.office.com/todob2/api/v1"

GRAPH_SCOPE = "https://graph.microsoft.com/Tasks.ReadWrite"
SUBSTRATE_SCOPE = "https://outlook.office.com/Tasks.ReadWrite"
# offline_access is what makes Microsoft return a refresh token.
OIDC_SCOPES = ["openid", "profile", "offline_access"]
LOGIN_SCOPES = {
    "both": [GRAPH_SCOPE, SUBSTRATE_SCOPE],
    "graph": [GRAPH_SCOPE],
    "outlook": [SUBSTRATE_SCOPE],
}

# The only hosts that ever receive a bearer token, with the scope each one needs.
SCOPE_FOR_HOST = {
    "graph.microsoft.com": GRAPH_SCOPE,
    "substrate.office.com": SUBSTRATE_SCOPE,
}

TIMEOUT_SECONDS = 30
USER_AGENT = "todo-spike/0.3"


class SpikeError(Exception):
    """An expected failure: shown as one line, without a traceback."""


# --- Configuration -----------------------------------------------------------


def read_client_id() -> str:
    if not LOCAL_CONFIG.is_file():
        raise SpikeError(
            "Config/Local.xcconfig does not exist. Copy Config/Local.example.xcconfig to that name "
            "and put your client ID in it (README.md, steps 1 and 3)."
        )
    for line in LOCAL_CONFIG.read_text(encoding="utf-8").splitlines():
        match = re.match(r"\s*MS_CLIENT_ID\s*=\s*(\S*)", line.split("//", 1)[0])
        if match:
            value = match.group(1)
            is_guid = re.fullmatch(r"[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", value)
            if not is_guid or set(value) <= set("0-"):
                break
            return value
    raise SpikeError(
        "MS_CLIENT_ID in Config/Local.xcconfig is missing or still the placeholder. "
        "Put the Application (client) ID of your app registration there (README.md, steps 1 and 3)."
    )


# --- State folder (outside the repository) -----------------------------------


def state_dir() -> Path:
    override = os.environ.get(STATE_DIR_VARIABLE)
    return (Path(override) if override else DEFAULT_STATE_DIR).resolve()


def prepare_state_dir() -> Path:
    """Create the state folder with owner-only access, and return it."""
    folder = state_dir()
    # A folder is inside a git working tree when it, or a parent, contains ".git".
    for candidate in [folder, *folder.parents]:
        if (candidate / ".git").exists():
            raise SpikeError(
                "The state folder %s is inside a git working tree (%s). The token and the raw "
                "responses must stay outside any repository: refusing to run." % (folder, candidate)
            )
    for path in (folder, folder / "out"):
        path.mkdir(parents=True, exist_ok=True)
        os.chmod(path, 0o700)  # owner only
    return folder


def write_private(path: Path, text: str) -> None:
    """Write a file only its owner can read (mode 600), replacing it in one step."""
    temporary = path.with_name(path.name + ".tmp")
    descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as file:
        file.write(text)
    os.chmod(temporary, 0o600)  # in case the file existed with wider permissions
    os.replace(temporary, path)  # atomic: a crash never leaves half a file


def token_file() -> Path:
    return state_dir() / "token.json"


def save_refresh_token(value: str) -> None:
    write_private(token_file(), json.dumps({"refresh_token": value}) + "\n")


def load_refresh_token() -> str:
    try:
        value = json.loads(token_file().read_text(encoding="utf-8")).get("refresh_token")
    except (OSError, ValueError, AttributeError):
        value = None
    if not value:
        raise SpikeError("Not signed in. Run: python3 spike/todo_spike.py login")
    return value


# --- HTTP --------------------------------------------------------------------


class Response(NamedTuple):
    status: int
    reason: str
    headers: list[tuple[str, str]]
    body: bytes


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Report a redirect as a plain response instead of following it.

    urllib would resend the Authorization header to the new address, which
    could be another host.
    """

    def redirect_request(self, *args: Any, **kwargs: Any) -> None:
        return None


_opener = urllib.request.build_opener(_NoRedirect)


def send(method: str, url: str, headers: dict[str, str], body: bytes | None = None) -> Response:
    request = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with _opener.open(request, timeout=TIMEOUT_SECONDS) as reply:
            return Response(reply.status, reply.reason, reply.getheaders(), reply.read())
    except urllib.error.HTTPError as error:  # a 3xx, 4xx or 5xx answer is still an answer
        return Response(error.code, error.reason, list(error.headers.items()), error.read())
    except urllib.error.URLError as error:
        raise SpikeError("Network error: %s" % error.reason)
    except OSError as error:  # includes a timeout while reading
        raise SpikeError("Network error: %s" % error)


def parse_json(body: bytes) -> Any:
    """Return the decoded JSON, or None when the body is empty or not JSON."""
    try:
        return json.loads(body.decode("utf-8"))
    except ValueError:
        return None


# --- Sign-in and tokens ------------------------------------------------------


def post_form(url: str, fields: dict[str, str]) -> tuple[int, dict[str, Any]]:
    """POST to a sign-in endpoint. The answer stays in memory: never printed, never saved."""
    body = urllib.parse.urlencode(fields).encode()
    headers = {"Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json", "User-Agent": USER_AGENT}
    response = send("POST", url, headers, body)
    payload = parse_json(response.body)
    return response.status, payload if isinstance(payload, dict) else {}


def oauth_error(what: str, status: int, payload: dict[str, Any]) -> str:
    # `error` and `error_description` are Microsoft's explanation. They hold
    # trace IDs and a timestamp, never a token.
    code = payload.get("error", "no error code")
    description = str(payload.get("error_description", "")).strip()
    return "%s failed (HTTP %d, %s). %s" % (what, status, code, description)


def tenant_of(id_token: str) -> str | None:
    """Read the `tid` claim. An ID token is three base64url parts; the second is JSON."""
    try:
        payload = id_token.split(".")[1]
        payload += "=" * (-len(payload) % 4)  # base64 needs its padding back
        return json.loads(base64.urlsafe_b64decode(payload)).get("tid")
    except (IndexError, ValueError, AttributeError):
        return None


def command_login(arguments: argparse.Namespace) -> int:
    client_id = read_client_id()
    scope = " ".join(OIDC_SCOPES + LOGIN_SCOPES[arguments.scopes])

    status, device = post_form(DEVICE_CODE_URL, {"client_id": client_id, "scope": scope})
    if status != 200 or "device_code" not in device:
        message = oauth_error("The device-code request", status, device)
        if arguments.scopes == "both":
            message += (
                "\nIf Microsoft refuses two APIs in one sign-in, sign in twice: "
                "`login --scopes graph`, then `login --scopes outlook`."
            )
        raise SpikeError(message)

    print("1. Open       %s" % device.get("verification_uri", "https://microsoft.com/devicelogin"))
    print("2. Enter code %s" % device.get("user_code"))
    print("3. Sign in with your PERSONAL Microsoft account (the one To Do uses) and accept.")
    print("Waiting for you…", flush=True)

    interval = int(device.get("interval", 5))
    deadline = time.monotonic() + int(device.get("expires_in", 900))
    payload: dict[str, Any] = {}
    while True:
        time.sleep(interval)
        if time.monotonic() > deadline:
            raise SpikeError("The code expired before sign-in was completed. Run login again.")
        status, payload = post_form(
            TOKEN_URL, {"grant_type": DEVICE_CODE_GRANT, "client_id": client_id, "device_code": device["device_code"]}
        )
        if status == 200 and "access_token" in payload:
            break
        if payload.get("error") == "authorization_pending":
            continue
        if payload.get("error") == "slow_down":
            interval += 5
            continue
        raise SpikeError(oauth_error("Sign-in", status, payload))

    # Fourth guard of design.md §4.3: only the personal-account tenant is accepted.
    tenant = tenant_of(payload.get("id_token", ""))
    if tenant is None:
        print("Note: no ID token in the answer, so the tenant could not be checked.")
    elif tenant != PERSONAL_TENANT_ID:
        raise SpikeError("This is not a personal Microsoft account (tenant %s). Nothing was saved." % tenant)
    else:
        print("Tenant check: personal account, as expected.")

    if not payload.get("refresh_token"):
        raise SpikeError("Microsoft returned no refresh token (offline_access was not granted). Nothing was saved.")
    save_refresh_token(payload["refresh_token"])
    print("Signed in. Granted scope: %s" % payload.get("scope", "(not reported)"))
    print("Refresh token saved in %s (mode 600)." % token_file())
    return 0


def command_logout(arguments: argparse.Namespace) -> int:
    try:
        token_file().unlink()
        print("Deleted %s." % token_file())
    except FileNotFoundError:
        print("Already signed out: %s does not exist." % token_file())
    print("This only forgets the token on this Mac. To revoke it, remove the app's access in your Microsoft account settings.")
    return 0


_access_tokens: dict[str, str] = {}  # scope → access token, for the life of this process only


def access_token(scope: str) -> str:
    """Mint an access token for one API from the refresh token."""
    if scope in _access_tokens:
        return _access_tokens[scope]
    status, payload = post_form(
        TOKEN_URL,
        {
            "grant_type": "refresh_token",
            "client_id": read_client_id(),
            "refresh_token": load_refresh_token(),
            "scope": scope + " offline_access",
        },
    )
    if status != 200 or "access_token" not in payload:
        message = oauth_error("Getting a token for %s" % scope, status, payload)
        if payload.get("error") == "invalid_grant":
            message += "\nThe refresh token is no longer valid, or this API was never consented: run login again."
        raise SpikeError(message)
    # Microsoft replaces the refresh token on every use: keep the new one before anything else.
    if payload.get("refresh_token"):
        save_refresh_token(payload["refresh_token"])
    print(
        "[token] %s: ok, granted scope \"%s\", valid %s s"
        % (scope, payload.get("scope", "?"), payload.get("expires_in", "?"))
    )
    _access_tokens[scope] = payload["access_token"]
    return payload["access_token"]


# --- API calls ---------------------------------------------------------------

_saved_count = 0


def save_exchange(label: str, method: str, url: str, sent: dict[str, str], body: Any, response: Response) -> Path:
    """Write one request and its raw response to out/. `sent` never includes Authorization."""
    global _saved_count
    _saved_count += 1
    now = datetime.datetime.now().astimezone()
    parsed = parse_json(response.body)
    record = {
        "command": label,
        "time": now.isoformat(timespec="seconds"),
        "request": {"method": method, "url": url, "headers": sent, "body": body},
        "response": {
            "status": response.status,
            "reason": response.reason,
            "headers": [[name, value] for name, value in response.headers],
            "body": parsed,
            # Kept only when the body is not JSON (an HTML error page, for instance).
            "body_text": None if parsed is not None else response.body.decode("utf-8", "replace"),
        },
    }
    name = "%s-%s-%d-%d.json" % (now.strftime("%Y%m%d-%H%M%S"), label, os.getpid(), _saved_count)
    path = state_dir() / "out" / name
    write_private(path, json.dumps(record, indent=2, ensure_ascii=False) + "\n")
    return path


def call(
    label: str,
    method: str,
    url: str,
    body: Any = None,
    extra_headers: dict[str, str] | None = None,
    scope: str | None = None,
    show_body: bool = False,
) -> tuple[Response, Any]:
    """Send one authorized request, save the raw response, print status and headers."""
    parts = urllib.parse.urlsplit(url)
    if parts.scheme != "https" or parts.hostname not in SCOPE_FOR_HOST:
        raise SpikeError(
            "Refusing %s: a bearer token only goes to https://%s." % (url, " or https://".join(sorted(SCOPE_FOR_HOST)))
        )
    token = access_token(scope or SCOPE_FOR_HOST[parts.hostname])

    sent = {"Accept": "application/json", "User-Agent": USER_AGENT}
    data = None
    if body is not None:
        sent["Content-Type"] = "application/json"
        data = json.dumps(body).encode()
    for name, value in (extra_headers or {}).items():
        if name.lower() == "authorization":
            raise SpikeError("The Authorization header is set by the script, not on the command line.")
        sent[name] = value

    response = send(method, url, dict(sent, Authorization="Bearer " + token), data)
    saved = save_exchange(label, method, url, sent, body, response)
    parsed = parse_json(response.body)

    print()
    print("%s %s" % (method, url))
    for name, value in sent.items():
        if name not in ("Accept", "User-Agent"):
            print("  > %s: %s" % (name, value))
    if body is not None:
        print("  > body: %s" % json.dumps(body, ensure_ascii=False))
    print("%d %s" % (response.status, response.reason))
    for name, value in response.headers:
        print("  < %s: %s" % (name, value))
    print("saved: %s" % saved)
    if show_body or response.status >= 400:
        print(pretty(parsed) if parsed is not None else response.body.decode("utf-8", "replace"))
    return response, parsed


def pretty(value: Any) -> str:
    return json.dumps(value, indent=2, ensure_ascii=False)


def succeeded(response: Response) -> bool:
    return 200 <= response.status < 300


def items_of(payload: Any) -> list[Any]:
    """Collections arrive as {"value": […]}, {"Value": […]} or a bare array (design.md S9)."""
    if isinstance(payload, list):
        return payload
    if isinstance(payload, dict):
        for key in ("value", "Value"):
            if isinstance(payload.get(key), list):
                return payload[key]
    return []


def path_part(identifier: str) -> str:
    """Exchange IDs can contain "/", "+" and "=": encode them before putting one in a URL path."""
    return urllib.parse.quote(identifier, safe="")


def query(name: str, value: str) -> str:
    # The "$" of OData parameters stays literal; only the value is encoded.
    return "%s=%s" % (name, urllib.parse.quote(value, safe=""))


def day_argument(text: str) -> str:
    try:
        return datetime.date.fromisoformat(text).isoformat()
    except ValueError:
        raise argparse.ArgumentTypeError("expected a date such as 2026-11-14")


def local_today() -> str:
    # The local calendar day, never the UTC one: they differ around midnight (design.md S5).
    return datetime.date.today().isoformat()


def anchor_headers(arguments: argparse.Namespace) -> dict[str, str]:
    anchor = getattr(arguments, "anchor", None)
    return {"x-anchormailbox": anchor} if anchor else {}


def print_substrate_tasks(payload: Any) -> None:
    tasks = items_of(payload)
    print()
    print("%d task(s), in the order the server returned them:" % len(tasks))
    for index, task in enumerate(tasks, 1):
        if not isinstance(task, dict):
            print("%2d. %r" % (index, task))
            continue
        done = "x" if str(task.get("Status", "")).lower() == "completed" else " "
        print("%2d. [%s] %s" % (index, done, task.get("Subject")))
        for key in ("Status", "CommittedDay", "PostponedDay", "CommittedOrder", "OrderDateTime", "DueDateTime", "CompletedDateTime"):
            if key in task:
                print("      %-17s %s" % (key, json.dumps(task[key], ensure_ascii=False)))
        print("      list  %s" % task.get("ParentFolderId"))
        print("      task  %s" % task.get("Id"))
    if isinstance(payload, dict):
        others = [key for key in payload if key not in ("value", "Value")]
        if others:
            print("Other top-level keys: %s" % ", ".join(others))


def command_lists(arguments: argparse.Namespace) -> int:
    response, payload = call("lists", "GET", GRAPH_BASE + "/me/todo/lists", show_body=arguments.body)
    if succeeded(response):
        print()
        for item in items_of(payload):
            print("%s" % item.get("displayName"))
            print("      wellknownListName %s, isShared %s" % (item.get("wellknownListName"), item.get("isShared")))
            print("      list  %s" % item.get("id"))
        if isinstance(payload, dict) and "@odata.nextLink" in payload:
            print("There are more lists: pass the @odata.nextLink of the saved file to `raw GET`.")
    return 0 if succeeded(response) else 1


def command_myday(arguments: argparse.Namespace) -> int:
    url = SUBSTRATE_BASE + "/myDayFeed/sections/tasks?" + query("date", arguments.date or local_today())
    response, payload = call("myday", "GET", url, extra_headers=anchor_headers(arguments), show_body=arguments.body)
    if succeeded(response):
        print_substrate_tasks(payload)
    return 0 if succeeded(response) else 1


def command_myday_filter(arguments: argparse.Namespace) -> int:
    # Sources disagree on the filter syntax (design.md S6): --filter replaces the whole expression.
    expression = arguments.filter or "CommittedDay eq %sT00:00:00Z" % (arguments.date or local_today())
    url = SUBSTRATE_BASE + "/tasks?" + query("$filter", expression)
    response, payload = call("myday-filter", "GET", url, extra_headers=anchor_headers(arguments), show_body=arguments.body)
    if succeeded(response):
        print_substrate_tasks(payload)
        if isinstance(payload, dict) and any("nextlink" in key.lower() for key in payload):
            print("There are more pages: see the NextLink in the saved file.")
    return 0 if succeeded(response) else 1


def command_task(arguments: argparse.Namespace) -> int:
    list_id, task_id = path_part(arguments.list_id), path_part(arguments.task_id)
    graph, _ = call("task-graph", "GET", "%s/me/todo/lists/%s/tasks/%s" % (GRAPH_BASE, list_id, task_id), show_body=True)
    substrate, _ = call(
        "task-substrate",
        "GET",
        "%s/taskfolders/%s/tasks/%s" % (SUBSTRATE_BASE, list_id, task_id),
        extra_headers=anchor_headers(arguments),
        show_body=True,
    )
    return 0 if succeeded(graph) and succeeded(substrate) else 1


def command_add(arguments: argparse.Namespace) -> int:
    # 1. Find the built-in list ("Tasks"): new tasks go there, as in the To Do apps.
    response, payload = call("add-lists", "GET", GRAPH_BASE + "/me/todo/lists")
    default_list = next((item for item in items_of(payload) if item.get("wellknownListName") == "defaultList"), None)
    if not succeeded(response) or default_list is None:
        raise SpikeError("Could not find the default list in the answer of Graph.")
    list_id = default_list["id"]

    # 2. Create the task through official Graph: whatever happens next, it exists.
    url = "%s/me/todo/lists/%s/tasks" % (GRAPH_BASE, path_part(list_id))
    response, created = call("add-create", "POST", url, body={"title": arguments.title}, show_body=arguments.body)
    if not succeeded(response) or not isinstance(created, dict) or "id" not in created:
        raise SpikeError("Graph did not create the task.")
    task_id = created["id"]

    # 3. Put it in My Day through the undocumented endpoint.
    day = arguments.committed_day or arguments.date or local_today()
    url = "%s/taskfolders/%s/tasks/%s" % (SUBSTRATE_BASE, path_part(list_id), path_part(task_id))
    response, _ = call(
        "add-myday",
        "PATCH",
        url,
        body={"CommittedDay": day, "PostponedDay": None},
        extra_headers=anchor_headers(arguments),
        show_body=arguments.body,
    )
    print()
    print("Created at %s (local time): compare with when the phone shows it." % datetime.datetime.now().strftime("%H:%M:%S"))
    print("      list  %s" % list_id)
    print("      task  %s" % task_id)
    if not succeeded(response):
        print("The task exists in the default list, but it was NOT added to My Day.")
    return 0 if succeeded(response) else 1


def command_unmyday(arguments: argparse.Namespace) -> int:
    url = "%s/taskfolders/%s/tasks/%s" % (SUBSTRATE_BASE, path_part(arguments.list_id), path_part(arguments.task_id))
    response, _ = call(
        "unmyday", "PATCH", url, body={"CommittedDay": None}, extra_headers=anchor_headers(arguments), show_body=arguments.body
    )
    return 0 if succeeded(response) else 1


def command_complete(arguments: argparse.Namespace) -> int:
    url = "%s/me/todo/lists/%s/tasks/%s" % (GRAPH_BASE, path_part(arguments.list_id), path_part(arguments.task_id))
    response, _ = call("complete", "PATCH", url, body={"status": "completed"}, show_body=arguments.body)
    return 0 if succeeded(response) else 1


def command_raw(arguments: argparse.Namespace) -> int:
    body = None
    if arguments.json is not None:
        try:
            body = json.loads(arguments.json)
        except ValueError as error:
            raise SpikeError("The body is not valid JSON: %s" % error)
    headers = {}
    for header in arguments.header or []:
        name, separator, value = header.partition(":")
        if not separator or not name.strip():
            raise SpikeError('A header is written "Name: value".')
        headers[name.strip()] = value.strip()
    response, _ = call(
        "raw", arguments.method.upper(), arguments.url, body=body, extra_headers=headers, scope=arguments.scope, show_body=True
    )
    return 0 if succeeded(response) else 1


# --- sanitize: from a raw response to a fixture that can be committed --------
#
# The rule is "remove unless known to be harmless": a text value survives only
# if it is a date, or if its key is in KEPT_KEYS and it looks like an enum.
# IDs, titles and list names are replaced by stable fakes, so that the same task
# has the same fake ID in every fixture. Everything else becomes REMOVED.

REMOVED = "<removed>"
DROPPED_KEYS = {"@odata.context"}  # holds an account identifier (design.md P12)
TITLE_KEYS = {"title", "subject"}
LIST_NAME_KEYS = {"displayname", "name"}
ETAG_KEYS = {"@odata.etag", "etag", "changekey"}
EMPTIED_KEYS = {"content", "bodypreview", "preview"}  # note bodies
KEPT_KEYS = {
    "status", "importance", "sensitivity", "wellknownlistname", "contenttype", "timezone", "@odata.type",
    # recurrence patterns and reminders
    "type", "firstdayofweek", "daysofweek", "index", "recurrencetimezone", "recurrencetype", "remindertype",
}
LINK_KEYS = {"@odata.nextlink", "nextlink", "@odata.deltalink", "deltalink"}  # address of the next page
OPAQUE_PARAMETER_RE = re.compile(r"((?:%24|\$)(?:skiptoken|deltatoken)=)[^&]*", re.IGNORECASE)
ENUM_LIKE_RE = re.compile(r"[A-Za-z0-9 ._/#+-]{0,64}")
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?")
# "%40" is "@" inside a URL: Graph writes the account's address that way in "@odata.context".
EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+(@|%40)[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")


def is_id_key(key: str) -> bool:
    return key.lower() == "id" or key.endswith(("Id", "ID", "Ids"))


def letters(number: int) -> str:
    """1 → A, 26 → Z, 27 → AA."""
    text = ""
    while number > 0:
        number, remainder = divmod(number - 1, 26)
        text = chr(ord("A") + remainder) + text
    return text


class Sanitizer:
    def __init__(self, mapping: dict[str, dict[str, str]]) -> None:
        # mapping[kind][real value] = fake value. It is kept in the state folder
        # between runs: that is what makes the fakes stable across fixtures.
        self.mapping = mapping
        self.report: dict[str, set[str]] = {"replaced": set(), "kept": set(), "removed": set(), "dropped": set()}

    def fake(self, kind: str, real: str) -> str:
        known = self.mapping.setdefault(kind, {})
        if real not in known:
            number = len(known) + 1
            known[real] = {
                "id": "fake-id-%04d" % number,
                "etag": "fake-etag-%04d" % number,
                "task": "Task %d" % number,
                "list": "List %s" % letters(number),
            }[kind]
        return known[real]

    def clean(self, value: Any, key: str = "") -> Any:
        if isinstance(value, dict):
            # The two built-in lists carry a name chosen by Microsoft ("Tâches",
            # "Flagged Emails"), not by the user: it is kept, because the mix of
            # languages is something the app has to cope with.
            is_builtin_list = str(value.get("wellknownListName", "none")) != "none"
            cleaned = {}
            for name, item in value.items():
                if name.lower() in DROPPED_KEYS:
                    self.report["dropped"].add(name)
                elif is_builtin_list and name == "displayName" and isinstance(item, str):
                    self.report["kept"].add("displayName of a built-in list")
                    cleaned[name] = item
                else:
                    cleaned[name] = self.clean(item, name)
            return cleaned
        if isinstance(value, list):
            return [self.clean(item, key) for item in value]
        if not isinstance(value, str):
            return value  # numbers, true, false, null
        return self.clean_text(value, key)

    def clean_text(self, value: str, key: str) -> str:
        lowered = key.lower()
        if value == "":
            return value
        for kind, matches in (
            ("etag", lowered in ETAG_KEYS),
            ("id", is_id_key(key)),
            ("task", lowered in TITLE_KEYS),
            ("list", lowered in LIST_NAME_KEYS),
        ):
            if matches:
                self.report["replaced"].add(key)
                return self.fake(kind, value)
        if lowered in EMPTIED_KEYS:
            self.report["removed"].add(key)
            return ""
        if lowered in LINK_KEYS:
            self.report["replaced"].add(key)
            return self.clean_link(value)
        if DATE_RE.fullmatch(value) or (lowered in KEPT_KEYS and ENUM_LIKE_RE.fullmatch(value)):
            self.report["kept"].add(key)
            return value
        self.report["removed"].add(key)
        return REMOVED

    def clean_link(self, link: str) -> str:
        """Keep a next-page link usable in a test: same shape, fake IDs, no opaque token."""
        parts = urllib.parse.urlsplit(link)
        segments = [
            # A path segment this long is an ID.
            urllib.parse.quote(self.fake("id", urllib.parse.unquote(segment)), safe="") if len(segment) >= 40 else segment
            for segment in parts.path.split("/")
        ]
        query = OPAQUE_PARAMETER_RE.sub(lambda match: match.group(1) + "removed", parts.query)
        return urllib.parse.urlunsplit((parts.scheme, parts.netloc, "/".join(segments), query, ""))

    def verify(self, text: str) -> None:
        """Last net: nothing real may be left in the output."""
        if EMAIL_RE.search(text):
            raise SpikeError("sanitize: an email address is left in the output. Nothing was written.")
        for kind in ("id", "etag"):
            for real in self.mapping.get(kind, {}):
                if len(real) >= 8 and real in text:
                    raise SpikeError("sanitize: a real ID is left in the output. Nothing was written.")


def command_sanitize(arguments: argparse.Namespace) -> int:
    try:
        record = json.loads(Path(arguments.file).read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise SpikeError("Cannot read %s: %s" % (arguments.file, error))

    # A file from out/ wraps the body in {"request": …, "response": …}. A bare body works too.
    is_saved_exchange = isinstance(record, dict) and isinstance(record.get("response"), dict) and "body" in record["response"]
    response = record["response"] if is_saved_exchange else {"body": record}
    if response.get("body") is None:
        raise SpikeError("%s has no JSON body to sanitize." % arguments.file)

    map_file = state_dir() / "sanitize_map.json"
    try:
        mapping = json.loads(map_file.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        mapping = {}

    sanitizer = Sanitizer(mapping)
    result = sanitizer.clean(response["body"])
    if arguments.envelope:
        # Header names tell which headers exist; their values can identify the account.
        result = {
            "status": response.get("status"),
            "headers": {name: REMOVED for name, _ in response.get("headers", [])},
            "body": result,
        }
    text = json.dumps(result, indent=2, ensure_ascii=False) + "\n"
    sanitizer.verify(text)
    write_private(map_file, json.dumps(mapping, indent=2, ensure_ascii=False) + "\n")

    if arguments.output:
        Path(arguments.output).write_text(text, encoding="utf-8")
    else:
        sys.stdout.write(text)

    # The report goes to stderr, so that `sanitize file > fixture.json` stays clean.
    for title, kind in (
        ("replaced by a stable fake", "replaced"),
        ("kept as is", "kept"),
        ("emptied or removed", "removed"),
        ("key deleted", "dropped"),
    ):
        keys = ", ".join(sorted(sanitizer.report[kind])) or "(none)"
        print("sanitize: %-25s %s" % (title + ":", keys), file=sys.stderr)
    print("sanitize: read the result once yourself before committing it.", file=sys.stderr)
    return 0


# --- Command line ------------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="M0 spike for Microsoft To Do: Graph and the undocumented My Day endpoint.",
        epilog="State (token, raw responses) lives in %s, outside the repository." % DEFAULT_STATE_DIR,
    )
    commands = parser.add_subparsers(dest="command", metavar="command", required=True)

    def add(name: str, function: Any, help: str) -> argparse.ArgumentParser:
        command = commands.add_parser(name, help=help, description=help)
        command.set_defaults(function=function)
        return command

    def with_body(command: argparse.ArgumentParser) -> None:
        command.add_argument("--body", action="store_true", help="also print the whole response body")

    def with_anchor(command: argparse.ArgumentParser) -> None:
        command.add_argument("--anchor", metavar="VALUE", help="send this x-anchormailbox header to the undocumented endpoint")

    def with_date(command: argparse.ArgumentParser) -> None:
        command.add_argument("--date", type=day_argument, metavar="YYYY-MM-DD", help="the day (default: today, local time)")

    def with_ids(command: argparse.ArgumentParser) -> None:
        command.add_argument("list_id", metavar="listId")
        command.add_argument("task_id", metavar="taskId")

    command = add("login", command_login, "sign in with a code typed in a browser (device-code flow)")
    command.add_argument(
        "--scopes", choices=sorted(LOGIN_SCOPES), default="both", help="which API to ask consent for (default: both)"
    )
    add("logout", command_logout, "delete the saved refresh token")

    command = add("lists", command_lists, "Graph: the task lists")
    with_body(command)

    command = add("myday", command_myday, "undocumented: the My Day feed of one day")
    with_date(command)
    with_anchor(command)
    with_body(command)

    command = add("myday-filter", command_myday_filter, "undocumented: tasks filtered on CommittedDay")
    with_date(command)
    with_anchor(command)
    with_body(command)
    command.add_argument("--filter", metavar="EXPRESSION", help="replace the whole $filter expression")

    command = add("task", command_task, "one task as Graph sees it, then as the undocumented endpoint sees it")
    with_ids(command)
    with_anchor(command)

    command = add("add", command_add, "create a task in the default list (Graph), then put it in My Day (undocumented)")
    command.add_argument("title")
    with_date(command)
    with_anchor(command)
    with_body(command)
    command.add_argument("--committed-day", metavar="VALUE", help="send this exact CommittedDay value instead of YYYY-MM-DD")

    command = add("unmyday", command_unmyday, "undocumented: remove a task from My Day")
    with_ids(command)
    with_anchor(command)
    with_body(command)

    command = add("complete", command_complete, "Graph: mark a task completed")
    with_ids(command)
    with_body(command)

    command = add("raw", command_raw, "any request to graph.microsoft.com or substrate.office.com")
    command.add_argument("method", metavar="METHOD")
    command.add_argument("url")
    command.add_argument("json", nargs="?", help="request body, as JSON")
    command.add_argument("--header", action="append", metavar='"Name: value"', help="extra request header (repeatable)")
    command.add_argument("--scope", help="ask for a token with this scope instead of the host's usual one")

    command = add("sanitize", command_sanitize, "turn a raw response from out/ into a fixture without personal data")
    command.add_argument("file")
    command.add_argument("-o", "--output", metavar="FILE", help="write there instead of printing")
    command.add_argument("--envelope", action="store_true", help="keep the status and the header names around the body")
    return parser


def main() -> int:
    arguments = build_parser().parse_args()
    try:
        prepare_state_dir()
        return arguments.function(arguments)
    except SpikeError as error:
        print("todo_spike: %s" % error, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\ntodo_spike: interrupted.", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(main())
