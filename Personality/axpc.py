#!/usr/bin/env python3
"""Compile a personality text file (Personality/<language>.txt) into the
binary the daemon maps (<language>.axp).

    python3 axpc.py en.txt en.axp        compile
    python3 axpc.py --check en.txt       check only
    python3 axpc.py --phrasings en.txt   every trigger and filler phrasing as
                                         written, a tab, and as stored
    python3 axpc.py --normalize          each line of stdin, a tab, and
                                         normalized
    python3 axpc.py --topics en.txt      the topic names, one per line

The binary (little-endian, every section 4-byte aligned):

    header   "AXPL", u16 version, u16 header size, then u32 pairs
             (count, offset) for topics, exact triggers, patterns, fillers,
             levels and lines, the language's string offset, and the string
             pool's offset and size
    topic    u32 name, u16 flags, u16 level count, u32 first level
    level    u32 first line, u32 line count
    line     u32 shown text, u32 spoken text, u32 flags
    exact    u32 FNV-1a hash, u32 trigger, u32 topic (sorted by hash)
    pattern  u32 trigger, u32 topic, u32 literal words (most literal first)
    filler   u32 words (most words first)
    strings  NUL-terminated UTF-8, offset 0 is the empty string

Triggers and fillers are stored normalized (see normalize).
"""

import os
import struct
import sys
import unicodedata

VERSION = 1
HEADER = struct.Struct("<4sHH" + "I" * 15)

TOPIC_DISMISS = 1
TOPIC_LISTEN = 2
TOPIC_RANDOM = 4
TOPIC_CORE = 8
TOPIC_FLAGS = {"dismiss": TOPIC_DISMISS, "listen": TOPIC_LISTEN, "random": TOPIC_RANDOM}

LINE_NEEDS_NAME = 1
PLACEHOLDERS = {"name", "time", "day", "device", "year"}


class CompileError(Exception):
    pass


def unspaced(ch):
    c = ord(ch)
    return (
        0x3400 <= c <= 0x4DBF
        or 0x4E00 <= c <= 0x9FFF
        or 0xF900 <= c <= 0xFAFF
        or 0x3040 <= c <= 0x30FF
        or 0xFF66 <= c <= 0xFF9F
    )


def normalize(text):
    out = []
    for whole in unicodedata.normalize("NFC", text.lower()):
        if unspaced(whole):
            out.append(" " + whole + " ")
            continue
        for ch in unicodedata.normalize("NFD", whole):
            if unicodedata.combining(ch) or ch in "'’‘":
                continue
            out.append(ch if ch.isalnum() else " ")
    return unicodedata.normalize("NFC", " ".join("".join(out).split()))


def fnv1a(data):
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


def split_top(text, sep, where):
    parts, depth, cur = [], 0, []
    for ch in text:
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth -= 1
            if depth < 0:
                raise CompileError(f'{where}: unbalanced "{ch}"')
        if ch == sep and depth == 0:
            parts.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    if depth != 0:
        raise CompileError(f"{where}: unbalanced brackets")
    parts.append("".join(cur))
    return parts


def expand(text, where):
    results = [""]
    i = 0
    while i < len(text):
        ch = text[i]
        if ch in "([":
            close = ")" if ch == "(" else "]"
            depth, j = 0, i
            while j < len(text):
                if text[j] in "([":
                    depth += 1
                elif text[j] in ")]":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            if j >= len(text) or text[j] != close:
                raise CompileError(f'{where}: "{ch}" is not closed with "{close}"')
            choices = []
            for alt in split_top(text[i + 1 : j], "|", where):
                choices.extend(expand(alt, where))
            if ch == "[":
                choices.append("")
            results = [r + " " + c + " " for r in results for c in choices]
            i = j + 1
        else:
            results = [r + ch for r in results]
            i += 1
    return results


def pattern_words(trigger):
    words = []
    for piece in trigger.replace("*", " * ").split():
        if piece == "*":
            if not words or words[-1] != "*":
                words.append("*")
        else:
            words.extend(normalize(piece).split())
    return words


