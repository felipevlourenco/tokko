<p align="center">
  <img src="docs/logo.png" alt="Tokko" width="128" height="128">
</p>

<h1 align="center">Tokko</h1>

<p align="center">
  See how much of your AI coding agents' rate limits is left, right from the macOS menu bar or a desktop widget.
</p>

<p align="center">
  <a href="https://felipevlourenco.github.io/tokko/"><b>felipevlourenco.github.io/tokko</b></a>
</p>

<p align="center">
  <a href="https://github.com/felipevlourenco/tokko/releases/latest"><img src="https://img.shields.io/github/v/release/felipevlourenco/tokko?color=2eb398" alt="Latest release"></a>
  <a href="https://github.com/felipevlourenco/tokko/actions/workflows/ci.yml"><img src="https://github.com/felipevlourenco/tokko/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-lightgrey" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/popover.png" alt="Tokko popover with one card per agent and the one to use on top" width="384">
</p>

The menu bar shows the **lowest `% left`** across your agents, next to that agent's icon, so one glance tells you what you are about to run out of. To always show one agent instead, pick it in Settings → General (right-click the menu bar icon). Settings has General, Alerts, Agents and About tabs. Click it for one card per agent, with each window's remaining quota and when it resets.

## Supported agents

| Agent | Where the numbers come from | What you get |
|---|---|---|
| **Claude** | Anthropic's usage endpoint with Claude Code's login (see below), else `rate_limits` from Claude Code's statusline (one click to enable, see [below](#claude-code-exact-)), else your local transcripts | 5 h and 7 d `% left`; tokens only until enabled |
| **Codex** | newest `rate_limits` in `~/.codex/sessions` (`$CODEX_HOME` respected) | 5 h and 7 d `% left`, works out of the box |
| **Cursor** | Cursor's usage endpoint, using Cursor's own login | `% left` of the 7-day billing cycle |
| **Copilot** | GitHub's Copilot endpoint, using your `gh` login | `% left` of the two tightest monthly quotas |
| **Gemini CLI** | token counts in `~/.gemini/tmp` | tokens and requests in the last 24 h (Gemini saves no quota %) |
| **Grok** | `grok usage --json` | `% left` of the weekly window, if the CLI is installed and signed in (`grok login`) |

An agent that is not installed or signed in shows as "No local data". Nothing is ever invented: unreadable data is shown as "no data", not as a made-up number.

## Install

**Homebrew**

```sh
brew install --cask felipevlourenco/tokko/tokko
```

If Homebrew says the tap is untrusted, run `brew trust felipevlourenco/tokko` first.

**Download**

