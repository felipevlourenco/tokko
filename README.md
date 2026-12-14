# Tokko

A macOS menu bar app that shows how much of your AI coding agents' rate-limit window is left. The bar shows the lowest `% left` across all agents. Click it for a popover with one card per agent: Claude Code, Codex, Cursor, Copilot, Gemini CLI and Grok.

<!-- screenshot: save the popover as docs/popover.png and uncomment
![Tokko popover](docs/popover.png)
-->

## Install

1. Download `Tokko-<version>.zip` from the [latest release](https://github.com/felipevlourenco/tokko/releases/latest) and unzip it.
2. Move `Tokko.app` to Applications and open it. A gauge icon appears in the menu bar.
3. For Claude Code's exact percentage, open the popover and click **Enable exact %** on the Claude card (details below), then send a message in a new Claude Code session.

Needs macOS 13 or later. The app is signed with a Developer ID and notarized by Apple. Quit it from the popover. To start it at login, add it in System Settings → General → Login Items.

## Privacy

Tokko reads local files only, with two exceptions whose quotas live on the vendor's servers:

- **Cursor:** reads Cursor's own access token (read-only, never refreshed) and calls `api2.cursor.sh`. If the login has expired, the card says to open Cursor once.
- **Copilot:** asks the `gh` CLI for your GitHub token (`gh auth token`) and calls `api.github.com/copilot_internal/user`.

Tokens are never stored or logged, go only to those hosts, and are used at most every 5 minutes. Nothing is called if the agent is not installed or signed in. Both endpoints are undocumented and may change. **Grok** support is built from third-party docs and has not been checked against a real install.

## Build from source

Needs the Swift toolchain (Xcode).

```sh
scripts/build-app.sh && open build/Tokko.app     # ad-hoc signed build, menu bar item appears
swift run Tokko --print                          # same numbers as text, no UI
scripts/release.sh                               # signed + notarized universal zip (needs a Developer ID certificate and notarytool profile)
```

## What the numbers mean

- **% left** is the share of the plan's rate-limit window not yet used, for the 5 h window and the 7 d window. The headline is the lower of the two. Agents publish percentages, not token capacities, so the app does not invent a "tokens left" count.
- **Fresh tokens this window** is secondary: Claude `input + output + cache creation`; Codex `(input − cached) + output`. Cache reads are excluded, so it will not match `ccusage`.
- **exact** = the percentage comes straight from the agent. **estimate** = no percentage available; the row shows tokens in an estimated window only.
- **idle** = the window's reset time has passed, so 100 % is left until your next message.
- "as of N min ago" appears when the data is older than 2 minutes. The limit is shared with other surfaces (claude.ai, desktop, other machines) that leave no local file, so a percentage can lag behind reality.

| Agent | Source | Exact? |
|---|---|---|
| Codex | newest account-level `rate_limits` in `~/.codex/sessions/**/rollout-*.jsonl` (`$CODEX_HOME` respected) | yes, out of the box |
| Grok | output of `grok usage --json` (the CLI keeps its own login; Tokko never reads a token). Shown only if the `grok` CLI is installed. Format taken from third-party docs, not yet checked against a real install | yes, if the CLI is signed in |
| Claude Code | `rate_limits` from the statusline, saved by the tee script below | yes, after the 2 steps below |
| Claude Code (without the tee) | transcripts in `~/.claude/projects` (`$CLAUDE_CONFIG_DIR` respected), 5 h blocks like `ccusage` (UTC hour floor, 10 h look-back) | estimate: tokens only |

## Enable the exact Claude %, two steps

Claude Code only hands the percentage to a *statusline command*, so the app needs a tiny script in that slot. Nothing is edited for you.

1. Find the script's full path: `echo "$PWD/scripts/claude-statusline-tee.sh"` (run in this folder).
2. In `~/.claude/settings.json` set
   ```json
   "statusLine": { "type": "command", "command": "/full/path/from/step/1/scripts/claude-statusline-tee.sh" }
   ```
   If you already have a statusline, keep it by passing its command as the arguments, e.g. `"command": "/full/path/scripts/claude-statusline-tee.sh ~/.claude/my-statusline.sh"`. It still gets the same input and its output is still what Claude Code shows. (With no existing statusline, the status line simply stays blank.)

The script needs `jq` (preinstalled on macOS). It stores only `rate_limits` and a timestamp in `~/Library/Application Support/Tokko/claude-rate-limits.json` (mode 600), and ignores payloads without `rate_limits` (API-key use, or before the first reply) so the last good value survives. The file appears after Claude Code's next reply. Only Pro/Max plans send `rate_limits`.

If the snapshot's 5 h window has ended and transcripts show newer activity, the app drops back to the estimate row and says the snapshot is stale (the hook is no longer running).

## Limits and known quirks

- Both agents' log formats are undocumented internals (tested with Claude Code 2.1.346 and codex-cli 0.175.0). Unreadable data shows a "no data" row, never a made-up number.
- Claude estimate: unbroken activity for more than 10 h can place the block start wrong. The hour-floor rule is a community approximation, not Anthropic's.
- Polls every 30 s and again each time the popover opens. A pass opens only recently modified files (about 0.1 s here).
- If the item is not visible, the menu bar may be full (notch / many items): macOS hides what does not fit. Quit another item to check.
- With menu-bar auto-hide on, the bar can hide while the popover is open (a known `MenuBarExtra` quirk).
- Not included: Cursor/Gemini/others, context-window gauge, alerts, notarization, launch at login.

## Develop

```sh
swift test                                    # 19 unit tests, synthetic fixtures only
swift run Tokko --snapshot build/popover.png   # render the popover to a PNG
grep -rEn 'URLSession|NWConnection|Keychain|SecItem|\.env\b' Sources scripts   # must print nothing
```

Code: `Sources/Tokko/Collectors.swift` (pure, `now` injected) and `App.swift` (UI and the two CLI modes).
