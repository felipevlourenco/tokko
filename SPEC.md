# SPEC — TokensLeft: macOS menu bar app for agent budget

Reasons for every decision are in GRILL.md (D1–D31). This file is the contract for the build.

## Goal

A macOS menu bar app that shows, at a glance, how much budget is left in the current rate-limit window. Click it and a popover lists every code agent's usage (Claude Code and Codex CLI tonight).
The numbers come from local files only. The app never touches the network, the Keychain, or any credential.

## Decisions (short form)

| # | Decision | Why (one line) |
|---|----------|----------------|
| D1 | "Window" = the plan's rate-limit window (5 h and 7 d), not the context window | User runs agents overnight and watches budget; both agents expose these windows |
| D2 | Agents: Claude Code + Codex CLI | The two installed and active on this machine |
| D3 | Native Swift/SwiftUI `MenuBarExtra`; name `TokensLeft`, bundle id `local.tokensleft` | Toolchain present; light; Apple's own popover-style API |
| D4 | Local files only: no network, no Keychain, no secrets | Unattended run may not read secrets; a budget watcher should not hold credentials |
| D5 | Codex: newest non-null `payload.rate_limits` from rollouts; classify windows by `window_minutes` | Exact, on disk, verified on this machine |
| D6 | Claude: exact % from the statusline `rate_limits` captured by a tee script; else honest estimate row (tokens used, no %) | Only credential-free exact source; never invent "tokens left" |
| D7 | Headline is **% left**; tokens used is secondary | Agents publish percentages, not capacities |
| D8 | SwiftPM + `scripts/build-app.sh` → `build/TokensLeft.app`, `LSUIElement`, ad-hoc signed, macOS 13+ | Headless build, reviewable, no Xcode project |
| D9 | `MenuBarExtra` with `.window` style | ~15 lines vs an AppKit popover stack |
| D10 | "Fresh tokens" = Claude `input + output + cache_creation`; Codex `(input − cached) + output`; cache reads excluded | Cache reads dominate volume and are cheap; keeps the two agents comparable |
| D11 | Claude estimate window: ccusage-style 5 h blocks over a 10 h look-back, hour floor in UTC | Community-standard approximation of the real window |
| D12 | Dedupe Claude usage by `(message.id, requestId)` globally | Observed duplicates in real transcripts |
| D13 | Codex tokens in window = sum of per-file deltas of cumulative totals since window start | Totals are cumulative and repeat |
| D14 | Every row has an "as of"; a window past `resets_at` is idle = 100% left | Stale percent must not look live |
| D15 | Claude tee script ships in the repo; user enables it by hand | Tonight may not edit files outside this folder |
| D16 | Title = gauge icon + lowest % left over all exact rows (min of 5 h and 7 d per agent); "—" if none | One glanceable number; the true blocking constraint |
| D17 | Popover = one card per agent, worst first, ≤6 lines each, Quit in footer | "popover with all code agents usage" |
| D18 | Poll every 30 s, background task, no file watchers | Simple; only recent files opened |
| D19 | One executable target, two source files, one test target; pure functions taking `now` | Fewest files that stay testable |
| D20 | Tolerant parsing; bad data → "no data" row; log text is never shown or executed | Undocumented formats drift; logs can hold injected text |
| D21 | No login item, no installer | Do not change system state for a sleeping user |
| D22 | Four checks: unit tests, `--print` cross-check, `--snapshot` PNG, launch smoke test | Tests alone can pass while the app shows nothing |
| D23 | Synthetic fixtures; nothing committed or pushed | Real logs hold private text; commit only when asked |
| D24–D30 | UTC block math; local-time display; data-driven plan variants; env-var-aware log dirs; no Cursor; unsandboxed; empty state; compact title | See GRILL.md Round 5 |

## What will exist by morning (a working project)

```
Package.swift                          # tools 5.9, macOS 13, one executable target + test target
Sources/TokensLeft/App.swift           # @main, MenuBarExtra, title label, popover view, --print / --snapshot modes
Sources/TokensLeft/Collectors.swift    # Row model, claude(), codex(), blocks, tee reader, formatting (pure, `now` injected)
Tests/TokensLeftTests/CollectorsTests.swift   # inline synthetic fixtures
scripts/build-app.sh                   # swift build -c release → build/TokensLeft.app (Info.plist LSUIElement, ad-hoc codesign)
scripts/claude-statusline-tee.sh       # saves rate_limits only (via jq); optional pass-through to an existing statusline
README.md                              # build, run, enable exact Claude %, limits, what "estimate" means
.gitignore                             # .build/  build/
```

