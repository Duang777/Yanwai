#!/bin/bash
# The default test path never links the UI adapter or starts an IMK server.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/.build/mac"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
compiler=(xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target "$(uname -m)-apple-macosx14.0" \
  -swift-version 6 -warnings-as-errors -parse-as-library)
resources=(Resources/*.{txt,tsv,sqlite,xcprivacy} Keyboard/{Context,Extended,Keypad,PinyinShortcuts}.tsv)
case "${1:-build}" in
  test)
    cp "${resources[@]}" "$work/"
    "${compiler[@]}" -Onone Core/*.swift Mac/Sources/{MacInputSession,Practice}.swift \
      Mac/Tests/Headless.swift -o "$work/Headless"
    otool -L "$work/Headless" > "$work/links"
    if grep -E 'AppKit.framework|InputMethodKit.framework|SwiftUI.framework' "$work/links"; then
      echo "Refusing to run a desktop-linked test binary" >&2
      exit 1
    fi
    "$work/Headless"
    exit 0
    ;;
  check)
    # Compile both entry points without running either of them.
    for entry in Mac/Main.swift Mac/Tests/Host.swift; do
      "${compiler[@]}" -whole-module-optimization -emit-sil Core/*.swift Mac/Sources/*.swift "$entry" -o /dev/null
    done
    exit 0
    ;;
  build) ;;
  *) echo "Usage: Mac/build.sh [build|test|check]" >&2; exit 2 ;;
esac
app=Yanwai
contents="$work/$app.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$build"
cp "${resources[@]}" "$contents/Resources/"
cp Mac/Info.plist "$contents/Info.plist"
xcrun swift Mac/Icon.swift "$contents/Resources/Yanwai.tiff"
plutil -lint "$contents/Info.plist"
"${compiler[@]}" -O -whole-module-optimization Core/*.swift Mac/Sources/*.swift Mac/Main.swift -o "$contents/MacOS/$app"
codesign --force --sign - --timestamp=none "$work/$app.app"
codesign --verify --strict "$work/$app.app"
ditto -c -k --keepParent "$work/$app.app" "$build/Yanwai-macOS-$(uname -m).zip"
rm -rf "$build/$app.app"
mv "$work/$app.app" "$build/"
echo "$build/$app.app"
