#!/bin/bash
# Claude Code's PermissionRequest hook -> Meow. Claude shows its own question meanwhile, and whichever is answered
# first counts. This prints the answer given on Meow's card, or nothing: then only Claude's own question counts.
port="${MEOW_PORT:-47824}"
(exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null || exit 0 # Meow is not running
# (exec: when this hook is stopped, curl stops with it, and Meow takes the card away.)
exec curl -s -f --noproxy '*' -X POST "http://127.0.0.1:$port/ask" \
  -H "Content-Type: application/json" -H "X-Meow: 1" -H "Expect:" \
  -H "X-App-Bundle: ${__CFBundleIdentifier:-}" -H "X-Term-Program: ${TERM_PROGRAM:-}" \
  -H "X-Entrypoint: ${CLAUDE_CODE_ENTRYPOINT:-}" \
  -H "X-Hook-Parent: $PPID" \
  --data-binary @- 2>/dev/null
