#!/bin/bash
# Creates, once, a stable local code-signing identity and prints its name.
#
# Why this exists: macOS ties the Screen Recording permission to the app's code signature. An ad-hoc
# signature changes with every build, so the permission would be lost after each rebuild. A self-signed
# certificate that stays the same keeps the designated requirement ("identifier + certificate hash")
# identical, and the permission survives.
#
# The private key lives in its own keychain, so builds never prompt for the login keychain. The keychain
# password is generated here, kept in a file only you can read, and never leaves this machine.
#
# Environment:
#   GIFWINK_TRUST_CERT=0   skip marking the certificate as trusted for code signing (default: 1).
set -euo pipefail

NAME="${GIFWINK_IDENTITY_NAME:-Gifwink Local Codesign}"
KEYCHAIN="${GIFWINK_KEYCHAIN:-$HOME/Library/Keychains/gifwink-codesign.keychain-db}"
CONFIG_DIR="${GIFWINK_CONFIG_DIR:-$HOME/.config/gifwink}"
PASSFILE="$CONFIG_DIR/codesign-keychain-password"

mkdir -p "$CONFIG_DIR"
chmod 700 "$CONFIG_DIR"
if [ ! -f "$PASSFILE" ]; then
  (umask 077 && openssl rand -hex 24 >"$PASSFILE")
fi
TMPDIRS=()
cleanup() { if [ "${#TMPDIRS[@]}" -gt 0 ]; then rm -rf "${TMPDIRS[@]}"; fi; }
trap cleanup EXIT
PASS="$(cat "$PASSFILE")"
export GIFWINK_P12_PASS="$PASS"

if [ ! -f "$KEYCHAIN" ]; then
  security create-keychain -p "$PASS" "$KEYCHAIN"
  security set-keychain-settings -lut 21600 "$KEYCHAIN"
fi
security unlock-keychain -p "$PASS" "$KEYCHAIN" >/dev/null

if ! security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" >/dev/null; then
  TMP="$(mktemp -d)"
  TMPDIRS+=("$TMP")
  openssl req -x509 -newkey rsa:2048 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -days 3650 -nodes \
    -subj "/CN=$NAME" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1
  # OpenSSL 3 needs -legacy so that macOS can import the file; LibreSSL (the system one) has no such flag.
  if ! openssl pkcs12 -export -out "$TMP/cert.p12" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -passout env:GIFWINK_P12_PASS -legacy >/dev/null 2>&1; then
    openssl pkcs12 -export -out "$TMP/cert.p12" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
      -name "$NAME" -passout env:GIFWINK_P12_PASS >/dev/null
  fi
  security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$PASS" -f pkcs12 -A >/dev/null
fi

# codesign only uses identities that the system trusts for code signing. This asks macOS once
# (it shows its own authorization dialog; nothing is typed into a script).
if [ "${GIFWINK_TRUST_CERT:-1}" = "1" ] \
  && ! security find-identity -v -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" >/dev/null; then
  TMP="$(mktemp -d)"
  TMPDIRS+=("$TMP")
  security find-certificate -c "$NAME" -p "$KEYCHAIN" >"$TMP/cert.pem"
  security add-trusted-cert -d -r trustRoot -p codeSign \
    -k "$HOME/Library/Keychains/login.keychain-db" "$TMP/cert.pem"
fi

security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" \
  -D "Imported Private Key" "$KEYCHAIN" >/dev/null 2>&1 || true
printf '%s\n' "$NAME"
