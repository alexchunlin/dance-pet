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
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>DancePet</string>
  <key>CFBundleIdentifier</key><string>dev.local.dancepet</string>
  <key>CFBundleName</key><string>Dance Pet</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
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
