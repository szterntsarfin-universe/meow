#!/bin/bash
# Builds and runs Meow's own test in a throwaway home (see selftest/main.swift). Arguments go to it.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build 2>&1 | tail -1
BIN="$(swift build --show-bin-path)"
OUT="$PWD/.build/selftest"; mkdir -p "$OUT"
FILES=(); for f in Sources/Meow/*.swift; do [ "$(basename "$f")" = main.swift ] || FILES+=("$f"); done
rm -f "$OUT/meow-selftest"
swiftc -swift-version 5 -Onone -module-name MeowSelfTest -F "$BIN" -framework Sparkle -Xlinker -rpath -Xlinker "$BIN" \
  "${FILES[@]}" scripts/selftest/main.swift -o "$OUT/meow-selftest" 2>&1 | grep -E "error:" || true
[ -x "$OUT/meow-selftest" ] || { echo "the test did not build"; exit 1; }
[ "${1:-}" = "--build-only" ] && exit 0
HOME_DIR="$(mktemp -d)"; trap 'rm -rf "$HOME_DIR"; defaults delete meow-selftest 2>/dev/null || true' EXIT
MEOW_HOME="$HOME_DIR" MEOW_PORT="${MEOW_PORT:-48931}" MEOW_SCRIPTS="$PWD/scripts" "$OUT/meow-selftest" "$@"