def check_placeholders(text, where):
    flags, i = 0, 0
    while True:
        i = text.find("{", i)
        if i < 0:
            return flags
        j = text.find("}", i)
        if j < 0:
            raise CompileError(f'{where}: "{{" without "}}"')
        name = text[i + 1 : j]
        if name not in PLACEHOLDERS:
            raise CompileError(
                f'{where}: unknown placeholder {{{name}}} ' f'(known: {", ".join(sorted(PLACEHOLDERS))})'
            )
        if name == "name":
            flags |= LINE_NEEDS_NAME
        i = j + 1


def parse(path):
    language, fillers, topics, written = None, [], [], []
    topic = None
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    for number, raw in enumerate(lines, 1):
        where = f"{path}:{number}"
        line = raw.strip()
        if not line or line.startswith(";"):
            continue
        if line.startswith("@"):
            key, _, value = line[1:].partition(" ")
            value = value.strip()
            if key == "language":
                language = value
            elif key == "filler":
                for alt in split_top(value, "|", where):
                    for phrase in expand(alt, where):
                        words = normalize(phrase)
                        if words:
                            fillers.append(words)
                            written.append((phrase, words))
            else:
                raise CompileError(f"{where}: unknown setting @{key}")
            continue
        if line.startswith("#"):
            fields = line[1:].split()
            if not fields:
                raise CompileError(f"{where}: a topic needs a name")
            flags = 0
            for flag in fields[1:]:
                if not flag.startswith("!") or flag[1:] not in TOPIC_FLAGS:
                    raise CompileError(f'{where}: unknown topic flag "{flag}" ' f"(known: !dismiss, !listen, !random)")
                flags |= TOPIC_FLAGS[flag[1:]]
            if any(t["name"] == fields[0] for t in topics):
                raise CompileError(f'{where}: topic "{fields[0]}" is defined twice')
            if fields[0].startswith("core."):
                flags |= TOPIC_CORE
            topic = {"name": fields[0], "flags": flags, "triggers": [], "levels": [[]], "where": where}
            topics.append(topic)
            continue
        if topic is None:
            raise CompileError(f"{where}: text before the first # topic")
        if line.startswith(">"):
            for alt in split_top(line[1:], "|", where):
                phrasings = [(p, pattern_words(p)) for p in expand(alt, where)]
                phrasings = [(p, w) for p, w in phrasings if w]
                if not phrasings:
                    raise CompileError(f"{where}: empty trigger")
                for phrase, words in phrasings:
                    if words == ["*"]:
                        raise CompileError(f'{where}: a trigger of only "*" ' f"would take everything")
                    topic["triggers"].append((words, where))
                    written.append((phrase.replace("*", " "), " ".join(w for w in words if w != "*")))
            continue
        if line.startswith("+"):
            if line[1:].strip() != "again":
                raise CompileError(f'{where}: expected "+ again"')
            if not topic["levels"][-1]:
                raise CompileError(f'{where}: "+ again" with no lines before it')
            topic["levels"].append([])
            continue
        shown, sep, spoken = line.partition("||")
        shown, spoken = shown.strip(), spoken.strip()
        if not shown or (sep and not spoken):
            raise CompileError(f"{where}: empty answer")
        flags = check_placeholders(shown, where) | check_placeholders(spoken, where)
        topic["levels"][-1].append((shown, spoken or shown, flags))
    if not language:
        raise CompileError(f'{path}: missing "@language"')
    stem = os.path.splitext(os.path.basename(path))[0]
    if language.replace("_", "-").lower() != stem.replace("_", "-").lower():
        raise CompileError(
            f'{path}: "@language {language}" in a file named '
            f"{os.path.basename(path)} (the daemon picks the "
            f"file by its name)"
        )
    for t in topics:
        if t["flags"] & TOPIC_CORE and t["triggers"] and len(t["levels"]) == 1 and not t["levels"][0]:
            continue
        if not t["levels"][-1]:
            raise CompileError(
                f'{t["where"]}: topic "{t["name"]}" '
                f'has no answers' + (' after "+ again"' if len(t["levels"]) > 1 else "")
            )
    return language, fillers, topics, written


