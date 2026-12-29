#!/bin/bash
# Claude Code hook -> Meow. Tells the app what a session is doing. Prints nothing and never blocks Claude.
# (--noproxy: it stays on this Mac, whatever proxy the terminal uses.)
# With the argument "codex" (Codex's hooks.json) the event is marked as Codex's.
from=()
[ "${1:-}" = "codex" ] && from=(-H "X-Meow-Source: codex")
curl -s -m 1 --noproxy '*' -X POST "http://127.0.0.1:${MEOW_PORT:-47824}/event" \
  -H "Content-Type: application/json" -H "X-Meow: 1" -H "Expect:" \
  -H "X-App-Bundle: ${__CFBundleIdentifier:-}" -H "X-Term-Program: ${TERM_PROGRAM:-}" \
  -H "X-Entrypoint: ${CLAUDE_CODE_ENTRYPOINT:-}" \
  ${from[@]+"${from[@]}"} --data-binary @- >/dev/null 2>&1
exit 0
