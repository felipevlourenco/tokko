#!/bin/bash
# Updates the Homebrew cask in felipevlourenco/homebrew-tokko to <version> <sha256> and pushes it.
# Called by publish.sh after the GitHub Release exists. DRY_RUN=1 shows the diff and does not push.
set -euo pipefail
version=${1:?usage: update-cask.sh <version> <sha256>}
sha=${2:?usage: update-cask.sh <version> <sha256>}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gh repo clone felipevlourenco/homebrew-tokko "$tmp" -- -q
cd "$tmp"
sed -i '' -E "s/^( *version )\".*\"/\1\"$version\"/; s/^( *sha256 )\".*\"/\1\"$sha\"/" Casks/tokko.rb
grep -q "version \"$version\"" Casks/tokko.rb && grep -q "sha256 \"$sha\"" Casks/tokko.rb || { echo "cask edit failed" >&2; exit 1; }
if git diff --quiet; then echo "cask already at $version"; exit 0; fi
git diff
if [ "${DRY_RUN:-}" = 1 ]; then echo "(dry run: not pushed)"; exit 0; fi
git commit -qam "Update tokko to $version"
git push -q origin main
echo "cask updated to $version"
