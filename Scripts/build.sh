#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
configuration=${1:-release}
case "$configuration" in
    debug|release) ;;
    *) echo "Usage: bash Scripts/build.sh [debug|release]" >&2; exit 2 ;;
esac

swift build -c "$configuration"
bin=$(swift build -c "$configuration" --show-bin-path)
iconset="$PWD/.build/AppIcon.iconset"
if [ ! -e .build/AppIcon.icns ] || [ Tools/MakeIcon.swift -nt .build/AppIcon.icns ]; then
    swift Tools/MakeIcon.swift "$iconset"
    iconutil -c icns "$iconset" -o .build/AppIcon.icns
fi
mkdir -p dist
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Psst.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Resources/Info.plist "$app/Contents/"
cp .build/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/Psst" "$app/Contents/MacOS/"
if [ "$configuration" = release ]; then
    strip -x "$app/Contents/MacOS/Psst"
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict "$app"
if [ -e dist/Psst.app ]; then
    test "$(plutil -extract CFBundleIdentifier raw dist/Psst.app/Contents/Info.plist)" = xyz.ruizichen.Psst
    mv dist/Psst.app "$stage/previous.app"
fi
mv "$app" dist/
echo "$PWD/dist/Psst.app"
