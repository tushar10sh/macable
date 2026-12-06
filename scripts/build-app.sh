#!/bin/zsh
# Builds Macable.app (release, ad-hoc signed) and the macable CLI into ./build
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=${CONFIG:-release}
swift build -c "$CONFIG" --product Macable
swift build -c "$CONFIG" --product macable-cli
BIN=$(swift build -c "$CONFIG" --show-bin-path)

APP=build/Macable.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Macable" "$APP/Contents/MacOS/Macable"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/" && \
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
cp "$BIN/macable-cli" build/macable

codesign --force --deep --sign - --options runtime "$APP"
codesign --force --sign - build/macable
echo "Built $APP and build/macable"
