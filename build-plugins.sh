#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
THEOS=${THEOS:-$HOME/theos}
SDK="$THEOS/sdks/iPhoneOS6.0.sdk"
SDK64="$THEOS/sdks/iPhoneOS7.0.sdk"
MIN=5.0
MIN64=7.0

CLANG=$(xcrun --sdk iphoneos --find clang 2>/dev/null || echo clang)
STRIP=$(xcrun --sdk iphoneos --find strip 2>/dev/null || echo strip)

if [ -n "${AX_RELEASE:-}" ]; then DEBUGDEF=""; else DEBUGDEF="-DDEBUG"; fi
LDID=$(command -v ldid 2>/dev/null || true)

SHIM="$ROOT/AssistantdX/Plugin/AssistantXPluginSDK.m"
SDKINC="$ROOT/AssistantdX/Plugin"
COREINC="$ROOT/AssistantdX/Core"
OUT="$ROOT/layout/Library/Application Support/AssistantX/Plugins"

rm -rf "$OUT"
mkdir -p "$OUT"
for dir in "$ROOT"/Plugins/*/; do
    [ -f "$dir/Info.plist" ] || continue
    name=$(basename "$dir")
    bundle="$OUT/$name.asxplugin"
    rm -rf "$bundle"

    mkdir -p "$bundle"

    fwflags=""
    if [ -f "$dir/frameworks.txt" ]; then
        while read -r fw; do
            [ -z "$fw" ] && continue
            case "$fw" in \#*) continue;; esac
            fwflags="$fwflags -framework $fw"
        done < "$dir/frameworks.txt"
    fi

    "$CLANG" -arch armv7 -arch armv7s -isysroot "$SDK" -miphoneos-version-min="$MIN" \
        -Wall -O2 $DEBUGDEF -I"$SDKINC" -I"$COREINC" \
        -F"$SDK/System/Library/PrivateFrameworks" \
        -dynamiclib -framework Foundation $fwflags -install_name "$name.dylib" \
        -o "$bundle/$name.dylib.armv7" "$dir"*.m "$SHIM"
    "$CLANG" -arch arm64 -isysroot "$SDK64" -miphoneos-version-min="$MIN64" \
        -Wall -O2 $DEBUGDEF -I"$SDKINC" -I"$COREINC" \
        -F"$SDK64/System/Library/PrivateFrameworks" \
        -dynamiclib -framework Foundation $fwflags -install_name "$name.dylib" \
        -o "$bundle/$name.dylib.arm64" "$dir"*.m "$SHIM"
    lipo -create "$bundle/$name.dylib.armv7" "$bundle/$name.dylib.arm64" \
        -output "$bundle/$name.dylib"
    rm -f "$bundle/$name.dylib.armv7" "$bundle/$name.dylib.arm64"
    [ -n "${AX_RELEASE:-}" ] && "$STRIP" -x "$bundle/$name.dylib"

    cp "$dir/Info.plist" "$bundle/Info.plist"

    python3 "$ROOT/tools/check-strings.py" "$dir"

    for lproj in "$dir"*.lproj; do
        [ -d "$lproj" ] || continue
        cp -R "$lproj" "$bundle/"
        plutil -convert binary1 \
            "$bundle/$(basename "$lproj")/Localizable.strings"
    done
    [ -n "$LDID" ] && "$LDID" -S "$bundle/$name.dylib" || true

    chmod -R a+rX "$bundle"
    echo "built $name.asxplugin"
done

PERSONALITY="$ROOT/layout/Library/Application Support/AssistantX/Personality"
rm -rf "$PERSONALITY"
mkdir -p "$PERSONALITY"
for txt in "$ROOT"/Personality/*.txt; do
    [ -f "$txt" ] || continue
    python3 "$ROOT/Personality/axpc.py" "$txt" \
        "$PERSONALITY/$(basename "$txt" .txt).axp"
done

chmod -R a+rX "$PERSONALITY"

sh "$ROOT/Personality/check.sh"
