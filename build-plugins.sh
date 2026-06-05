#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
THEOS=${THEOS:-/Users/mauro/theos}
SDK="$THEOS/sdks/iPhoneOS6.0.sdk"
ARCH=armv7
MIN=6.0

CLANG=$(xcrun --sdk iphoneos --find clang 2>/dev/null || echo clang)
LDID=$(command -v ldid 2>/dev/null || true)

SHIM="$ROOT/AssistantdX/Plugin/AssistantXPluginSDK.m"
SDKINC="$ROOT/AssistantdX/Plugin"
COREINC="$ROOT/AssistantdX/Core"
CMUDICT="$ROOT/Voice Recognition/pocketsphinx/model/en-us/cmudict-en-us.dict"
BUILDDICT="$ROOT/Voice Recognition/Model Generator/build_dict.py"
OUT="$ROOT/layout/Library/Application Support/AssistantX/Plugins"

mkdir -p "$OUT"
for dir in "$ROOT"/Plugins/*/; do
    [ -f "$dir/Info.plist" ] || continue
    name=$(basename "$dir")
    bundle="$OUT/$name.asxplugin"
    rm -rf "$bundle"

    # Test-only plugins (e.g. CrashTest)
    testonly=$(/usr/libexec/PlistBuddy -c "Print :AXTestOnly" "$dir/Info.plist" 2>/dev/null || true)
    if [ "$testonly" = "true" ] && [ -z "${AX_TEST:-}" ]; then
        echo "skipping $name.asxplugin (test-only; set AX_TEST=1 to include)"
        continue
    fi

    mkdir -p "$bundle"

    "$CLANG" -arch "$ARCH" -isysroot "$SDK" -miphoneos-version-min="$MIN" \
        -Wall -O2 -I"$SDKINC" -I"$COREINC" \
        -dynamiclib -framework Foundation -install_name "$name.dylib" \
        -o "$bundle/$name.dylib" "$dir"*.m "$SHIM"

    cp "$dir/Info.plist" "$bundle/Info.plist"
    if [ -f "$dir/vocab.corpus" ]; then
        cp "$dir/vocab.corpus" "$bundle/vocab.corpus"
        python3 "$BUILDDICT" "$dir/vocab.corpus" "$CMUDICT" "$bundle/vocab.dict" \
            >/dev/null 2>&1 || true
    fi
    [ -n "$LDID" ] && "$LDID" -S "$bundle/$name.dylib" || true

    chmod -R a+rX "$bundle"
    echo "built $name.asxplugin"
done