def build(language, fillers, topics):
    pool, offsets = bytearray(b"\0"), {"": 0}

    def string(s):
        if s not in offsets:
            offsets[s] = len(pool)
            pool.extend(s.encode("utf-8") + b"\0")
        return offsets[s]

    topics = sorted(topics, key=lambda t: t["name"].encode("utf-8"))
    topic_rows, level_rows, line_rows = [], [], []
    exact, patterns, seen = [], [], {}
    for index, t in enumerate(topics):
        topic_rows.append((string(t["name"]), t["flags"], len(t["levels"]), len(level_rows)))
        for level in t["levels"]:
            level_rows.append((len(line_rows), len(level)))
            for shown, spoken, flags in level:
                line_rows.append((string(shown), string(spoken), flags))
        space = t["name"].startswith("core.")
        for order, (words, where) in enumerate(t["triggers"]):
            key = " ".join(words)
            if (key, space) in seen:
                if seen[(key, space)][0] != index:
                    raise CompileError(
                        f'{where}: "{key}" is already a trigger '
                        f'of "{topics[seen[(key, space)][0]]["name"]}" '
                        f'({seen[(key, space)][1]})'
                    )
                continue
            seen[(key, space)] = (index, where)
            if "*" in words:
                literal = sum(1 for w in words if w != "*")
                patterns.append((literal, len(patterns), string(key), index))
            else:
                exact.append((fnv1a(key.encode("utf-8")), key.encode("utf-8"), string(key), index))
    exact.sort(key=lambda e: (e[0], e[1]))
    patterns.sort(key=lambda p: (-p[0], p[1]))
    fillers = sorted(set(fillers), key=lambda f: (-len(f.split()), f))
    filler_rows = [string(f) for f in fillers]
    language_off = string(language)

    sections = [
        b"".join(struct.pack("<IHHI", *r) for r in topic_rows),
        b"".join(struct.pack("<III", h, s, t) for h, _, s, t in exact),
        b"".join(struct.pack("<III", s, t, lit) for lit, _, s, t in patterns),
        b"".join(struct.pack("<I", s) for s in filler_rows),
        b"".join(struct.pack("<II", *r) for r in level_rows),
        b"".join(struct.pack("<III", *r) for r in line_rows),
    ]
    counts = [len(topic_rows), len(exact), len(patterns), len(filler_rows), len(level_rows), len(line_rows)]
    body, offs = bytearray(), []
    at = HEADER.size
    for data in sections:
        offs.append(at)
        body.extend(data)
        at += len(data)
    while len(pool) % 4:
        pool.append(0)
    strings_off = at
    fields = []
    for count, off in zip(counts, offs):
        fields += [count, off]
    header = HEADER.pack(b"AXPL", VERSION, HEADER.size, *fields, language_off, strings_off, len(pool))
    return bytes(header + body + pool), {
        "topics": len(topic_rows),
        "answers": len(line_rows),
        "exact": len(exact),
        "patterns": len(patterns),
    }


def main(argv):
    mode = argv[1] if argv[1:2] and argv[1].startswith("--") else None
    args = argv[2:] if mode else argv[1:]
    wanted = {None: 2, "--check": 1, "--phrasings": 1, "--normalize": 0, "--topics": 1}
    if wanted.get(mode, -1) != len(args):
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    if mode == "--normalize":
        for line in sys.stdin.read().splitlines():
            print(f"{line}\t{normalize(line)}")
        return 0
    try:
        language, fillers, topics, written = parse(args[0])
        if mode == "--topics":
            for t in topics:
                print(t["name"])
            return 0
        if mode == "--phrasings":
            for phrase, stored in written:
                print(f'{" ".join(phrase.split())}\t{stored}')
            return 0
        data, stats = build(language, fillers, topics)
    except (CompileError, OSError, UnicodeDecodeError) as e:
        sys.stderr.write(f"axpc: {e}\n")
        return 1
    if mode != "--check":
        with open(args[1], "wb") as f:
            f.write(data)
    print(
        f'{args[0]}: {stats["topics"]} topics, {stats["answers"]} answers, '
        f'{stats["exact"]} phrasings, {stats["patterns"]} patterns, '
        f'{len(data)} bytes'
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
