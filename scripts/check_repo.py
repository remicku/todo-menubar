#!/usr/bin/env python3
"""Secret and personal-data scan for this repository (design.md §4.8).

Usage:
    python3 scripts/check_repo.py              every file git would commit: tracked files,
                                               plus new files that are not git-ignored
    python3 scripts/check_repo.py --staged     the staged version of the staged files
                                               (this is what .githooks/pre-commit runs)
    python3 scripts/check_repo.py --history    every version of every file in the history,
                                               and every commit message
    python3 scripts/check_repo.py --self-test  check the rules on samples built at run time

It fails on:
    - a JSON Web Token (JWT);
    - a "Bearer" value;
    - a refresh_token, access_token or id_token field that holds a real value;
    - any value found in Config/Local.xcconfig (client ID, Apple team ID);
    - an email address outside the allow-list (example.com, noreply addresses);
    - a file that must never be committed (Config/Local.xcconfig, CLAUDE.local.md,
      anything in local/).

Exit status: 0 nothing found, 1 something found, 2 the scan could not run.

Python 3.9, standard library only.
"""

from __future__ import annotations  # lets Python 3.9 accept the "list[str]" style of type hints

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Iterator, NamedTuple

ROOT = Path(__file__).resolve().parent.parent

LOCAL_CONFIG = "Config/Local.xcconfig"
EXAMPLE_CONFIG = "Config/Local.example.xcconfig"

# Files that must never be committed, whatever they contain.
# Personal notes stay on the developer's Mac (.gitignore), even if added by force.
FORBIDDEN_PATHS = frozenset({LOCAL_CONFIG, "CLAUDE.local.md"})
FORBIDDEN_FOLDER = "local/"


# --- Rules -------------------------------------------------------------------

# A JWT is three base64url parts separated by dots. The first two are JSON
# objects, and the base64 form of '{"' is always "eyJ".
JWT_RE = re.compile(r"eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*")

# Characters seen in tokens: base64, base64url, URL-encoding, and the "!*$" of
# the opaque tokens Microsoft issues to personal accounts.
_TOKEN_CHARS = r"A-Za-z0-9_.~+/=!*$%-"

BEARER_RE = re.compile(r"\bBearer\s+([%s]+)" % _TOKEN_CHARS, re.IGNORECASE)

# Matches JSON ("refresh_token": "..."), form bodies (refresh_token=...) and
# assignments in code.
TOKEN_FIELD_RE = re.compile(
    r"""(refresh_token|access_token|id_token)["']?\s*[:=]\s*["']?([%s]+)""" % _TOKEN_CHARS
)

# What makes a value "real": real tokens are hundreds of characters long, while
# the fake ones in tests and docs ("fake-refresh-token") are short. Asking for a
# digit as well keeps long dotted code such as `access_token = response.body.value`
# from matching.
MIN_TOKEN_LENGTH = 32