Behaviour:

1. **Menu bar item.** Gauge icon + `NN%`, where NN is the lowest "% left" across exact rows. `—` when no row is exact.
2. **Popover** (~320 pt wide), one card per agent, worst-left first:
   - name, plan (Codex `plan_type`), tag `exact` or `estimate`
   - "NN% left" + bar (exact rows); estimate rows show "exact % off, see README"
   - "5h window: resets in 2h 14m (at 14:05)"
   - "7d window: NN% left, resets Mon 09:00" (when present)
   - "Fresh tokens this window: 1.2M"
   - "as of N min ago" when the data is older than 2 min
   - footer: "Updated HH:mm:ss", Quit
3. **Codex row** is exact: percent from the newest account-level `rate_limits`, 5 h and 7 d windows, tokens from deltas.
4. **Claude row** is exact when `~/Library/Application Support/TokensLeft/claude-rate-limits.json` exists and `five_hour.resets_at > now`; idle when the file exists but the window passed; estimate (tokens only, estimated window end) when the file does not exist.
5. **Empty/failed data** never crashes and never shows an invented number.
6. **CLI modes** (used by verification): `TokensLeft --print` prints rows as text and exits; `TokensLeft --snapshot <path.png>` renders the popover to a PNG and exits.
7. **No network code** anywhere (no `URLSession`, no sockets). No entitlements. Not sandboxed.

## Out of scope tonight

- Exact Claude % without the tee (needs the OAuth usage endpoint → Keychain credential). Option for the user later.
- Editing `~/.claude/settings.json`, `~/.codex/*`, Login Items, or anything outside this folder.
- Other agents: Gemini CLI, opencode, Amp, Aider, Cursor.
- Context-window gauge (the other reading of "window", see NOTES.md).
- Notifications/alerts at thresholds, cost in dollars, history charts, preferences UI or config file.
- Launch at login, notarization, DMG, Homebrew, auto-update, universal/Intel binary, localization.
- File watchers, parsed-file cache (add if a pass takes more than 1 s).
- `git commit`, push, PRs, publishing.

## How to check it works

Run from the project folder, in this order. Each must pass before the next.

1. **Unit tests.** `swift test` → all green. Covers: Codex idle vs active and percent math; Codex delta tokens (repeat totals count once, negative delta clamps); Claude dedupe, cache reads excluded; block math (gap ≥ 5 h → new block, hour floor, active/inactive); tee snapshot valid/expired/absent; number and duration formatting.
2. **Real-data cross-check.** `swift run TokensLeft --print` finishes in under 1 s and prints one row per agent. Then, independently:
   - Codex: `100 − used_percent` from the newest non-null `rate_limits` (via `jq` on the newest rollout under `~/.codex/sessions`) equals the printed % left.
   - Claude estimate: a `jq` sum of `input + output + cache_creation` over assistant lines in the printed window, with `unique_by([.message.id, .requestId])`, equals the printed fresh tokens.
   - Tee: run `scripts/claude-statusline-tee.sh` with a synthetic JSON on stdin and `HOME` pointed at a temp dir; the output file contains only `written_at` and `rate_limits`, mode 600; a payload without `rate_limits` leaves the previous file untouched.
3. **Look at it.** `swift run TokensLeft --snapshot build/popover.png`, then open the PNG: cards, bars, text fit in 320 pt, worst row first.
4. **Bundle and launch.** `scripts/build-app.sh` → `build/TokensLeft.app` exists, `plutil -p` shows `LSUIElement = 1`, `codesign -v` passes. `open build/TokensLeft.app`; `pgrep -x TokensLeft` still finds it after 5 s; then quit it.
5. **No-network and no-secret check.** `grep -rEn 'URLSession|NWConnection|Keychain|SecItem|\.env' Sources scripts` returns nothing.
6. **Morning glance (cannot be automated unattended).** The item shows in the live menu bar and the popover opens on click. If the status item is missing, the cause is likely the macOS menu bar overflow, not the app; check with fewer menu bar items.

Definition of done: checks 1–5 pass, README explains how to enable the exact Claude % in two steps, and NOTES.md lists anything that deviated.
