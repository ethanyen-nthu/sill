#!/bin/bash
# Signs an app with a key that stays on this Mac, so macOS keeps its permissions from one build to the next.
#   ./sign.sh Sill.app workfolder
# The key is made once and kept in its own keychain. If anything goes wrong, the app is signed the plain way.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
APP="$1"; TEMP="$2"
KEEP="${SILL_SIGNING:-$HOME/Library/Application Support/Sill/signing}"
CHAIN="$KEEP/sill.keychain-db"

make_key() {
  umask 077
  mkdir -p "$KEEP" && openssl rand -hex 24 >"$KEEP/password" || return 1
  local pass; pass="$(cat "$KEEP/password")"
  printf '[req]\ndistinguished_name=n\nx509_extensions=e\nprompt=no\n[n]\nCN=Sill on this Mac\n[e]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' >"$TEMP/key.conf"
  openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$TEMP/key.conf" -keyout "$TEMP/key.pem" -out "$TEMP/cert.pem" 2>"$TEMP/openssl.txt" &&
    openssl pkcs12 -export -inkey "$TEMP/key.pem" -in "$TEMP/cert.pem" -out "$TEMP/key.p12" -passout "pass:$pass" &&
    security create-keychain -p "$pass" "$CHAIN" &&
    security set-keychain-settings "$CHAIN" &&
    security unlock-keychain -p "$pass" "$CHAIN" &&
    security import "$TEMP/key.p12" -k "$CHAIN" -P "$pass" -T /usr/bin/codesign >/dev/null &&
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$CHAIN" >/dev/null &&
    cp "$TEMP/cert.pem" "$KEEP/cert.pem"
}

lasting() {
  [ -f "$KEEP/cert.pem" ] || make_key || return 1
  security unlock-keychain -p "$(cat "$KEEP/password")" "$CHAIN" || return 1
  local name; name="$(openssl x509 -in "$KEEP/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
  # codesign only finds keys in keychains on the search list, so this one joins it for a moment. The others stay on it throughout.
  local others=() line
  while IFS= read -r line; do
    line="${line#*\"}"; line="${line%\"*}"
    [ -n "$line" ] && [ "$line" != "$CHAIN" ] && others+=("$line")
  done < <(security list-keychains -d user)
  [ ${#others[@]} -gt 0 ] || return 1
  security list-keychains -d user -s "${others[@]}" "$CHAIN" || return 1
  codesign --force --sign "$name" --keychain "$CHAIN" "$APP" && codesign --verify "$APP"
  local result=$?
  security list-keychains -d user -s "${others[@]}"
  return $result
}

lasting || { echo "Signing the plain way"; codesign --force --sign - "$APP"; }