# "%40" is "@" as written inside a URL: Graph puts the account's address in its
# "@odata.context" link in that form.
EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+(?:@|%40)[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")

# Domains reserved for documentation (RFC 2606): nobody owns an address there.
ALLOWED_EMAIL_DOMAINS = ("example.com", "example.org", "example.net")

# Values of Local.xcconfig shorter than this ("YES", "1"…) would match everywhere.
MIN_LOCAL_VALUE_LENGTH = 8


class Finding(NamedTuple):
    label: str  # file path, or a description of the commit
    line: int
    rule: str
    excerpt: str  # redacted: never the full value


def looks_like_token(value: str) -> bool:
    return (
        len(value) >= MIN_TOKEN_LENGTH
        and any(character.isdigit() for character in value)
        and any(character.isalpha() for character in value)
    )


def email_is_allowed(address: str) -> bool:
    local, _, domain = address.lower().replace("%40", "@").rpartition("@")
    if any(domain == allowed or domain.endswith("." + allowed) for allowed in ALLOWED_EMAIL_DOMAINS):
        return True
    if local in ("noreply", "no-reply") or domain == "users.noreply.github.com":
        return True
    if local == "git":
        # Not an address: the SSH form of a repository URL, git@host:owner/repo.git
        return True
    if re.match(r"[0-9]x\.", domain):
        # Not an address: a Retina image file name such as Icon@2x.png
        return True
    return False


def redact(value: str) -> str:
    """Enough to recognize the value, not enough to leak it into a terminal or a log."""
    return "%s… (%d characters)" % (value[:3], len(value))


def scan_text(label: str, text: str, local_values: list[tuple[str, str]]) -> list[Finding]:
    """Apply every content rule to one text. `local_values` is a list of (setting name, value)."""
    findings: list[Finding] = []

    def add(offset: int, rule: str, value: str) -> None:
        line = text.count("\n", 0, offset) + 1
        findings.append(Finding(label, line, rule, redact(value)))

    for match in JWT_RE.finditer(text):
        add(match.start(), "JSON Web Token", match.group())
    for match in BEARER_RE.finditer(text):
        if looks_like_token(match.group(1)):
            add(match.start(1), "Bearer value", match.group(1))
    for match in TOKEN_FIELD_RE.finditer(text):
        if looks_like_token(match.group(2)):
            add(match.start(2), "%s with a real value" % match.group(1), match.group(2))
    for match in EMAIL_RE.finditer(text):
        if not email_is_allowed(match.group()):
            add(match.start(), "email address", match.group())
    for name, value in local_values:
        # GUIDs are written in either case, so the search ignores case.
        for match in re.finditer(re.escape(value), text, re.IGNORECASE):
            add(match.start(), "value of %s from %s" % (name, LOCAL_CONFIG), match.group())

    return findings


# --- Config/Local.xcconfig ---------------------------------------------------

_XCCONFIG_LINE_RE = re.compile(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*(?:\[[^\]]*\]\s*)*=(.*)$")


def parse_xcconfig(text: str) -> dict[str, str]:
    """Read `NAME = value` lines. `//` starts a comment; `#include` lines are skipped."""
    settings: dict[str, str] = {}
    for line in text.splitlines():
        match = _XCCONFIG_LINE_RE.match(line.split("//", 1)[0])
        if match:
            settings[match.group(1)] = match.group(2).strip().rstrip(";").strip()
    return settings


def load_local_values(root: Path) -> tuple[list[tuple[str, str]], str | None]:
    """Return the values to search for, and a note to print when there are none."""
    local_file = root / LOCAL_CONFIG
    if not local_file.is_file():
        return [], "%s does not exist: its values cannot be searched for." % LOCAL_CONFIG

    example_file = root / EXAMPLE_CONFIG
    placeholders: set[str] = set()
    if example_file.is_file():
        placeholders = set(parse_xcconfig(example_file.read_text(encoding="utf-8")).values())

    values = [
        (name, value)
        for name, value in parse_xcconfig(local_file.read_text(encoding="utf-8")).items()
        # Placeholders are committed on purpose, in the example file.
        if len(value) >= MIN_LOCAL_VALUE_LENGTH and value not in placeholders and "$(" not in value
    ]
    if not values:
        return [], "%s still holds only placeholder values: nothing of yours to search for." % LOCAL_CONFIG
    return values, None


# --- What to scan ------------------------------------------------------------


class CheckError(Exception):
    """The scan could not run (exit status 2)."""


class Source(NamedTuple):
    label: str  # shown in findings
    paths: tuple[str, ...]  # repository paths of this content; empty for a commit message
    data: bytes


def git(*arguments: str, stdin: bytes | None = None) -> bytes:
    # When git runs this script from a hook, it passes GIT_DIR and GIT_INDEX_FILE
    # in the environment. They are inherited here on purpose: `git commit -a`
    # commits a temporary index, and that is the one to scan.
    try:
        result = subprocess.run(
            ["git", *arguments], cwd=ROOT, input=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
    except FileNotFoundError:
        raise CheckError("git is not installed.")
    if result.returncode != 0:
        message = result.stderr.decode("utf-8", "replace").strip()
        raise CheckError("git %s failed: %s" % (arguments[0], message))
    return result.stdout


def split_nul(output: bytes) -> list[str]:
    """Split the output of a `git … -z` command, which separates items with NUL bytes."""
    return [os.fsdecode(item) for item in output.split(b"\0") if item]


def require_repository() -> None:
    try:
        top_level = os.fsdecode(git("rev-parse", "--show-toplevel")).strip()
    except CheckError:
        raise CheckError("%s is not a git repository. Run `git init` first." % ROOT)
    if Path(top_level).resolve() != ROOT:
        raise CheckError("%s is inside another git repository (%s)." % (ROOT, top_level))


def read_blobs(object_ids: list[str]) -> Iterator[tuple[str, bytes]]:
    """Read many git objects with a single `git cat-file --batch` process."""
    if not object_ids:
        return
    output = git("cat-file", "--batch", stdin="\n".join(object_ids).encode() + b"\n")
    position = 0
    for object_id in object_ids:
        # Each record is "<id> <type> <size>\n<content>\n".
        end_of_header = output.index(b"\n", position)
        header = output[position:end_of_header].split()
        if len(header) != 3:
            raise CheckError("git cat-file could not read object %s." % object_id)
        size = int(header[2])
        start = end_of_header + 1
        yield object_id, output[start : start + size]
        position = start + size + 1


def worktree_sources() -> Iterator[Source]:
    """Tracked files plus untracked files that are not ignored, as they are on disk."""
    listing = git("ls-files", "-z", "--cached", "--others", "--exclude-standard")
    for path in sorted(set(split_nul(listing))):
        file = ROOT / path
        if file.is_symlink() or not file.is_file():  # deleted on disk, or a link
            continue
        yield Source(path, (path,), file.read_bytes())


def staged_sources() -> Iterator[Source]:
    """Staged files, read from the index: the working copy may differ from what is committed."""
    # A = added, C = copied, M = modified, R = renamed. Deleted files have no content to scan.
    staged = set(split_nul(git("diff", "--cached", "--name-only", "-z", "--diff-filter=ACMR")))
    blob_of: dict[str, str] = {}
    for entry in split_nul(git("ls-files", "--stage", "-z")):
        # "<mode> <object id> <stage>\t<path>"
        meta, path = entry.split("\t", 1)
        mode, object_id, _stage = meta.split()
        if path in staged and mode.startswith("100"):  # regular files only: no link, no submodule
            blob_of[path] = object_id
    paths = sorted(blob_of)
    contents = dict(read_blobs(sorted(set(blob_of.values()))))
    for path in paths:
        yield Source(path, (path,), contents[blob_of[path]])
    # A staged link or submodule has no text to scan, but its path still counts.
    for path in sorted(staged - set(paths)):
        yield Source(path, (path,), b"")


def history_sources() -> Iterator[Source]:
    """Every file version reachable from any branch, tag or stash, then every commit message."""
    paths_of: dict[str, list[str]] = {}
    for line in git("rev-list", "--all", "--objects").decode("utf-8", "replace").splitlines():
        object_id, _, path = line.partition(" ")
        paths_of.setdefault(object_id, [])
        if path and path not in paths_of[object_id]:
            paths_of[object_id].append(path)

    if paths_of:
        # rev-list also lists commits and folders ("trees"): keep the file contents ("blobs").
        kinds = git(
            "cat-file", "--batch-check=%(objectname) %(objecttype)", stdin="\n".join(paths_of).encode() + b"\n"
        )
        blobs = [line.split()[0] for line in kinds.decode().splitlines() if line.endswith(" blob")]
        for object_id, data in read_blobs(blobs):
            paths = tuple(paths_of[object_id])
            label = "%s (blob %s)" % (paths[0] if paths else "?", object_id[:10])
            yield Source(label, paths, data)

    for record in git("log", "--all", "-z", "--format=%H%n%B").split(b"\0"):
        if record.strip():
            commit_id, _, message = record.partition(b"\n")
            yield Source("message of commit %s" % commit_id.decode()[:10], (), message)


def decode(data: bytes) -> str | None:
    """Return the text of a file, or None for a binary file."""
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16", "replace")
    if b"\0" in data[:8000]:  # the test git itself uses to call a file binary
        return None
    return data.decode("utf-8", "replace")


# --- Commands ----------------------------------------------------------------


def run_scan(mode: str) -> int:
    require_repository()
    local_values, note = load_local_values(ROOT)
    if note:
        print("check_repo: note: " + note)

    sources = {"worktree": worktree_sources, "staged": staged_sources, "history": history_sources}[mode]
    findings: list[Finding] = []
    count = 0
    for source in sources():
        count += 1
        for path in source.paths:
            if path in FORBIDDEN_PATHS or path.startswith(FORBIDDEN_FOLDER):
                findings.append(Finding(source.label, 0, "this file must never be committed", path))
        text = decode(source.data)
        if text is not None:
            findings.extend(scan_text(source.label, text, local_values))

    what = {
        "worktree": "%d files",
        "staged": "%d staged files",
        "history": "%d file versions and commit messages",
    }[mode] % count
    if not findings:
        print("check_repo: %s scanned, nothing found." % what)
        return 0

    print("check_repo: %s scanned, %d problem(s) found:" % (what, len(findings)))
    for finding in sorted(set(findings)):
        where = finding.label if finding.line == 0 else "%s:%d" % (finding.label, finding.line)
        print("  %s: %s: %s" % (where, finding.rule, finding.excerpt))
    print("Values are cut short on purpose. Open the file at the line given to see the whole value.")
    if mode == "history":
        print("To find the commits that contain a blob: git log --all --find-object=<blob id>")
    return 1


def self_test() -> int:
    import base64
    import tempfile

    def b64(text: str) -> str:
        return base64.urlsafe_b64encode(text.encode()).decode().rstrip("=")

    # The sample secrets are assembled here, at run time. Written out in full,
    # they would make this file fail its own scan.
    jwt = ".".join([b64('{"alg":"none","typ":"JWT"}'), b64('{"sub":"self-test","n":1}'), b64("no signature")])
    opaque = "M.C5" + "x7Qz!" * 12  # shaped like the refresh token of a personal account
    address = "someone" + "@" + "outlook.com"
    client_id = "-".join(["1a2b3c4d", "5e6f", "7a8b", "9c0d", "1e2f3a4b5c6d"])
    local_values = [("MS_CLIENT_ID", client_id)]

    failures: list[str] = []

    def expect(condition: bool, description: str) -> None:
        if not condition:
            failures.append(description)

    must_flag = [
        ("a bare JWT", "token: %s" % jwt, "JSON Web Token"),
        ("a Bearer header", "Authorization: Bearer %s" % opaque, "Bearer value"),
        ("a lower-case bearer header", "authorization: bearer %s" % opaque, "Bearer value"),
        ("a JSON refresh token", '{"refresh_token": "%s"}' % opaque, "refresh_token with a real value"),
        ("a JSON access token", '{"access_token":"%s"}' % opaque, "access_token with a real value"),
        ("a form-encoded token", "grant_type=x&refresh_token=%s&scope=y" % opaque, "refresh_token with a real value"),
        ("an email address", "contact: %s" % address, "email address"),
        ("an email address inside a URL", "users('%s')/todo" % address.replace("@", "%40"), "email address"),
        ("the client ID", "MS_CLIENT_ID = %s" % client_id, "value of MS_CLIENT_ID"),
        ("the client ID in upper case", "id=%s" % client_id.upper(), "value of MS_CLIENT_ID"),
    ]
    for description, text, rule in must_flag:
        findings = scan_text("sample", "first line\n" + text, local_values)
        expect(any(rule in finding.rule for finding in findings), "%s is not flagged" % description)
        expect(all(finding.line == 2 for finding in findings), "%s: wrong line number" % description)
        for secret in (jwt, opaque, address, client_id):
            expect(all(secret not in finding.excerpt for finding in findings), "%s: value not redacted" % description)

    must_pass = [
        "Bearer tokens only go to graph.microsoft.com",
        'request.setValue("Bearer \\(accessToken)", forHTTPHeaderField: "Authorization")',
        '{"token_type": "Bearer", "refresh_token": "fake-refresh-token", "access_token": "fake-access-token-1"}',
        'refresh_token = response["refresh_token"]',
        "access_token = token_response.access_token_for_the_graph_resource",
        "body = \"refresh_token=\\(refreshToken)&client_id=\\(clientID)\"",
        "Microsoft account     name@example.com",
        "https://graph.microsoft.com/v1.0/$metadata#users('name%40example.com')/todo/lists",
        "https://registry.npmjs.org/%40types%2Fnode",
        "Signed-off-by: Someone <noreply@github.com>",
        "12345+someone@users.noreply.github.com",
        "git clone git@github.com:someone/project.git",
        '"filename" : "MenuBarIcon@2x.png"',
        "@MainActor @Observable final class TodayStore",
        "MS_CLIENT_ID = 00000000-0000-0000-0000-000000000000",
    ]
    for text in must_pass:
        findings = scan_text("sample", text, local_values)
        expect(not findings, "false alarm (%s) on: %s" % (", ".join(f.rule for f in findings), text))

    expect(decode(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR") is None, "a binary file is not recognized")
    expect(decode("plain".encode("utf-16")) == "plain", "a UTF-16 file is not decoded")

    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        (root / "Config").mkdir()
        example = "// template\nMS_CLIENT_ID = 00000000-0000-0000-0000-000000000000\nDEVELOPMENT_TEAM = XXXXXXXXXX\n"

        values, note = load_local_values(root)
        expect(values == [] and note is not None, "a missing Local.xcconfig is not reported")

        (root / EXAMPLE_CONFIG).write_text(example, encoding="utf-8")
        (root / LOCAL_CONFIG).write_text(example, encoding="utf-8")
        values, note = load_local_values(root)
        expect(values == [] and note is not None, "placeholder values are searched for")

        filled = "MS_CLIENT_ID = %s // mine\nDEVELOPMENT_TEAM = XXXXXXXXXX\nSHORT = YES\n" % client_id
        (root / LOCAL_CONFIG).write_text(filled, encoding="utf-8")
        values, note = load_local_values(root)
        expect(values == local_values and note is None, "Local.xcconfig is not parsed correctly")

    if failures:
        print("check_repo: self-test FAILED:")
        for failure in failures:
            print("  " + failure)
        return 1
    print("check_repo: self-test passed.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Scan the repository for secrets and personal data (design.md §4.8).",
        epilog="Without an option: scan every file git would commit (tracked, or new and not ignored).",
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--staged", action="store_true", help="scan the staged version of the staged files")
    group.add_argument("--history", action="store_true", help="scan every past file version and commit message")
    group.add_argument("--self-test", action="store_true", help="check the rules on samples built at run time")
    options = parser.parse_args()

    if options.self_test:
        return self_test()
    try:
        return run_scan("staged" if options.staged else "history" if options.history else "worktree")
    except CheckError as error:
        print("check_repo: %s" % error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
