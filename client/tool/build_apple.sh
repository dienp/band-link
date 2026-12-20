#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$(uname -s)" != Darwin ]; then
  echo "Run this script on macOS with Flutter and Xcode installed." >&2
  exit 1
fi
xcodebuild -version
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build macos --release --no-pub
flutter build ios --release --no-codesign --no-pub
printf '%s\n' 'The iOS build is unsigned. Select a development team in ios/Runner.xcworkspace for on-device testing.'
