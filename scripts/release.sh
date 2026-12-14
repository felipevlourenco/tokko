#!/bin/bash
# Signed + notarized + stapled universal release: build/Tokko-<version>.zip (+ .sha256) and build/Tokko-<version>.dmg.
# The zip feeds Sparkle and the Homebrew cask; the dmg is the drag-to-Applications download.
# One-time setup: xcrun notarytool store-credentials tokko-notary --apple-id <id> --team-id <team>
# SKIP_NOTARIZE=1 builds and signs only (no upload to Apple).
set -euo pipefail
cd "$(dirname "$0")/.."
profile=${NOTARY_PROFILE:-tokko-notary}
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)}
[ -n "$identity" ] || { echo "no 'Developer ID Application' certificate in the keychain" >&2; exit 1; }
[ -z "$(git status --porcelain Sources Package.swift VERSION)" ] || echo "warning: uncommitted changes in the release inputs" >&2

UNIVERSAL=1 SIGN_IDENTITY="$identity" scripts/build-app.sh
app=build/Tokko.app
version=$(tr -d '[:space:]' < VERSION)
zip=build/Tokko-$version.zip
lipo -archs "$app/Contents/MacOS/Tokko" | grep -q arm64 && lipo -archs "$app/Contents/MacOS/Tokko" | grep -q x86_64 \
  || { echo "binary is not universal" >&2; exit 1; }

if [ "${SKIP_NOTARIZE:-}" != 1 ]; then
  ditto -c -k --keepParent "$app" build/notarize.zip
  xcrun notarytool submit build/notarize.zip --keychain-profile "$profile" --wait
  rm build/notarize.zip
  xcrun stapler staple "$app"
  spctl --assess --type execute -v "$app"
fi

rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
(cd build && shasum -a 256 "Tokko-$version.zip" > "Tokko-$version.zip.sha256")

dmg=build/Tokko-$version.dmg
stage=$(mktemp -d)
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname Tokko -srcfolder "$stage" -format UDZO -fs HFS+ "$dmg"
rm -rf "$stage"
codesign --force --sign "$identity" --timestamp "$dmg"
if [ "${SKIP_NOTARIZE:-}" != 1 ]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature -v "$dmg"
fi
echo "release ready: $zip $dmg"
