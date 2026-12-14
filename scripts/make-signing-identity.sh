#!/bin/bash
# One-time: create a local self-signed code-signing identity in its own keychain, so every
# rebuild of CallRecorder has the same designated requirement and keeps the Screen Recording
# and Microphone permissions. Never leaves this Mac; nothing goes in the repo.
set -euo pipefail
S="$HOME/Library/Application Support/CallRecorder/signing"
[ -f "$S/identity" ] && { echo "identity exists: $(cat "$S/identity")"; exit 0; }
mkdir -p "$S"; chmod 700 "$S"; cd "$S"
# The private key exists outside the keychain only while this runs, even if a step fails.
trap 'rm -f id.p12 key.pem' EXIT
cat > cert.cnf <<'C'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=CallRecorder Local Signing
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
C
openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -config cert.cnf 2>/dev/null
PW=$(openssl rand -hex 16); echo "$PW" > kcpass; chmod 600 kcpass key.pem
openssl pkcs12 -export -inkey key.pem -in cert.pem -out id.p12 -passout pass:"$PW" -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey key.pem -in cert.pem -out id.p12 -passout pass:"$PW"
KC="$S/callrecorder.keychain-db"
# A run that failed half-way leaves a keychain without an identity file: start over from scratch.
security delete-keychain "$KC" 2>/dev/null || true; rm -f "$KC"
security create-keychain -p "$PW" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$PW" "$KC"
security import id.p12 -k "$KC" -P "$PW" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$PW" "$KC" >/dev/null
# Written last: its presence means the identity is complete (install.sh checks for it).
openssl x509 -in cert.pem -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' > identity.tmp && mv identity.tmp identity
echo "created identity $(cat identity)"
