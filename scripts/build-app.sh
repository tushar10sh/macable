#!/bin/zsh
# Builds Macable.app (release, ad-hoc signed) and the macable CLI into ./build
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=${CONFIG:-release}
# UNIVERSAL=1 builds arm64 + x86_64 separately and merges them with lipo (works with Command Line Tools only).
OUT=build/bin
rm -rf "$OUT"; mkdir -p "$OUT"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  for arch in arm64 x86_64; do
    for product in Macable macable-cli; do
      swift build -c "$CONFIG" --triple $arch-apple-macosx14.0 --product $product
    done
  done
  ARM=$(swift build -c "$CONFIG" --triple arm64-apple-macosx14.0 --show-bin-path)
  X86=$(swift build -c "$CONFIG" --triple x86_64-apple-macosx14.0 --show-bin-path)
  for product in Macable macable-cli; do
    lipo -create "$ARM/$product" "$X86/$product" -output "$OUT/$product"
  done
else
  swift build -c "$CONFIG" --product Macable
  swift build -c "$CONFIG" --product macable-cli
  BIN=$(swift build -c "$CONFIG" --show-bin-path)
  cp "$BIN/Macable" "$BIN/macable-cli" "$OUT/"
fi
BIN=$OUT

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
