#!/bin/bash
# Builds Maestro in release mode and assembles a menu-bar .app bundle.
set -eo pipefail
cd "$(dirname "$0")"

APP="Maestro.app"
CONTENTS="${APP}/Contents"

# The Ransom Note style needs its letter images; fetch on first build.
./fetch-assets.sh

echo ">> Building release binary..."
swift build -c release

echo ">> Assembling ${APP} ..."
rm -rf "${APP}"
mkdir -p "${CONTENTS}/MacOS" "${CONTENTS}/Resources"
cp ".build/release/Maestro" "${CONTENTS}/MacOS/Maestro"

cat > "${CONTENTS}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Maestro</string>
    <key>CFBundleDisplayName</key><string>Maestro</string>
    <key>CFBundleIdentifier</key><string>com.maestro.lyrics</string>
    <key>CFBundleExecutable</key><string>Maestro</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>1.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Maestro reads the current track and playback position from Spotify and Music so it can show lyrics in time with the song.</string>
    <key>NSHumanReadableCopyright</key><string>Copyright (c) 2026 Shreeshanth R. MIT License.</string>
</dict>
</plist>
PLIST

cp Resources/AppIcon.icns "${CONTENTS}/Resources/AppIcon.icns"

# Ransom-note letter cutouts (royalty-free Resource Boy pack, via anishfn.vercel.app)
if [ -d Resources/ransom ]; then
  echo ">> Copying ransom cutouts..."
  cp -R Resources/ransom "${CONTENTS}/Resources/ransom"
fi

printf 'APPL????' > "${CONTENTS}/PkgInfo"

echo ">> Ad-hoc signing..."
codesign --force --deep --sign - "${APP}"

echo ">> Built $(pwd)/${APP}"
