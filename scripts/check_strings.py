#!/usr/bin/env python3
"""Translation check for the app's string catalog (PLAN.md §4.8).

Usage:
    python3 scripts/check_strings.py              check TodoMenuBar/Localizable.xcstrings
    python3 scripts/check_strings.py FILE         check another string catalog
    python3 scripts/check_strings.py --self-test  check the rules on samples built at run time

It fails when a string of the catalog:
    - has no French translation, or an empty one;
    - has a French translation that is not in the state "translated": Xcode
      writes "new" for a string nobody translated yet and "needs_review" when
      the English changed after the translation. Plural variants are checked
      one by one;
    - is stale: the code no longer uses it. Xcode, and `make build`, mark it so
      when they sync the catalog with the code; delete it from the catalog;
    - has French placeholders (%@, %lld…) that differ from the English ones.
      A placeholder of the wrong type shows garbage or crashes the app.

Strings marked "Don't Translate" in Xcode ("shouldTranslate": false) need no
translation.

A string that is in the code but missing from the catalog is not seen here:
`make build` adds it to the catalog first, as Xcode does (PLAN.md P6).

Exit status: 0 nothing found, 1 something found, 2 the check could not run.

Python 3.9, standard library only.
"""

from __future__ import annotations  # lets Python 3.9 accept the "list[str]" style of type hints

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path
from typing import Iterator

ROOT = Path(__file__).resolve().parent.parent

CATALOG = ROOT / "TodoMenuBar" / "Localizable.xcstrings"

# The language the keys are written in (PLAN.md decision 18).
SOURCE_LANGUAGE = "en"

# Every string needs a translation into each of these. A new language of the
# UI (PLAN.md §9) is one more entry here and one more column in the catalog.
REQUIRED_LANGUAGES = ("fr",)


# --- Placeholders ------------------------------------------------------------

# A printf-style placeholder as Foundation reads it: an optional position
# ("1$"), flags, width, precision, a length ("ll" in "%lld") and the type.
# "%%" is a literal percent sign, not a placeholder.
PLACEHOLDER_RE = re.compile(
    r"%(?:%|(?:\d+\$)?[-+ #0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfFeEgGaAcCsSp]))"
)

# A reference to a substitution ("%#@count@"), the form Xcode writes in a
# string that holds two plurals. Its type is given in the substitution itself.
SUBSTITUTION_RE = re.compile(r"%(?:\d+\$)?#@[A-Za-z0-9_]+@")


def placeholders(text: str) -> Counter[str]:
    """The placeholders of a text by type, without their position or width.

    "%2$@ et %1$lld" and "%lld and %@" have the same placeholders: a translation
    may change their order, not their types.
    """
    text = SUBSTITUTION_RE.sub("", text)
    found: Counter[str] = Counter()
    for match in PLACEHOLDER_RE.finditer(text):
        if match.group(0) != "%%":
            found[(match.group(1) or "") + match.group(2)] += 1
    return found


def describe(counter: Counter[str]) -> str:
    return ", ".join("%" + kind for kind in sorted(counter.elements()))


# --- Rules -------------------------------------------------------------------


def string_units(node: dict, path: tuple[str, ...] = ()) -> Iterator[tuple[tuple[str, ...], dict]]:
    """Every translated text of one language of one string, with where it is.

    A language holds either one text (`stringUnit`) or variations, such as one
    text per plural category ("one", "many", "other" in French), which can
    themselves vary. A string with two plurals holds `substitutions`.
    """
    unit = node.get("stringUnit")
    if isinstance(unit, dict):
        yield path, unit
    for kind, cases in (node.get("variations") or {}).items():
        for case, child in (cases or {}).items():
            yield from string_units(child or {}, path + ("%s %s" % (kind, case),))
    for name, substitution in (node.get("substitutions") or {}).items():
        yield from string_units(substitution or {}, path + ("substitution %s" % name,))


def check_catalog(catalog: dict) -> list[str]:
    """The problems found in a parsed catalog, one line each."""
    problems: list[str] = []

    source_language = catalog.get("sourceLanguage")
    if source_language != SOURCE_LANGUAGE:
        problems.append("the source language is %r, not %r" % (source_language, SOURCE_LANGUAGE))

    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return problems + ['no "strings" object']

    for key in sorted(strings):
        entry = strings[key] or {}
        name = json.dumps(key, ensure_ascii=False)

        if entry.get("extractionState") == "stale":
            problems.append("%s: stale, the code no longer uses it: delete it from the catalog" % name)
            continue
        if entry.get("shouldTranslate") is False:
            continue

        localizations = entry.get("localizations") or {}

        # The English text is the key, unless the catalog gives it: a string
        # entered by hand in Xcode can have a key such as "remainingCount".
        source_units = list(string_units(localizations.get(SOURCE_LANGUAGE) or {}))
        source_text = source_units[0][1].get("value", key) if len(source_units) == 1 else key
        expected = placeholders(source_text)

        for language in REQUIRED_LANGUAGES:
            localization = localizations.get(language)
            units = list(string_units(localization or {}))
            if not units:
                problems.append("%s: no translation into %s" % (name, language))
                continue
            # With substitutions, the types live outside the texts: not compared.
            compare = "substitutions" not in localization
            for path, unit in units:
                where = "%s (%s%s)" % (name, language, "".join(", " + part for part in path))
                state = unit.get("state")
                value = unit.get("value") or ""
                if state != "translated":
                    problems.append("%s: state %r, not \"translated\"" % (where, state))
                elif not value.strip():
                    problems.append("%s: empty translation" % where)
                elif compare:
                    found = placeholders(value)
                    extra = found - expected
                    # A plural variant may leave its number out ("one task"):
                    # only a text without variations must keep every placeholder.
                    missing = expected - found if not path else Counter()
                    if extra:
                        problems.append("%s: placeholder %s not in the English" % (where, describe(extra)))
                    if missing:
                        problems.append("%s: placeholder %s of the English is missing" % (where, describe(missing)))

    return problems


