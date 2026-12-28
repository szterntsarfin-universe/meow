#!/bin/bash
# Removes Meow: its hooks, the app, its settings and its list of sessions. Claude is left alone.
set -euo pipefail
cd "$(dirname "$0")"
python3 scripts/meow_hooks.py --remove
rm -f "$HOME/.claude/hooks/meow-hook.sh" "$HOME/.claude/hooks/meow-ask.sh"
pkill -x Meow 2>/dev/null || true
for _ in $(seq 1 25); do pgrep -x Meow >/dev/null || break; sleep 0.2; done
rm -rf "$HOME/Applications/Meow.app" "$HOME/Library/Application Support/Meow"
defaults delete local.meow.beta 2>/dev/null || true
tccutil reset Accessibility local.meow.beta >/dev/null 2>&1 || true
bash scripts/local-signing.sh --remove >/dev/null 2>&1 || true
echo "Meow is removed. If you added its Chrome extension, remove it in chrome://extensions."
