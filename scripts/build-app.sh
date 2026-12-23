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
# BUNDLE_ID / APP_NAME build a side-by-side test copy (no auto-update), so it cannot replace the installed app.
id=${BUNDLE_ID:-com.felipelourenco.tokko}
name=${APP_NAME:-Tokko}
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
if [ -s resources/sparkle-public-key.txt ] && [ -z "${BUNDLE_ID:-}" ]; then
  sparkle_keys="<key>SUFeedURL</key><string>https://github.com/felipevlourenco/tokko/releases/latest/download/appcast.xml</string>
  <key>SUPublicEDKey</key><string>$(tr -d '[:space:]' < resources/sparkle-public-key.txt)</string>
  <key>SUEnableAutomaticChecks</key><true/>"
fi
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$id</string>
  <key>CFBundleName</key><string>$name</string>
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
# The desktop widget: an app extension assembled by hand, since SwiftPM has no target type for it.
appex="$app/Contents/PlugIns/TokkoWidget.appex"
mkdir -p "$appex/Contents/MacOS"
cp "$bin/TokkoWidget" "$appex/Contents/MacOS/TokkoWidget"
cat > "$appex/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$id.widget</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundleExecutable</key><string>TokkoWidget</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict></plist>
PLIST
# The widget is sandboxed and may only read the folder holding its snapshot. Not an App Group: without a provisioning
# profile macOS 27 refuses one for a Developer ID app.
cat > build/widget.entitlements <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
  <array><string>/Library/Application Support/Tokko/widget/</string></array>
</dict></plist>
PLIST
sign --entitlements build/widget.entitlements "$appex"
sign "$app"
codesign -v --deep --strict "$app"
echo "built $app"
