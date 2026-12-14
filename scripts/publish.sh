#!/bin/bash
# Publishes the version in VERSION: signed + notarized build, git tag, GitHub Release with zip, dmg and checksum, Homebrew cask update.
# Flow: bump VERSION on a branch -> PR -> merge -> `git checkout main && git pull` -> scripts/publish.sh
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(tr -d '[:space:]' < VERSION)
tag=v$version

[ "$(git branch --show-current)" = main ] || { echo "not on main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "working tree not clean" >&2; exit 1; }
git fetch -q origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main is not in sync with origin/main (pull or push first)" >&2; exit 1; }
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && { echo "$tag already exists: bump VERSION first" >&2; exit 1; }

[ -s resources/sparkle-public-key.txt ] || { echo "resources/sparkle-public-key.txt missing: this build would ship without auto-update (see README, 'Releasing')" >&2; exit 1; }
sparkle=.build/artifacts/sparkle/Sparkle/bin

read -r -p "Publish Tokko $version from $(git rev-parse --short HEAD)? [y/N] " ok
[ "$ok" = y ] || { echo aborted; exit 1; }

scripts/release.sh
zip=build/Tokko-$version.zip
dmg=build/Tokko-$version.dmg
sha=$(cut -d' ' -f1 "$zip.sha256")
# Sparkle appcast: lists this version's zip, signed with the EdDSA key in your login keychain (made once with generate_keys).
appcast_dir=$(mktemp -d)
cp "$zip" "$appcast_dir/"
"$sparkle/generate_appcast" --download-url-prefix "https://github.com/felipevlourenco/tokko/releases/download/$tag/" "$appcast_dir"
grep -q 'sparkle:edSignature' "$appcast_dir/appcast.xml" || { echo "appcast has no signature: is the EdDSA key in the keychain?" >&2; exit 1; }
cp "$appcast_dir/appcast.xml" build/appcast.xml
rm -rf "$appcast_dir"

git tag "$tag"
git push origin "$tag"
gh release create "$tag" "$dmg" "$zip" "$zip.sha256" build/appcast.xml --title "Tokko $version" --generate-notes \
  --notes "Download \`Tokko-$version.dmg\`, drag Tokko to Applications and open it (or use the zip). Signed with Developer ID and notarized by Apple.

SHA-256: \`$sha\`"

scripts/update-cask.sh "$version" "$sha"
