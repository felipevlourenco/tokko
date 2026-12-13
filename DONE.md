# DONE — TokensLeft (macOS menu bar app)

## What was made

A menu bar app, `TokensLeft`. The bar shows a gauge icon and the lowest `% left` over all agents' rate-limit windows (5 h and 7 d), or `—` if no agent has an exact number. Click it: a 320 pt popover with one card per code agent (Claude Code, Codex CLI), worst first. Each card has `% left`, a bar, window reset times, fresh tokens used in the window, an `exact` or `estimate` tag, and Quit in the footer.

- **Codex**: exact out of the box (reads `rate_limits` from `~/.codex/sessions`).
- **Claude Code**: exact after a 2-step setup (statusline tee script, see README). Until then: an estimate row (tokens in the estimated 5 h block, no %).
- Local files only. No network, no credentials, no secrets. Nothing outside this folder was changed.

## Try it

```sh
scripts/build-app.sh && open build/TokensLeft.app     # look at the menu bar, click the gauge
swift run TokensLeft --print                          # same data as text (no UI)
```

For exact Claude %: README → "Enable the exact Claude %, two steps".

## What was checked, and how

| Check | Result |
|---|---|
| `swift test` | 19 tests pass: Codex percent/idle/slot-swap/model-specific limits/token deltas; Claude dedupe, cache reads excluded, 10 h look-back, block math; tee valid/expired/stale/absent/garbage; formatting |
| `--print` vs real data | runs in ~0.12 s. Codex: `% left` (88 and 95) equals `100 − used_percent` from `jq`; fresh tokens equal an independent jq delta sum (190876 = 190876). Claude estimate: 309797 = jq `unique_by([id, requestId])` sum over the same window |
| Tee script (temp HOME) | output has only `written_at` + `rate_limits`, mode 600; payload without `rate_limits` and garbage leave the file untouched; pass-through to an existing statusline works; no temp files left |
| `--snapshot` | `build/popover.png` rendered and read: cards, bars, text fit in 320 pt (a bar overflow was found and fixed). A synthetic-HOME run (`build/popover-synthetic.png`) shows both agents as exact with colours |
| Bundle + launch | `build/TokensLeft.app` exists, `LSUIElement` true, bundle id `local.tokensleft`, `codesign -v` ok; launched with `open`, alive after 6 s, 0 % CPU, ~90 MB, no crash report; quit afterwards |
| No network / secrets grep | `grep -rEn 'URLSession\|NWConnection\|Keychain\|SecItem\|\.env\b' Sources scripts` prints nothing |

## What is left

- **Morning glance (could not be automated: Accessibility permission denied for `osascript`):** confirm the gauge + `NN%` shows in the live menu bar and the popover opens on click. If missing, the menu bar is probably full (macOS hides overflow); free a slot.
- Enable the Claude tee (README) to get an exact Claude %. I did not edit `~/.claude/settings.json`.
- Not built (out of scope per SPEC): Cursor/Gemini and other agents, context-window gauge, alerts, launch at login, notarization, universal binary.
- Nothing is committed or pushed. Review `NOTES.md` → "Deviations from SPEC.md" (8 small items) and "Decisions that could change what you get" (e.g. "window" = rate-limit window, headline is a percent not a token count).
