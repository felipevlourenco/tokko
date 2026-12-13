# GRILL — macOS menu bar app: tokens left in the current window

Unattended grilling. Every question is asked and answered here. No code was written.
Decisions marked **D#** feed SPEC.md. Anything I had to assume is also in NOTES.md.

## Evidence inventory (cited below as [T1], [M1], [W1]…)

**The user's own words.** TASK.md is one sentence and one pin line. It quotes no notes and no sessions.
`.sleepytoken/01-claude-grilling.log` is empty (0 bytes). So "decide the way their notes suggest" has very little to go on.

- [T1] "a menu bar app (macos) that shows tokens left in the current window (click on it, shows a popover with all code agents usage)". Kind: build.
- [T2] "You pinned this with `sleepytoken pin`." The user runs agents unattended and cares about budget.
- Taste inferred from [T1]: terse, glanceable, one number in the bar, detail on click, "all code agents" (plural, not just one).

**This machine (checked tonight, key names and numbers only, no content read).**

- [M1] macOS 27.0.1, Xcode installed, Swift 6.4.2 (arm64), `jq` at `/usr/bin/jq`.
- [M2] `claude` 2.1.346 and `codex-cli` 0.175.0 are installed. `~/.claude`, `~/.codex`, `~/.cursor` exist. `~/.gemini`, opencode, amp do not exist. `gemini`, `opencode`, `amp`, `aider` are not on PATH. `CLAUDE_CONFIG_DIR` is unset. `~/.config/claude` does not exist.
- [M3] Codex: 12 rollout files, 2 modified in the last 5 h. A real `token_count` line has `payload.rate_limits = {limit_id:"codex", plan_type:"plus", primary:{used_percent:3.0, window_minutes:300, resets_at:<epoch s>}, secondary:{used_percent:3.0, window_minutes:10080, resets_at:<epoch s>}, credits, …}` and `payload.info = {total_token_usage:{input_tokens, cached_input_tokens, cache_write_input_tokens, output_tokens, reasoning_output_tokens, total_tokens}, last_token_usage, model_context_window}`. 10 of 10 `token_count` lines in the newest file had non-null `rate_limits`. `total_tokens` = input + output (input already includes cached).
- [M4] Claude Code: 104 transcript files, 2.0 GB, 22 project dirs, only 3 modified in the last 5 h. Assistant lines carry `message.usage = {input_tokens, cache_creation_input_tokens, cache_read_input_tokens, output_tokens, output_tokens_details.thinking_tokens, …}`, plus `message.id` and `requestId`. In the newest file 6 `(message.id, requestId)` pairs appear on more than one line. The usage objects and the top-level key sets I inspected carry no rate-limit fields.

**Web facts.**

- [W1] Claude Code statusline docs (code.claude.com/docs/en/statusline): the command gets JSON on stdin with `rate_limits.five_hour.{used_percentage 0–100, resets_at epoch s}` and `rate_limits.seven_day.{…}`. Present only for Pro/Max/Ultra, only after the first API response, each window can be absent on its own, and a window is dropped once `resets_at` passes. Runs on each new assistant message, on `/compact`, and every `refreshInterval` seconds if set. Config: `"statusLine": {"type":"command","command":"…","padding":0}` in settings.json.
- [W2] Codex rollout schema (codex-ops `scan.rs` fixtures, lin-guanguo schema doc, abtop): `used_percent` is 0–100, `window_minutes` 300 = 5 h and 10080 = 7 d, `resets_at` is absolute epoch seconds, `rate_limits` can be null on some lines, `limit_id` distinguishes account limits from model-specific ones. [M3] confirms all of it on this machine.
- [W3] ccusage docs: 5-hour blocks; a block starts with the first message after the previous block expires; boundaries are UTC; start floored to the hour (floor is documented by a third-party port, not by ccusage itself); the token limit is user-supplied (`--token-limit N|max`), not an Anthropic figure.
- [W4] Apple docs: `MenuBarExtra` with `.menuBarExtraStyle(.window)` renders "in a popover-like window"; `LSUIElement` in Info.plist hides the Dock icon.
- [W5] Claude docs: transcripts live at `<config dir>/projects/<project>/<session>.jsonl`, subagents in a `subagents/` folder beside them; config dir moves with `CLAUDE_CONFIG_DIR`; transcripts are deleted after `cleanupPeriodDays` (default 30).