def run_check(path: Path) -> int:
    try:
        catalog = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        print("check_strings: cannot read %s: %s" % (path, error), file=sys.stderr)
        return 2
    if not isinstance(catalog, dict):
        print("check_strings: %s is not a string catalog" % path, file=sys.stderr)
        return 2

    problems = check_catalog(catalog)
    try:
        shown = path.resolve().relative_to(ROOT)
    except ValueError:
        shown = path
    count = len(catalog.get("strings") or {})
    if not problems:
        print("check_strings: %s, %d strings, nothing found." % (shown, count))
        return 0
    print("check_strings: %s, %d strings, %d problem(s) found:" % (shown, count, len(problems)))
    for problem in problems:
        print("  " + problem)
    print("Fix them in Xcode's catalog editor, or in the file itself (it is JSON).")
    return 1


# --- Self-test ---------------------------------------------------------------


def self_test() -> int:
    def unit(value: str, state: str = "translated") -> dict:
        return {"stringUnit": {"state": state, "value": value}}

    def plural(one: dict, other: dict) -> dict:
        return {"variations": {"plural": {"one": one, "many": other, "other": other}}}

    def catalog(key: str, entry: dict) -> dict:
        return {"sourceLanguage": "en", "strings": {key: entry}, "version": "1.0"}

    must_pass = [
        ("a translated string", "Refresh", {"localizations": {"fr": unit("Actualiser")}}),
        ("a translated plural", "%lld remaining", {
            "extractionState": "manual",
            "localizations": {"fr": plural(unit("%lld restante"), unit("%lld restantes"))},
        }),
        ("a plural variant without its number", "%lld tasks", {
            "localizations": {"fr": plural(unit("Une tâche"), unit("%lld tâches"))},
        }),
        ("placeholders in another order", "%1$@ in %2$@", {"localizations": {"fr": unit("%2$@ : %1$@")}}),
        ("a literal percent sign", "100%% done", {"localizations": {"fr": unit("Fait à 100 %%")}}),
        ("a string marked \"Don't Translate\"", "⌃⌥T", {"shouldTranslate": False}),
        ("a key that is not the English text", "remainingCount", {
            "extractionState": "manual",
            "localizations": {"en": unit("%lld remaining"), "fr": unit("%lld restantes")},
        }),
    ]
    must_flag = [
        ("no French", "Refresh", {}),
        ("an empty French object", "Refresh", {"localizations": {"fr": {}}}),
        ("the state new", "Refresh", {"localizations": {"fr": unit("", "new")}}),
        ("the state needs_review", "Refresh", {"localizations": {"fr": unit("Actualiser", "needs_review")}}),
        ("an empty translation", "Refresh", {"localizations": {"fr": unit("  ")}}),
        ("a stale string", "Refresh", {"extractionState": "stale", "localizations": {"fr": unit("Actualiser")}}),
        ("an untranslated plural variant", "%lld remaining", {
            "localizations": {"fr": plural(unit("%lld restante"), unit("%lld remaining", "new"))},
        }),
        ("a placeholder of another type", "Quit %@", {"localizations": {"fr": unit("Quitter %lld")}}),
        ("a missing placeholder", "Quit %@", {"localizations": {"fr": unit("Quitter")}}),
        ("an extra placeholder in a plural", "%lld remaining", {
            "localizations": {"fr": plural(unit("%lld restante"), unit("%lld restantes %@"))},
        }),
        ("a wrong placeholder for a key that is not the English text", "remainingCount", {
            "localizations": {"en": unit("%lld remaining"), "fr": unit("%@ restantes")},
        }),
    ]

    failures: list[str] = []
    for description, key, entry in must_pass:
        problems = check_catalog(catalog(key, entry))
        if problems:
            failures.append("false alarm on %s: %s" % (description, "; ".join(problems)))
    for description, key, entry in must_flag:
        if not check_catalog(catalog(key, entry)):
            failures.append("%s is not flagged" % description)
    if not check_catalog({"sourceLanguage": "fr", "strings": {}}):
        failures.append("a catalog whose source language is not English is not flagged")

    if failures:
        print("check_strings: self-test FAILED:")
        for failure in failures:
            print("  " + failure)
        return 1
    print("check_strings: self-test passed.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Fail when a string of the catalog has no French translation, is stale, "
        "or has French placeholders that differ from the English ones."
    )
    parser.add_argument("catalog", nargs="?", type=Path, default=CATALOG, help="the .xcstrings file to check")
    parser.add_argument("--self-test", action="store_true", help="check the rules on samples built at run time")
    arguments = parser.parse_args()
    if arguments.self_test:
        return self_test()
    return run_check(arguments.catalog)


if __name__ == "__main__":
    sys.exit(main())
