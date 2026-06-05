#!/usr/bin/env python3
"""
build_dict.py — Build a PocketSphinx pronunciation dictionary from a corpus.

Reads a text corpus (one sentence per line) and the CMU Pronouncing
Dictionary, then outputs a PocketSphinx-compatible .dict file containing
only the words that appear in the corpus.

Usage:
    python3 build_dict.py corpus.txt /path/to/cmudict-en-us.dict > assistant.dict

It also prints statistics and lists missing words to stderr so you can
add custom pronunciations for proper nouns or unusual words.
"""

import re
import sys
from collections import Counter


def load_cmudict(path):
    """
    Load CMU dict into a dict of { word: [pronunciation1, pronunciation2, ...] }.
    Handles alternate pronunciations like: word(2) P H O N E M E S
    """
    entries = {}
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith(";;;"):
                continue
            parts = line.split(None, 1)
            if len(parts) < 2:
                continue
            word_raw, phonemes = parts
            # Normalize: the base word (strip (2), (3) suffixes)
            base = re.sub(r"\(\d+\)$", "", word_raw).lower()
            if base not in entries:
                entries[base] = []
            entries[base].append((word_raw.upper(), phonemes))
    return entries


def extract_words(corpus_path):
    """Extract all unique words from the corpus, with frequency counts."""
    counter = Counter()
    with open(corpus_path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            # Normalize same way as corpus generator
            line = line.lower()
            line = re.sub(r"['\.\,\?\!\-]", " ", line)
            words = line.split()
            counter.update(words)
    return counter


def build_dict(corpus_path, cmudict_path, custom_prons=None):
    """
    Build the dict entries and report statistics.

    Returns:
        dict_lines: list of "WORD  PHONEMES" strings
        missing: list of words not found in cmudict
        stats: dict of statistics
    """
    if custom_prons is None:
        custom_prons = {}

    cmudict = load_cmudict(cmudict_path)
    word_freq = extract_words(corpus_path)

    dict_lines = []
    missing = []
    found_count = 0
    custom_count = 0

    # Sort by frequency (most common first) for readability
    for word, freq in word_freq.most_common():
        if not word or not word.isalpha() and not " " in word:
            # Skip non-alpha tokens (numbers as digits, etc.)
            # But keep them in missing for tracking
            if word and word not in cmudict:
                missing.append((word, freq))
            continue

        if word in custom_prons:
            # Custom pronunciation provided
            w_upper = word.upper()
            dict_lines.append(f"{word} {custom_prons[word]}")
            custom_count += 1
        elif word in cmudict:
            # Found in CMU dict — include all pronunciations
            for entry_word, phonemes in cmudict[word]:
                dict_lines.append(f"{entry_word.lower()} {phonemes}")
            found_count += 1
        else:
            missing.append((word, freq))

    stats = {
        "total_unique_words": len(word_freq),
        "found_in_cmudict": found_count,
        "custom_pronunciations": custom_count,
        "missing": len(missing),
        "dict_entries": len(dict_lines),
    }

    return dict_lines, missing, stats


# ---------------------------------------------------------------------------
# Custom pronunciations for common assistant words not in CMU dict.
# Add yours here as needed.
# ---------------------------------------------------------------------------
CUSTOM_PRONUNCIATIONS = {
    "siri":       "S IH R IY",
    "facetime":   "F EY S T AY M",
    "wifi":       "W AY F AY",
    "bluetooth":  "B L UW T UW TH",
    "iphone":     "AY F OW N",
    "ipad":       "AY P AE D",
    "ipod":       "AY P AA D",
    "youtube":    "Y UW T UW B",
    "facebook":   "F EY S B UH K",
    "imessage":   "AY M EH S IH JH",
    "emoji":      "IH M OW JH IY",
    "selfie":     "S EH L F IY",
    "podcast":    "P AA D K AE S T",
    "playlist":   "P L EY L IH S T",
    "screenshot": "S K R IY N SH AA T",
    "hotspot":    "HH AA T S P AA T",
    "reboot":     "R IY B UW T",
    "untoggle":   "AH N T AA G AH L",
    "unpause":    "AH N P AO Z",
    "unmute":     "AH N M Y UW T",
    "snooze":     "S N UW Z",
    "uber":       "UW B ER",
    "google":     "G UW G AH L",
    "whatsapp":   "W AH T S AE P",
    "spotify":    "S P AA T IH F AY",
    "instagram":  "IH N S T AH G R AE M",
    "cydia":      "S IH D IY AH",
    "winterboard": "W IH N T ER B AO R D",
    "ifile":      "AY F AY L",
    "podcasts":   "P AA D K AE S T S",
    "mallorca":   "M AH Y AO R K AH",
    # Contractions with apostrophes stripped by the normalizer
    "dont":       "D OW N T",
    "youre":      "Y UH R",
    "whats":      "W AH T S",
    "todays":     "T AH D EY Z",
    "im":         "AY M",
    "lets":       "L EH T S",
    "thats":      "DH AE T S",
    "its":        "IH T S",
    "hes":        "HH IY Z",
    "shes":       "SH IY Z",
    "whos":       "HH UW Z",
    "theyre":     "DH EH R",
    "weve":       "W IY V",
    "ive":        "AY V",
    "isnt":       "IH Z AH N T",
    "cant":       "K AE N T",
    "wont":       "W OW N T",
    "didnt":      "D IH D AH N T",
    "doesnt":     "D AH Z AH N T",
}


def main():
    if len(sys.argv) < 3:
        print("Usage: python3 build_dict.py <corpus.txt> <cmudict-en-us.dict> [output.dict]",
              file=sys.stderr)
        print("\nOutputs PocketSphinx dict to stdout (or output.dict if specified).",
              file=sys.stderr)
        sys.exit(1)

    corpus_path = sys.argv[1]
    cmudict_path = sys.argv[2]
    output_path = sys.argv[3] if len(sys.argv) > 3 else None

    dict_lines, missing, stats = build_dict(
        corpus_path, cmudict_path, CUSTOM_PRONUNCIATIONS
    )

    # Output dict
    output = "\n".join(dict_lines) + "\n"
    if output_path:
        with open(output_path, "w", encoding="utf-8") as f:
            f.write(output)
        print(f"Dict written to: {output_path}", file=sys.stderr)
    else:
        sys.stdout.write(output)

    # Report statistics
    print(f"\n{'='*60}", file=sys.stderr)
    print(f"Dictionary Build Report", file=sys.stderr)
    print(f"{'='*60}", file=sys.stderr)
    print(f"Total unique words in corpus: {stats['total_unique_words']}", file=sys.stderr)
    print(f"Found in CMU dict:            {stats['found_in_cmudict']}", file=sys.stderr)
    print(f"Custom pronunciations:        {stats['custom_pronunciations']}", file=sys.stderr)
    print(f"Missing (no pronunciation):   {stats['missing']}", file=sys.stderr)
    print(f"Total dict entries:           {stats['dict_entries']}", file=sys.stderr)
    print(f"{'='*60}", file=sys.stderr)

    if missing:
        print(f"\n⚠️  Missing words (need custom pronunciations):", file=sys.stderr)
        for word, freq in sorted(missing, key=lambda x: -x[1]):
            print(f"  {word:20s}  (appears {freq}x)", file=sys.stderr)
        print(f"\nAdd pronunciations for these in the CUSTOM_PRONUNCIATIONS",
              file=sys.stderr)
        print(f"dict in this script, or they won't be recognized.", file=sys.stderr)


if __name__ == "__main__":
    main()