## Design tree

```
GOAL: glanceable "how much agent budget is left" in the macOS menu bar + popover per agent
├─ R1 roots ........ Q1 what is "window"  Q2 which agents  Q3 stack  Q4 data boundary
├─ R2 ............. Q5 Codex source  Q6 Claude source  Q7 unit of "left"  Q8 packaging  Q9 popover container
├─ R3 ............. Q10 token def  Q11 Claude estimate  Q12 dedupe  Q13 Codex window tokens
│                   Q14 freshness/idle  Q15 tee install  Q16 title  Q17 popover  Q18 refresh/perf
├─ R4 ............. Q19 layout  Q20 failure/trust  Q21 lifecycle  Q22 verification  Q23 repo hygiene
└─ R5 sweep ....... Q24 time  Q25 plan variants  Q26 config dirs  Q27 Cursor  Q28 permissions
                    Q29 empty state  Q30 bar space  Q31 scope cut line
```

---

## Round 1 — roots (no prerequisites)

**Q1. What does "the current window" mean?** Candidates: (a) the rate-limit window of the plan (Claude's 5-hour window, Codex's 5-hour window); (b) the model's context window of the active session; (c) a calendar window (today, this month).

**A1.** (a), the rate-limit window. **D1.**
Evidence: [T2] the user runs agents overnight and pins things for budget reasons, which points at "how long can I keep going". [T1] says "all code agents usage", and rate-limit windows are the thing every agent has and every agent reports. Context window (b) is per session, so "all agents" would mean a list of sessions, not agents. Both Claude [W1] and Codex [M3] expose a 5-hour window and a 7-day window, so the shared word "window" fits (a) best.
Risk: (b) is a real alternative reading. Not built tonight; recorded in NOTES.md and SPEC out-of-scope. The data for it is in the same files (`context_window` in [W1], `model_context_window` in [M3]), so adding it later is cheap.
Opens: Q5, Q6, Q7.

**Q2. Which agents are "all code agents"?**

**A2.** Claude Code and Codex CLI. **D2.**
Evidence: [M2] those are the two installed and in use today (both have sessions modified in the last 5 h, [M3] [M4]). gemini, opencode, amp, aider are absent. `~/.cursor` exists, but Cursor is an IDE whose usage lives behind an authenticated web API, which means a session credential (see Q4, Q27). Each agent is one function returning the same row type, so a third agent later is one more function and one more line in the list. No plugin system now.
Opens: Q5, Q6, Q17.

**Q3. What stack?** Options: native Swift/SwiftUI, Electron, Python `rumps`, Tauri.

**A3.** Native Swift + SwiftUI `MenuBarExtra`. **D3.**
Evidence: [M1] Swift 6.4.2 and Xcode are present, so no install needed. [W4] `MenuBarExtra` with `.window` style is Apple's own popover-like menu bar API. A menu bar app should idle at ~0 CPU and a few tens of MB; Electron would be ~200 MB for one number. Python `rumps` needs a py2app bundle and a menu-only UI (no custom popover). Name: `TokensLeft` (matches [T1], no personal data in it); bundle id `local.tokensleft`.
Opens: Q8, Q9, Q19.

**Q4. What is the data boundary? Network? Credentials?**

**A4.** Local files only. No network, no Keychain, no tokens, no `.env`. **D4.**
Evidence: Claude's exact usage endpoint needs the OAuth token from the Keychain (a secret), and this unattended run is forbidden from reading secrets, so it could not even be tested tonight. Both agents already write what we need to disk: Codex in rollouts [M3], Claude through the statusline payload [W1] and transcripts [M4]. A tool that watches your budget should not itself need to hold your credentials. The user can opt into the exact-endpoint route later; that is a decision for them, not for a sleeping agent.
Opens: Q5, Q6, Q28.

---

## Round 2 — needs R1

**Q5. Where does Codex's "left" come from?**

