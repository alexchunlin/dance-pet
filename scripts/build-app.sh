#!/bin/zsh
# Builds a release "Dance Pet.app" in build/. Pass --install to also copy it into /Applications.
#
# The app is signed ad hoc, so macOS treats every rebuild as a new app: after rebuilding you
# have to grant Screen & System Audio Recording again (see the README if it keeps asking).
set -e
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DancePet"

APP="build/Dance Pet.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DancePet"
mkdir -p "$APP/Contents/Resources"
cp Sources/DancePet/Resources/{motion.json,thor-dance.png,thunder.wav} "$APP/Contents/Resources/"
cp scripts/DancePet-Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

if [[ "$1" == "--install" ]]; then
  pkill -x DancePet || true
  rm -rf "/Applications/Dance Pet.app"
  ditto "$APP" "/Applications/Dance Pet.app"
  touch "/Applications/Dance Pet.app"   # nudges Spotlight to index it
  echo "Installed to /Applications/Dance Pet.app"
  echo "If macOS keeps asking for permission, run: tccutil reset ScreenCapture dev.local.dancepet"
fi
