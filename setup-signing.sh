#!/bin/bash
# One-time setup: make a self-signed code-signing certificate ("District Dev") in its own
# keychain. Signing every build with the same certificate keeps the Accessibility
# permission across rebuilds; ad-hoc signatures lose it each time.
#
# The keychain holds nothing but this throwaway development certificate, so its password
# is not a secret. To undo: security delete-keychain "$KEYCHAIN"
set -euo pipefail

IDENTITY="District Dev"
KEYCHAIN="$HOME/Library/Keychains/district-signing.keychain-db"
KEYCHAIN_PASSWORD="district"

if security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "✓ signing certificate already set up"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = District Dev
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

# The system LibreSSL writes a .p12 that the macOS keychain can read.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$IDENTITY" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$WORK/identity.p12" -passout pass:district

[ -f "$KEYCHAIN" ] || security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"   # no auto-lock timeout
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P district -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null

# Add the keychain to the user's search list (keeping the ones already there).
EXISTING=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%\"}"; line="${line#\"}"
  [ -n "$line" ] && EXISTING+=("$line")
done < <(security list-keychains -d user)
if [ "${#EXISTING[@]}" -eq 0 ]; then
  echo "✗ could not read the keychain search list; leaving it unchanged" >&2
  exit 1
fi
if ! printf '%s\n' "${EXISTING[@]}" | grep -qxF "$KEYCHAIN"; then
  security list-keychains -d user -s "${EXISTING[@]}" "$KEYCHAIN"
fi

echo "✓ created signing certificate \"$IDENTITY\" in $KEYCHAIN"
