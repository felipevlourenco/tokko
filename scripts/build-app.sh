#!/bin/bash
# Builds build/Tokko.app (menu-bar only). No install step.
# Default: native arch, ad-hoc signed. scripts/release.sh sets UNIVERSAL=1 and SIGN_IDENTITY="Developer ID Application: ...".
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(tr -d '[:space:]' < VERSION)
flags=(-c release)
[ "${UNIVERSAL:-}" = 1 ] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}"
app=build/Tokko.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$(swift build "${flags[@]}" --show-bin-path)/Tokko" "$app/Contents/MacOS/Tokko"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.felipelourenco.tokko</string>
  <key>CFBundleName</key><string>Tokko</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>Tokko</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
else
  codesign --force --sign - "$app"
fi
codesign -v "$app"
echo "built $app"
