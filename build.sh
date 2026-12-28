#!/bin/bash
# Builds build/Sill.app. Needs macOS and Apple's Command Line Tools, not Xcode.
#   ./build.sh            for this Mac
#   ./build.sh universal  for Apple silicon and Intel
#   ./build.sh install    for this Mac, then put it in ~/Applications and open it
set -euo pipefail
cd "$(dirname "$0")"
[ "$(uname)" = Darwin ] || { echo "Sill can only be built on a Mac."; exit 1; }
xcode-select -p >/dev/null 2>&1 || { echo "Install Apple's Command Line Tools first: xcode-select --install"; exit 1; }

ARCHS="$(uname -m)"
[ "${1:-}" = universal ] && ARCHS="arm64 x86_64"
APP=build/Sill.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

PARTS=()
for arch in $ARCHS; do
  echo "Compiling for $arch"
  xcrun swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macosx13.0" native/*.swift -o "build/Sill-$arch"
  PARTS+=("build/Sill-$arch")
done
lipo -create "${PARTS[@]}" -output "$APP/Contents/MacOS/Sill"

cp Info.plist "$APP/Contents/"
cp -R ui looks licenses Sill.icns LICENSE "$APP/Contents/Resources/"
if [ "${1:-}" = install ]; then ./sign.sh "$APP" build; else codesign --force --sign - "$APP"; fi
echo "Built $APP"

if [ "${1:-}" = install ]; then
  pkill -x Sill 2>/dev/null && sleep 1 || true
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Sill.app"
  ditto "$APP" "$HOME/Applications/Sill.app"
  open "$HOME/Applications/Sill.app"
  echo "Installed in ~/Applications"
fi
