#!/bin/bash
# Claude Code statusLine command for Tokko.
# Claude Code pipes a JSON blob to this script on stdin. We keep ONLY `rate_limits` and the context window's
# used percentage (each plus a timestamp) in ~/Library/Application Support/Tokko/ (mode 600). Nothing else is stored.
# To keep an existing statusline, pass its command as arguments:  claude-statusline-tee.sh <your command...>
# It then gets the original JSON on stdin and its output is what Claude Code shows.
in=$(cat)
dir="$HOME/Library/Application Support/Tokko"
# no rate_limits in the payload (API-key use, or before the first reply) → select yields nothing → keep the last good file
out=$(printf '%s' "$in" | jq -c 'select(.rate_limits != null) | {written_at: (now | floor), rate_limits}' 2>/dev/null)
if [ -n "$out" ]; then
  umask 077
  mkdir -p "$dir" && tmp=$(mktemp "$dir/.tmp.XXXXXX") \
    && printf '%s\n' "$out" > "$tmp" && mv "$tmp" "$dir/claude-rate-limits.json"
fi
ctx=$(printf '%s' "$in" | jq -c 'select(.context_window.used_percentage != null) | {written_at: (now | floor), used_percentage: .context_window.used_percentage}' 2>/dev/null)
if [ -n "$ctx" ]; then
  umask 077
  mkdir -p "$dir" && tmp=$(mktemp "$dir/.tmp.XXXXXX") \
    && printf '%s\n' "$ctx" > "$tmp" && mv "$tmp" "$dir/claude-context.json"
fi
[ $# -gt 0 ] && printf '%s' "$in" | /bin/sh -c "$*"
exit 0
