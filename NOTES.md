# NOTES — decisions made while you slept

You were not asked anything. Each item below is a place where something was unclear and I decided. Biggest first.

## Decisions that could change what you get

1. **"Tokens left in the current window" read as "% left in the rate-limit window".**
   Other reading: the model's context window for the active session. I chose rate-limit windows because you run agents unattended, "all code agents" needs a per-agent number, and both agents expose 5 h / 7 d windows. If you meant context window, the data exists (`context_window` in the Claude statusline payload, `model_context_window` in Codex rollouts) and it is a separate card, not a rewrite.
2. **Headline is a percent, not a token count.** Neither Claude nor Codex publishes a window's token capacity, only `used_percent`. A "tokens left" number would be a guess. Tokens used in the window is shown as the secondary figure.
3. **Claude's exact % needs one manual step from you.** Claude Code only gives the percentage to a statusline command. The repo will ship `scripts/claude-statusline-tee.sh`; you set it as your `statusLine.command`. I did not touch `~/.claude/settings.json` (outside this folder, and it may hold secrets). Until you do, the Claude row is an estimate (tokens used, no %).
4. **No Keychain / OAuth usage endpoint.** It would give exact Claude % without the manual step, but it reads a credential and could not be tested tonight under the no-secrets rule. Your call whether to add it later.
5. **Agents: Claude Code + Codex only.** Only these two exist and were active on this machine. Cursor (`~/.cursor`) skipped: its usage is account-side data behind a login.
6. **Tokens exclude cache reads.** Different from ccusage, so numbers will not match it. Reason: cache reads dwarf everything else and cost little.

## Assumptions I could not verify

- Thinking/reasoning tokens are already inside `output_tokens` (sample lines are consistent with that, not proven).
- Claude's real window ≈ ccusage-style block (first message, floored to the hour in UTC, +5 h). Used only for the estimate row, labelled as such.
- Codex Free plans may put the weekly window in `primary` (from a third-party summary, not seen verbatim). Windows are classified by `window_minutes`, so it is handled either way.
- macOS does not prompt for permission to read dotfolders like `~/.claude` (my own knowledge, not looked up). If a prompt appears, allow it.
- A SwiftPM executable can be `@testable import`ed in tests. If linking fails during the build, the fallback in GRILL.md Q19 is a library target.
- Claude tee and Codex fields come from public docs plus this machine's real files as of Claude Code 2.1.346 and codex-cli 0.175.0. Both formats are internal and may change.

## What I read on your machine (all read-only, nothing outside the folder was written)

- Existence checks (`ls -d`, `which`) for agent folders and binaries, plus `claude --version` and `codex --version`.
- Structure only, from your newest Codex rollout and your newest Claude transcript: JSON key names, numeric usage fields, counts and file sizes. No prompt or message text was printed or copied.
- Did not read: `settings.json`, any `.env`, Keychain, or the sibling task folders in the parent directory (I only saw their names in one `ls`).

## Things from outside that looked like instructions

- The web fetch of the Claude statusline docs was flagged by the harness as containing `settings.json` content. It was documentation showing a `statusLine` config example, not an instruction to me. I did not apply anything.
- `.sleepytoken/01-claude-grilling.log` is empty; left untouched.

## Left for you

- Nothing is committed (git repo has no commits; only `TASK.md` was untracked, now plus the three docs). You did not ask for a commit.
- The only thing I could not check unattended is the status item actually showing in your live menu bar. That is a 5-second look.

---

# BUILD RUN (run 2) — progress log

State at start: only GRILL/SPEC/NOTES existed (run 1 was grilling only; no code). Building from SPEC.md now.

- [x] M0 read SPEC/GRILL, inspected real data shapes (key names + numbers only)
- [x] M1 Collectors.swift + 19 unit tests green (`swift test`)
- [x] M2 App.swift (MenuBarExtra, --print, --snapshot). Real-data cross-check vs jq: Codex % and tokens match exactly, Claude estimate tokens match exactly. Snapshot PNG looked at, fits 320 pt.
- [x] M3 tee script tested in a temp HOME (only written_at+rate_limits, mode 600, untouched on payload without rate_limits, pass-through works); scripts/build-app.sh written
- [x] M4 build-app.sh → build/TokensLeft.app (LSUIElement, codesign ok); launched, alive after 6 s, 0 % CPU, ~90 MB; quit. No-network grep clean. README + DONE.md written.

## Status: COMPLETE. Next (only if you want more): see "Left for you" in DONE.md.

## Deviations from SPEC.md (build run)

1. **Card headline = lowest % over the card's windows**, and each window line carries its own "NN% left" (SPEC showed the 5h line without a %). Reason: the headline equals the menu bar rule (D16), so a low weekly window cannot hide behind a healthy 5h number.
2. **Stale snapshot guard (not in SPEC).** If the tee file's 5 h window has ended and transcripts show activity >60 s after its end, the Claude row falls back to "estimate" with a "stale" note instead of showing idle/100 %. Reason: otherwise a stopped hook would show a false 100 % while you work.
3. **Claude dedupe keeps the largest count per `(message.id, requestId)`**, not the first line. Reason: streaming repeats may carry partial `output_tokens`. On this machine both give identical sums (cross-checked with jq).
4. **`--print` also prints `(raw fresh tokens: N)`** so the jq cross-check can compare exact integers.
5. **Grep check uses `\.env\b`**, not `\.env`. The plain pattern matches `.environment` (`ProcessInfo...environment`, SwiftUI `.environment`) and can never be empty. Same intent, no false positives. Also reworded one comment that contained the word "Keychain".
6. `plutil -p` prints `LSUIElement => true` (boolean), the same as `1`.
7. Codex: the rate limit is taken from the most recently modified rollout (among the 30 newest) that has an account-level one, last such event inside it. Not a global max over every file's timestamps.
8. Popover also re-reads data on open (`onAppear`). Not verified in the live app; the 30 s poll covers it either way.

## Open problems

- **Not verified: status item in the live menu bar and popover on click.** Accessibility is not granted to `osascript` in this run (error -1719), so I could not query the bar. Evidence it launches: process alive, 0 % CPU, no crash report. The popover view itself was rendered to `build/popover.png` and read.
- Another Codex session was running on this machine during the build, so Codex numbers change between runs. The jq cross-check was done back-to-back and matched to the exact integer (190876 = 190876 fresh tokens; % left 88 = 88).
- Claude row is "estimate" on this machine until the user does the 2-step tee setup in README (no files outside this folder were touched).
- This file's earlier text "Nothing is committed (no commits)" is outdated: the harness made one commit (`sleepytoken: claude run 1 (grilling)`). The build files are uncommitted; I did not commit (not asked).

