#!/bin/bash
# Builds build/TokensLeft.app (menu-bar only, ad-hoc signed). No install step.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app=build/TokensLeft.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/TokensLeft" "$app/Contents/MacOS/TokensLeft"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.tokensleft</string>
  <key>CFBundleName</key><string>TokensLeft</string>
  <key>CFBundleExecutable</key><string>TokensLeft</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign -v "$app"
echo "built $app"
