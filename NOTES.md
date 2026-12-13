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
