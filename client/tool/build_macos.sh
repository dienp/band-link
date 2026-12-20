#!/bin/sh
# Run from a Mac with Flutter and the Xcode macOS toolchain.
set -eu
cd "$(dirname "$0")/.."
if [ "$(uname -s)" != Darwin ]; then
  echo "Band Link for macOS requires a Mac with Xcode and Flutter." >&2
  exit 1
fi

xcodebuild -version
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build macos --release --no-pub

app="build/macos/Build/Products/Release/Band Link.app"
test -x "$app/Contents/MacOS/Band Link"
codesign --verify --deep --strict --verbose=2 "$app"
python3 tool/check_macos.py "$app"
lipo -archs "$app/Contents/MacOS/Band Link"

zip="build/Band-Link-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
unzip -tq "$zip"
shasum -a 256 "$zip"
