#!/bin/bash
# make-identity.sh: once per Mac that builds the app. Makes a certificate of its own, so that macOS sees every build as the same
# app and keeps its permissions. Without one each build is a stranger. It proves nothing to other Macs: for that Apple's is needed.
# The certificate and its key stay in a keychain of their own on this Mac. scripts/make-app.sh finds it by itself.
set -euo pipefail
NAME="Open Dive Local Signing"; KEYCHAIN="$HOME/Library/Keychains/open-dive-signing.keychain-db"; PASSWORD_FILE="$HOME/Library/Application Support/open-dive-signing"
if security find-identity "$KEYCHAIN" 2>/dev/null | grep -q "$NAME"; then echo "there is one already"; exit 0; fi
umask 077
PASSWORD="$(openssl rand -hex 24)"; echo "$PASSWORD" > "$PASSWORD_FILE"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/request.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = signing
prompt = no
[name]
CN = $NAME
[signing]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/request.conf" -keyout "$WORK/key.pem" -out "$WORK/certificate.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/certificate.pem" -name "$NAME" -passout "pass:$PASSWORD" -out "$WORK/both.p12"
security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN" # does not lock by itself
security import "$WORK/both.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null
# codesign looks only in keychains of the list. The ones that are there stay.
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
echo "made: $NAME"
