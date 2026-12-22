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
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Agent logos, shared with the landing page.
cp docs/assets/icons/{claude,openai,grok,gemini,cursor,github-copilot}.svg "$app/Contents/Resources/"
bin=$(swift build "${flags[@]}" --show-bin-path)
cp "$bin/Tokko" "$app/Contents/MacOS/Tokko"
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
# Auto-update is enabled only when resources/sparkle-public-key.txt exists (the key that signs update archives).
sparkle_keys=""
if [ -s resources/sparkle-public-key.txt ]; then
  sparkle_keys="<key>SUFeedURL</key><string>https://github.com/felipevlourenco/tokko/releases/latest/download/appcast.xml</string>
  <key>SUPublicEDKey</key><string>$(tr -d '[:space:]' < resources/sparkle-public-key.txt)</string>
  <key>SUEnableAutomaticChecks</key><true/>"
fi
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
  $sparkle_keys
</dict></plist>
PLIST
# Sign inside-out: Sparkle's helpers, then the framework, then the app.
sign() { if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$@"; else codesign --force --sign - "$@"; fi; }
sp="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for item in "$sp"/XPCServices/*.xpc "$sp/Autoupdate" "$sp/Updater.app"; do [ -e "$item" ] && sign "$item"; done
sign "$app/Contents/Frameworks/Sparkle.framework"
sign "$app"
codesign -v "$app"
echo "built $app"