1. Get `Tokko-<version>.dmg` from the [latest release](https://github.com/felipevlourenco/tokko/releases/latest) (a `.zip` is there too).
2. Open it, drag `Tokko` to Applications and open it. Tokko appears in the menu bar.

Needs macOS 13 or later (14 for the desktop widget). The app is signed with a Developer ID and notarized by Apple. Tick **Open at login** in the popover to start it with your Mac; **Quit** is there too.

**Updates:** the app checks for new versions on its own (via [Sparkle](https://sparkle-project.org)) and asks before installing; **Settings → About → Check for Updates** checks right away. Updates are signed, and Sparkle refuses any archive that doesn't match the key built into the app. Homebrew users can also run `brew upgrade --cask tokko`.

## Claude Code: exact %

Claude Code only hands its percentage to a *statusline command*, so Tokko needs a tiny script in that slot.

1. Open the popover and click **Enable exact %** on the Claude Code card.
2. Start a new Claude Code session and send one message. The card switches from `estimate` to `exact` within 30 s.

The button installs a script in `~/Library/Application Support/Tokko/` and points `statusLine` in `~/.claude/settings.json` at it. If you already have a statusline, it is kept: the script passes everything through and your statusline's output is unchanged. A backup is saved as `settings.json.tokko-backup`. The script needs `jq` (preinstalled on macOS), stores only `rate_limits`, the context window's used percentage and timestamps (mode 600), and only Pro and Max plans send `rate_limits`.

<details>
<summary>Prefer to set it up by hand?</summary>

Set this in `~/.claude/settings.json`, using the full path to `scripts/claude-statusline-tee.sh` from this repo:

```json
"statusLine": { "type": "command", "command": "/full/path/scripts/claude-statusline-tee.sh" }
```

To keep an existing statusline, pass its command as arguments: `"command": "/full/path/scripts/claude-statusline-tee.sh ~/.claude/my-statusline.sh"`.

</details>

## Reading the numbers

- **Use X** at the top of the popover names the agent whose tightest window has the most left. It needs two exact readings, and disappears when every agent is at the low level or below.
- **% left** is the share of the plan's window not yet used. A card's headline is the lowest of its windows. Agents publish percentages, not token capacities, so Tokko does not invent a "tokens left" count.
- **At this pace, out in N** appears under a window that would run out before it resets, going by the average pace since it started. It stays hidden in the first tenth of a window.
- **Session context** shows how full the context window of a session active in the last 30 minutes is. Codex comes from its session logs, Cursor from its local database, and Copilot from the Copilot CLI's session logs (chats in editors leave none). Claude comes from Claude Code's statusline (see [below](#claude-code-exact-)), so it needs that hook and a Claude Code that runs statuslines, such as the terminal; without it nothing is shown rather than a guess. Hide the gauge with **Session context gauge** in Settings.
- **fresh tokens** is secondary: Claude `input + output + cache creation`, Codex `(input − cached) + output`. Cache reads are excluded, so it will not match `ccusage`.
- **exact** means the percentage comes straight from the agent. **estimate** means no percentage is available.
- **idle** means the window's reset time has passed, so 100 % is left until your next message.
- **Sampled N ago** appears when the data is older than 2 minutes. Limits are shared with other surfaces (claude.ai, other machines) that leave no local file, so a percentage can lag behind reality.

## Desktop widget

<p align="center">
  <img src="docs/widgets.png" alt="Small, medium and large Tokko widgets" width="720">
</p>

On macOS 14 or later, right-click the desktop, choose **Edit Widgets** and search for Tokko. The small size shows the menu bar's agent, the medium size up to four agents and the large size up to five, each with its windows and reset times. Only exact readings appear. Tokko has to be running: after 45 minutes without it, the widget says its data is old. macOS decides how often a widget may redraw, so it can lag behind the popover.

## History

Click a card to chart the last 7 days of its longest window; at least 6 hours of data are needed. Tokko starts collecting when you install the version that has this, and only while it is running. Turning **Usage history chart** off in Settings stops saving and deletes what was saved.

## Notifications

Tokko sends a macOS notification when a window reaches the low level (15% left, or 10% or 25% if you pick that in Settings; the bars turn red at the same level), and another when that window resets. It also warns when, at the average pace since the window started, it would run out within 1 hour (not in the first tenth of a window, and not from readings older than 30 minutes). Each fires once per window, only for exact readings of agents that are not hidden. Turn them off in Settings → Alerts.

## Privacy

Tokko reads local files only, with three exceptions whose quotas live on the vendor's servers:

- **Cursor:** reads Cursor's own access token (read-only, never refreshed) and calls `api2.cursor.sh`. If the login has expired, the card says to open Cursor once.
- **Claude:** reads Claude Code's login from the Keychain (`Claude Code-credentials`, via `security`, so macOS may ask once) and calls `api.anthropic.com/api/oauth/usage`. Includes chat usage. No login or a failed call falls back to the statusline snapshot, then the transcript estimate.
- **Copilot:** asks the `gh` CLI for your GitHub token (`gh auth token`) and calls `api.github.com/copilot_internal/user`.

For the desktop widget, Tokko writes `~/Library/Application Support/Tokko/widget/widget.json` (mode 600): agent names, percentages and reset times. The widget is sandboxed and can read that folder and nothing else of yours.

For the 7-day chart, Tokko saves `~/Library/Application Support/Tokko/history.json` (mode 600): agent name, window, percentage and time, at most one point per hour, deleted after 7 days. It never leaves your Mac.

Tokens are never stored or logged, go only to those hosts, and are used at most every 5 minutes. Nothing is called if the agent is not installed or signed in. Both endpoints are undocumented and may change.

The third network use is the update check: Sparkle downloads `appcast.xml` from this repo's GitHub Releases about once a day. System profiling is off, so nothing about your Mac is sent. There is no analytics, no telemetry and no account.

## Known limits

- Agents' log formats and endpoints are undocumented internals (tested with Claude Code 2.1.346 and codex-cli 0.175.0) and can change without notice.
- The Claude estimate uses 5 h blocks like `ccusage` (UTC hour floor, 10 h look-back); unbroken activity longer than 10 h can place the block start wrong. It is a community approximation, not Anthropic's rule.
- Tokko polls every 30 s and again whenever the popover opens.
- If the menu bar item is not visible, the bar may be full (notch, many items): macOS hides what does not fit. With menu bar auto-hide on, the bar can hide while the popover is open (a known `MenuBarExtra` quirk).

## Build from source

Needs the Swift toolchain (Xcode).

```sh
scripts/build-app.sh && open build/Tokko.app    # ad-hoc signed build; the menu bar item appears
swift run Tokko --print                         # the same numbers as text, no UI
swift run Tokko --snapshot build/popover.png    # render the popover to a PNG
swift test                                      # unit tests, synthetic fixtures only
```

Code: `Sources/TokkoWidget` is the widget, `Sources/TokkoShared` its views and the snapshot the app writes for it. `Collectors.swift` holds the pure collectors for Claude, Codex and Gemini (`now` is injected). `Cursor.swift`, `Copilot.swift` and `Grok.swift` hold the others, `Popover.swift` and `App.swift` the UI, and `Setup.swift` the one-click Claude setup. `Cursor.swift` and `Copilot.swift` use the network for quotas, and `Updates.swift` wraps Sparkle.

### Releasing

`main` is protected: changes go through a pull request with CI passing. To release, bump `VERSION` in a PR and merge it, then:

```sh
git checkout main && git pull && scripts/publish.sh
```

`publish.sh` builds a universal app, signs it with a Developer ID, notarizes and staples it, signs the update feed (`appcast.xml`), tags the commit, creates the GitHub Release and updates the Homebrew cask. It needs a Developer ID certificate, a `notarytool` profile named `tokko-notary` (see `scripts/release.sh`), and Sparkle's update-signing key in your login keychain.

One-time setup for the update key (the private key never leaves the keychain; the public key is committed):

```sh
swift build   # fetches Sparkle's tools into .build/artifacts
.build/artifacts/sparkle/Sparkle/bin/generate_keys                       # creates the key, prints the public key
.build/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/tokko-update-key # back it up somewhere safe, then delete the copy here
echo "<public key>" > resources/sparkle-public-key.txt
```

Lose the private key and existing installs can no longer verify updates, so keep the backup.

## License

[MIT](LICENSE)

The agent logos come from [gilbarbara/logos](https://github.com/gilbarbara/logos) (CC0). The marks belong to their owners; Tokko is not affiliated with them.
