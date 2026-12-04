#!/bin/sh
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CORE="$HERE/../AssistantdX/Core"

if ! xcrun --sdk macosx --show-sdk-path > /dev/null 2>&1; then
    echo "check.sh: no macOS SDK here; phrase check skipped"
    exit 0
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
xcrun --sdk macosx clang -fno-objc-arc -O1 -Wall -Werror -DDEBUG -I"$CORE" \
    -framework Foundation -o "$WORK/check" \
    "$HERE/tests/check.m" "$CORE/AXPhrases.m" "$CORE/AXLanguage.m"

status=0
pairs="$WORK/pairs"
python3 "$HERE/axpc.py" --normalize < "$HERE/tests/normalize.txt" > "$pairs"
for txt in "$HERE"/*.txt; do
    [ -f "$txt" ] || continue
    lang=$(basename "$txt" .txt)
    if ! python3 "$HERE/axpc.py" "$txt" "$WORK/$lang.axp" > /dev/null; then
        status=1
        continue
    fi
    python3 "$HERE/axpc.py" --phrasings "$txt" >> "$pairs"
    if [ "$lang" != en ]; then
        python3 "$HERE/axpc.py" --topics "$txt" > "$WORK/$lang.topics"
        for topic in $(python3 "$HERE/axpc.py" --topics "$HERE/en.txt" |
                       grep -E '^(core\.|fallback$)'); do
            if ! grep -qx "$topic" "$WORK/$lang.topics"; then
                echo "$lang.txt: no \"# $topic\" (en.txt has it)"
                status=1
            fi
        done
    fi
    if [ -f "$HERE/tests/$lang.tests" ]; then
        "$WORK/check" match "$WORK/$lang.axp" "$HERE/tests/$lang.tests" || status=1
    fi
done
"$WORK/check" normalize < "$pairs" || status=1
"$WORK/check" language "$HERE/tests/language.tests" || status=1

[ "$status" -eq 0 ] || echo "check.sh: the phrase check failed" >&2
exit "$status"
