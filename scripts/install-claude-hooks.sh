#!/usr/bin/env bash
# Adds Mochi's opt-in Claude Code hooks (Character Shadow Clones) to
# ~/.claude/settings.json. Adapted from Glance for Mac (MIT).
set -euo pipefail

APP="${MOCHI_APP:-/Applications/Mochi.app}"
HOOK="$APP/Contents/MacOS/mochi-hook"
SETTINGS="${MOCHI_CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

if [[ ! -x "$HOOK" ]]; then
    printf 'Error: %s not found. Install Mochi first or set MOCHI_APP.\n' "$HOOK" >&2
    exit 1
fi
mkdir -p "$(dirname "$SETTINGS")"
[[ -f "$SETTINGS" ]] || printf '{}\n' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.before-mochi"

python3 - "$SETTINGS" "$HOOK" <<'PY'
import json, sys
path, hook = sys.argv[1], sys.argv[2]
with open(path) as f:
    settings = json.load(f)
hooks = settings.setdefault("hooks", {})
events = {
    "SubagentStart": ("*", 10), "SubagentStop": ("*", 10),
    "PermissionRequest": ("*", 10), "Stop": ("*", 10),
    "SessionEnd": ("*", 10), "StopFailure": ("*", 10),
}
for event, (matcher, timeout) in events.items():
    group_list = hooks.setdefault(event, [])
    group = next((g for g in group_list if isinstance(g, dict) and g.get("matcher") == matcher), None)
    if group is None:
        group = {"matcher": matcher, "hooks": []} if event != "Stop" else {"hooks": []}
        group_list.append(group)
    entries = group.setdefault("hooks", [])
    if not any(isinstance(e, dict) and e.get("command") == hook for e in entries):
        entries.append({"type": "command", "command": hook, "timeout": timeout})
with open(path, "w") as f:
    json.dump(settings, f, indent=2, sort_keys=True)
    f.write("\n")
PY
printf 'Added Mochi hooks to %s (backup: %s.before-mochi).\n' "$SETTINGS" "$SETTINGS"
printf 'Restart any running Claude Code sessions to load them.\n'
