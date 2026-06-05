#!/usr/bin/env python3
"""
build_lm.py - Build a small ARPA trigram language model from a corpus.

This is intentionally lightweight so AssistantX model generation does not
depend on KenLM being installed on every machine. It writes a valid ARPA
model for PocketSphinx using maximum-likelihood n-gram probabilities and
zero backoff weights. For larger production corpora, KenLM's `lmplz` can
still produce a better-smoothed model, but this is enough for the compact
assistant command corpus generated here.

Usage:
    python3 build_lm.py corpus.txt assistant.lm
"""

import math
import re
import sys
from collections import Counter


def normalize(line):
    line = line.lower().strip()
    line = re.sub(r"['\.\,\?\!\-]", " ", line)
    line = " ".join(line.split())
    return line


def read_sentences(path):
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = normalize(line)
            if line and not line.startswith("#"):
                yield line.split()


def log10_prob(numerator, denominator):
    if numerator <= 0 or denominator <= 0:
        return -99.0
    return math.log10(numerator / denominator)


def fmt_prob(value):
    if value == 0:
        return "0"
    return f"{value:.7f}".rstrip("0").rstrip(".")


def build_counts(sentences):
    unigrams = Counter({"<unk>": 1})
    bigrams = Counter()
    trigrams = Counter()

    for words in sentences:
        tokens = ["<s>"] + words + ["</s>"]
        unigrams.update(tokens)
        bigrams.update(zip(tokens, tokens[1:]))
        trigrams.update(zip(tokens, tokens[1:], tokens[2:]))

    return unigrams, bigrams, trigrams


def write_arpa(path, unigrams, bigrams, trigrams):
    total_unigrams = sum(unigrams.values())

    with open(path, "w", encoding="utf-8") as f:
        f.write("\\data\\\n")
        f.write(f"ngram 1={len(unigrams)}\n")
        f.write(f"ngram 2={len(bigrams)}\n")
        f.write(f"ngram 3={len(trigrams)}\n\n")

        f.write("\\1-grams:\n")
        for word in sorted(unigrams):
            if word == "<s>":
                prob = 0.0
            else:
                prob = log10_prob(unigrams[word], total_unigrams)
            f.write(f"{fmt_prob(prob)}\t{word}\t0\n")

        f.write("\n\\2-grams:\n")
        for w1, w2 in sorted(bigrams):
            prob = log10_prob(bigrams[(w1, w2)], unigrams[w1])
            f.write(f"{fmt_prob(prob)}\t{w1} {w2}\t0\n")

        f.write("\n\\3-grams:\n")
        for w1, w2, w3 in sorted(trigrams):
            prob = log10_prob(trigrams[(w1, w2, w3)], bigrams[(w1, w2)])
            f.write(f"{fmt_prob(prob)}\t{w1} {w2} {w3}\n")

        f.write("\n\\end\\\n")


def main():
    if len(sys.argv) != 3:
        print("Usage: python3 build_lm.py <corpus.txt> <assistant.lm>",
              file=sys.stderr)
        sys.exit(1)

    sentences = list(read_sentences(sys.argv[1]))
    unigrams, bigrams, trigrams = build_counts(sentences)
    write_arpa(sys.argv[2], unigrams, bigrams, trigrams)

    print(f"Sentences: {len(sentences)}", file=sys.stderr)
    print(f"Unigrams:  {len(unigrams)}", file=sys.stderr)
    print(f"Bigrams:   {len(bigrams)}", file=sys.stderr)
    print(f"Trigrams:  {len(trigrams)}", file=sys.stderr)
    print(f"LM written to: {sys.argv[2]}", file=sys.stderr)


if __name__ == "__main__":
    main()
