#!/bin/bash
# Optional: a signing certificate made on this Mac, for this Mac only. With it every build of Meow is the same app
# to macOS, so its Accessibility switch stays on when Meow is installed again. (Without it each build is a new app.)
# It lives in a keychain of its own; that keychain's password is an item of the login keychain. Nothing leaves the Mac.
#   bash scripts/local-signing.sh            makes it (once)
#   bash scripts/local-signing.sh --sign X   signs X with it; fails when there is none
#   bash scripts/local-signing.sh --remove   takes it all away
set -euo pipefail
NAME="Meow Local Signing"
KEYS="$HOME/Library/Keychains/meow-signing.keychain-db"
others() { security list-keychains -d user | sed 's/^ *"//; s/"$//' | grep -vxF "$KEYS" || true; }
password() { security find-generic-password -a meow -s "$NAME" -w 2>/dev/null; }
listed() { # sets the user's keychain list: what was there, and with "with" Meow's own
  local all=() k
  while IFS= read -r k; do [ -n "$k" ] && all+=("$k"); done < <(others)
  [ "$1" = with ] && all+=("$KEYS")
  [ ${#all[@]} -gt 0 ] && security list-keychains -d user -s "${all[@]}"
}
case "${1:-}" in
--sign)
  [ -f "$KEYS" ] || exit 1
  security unlock-keychain -p "$(password)" "$KEYS"
  trap 'security lock-keychain "$KEYS"' EXIT
  ID="$(security find-identity "$KEYS" | grep -F "$NAME" | grep -oE "[0-9A-F]{40}" | head -1)"
  codesign --force --sign "$ID" "$2"
  ;;
--remove)
  listed without
  [ -f "$KEYS" ] && security delete-keychain "$KEYS"
  security delete-generic-password -a meow -s "$NAME" >/dev/null 2>&1 || true
  ;;
"")
  [ -f "$KEYS" ] && { echo "Meow's certificate is there already."; exit 0; }
  WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT; chmod 700 "$WORK"
  PASS="$(/usr/bin/openssl rand -hex 24)"
  printf '[req]\ndistinguished_name=d\nx509_extensions=e\nprompt=no\n[d]\nCN=%s\n[e]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$NAME" > "$WORK/c.cnf"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$WORK/k.pem" -out "$WORK/c.pem" -config "$WORK/c.cnf" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$WORK/k.pem" -in "$WORK/c.pem" -out "$WORK/i.p12" -passout "pass:$PASS" -name "$NAME"
  security create-keychain -p "$PASS" "$KEYS"
  security add-generic-password -U -a meow -s "$NAME" -w "$PASS"
  security unlock-keychain -p "$PASS" "$KEYS"
  security import "$WORK/i.p12" -k "$KEYS" -P "$PASS" -x -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYS" >/dev/null 2>&1
  security set-keychain-settings -l "$KEYS"
  listed with
  security lock-keychain "$KEYS"
  echo "Meow's certificate is made."
  ;;
esac
