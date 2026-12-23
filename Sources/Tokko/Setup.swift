import Foundation

/// One-click setup: installs the statusline tee into ~/.claude/settings.json (wrapping any existing statusline).
/// The script is embedded so a downloaded .app needs no repo checkout.
let teeScript = """
#!/bin/bash
# Tokko: keeps only rate_limits and the context % from Claude Code's statusline JSON. Extra args = original statusline command.
in=$(cat)
dir="$HOME/Library/Application Support/Tokko"
out=$(printf '%s' "$in" | jq -c 'select(.rate_limits != null) | {written_at: (now | floor), rate_limits}' 2>/dev/null)
if [ -n "$out" ]; then
  umask 077
  mkdir -p "$dir" && tmp=$(mktemp "$dir/.tmp.XXXXXX") && printf '%s\\n' "$out" > "$tmp" && mv "$tmp" "$dir/claude-rate-limits.json"
fi
ctx=$(printf '%s' "$in" | jq -c 'select(.context_window.used_percentage != null) | {written_at: (now | floor), used_percentage: .context_window.used_percentage}' 2>/dev/null)
if [ -n "$ctx" ]; then
  umask 077
  mkdir -p "$dir" && tmp=$(mktemp "$dir/.tmp.XXXXXX") && printf '%s\\n' "$ctx" > "$tmp" && mv "$tmp" "$dir/claude-context.json"
fi
[ $# -gt 0 ] && printf '%s' "$in" | /bin/sh -c "$*"
exit 0
"""

func shq(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

/// Brings an already installed script up to date with this version of the app. Installs nothing.
func refreshClaudeHook(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
    let script = home.appendingPathComponent("Library/Application Support/Tokko/statusline-tee.sh")
    guard let installed = try? String(contentsOf: script, encoding: .utf8), installed != teeScript else { return }
    // Written in place: an atomic write would replace the file and drop its executable bit.
    try? teeScript.write(to: script, atomically: false, encoding: .utf8)
}

/// Returns nil on success (or already installed), else an error message.
func enableClaudeHook(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
    let fm = FileManager.default
    let dir = home.appendingPathComponent("Library/Application Support/Tokko")
    let script = dir.appendingPathComponent("statusline-tee.sh")
    let settings = home.appendingPathComponent(".claude/settings.json")
    do {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try teeScript.write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        var obj: [String: Any] = [:]
        if fm.fileExists(atPath: settings.path) {
            guard let o = try JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any]
            else { return "~/.claude/settings.json is not a JSON object" }
            obj = o
        } else { try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true) }
        let old = (obj["statusLine"] as? [String: Any])?["command"] as? String
        if old?.contains("statusline-tee.sh") == true || old?.contains("claude-statusline-tee.sh") == true { return nil }
        if fm.fileExists(atPath: settings.path) {
            let bak = settings.appendingPathExtension("tokko-backup")
            if !fm.fileExists(atPath: bak.path) { try fm.copyItem(at: settings, to: bak) }
        }
        obj["statusLine"] = ["type": "command", "command": shq(script.path) + (old.map { " " + shq($0) } ?? "")]
        try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]).write(to: settings, options: .atomic)
        return nil
    } catch { return error.localizedDescription }
}
