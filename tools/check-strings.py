#!/usr/bin/env python3
"""Checks a plugin's sentences before they are packed.

python3 check-strings.py PLUGIN_DIR"""

import json
import os
import re
import subprocess
import sys

SPEC = re.compile(
    r"%(?:(\d+)\$)?[-+ #0\']*(?:\d+|\*)?(?:\.(?:\d+|\*))?" r"(?:hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfFeEgGcCsSpaA%])"
)


NO_SINGULAR = {"ja", "ko", "zh"}


def base(lang):
    return lang.replace("_", "-").split("-")[0].lower()


def table(path):
    out = subprocess.run(["plutil", "-convert", "json", "-o", "-", path], capture_output=True, text=True)
    if out.returncode != 0:
        raise ValueError(out.stderr.strip() or out.stdout.strip())
    data = json.loads(out.stdout)
    if not isinstance(data, dict) or not all(isinstance(v, str) for v in data.values()):
        raise ValueError("not a table of strings")
    return data


def values(sentence):
    found, n = [], 0
    for m in SPEC.finditer(sentence):
        if m.group(2) == "%":
            continue
        n += 1
        kind = m.group(2)
        kind = {"i": "d", "D": "d", "U": "u", "O": "o", "S": "s", "C": "c", "F": "f", "E": "e", "G": "g", "X": "x"}.get(
            kind, kind
        )
        found.append((int(m.group(1)) if m.group(1) else n, kind))
    return sorted(found)


def main(argv):
    if len(argv) != 2:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    plugin = argv[1]
    name = os.path.basename(os.path.normpath(plugin))
    languages = sorted(d[:-6] for d in os.listdir(plugin) if d.endswith(".lproj") and len(d) > 6)
    if not languages:
        print(f"{name}: no <language>.lproj folder (it would answer in no " f"language)")
        return 1
    tables, problems = {}, []
    for lang in languages:
        path = os.path.join(plugin, f"{lang}.lproj", "Localizable.strings")
        try:
            tables[lang] = table(path)
        except (OSError, ValueError) as e:
            problems.append(f"{lang}.lproj/Localizable.strings: {e}")
    first = "en" if "en" in tables else next(iter(tables), None)
    ref = tables.get(first, {})
    counted = {k[: -len(".other")] for k in ref if k.endswith(".other")}

    def form(key):
        for f in ("one", "other"):
            stem = key[: -len(f) - 1]
            if key.endswith("." + f) and stem in counted:
                return stem, f
        return None

    def check_values(lang, t, key):
        f = form(key)
        mine = values(t[key])
        if f and f[1] == "one":
            allowed = set(values(ref[f[0] + ".other"]))
            if not set(mine) <= allowed:
                problems.append(f'{lang}.lproj: "{key}" takes values ' f'"{f[0]}.other" doesn\'t')
        elif key in ref and mine != values(ref[key]):
            problems.append(f'{lang}.lproj: "{key}" takes other values ' f"than in {first}.lproj")

    for lang, t in tables.items():
        if lang == first:
            for key in t:
                if form(key) and form(key)[1] == "one":
                    check_values(lang, t, key)
            continue
        for key in sorted(set(ref) - set(t)):
            if key.endswith(".spoken"):
                continue
            f = form(key)
            if f and f[1] == "one" and base(lang) in NO_SINGULAR:
                continue
            problems.append(f'{lang}.lproj: missing "{key}"')
        for key in sorted(set(t) - set(ref)):
            f = form(key)
            if key.endswith(".spoken") or (f and f[1] == "one"):
                continue
            problems.append(f'{lang}.lproj: "{key}" is not in {first}.lproj')
        for key in sorted(t):
            if not key.endswith(".spoken") and (key in ref or form(key)):
                check_values(lang, t, key)
    for lang, t in tables.items():
        for key, sentence in sorted(t.items()):
            used = sorted({p for p, _ in values(sentence)})
            if used != list(range(1, len(used) + 1)):
                problems.append(f'{lang}.lproj: "{key}" skips a value ' f'(uses {", ".join(f"%{p}$" for p in used)})')
    for lang, t in tables.items():
        for key in sorted(k for k in t if k.endswith(".spoken")):
            plain = key[: -len(".spoken")]
            if plain not in t:
                problems.append(f'{lang}.lproj: "{key}" without "{plain}"')
            elif values(t[plain]) != values(t[key]):
                problems.append(f'{lang}.lproj: "{key}" takes other values ' f'than "{plain}"')
    for p in problems:
        print(f"{name}: {p}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
