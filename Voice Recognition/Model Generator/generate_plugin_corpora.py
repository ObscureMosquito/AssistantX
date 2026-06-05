#!/usr/bin/env python3
"""
generate_plugin_corpora.py — write each built-in plugin's vocab.corpus.

Each plugin owns its language: a vocab.corpus of example phrasings lives in
the plugin's source dir. build-plugins.sh turns each into a vocab.dict
(pronunciations) and bundles both inside the .asxplugin; the on-device
AXModelComposer builds the recognizer model from the enabled plugins' fragments.

This script regenerates the built-in plugins' corpora. Third-party developers
just hand-write their own vocab.corpus — no generator needed.

Usage:
    python3 generate_plugin_corpora.py
"""

import os

PLUGINS_DIR = os.path.normpath(
    os.path.join(os.path.dirname(__file__), "..", "..", "Plugins"))

PLACES = [
    "new york", "los angeles", "san francisco", "chicago", "toronto",
    "mexico city", "london", "paris", "madrid", "berlin", "rome",
    "amsterdam", "moscow", "istanbul", "cairo", "tokyo", "beijing",
    "dubai", "mumbai", "bangkok", "singapore", "hong kong", "seoul",
    "sydney", "melbourne", "dublin", "lisbon", "vienna", "zurich",
    "stockholm", "oslo", "helsinki", "prague", "athens", "delhi",
    "shanghai", "taipei", "manila", "jakarta", "washington", "boston",
    "seattle", "miami", "vancouver", "montreal", "barcelona", "munich",
    "milan", "jerusalem", "nairobi",
]

WEEKDAYS = ["monday", "tuesday", "wednesday", "thursday", "friday",
            "saturday", "sunday"]

SMALL_NUMBERS = [
    "one", "two", "three", "four", "five", "six", "seven", "eight",
    "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen",
    "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
]

MED_NUMBERS = SMALL_NUMBERS + [
    "twenty one", "twenty two", "twenty three", "twenty four",
    "twenty five", "thirty", "thirty five", "forty", "forty five",
    "fifty", "fifty five", "sixty",
]

UNITS_S = ["second", "minute", "hour"]
UNITS_P = ["seconds", "minutes", "hours"]


def durations():
    out = []
    for n in MED_NUMBERS:
        for us, up in zip(UNITS_S, UNITS_P):
            out.append(f"{n} {us if n == 'one' else up}")
    for n1 in ["one", "two", "three", "five", "ten", "fifteen", "twenty", "thirty"]:
        for n2 in ["one", "five", "ten", "fifteen", "twenty", "thirty", "forty five"]:
            u1 = "minute" if n1 == "one" else "minutes"
            u2 = "second" if n2 == "one" else "seconds"
            out.append(f"{n1} {u1} and {n2} {u2}")
    for n1 in ["one", "two", "three"]:
        for n2 in ["one", "five", "ten", "fifteen", "twenty", "thirty", "forty five"]:
            u1 = "hour" if n1 == "one" else "hours"
            u2 = "minute" if n2 == "one" else "minutes"
            out.append(f"{n1} {u1} and {n2} {u2}")
    return out


DURATIONS = durations()

def greeting():
    base = ["hello", "hi", "hey", "hey there", "hi there"]
    return base + base * 40


def thanks():
    base = ["thank you", "thanks", "thanks a lot", "thank you very much",
            "you are the best", "youre the best"]
    return base + ["thank you", "thanks"] * 40


def goodbye():
    base = ["goodbye", "bye", "bye bye", "okay bye"]
    return base + ["goodbye", "bye"] * 40


def about():
    return ["what are you", "who are you",
            "tell me about you", "tell me about yourself"] * 10


def time_intent():
    out = []
    clock = ["what time is it", "what is the time", "whats the time",
             "tell me the time", "what hour is it", "what time is it now",
             "do you have the time", "can you tell me the time"]
    for phr in clock:
        out.append(phr)
        for place in PLACES:
            out.append(f"{phr} in {place}")
    out += ["what is the date", "whats the date", "what date is it",
            "what day is it", "what day is it today", "what is todays date",
            "tell me the date"]
    for day in ["today", "tomorrow", "yesterday"]:
        out.append(f"what is the date {day}")
        out.append(f"what day is it {day}")
    for wd in WEEKDAYS:
        out.append(f"what day is {wd}")
        out.append(f"what is the date this {wd}")
        out.append(f"what is the date next {wd}")
    out += ["what time is it", "what is the time", "what day is it",
            "what is the date"] * 20
    return out


def timer_intent():
    out = ["set a timer", "start a timer", "set the timer"]
    for dur in DURATIONS:
        out.append(f"set a timer for {dur}")
        out.append(f"start a timer for {dur}")
        out.append(f"set the timer for {dur}")
        out.append(f"set a {dur} timer")
        out.append(dur)
    out += ["how long is left", "how much time is left",
            "how long is left on the timer", "how much time is left on the timer",
            "how long is left on my timer", "how much is left",
            "check the timer", "whats left on the timer"]
    out += ["cancel the timer", "cancel my timer", "stop the timer",
            "pause the timer", "pause my timer",
            "resume the timer", "resume my timer", "continue the timer"]
    out += ["set a timer", "start a timer", "cancel the timer",
            "pause the timer", "resume the timer", "how long is left",
            "five minutes", "ten minutes", "one minute", "thirty seconds"] * 20
    return out


CORPORA = {
    "Greeting": greeting,
    "Thanks":   thanks,
    "Goodbye":  goodbye,
    "About":    about,
    "Time":     time_intent,
    "Timer":    timer_intent,
}


def normalize(s):
    for ch in "'.,?!":
        s = s.replace(ch, "")
    s = s.replace("-", " ")
    return " ".join(s.lower().split())


def main():
    for name, fn in CORPORA.items():
        lines = [normalize(s) for s in fn()]
        lines = [s for s in lines if s]
        path = os.path.join(PLUGINS_DIR, name, "vocab.corpus")
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        print(f"{name}: {len(lines)} lines -> {path}")


if __name__ == "__main__":
    main()