**A5.** The newest non-null `payload.rate_limits` in rollout files (`~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`), account-level (`limit_id` nil or `"codex"`). **D5.**
Evidence: [M3] it is on disk, exact, includes `plan_type`, and updates on every turn. Classify windows by `window_minutes` (≤300 → 5 h, else weekly), not by `primary`/`secondary` slot: [W2] (abtop) says Free accounts may put the weekly window in `primary`. That claim is unverified (marked in NOTES.md); classifying by length is correct either way.
Opens: Q10, Q13, Q14.

**Q6. Where does Claude's "left" come from?** Options: (1) OAuth usage endpoint; (2) statusline JSON `rate_limits` captured to a file; (3) estimate from transcripts against a user-set limit; (4) show only tokens used.

**A6.** (2) as the exact path, (4)-style honest estimate as the fallback. Not (1), not (3). **D6.**
Evidence: (1) violates D4. (3) needs a limit number nobody can supply: [W3] says ccusage's limit is user-supplied or "highest previous block", neither is Anthropic's real limit, and [M4] shows no limit field in transcripts. (2) is the only credential-free exact source: [W1] gives `used_percentage` and `resets_at` for 5 h and 7 d. Claude Code runs the statusline command with that JSON on stdin; a 10-line script saves just the `rate_limits` part to `~/Library/Application Support/TokensLeft/claude-rate-limits.json`, and the app reads it. Without that file, the Claude row shows tokens used in the estimated active window and says plainly that exact % is not set up. Never invent a "tokens left" figure.
Opens: Q11, Q14, Q15.

**Q7. Is "left" a token count or a percent?**

**A7.** Percent left is the headline; tokens used in the window is the secondary number. **D7.**
Evidence: [W1] and [M3] both report percentages. Neither agent publishes the window's token capacity, and it is not constant (limits are weighted by model and by load). Dividing tokens used by percent used gives a capacity guess that is noisy at low usage and wrong when usage came from another surface. The user wrote "tokens left"; the honest reading of that is "how much budget is left", which is a percent. Deviation from the literal wording is noted in NOTES.md.
Opens: Q10, Q16, Q17.

**Q8. How is it built and packaged unattended?**

