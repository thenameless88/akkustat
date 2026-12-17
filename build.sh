#!/bin/zsh
# Builds AkkuStat.app. ./build.sh install → /Applications, ./build.sh dmg → dist/AkkuStat.dmg
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/AkkuStat.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/AkkuStat "$APP/Contents/MacOS/"
cp icon/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AkkuStat</string>
  <key>CFBundleDisplayName</key><string>AkkuStat</string>
  <key>CFBundleIdentifier</key><string>io.github.thenameless88.akkustat</string>
  <key>CFBundleExecutable</key><string>AkkuStat</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
if [[ "$1" == "install" ]]; then
  pkill -x AkkuStat || true
  rm -rf /Applications/AkkuStat.app
  cp -R "$APP" /Applications/
  open /Applications/AkkuStat.app
  echo "Installed: /Applications/AkkuStat.app"
fi
if [[ "$1" == "dmg" ]]; then
  STAGE=build/dmg
  rm -rf "$STAGE" && mkdir -p "$STAGE" dist
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f dist/AkkuStat.dmg
  cp icon/AppIcon.icns "$STAGE/.VolumeIcon.icns"
  hdiutil create -volname AkkuStat -srcfolder "$STAGE" -ov -format UDRW build/rw.dmg >/dev/null
  MNT=$(hdiutil attach -nobrowse -readwrite build/rw.dmg | grep -o '/Volumes/.*')
  SetFile -a C "$MNT" 2>/dev/null || xattr -wx com.apple.FinderInfo "0000000000000000040000000000000000000000000000000000000000000000" "$MNT"
  hdiutil detach "$MNT" >/dev/null
  hdiutil convert build/rw.dmg -format UDZO -o dist/AkkuStat.dmg >/dev/null
  rm -f build/rw.dmg
  rm -rf "$STAGE"
  echo "DMG: $(pwd)/dist/AkkuStat.dmg"
fi
