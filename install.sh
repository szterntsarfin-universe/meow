#!/bin/bash
# Builds Meow, puts it in ~/Applications, connects it to Claude Code and starts it. bash uninstall.sh undoes it all.
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/Meow.app"
who() { codesign -d -r- "$APP" 2>/dev/null | sed -n "s/^.*designated => //p"; }
BEFORE="$(who || true)"
bash scripts/bundle.sh "$APP"
mkdir -p "$HOME/.claude/hooks"
cp scripts/meow-hook.sh scripts/meow-ask.sh "$HOME/.claude/hooks/"
chmod +x "$HOME/.claude/hooks/meow-hook.sh" "$HOME/.claude/hooks/meow-ask.sh"
python3 scripts/meow_hooks.py
# (-a: also when Meow itself runs this, to update. Without it they pass over the program that started them.)
pkill -a -x Meow 2>/dev/null || true
for _ in $(seq 1 25); do pgrep -a -x Meow >/dev/null || break; sleep 0.2; done
# (Each build is a new app to macOS, unless scripts/local-signing.sh was run: an old Accessibility switch no longer
# applies, so the app can ask cleanly.)
[ -n "$BEFORE" ] && [ "$BEFORE" = "$(who)" ] || tccutil reset Accessibility local.meow.beta >/dev/null 2>&1 || true
open "$APP"
echo "Done. Meow is at the edge of your screen. To remove it: bash uninstall.sh"