**A8.** SwiftPM package (no `.xcodeproj`) + `scripts/build-app.sh` that runs `swift build -c release`, assembles `build/TokensLeft.app` (binary + generated `Info.plist` with `LSUIElement=true`, `CFBundleIdentifier=local.tokensleft`), and ad-hoc signs it (`codesign -s -`). **D8.**
Evidence: [M1] `swift build` works headless; an Xcode project is a pile of generated XML that is awkward to review and to build unattended. [W4] `LSUIElement` lives in Info.plist, so a bundle is needed to hide the Dock icon (SwiftPM alone makes a bare binary; the wrapper is standard practice, and the script's own output is the check). Ad-hoc signing is enough to launch locally; notarization is out of scope. Deployment target macOS 13 (first with `MenuBarExtra` and `ImageRenderer`). Package tools-version 5.9, Swift 5 language mode, to avoid Swift 6 strict-concurrency churn in a small UI app.
Opens: Q19, Q21, Q22.

**Q9. NSStatusItem + NSPopover, or `MenuBarExtra(.window)`?**

**A9.** `MenuBarExtra(.window)`. **D9.**
Evidence: [W4] Apple describes `.window` as the popover-like presentation. It is ~15 lines versus an AppKit delegate, status item, popover and event monitor for dismissal. Known quirk (Apple forums, [W4] search): with menu-bar auto-hide the bar can hide while the window is open. Cosmetic; accepted, noted.
Opens: Q16, Q17.

---

## Round 3 — needs R2

**Q10. What counts as a token in "tokens used"?**

**A10.** "Fresh" tokens: Claude = `input_tokens + output_tokens + cache_creation_input_tokens`; Codex = `(input_tokens − cached_input_tokens) + output_tokens`. Cache reads are excluded. **D10.**
Evidence: [M3] Codex `input_tokens` already includes cached (500479 input, 445440 cached, total 504039 = input + output), so subtracting cached gives the same "fresh" meaning as Claude's field split. Cache reads are the bulk of volume (Claude sample: 50380 read vs 2 input) and are billed at a fraction; counting them would make the figure meaningless as a usage gauge. ccusage's total includes them, so numbers will differ from ccusage; the popover labels the figure "fresh tokens". Thinking/reasoning tokens are assumed already inside `output_tokens` (sample: thinking 504 < output 1618; Codex reasoning 765 < output 3560), so they are not added again.
This number is informational. The headline % never uses it (Q7).

**Q11. For Claude without the tee file, how is the "current window" estimated?**

**A11.** ccusage-style blocks: take assistant events from the last 10 h, sort by time, start a block at the first event, floor its start to the hour (UTC), end it 5 h later; the next event at or after the end (or a ≥5 h gap) starts a new block; the window is active if `now < end`. Tokens used = the active block's fresh tokens. Percent stays nil. **D11.**
Evidence: [W3] describes exactly this and it is the community-standard approximation of the real window. 10 h look-back (2 × window) is enough to place the start correctly unless activity is unbroken for >10 h; that ceiling is documented in code as a `ponytail:` comment and in SPEC. Only files with mtime in the last 10 h are opened, because [M4] shows 2.0 GB of transcripts of which 3 files are recent.
Opens: Q18.

**Q12. How are duplicates handled?**

**A12.** Count each `(message.id, requestId)` once, globally across all files. **D12.**
Evidence: [M4] observed 6 duplicated pairs in the newest file alone (streaming writes the same usage on several lines), and [W5] says subagent transcripts live in separate files that can repeat parent content. Without dedupe usage would be overcounted several times over. Lines missing either id fall back to counting once per line (never dropped silently).

**Q13. How are "tokens used in the window" computed for Codex?**

**A13.** Per file, walk `token_count` events in order using the cumulative `total_token_usage`; the contribution of an event is `fresh(total_now) − fresh(total_prev)` (unchanged totals contribute 0, negative deltas clamp to 0); only events with timestamp ≥ window start count, where window start = `primary.resets_at − window_minutes·60`. The baseline for the first in-window event is the last event before it. **D13.**
Evidence: [M3] totals are cumulative per session and the same total can repeat on consecutive lines (10 `token_count` lines in a small file), so summing `last_token_usage` naively double counts and summing totals overcounts everything before the window. Files are limited to mtime ≥ window start.

**Q14. How fresh must the data be, and what does "idle" mean?**

**A14.** Every row carries the timestamp the numbers were read at ("as of"). Show it in the popover when older than 2 min. If a window's `resets_at` is in the past, that window is idle: 0% used, 100% left, caption "idle — new window starts with your next message". Never show a stale percent as live. **D14.**
Evidence: [W1] Claude Code itself drops a window once `resets_at` passes, so absence-after-reset is the documented signal. The same limit is shared with other surfaces (claude.ai, desktop) that write no local file, so a percent can be stale for reasons the app cannot see; the "as of" age is the honest disclosure.
Rule for Claude's tee file: valid while `five_hour.resets_at > now`. If the file does not exist → estimate row (Q6). If it exists but the window has passed → idle.

**Q15. How does the Claude tee get installed, given tonight cannot touch `~/.claude/settings.json`?**

**A15.** The repo ships `scripts/claude-statusline-tee.sh` and the README says exactly how to enable it by hand: set `statusLine.command` to the script path. **D15.** Tonight's build does not edit any file outside the project folder.
Evidence: [W1] settings shape. Script behaviour: read stdin; with `jq` keep only `{written_at, rate_limits}` (drops cwd, session id, cost, model); skip the write if `rate_limits` is null so the last good snapshot survives; write to a temp file and `mv` (atomic); `chmod 600`. If extra args are given, run them with the original stdin so an existing statusline keeps working. `jq` is present [M1]. I cannot check whether the user already has a statusLine configured (reading their settings.json is outside the folder and may hold secrets), so pass-through is mandatory, not optional.

**Q16. What does the menu bar title show?**

**A16.** One compact item: a gauge SF Symbol + "NN%" where NN = the lowest "% left" across all rows that have an exact percent, taking, per agent, the lower of its 5 h and 7 d windows. If no agent has an exact percent: "—". Estimate-only rows never drive the title. **D16.**
Evidence: [T1] "shows tokens left" (singular, one glanceable thing). An agent is blocked when any one of its windows hits zero, so min-over-windows is the true constraint, and min-over-agents answers "when do I run out of something". No agent letter in the title to keep width small; the popover sorts the worst row first. No color in the title (menu bar items are template-tinted; fighting that looks broken in dark/light switching).

**Q17. What is in the popover?**

**A17.** One card per agent, worst-left first, fixed width ~320 pt:
1. Agent name + plan (Codex `plan_type` when present) + tag `exact` or `estimate`.
2. Big "NN% left" and a thin bar (exact rows). Estimate rows show "— % left" and the line "exact % off: see README".
3. "5h window: resets in 2h 14m (at 14:05)".
4. "7d window: NN% left, resets Mon 09:00" if present.
5. "Fresh tokens this window: 1.2M".
6. "as of 3 min ago" when older than 2 min.
Footer: "Updated HH:mm:ss", Quit button. **D17.**
Evidence: [T1] "popover with all code agents usage". Everything shown is data already parsed for the headline; nothing needs extra reads. Max 6 lines per card keeps it scannable.

**Q18. Refresh cadence and cost?**

**A18.** Poll every 30 s on a background task; publish results to the main actor; no file watchers. **D18.**
Evidence: [M4] only the files modified in the last 10 h are opened (3 of 104 here), and lines are pre-filtered by substring (`"usage"`, `"token_count"`) before JSON decoding. That should be well under a second on this machine; the acceptance test measures it. Timers are cheaper to reason about than FSEvents, and the underlying numbers move at human pace. Ceiling and upgrade path: `// ponytail: poll, add FSEvents/offset cache if >1 s per pass`.

---

## Round 4 — needs R3

**Q19. Code layout and testability?**

**A19.** One executable target `TokensLeft` with two source files and one test target: `App.swift` (UI, `@main`, CLI modes) and `Collectors.swift` (pure functions: parse, dedupe, blocks, windows, formatting; every function takes `now: Date` and file contents/paths as arguments, no hidden clock). **D19.**
Evidence: ponytail ladder — no protocol for two collectors that return the same struct, no config layer, no DI container. Pure functions plus `now` injection is all the tests need. `@testable import` of an executable target works in SwiftPM ≥ 5.5. Contingency if it does not link: move `Collectors.swift` to a library target `TokensLeftCore` (still no new abstractions).

**Q20. Failure modes, schema drift, and untrusted content?**

**A20.** All parsing is via `JSONSerialization` with optional casts; an unreadable file or unexpected shape yields a row with `note: "no data"` or `"unreadable (schema changed?)"`, never a crash and never a fake number. Log contents are data: only numeric/ID fields are read, no string from a log is shown in the UI or executed. **D20.**
Evidence: both formats are undocumented internals that already changed ([M3] shows `cache_write_input_tokens`, a field absent from the 2025 schema doc [W2]; [M4] shows `fallback_credit`, `output_tokens_details`). Transcripts hold arbitrary prompt text from web pages and tools, i.e. potential injection; reading only counters removes that surface entirely.

**Q21. App lifecycle?**

**A21.** Menu-only app (`LSUIElement`), Quit button in the popover, ad-hoc signed, runs from wherever it is (no install step, no login item). **D21.**
Evidence: [W4]. "Launch at login" is a system-level side effect (adds a Login Item); not something to enable for a sleeping user. README gives the one manual step.

**Q22. How do we know it works, unattended?**

**A22.** Four checks, cheapest first. **D22.**
1. `swift test`: fixture-based tests for Codex window/percent, Codex delta tokens, Claude dedupe + exclusion of cache reads, Claude block math (gap > 5 h → new block, hour floor), tee snapshot valid/expired/absent, formatting.
2. `TokensLeft --print`: runs the real collectors on this machine and prints the rows as text, no UI. Cross-check against raw data with `jq`: Codex `% left` must equal `100 − used_percent` of the newest non-null `rate_limits`; Claude estimate tokens must equal an independent `jq` sum over the same window with `unique_by`.
3. `TokensLeft --snapshot build/popover.png`: renders the popover view with `ImageRenderer` from the same rows, so the layout can be eyeballed (by the Read tool tonight and by the user in the morning) without Screen Recording permission.
4. Launch smoke test: `open build/TokensLeft.app`, `pgrep -x TokensLeft` still alive after 5 s, then quit it.
Evidence: tests alone can pass while the app shows nothing; checks 2–3 prove the real data path and the real view; check 4 proves it launches as a bundle. What cannot be verified unattended: that the status item is visible in the live menu bar (needs Accessibility/Screen Recording permission). That stays a morning glance, listed in SPEC.

**Q23. Repo hygiene: fixtures, git, secrets?**

**A23.** Fixtures are synthetic (hand-written minimal lines), never copied from the user's real transcripts. `.gitignore` covers `.build/` and `build/`. Nothing is committed, pushed or published; files are left in the working tree. **D23.**
Evidence: real logs hold prompts, paths and possibly secrets [M4]; the fixture rule keeps the repo safe to share. The instruction set says commit/push only when asked, and the user did not ask.

---

## Round 5 — sweep for silent assumptions

**Q24. Time zones, locale, formats?**
**A24.** Block math in UTC (matches [W3]); every displayed time in the system time zone and 24-hour or 12-hour per the user's locale via `Date.FormatStyle`. Countdowns as "2h 14m". No localization of strings tonight. **D24.**

**Q25. Plan variants?**
**A25.** Covered by data-driven rows: no `rate_limits` in Claude's payload (API-key or no subscription, per [W1]) → no tee file content → estimate row; Codex without a 5 h window → weekly only; either window absent → that line is omitted. Claude API-key users are explicitly "estimate only". **D25.**

**Q26. Where are the logs, really?**
**A26.** Claude: `$CLAUDE_CONFIG_DIR/projects` if set, else `~/.claude/projects`, plus `~/.config/claude/projects` if it exists (ccusage searches both, [W5]). Codex: `$CODEX_HOME/sessions` if set, else `~/.codex/sessions`. **D26.**
Evidence: [M2] only `~/.claude` exists here; the other two paths are cheap insurance and each is one `if`.

**Q27. Cursor (`~/.cursor` exists)?**
**A27.** Out. **D27.** Cursor usage is account-level server data behind a web session; getting it means reading a credential (breaks D4). No local counters were checked (that would be reading outside the folder for no tonight-value).

**Q28. Sandbox, permissions, entitlements?**
**A28.** Unsandboxed, no entitlements, no network. `~/.claude` and `~/.codex` are not TCC-protected folders, so no permission prompt. **D28.**
Evidence: macOS protects Desktop/Documents/Downloads/Photos etc., not dotfolders in `$HOME`. If a prompt appears on the user's machine anyway, the README names it.

**Q29. What if there is no data at all?**
**A29.** Title "—"; popover says which paths were checked ("no Codex sessions found in ~/.codex/sessions"). No spinner. **D29.**

**Q30. Menu bar space and notch?**
**A30.** Title kept to icon + ≤4 characters ("100%"). If the system hides it for lack of space the app cannot fix that. **D30.** Noted in README, not engineered.

**Q31. Where is the scope line for tonight?**
**A31.** In: everything above. Out: exact Claude % without the tee (needs credentials), other agents, context-window gauge, alerts/notifications, cost in dollars, history graphs, preferences UI, launch at login, notarization/DMG/Homebrew, universal binary, localization, editing the user's agent settings. **D31.** Full list in SPEC.md.
Why: each out-of-scope item either needs a secret, touches system settings outside the folder, or is a feature nobody asked for in [T1]. Ponytail rule: speculative need = skip, say so.

---

## Coverage check

Every branch of the tree was visited: window meaning (Q1) → agents (Q2) → sources (Q5, Q6) → unit (Q7) → counting rules (Q10–Q13) → freshness (Q14) → UI (Q16, Q17) → engineering (Q8, Q9, Q18–Q23) → edge cases (Q24–Q30) → scope (Q31).

Assumptions made without a human (all repeated in NOTES.md): "window" = rate-limit window (Q1); percent instead of token count (Q7); thinking tokens already inside `output_tokens` (Q10); hour-floor-in-UTC blocks match the real Claude window closely enough for an estimate (Q11); Codex Free-plan slot swap unverified (Q5).
