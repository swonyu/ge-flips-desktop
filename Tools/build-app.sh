#!/bin/sh
# Builds for the CPU of the current Mac without an Apple developer account.
set -eu
cd "$(dirname "$0")/.."
output="$PWD/artifacts"
mkdir -p "$output"
dest="$output/GE Flips.app"
if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "Move the previous app out of artifacts before building a new one." >&2
    exit 1
fi

work=$(mktemp -d "$output/.assemble.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
app="$work/GE Flips.app"
resources="$app/Contents/Resources"
mkdir -p "$resources" "$app/Contents/MacOS"

xcrun swift build -c release
bin=$(xcrun swift build -c release --show-bin-path)
install -m 755 "$bin/GEFlips" "$app/Contents/MacOS/GEFlips"
strip -S -x "$app/Contents/MacOS/GEFlips"
install -m 644 Tools/Info.plist "$app/Contents/Info.plist"
install -m 644 Notices/GE-Flips-BSD.txt "$resources/GE-Flips-BSD.txt"

xcrun swiftc -swift-version 6 -parse-as-library Sources/GEFlips/ExchangeMark.swift Tools/Icon.swift -o "$work/icon"
"$work/icon" "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$resources/AppIcon.icns"
plutil -lint "$app/Contents/Info.plist" >/dev/null
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
mv "$app" "$dest"
printf 'Built %s\n' "$dest"
