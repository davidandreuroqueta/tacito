#!/bin/bash
set -euo pipefail
N="Tacito Local"
K=~/Library/Keychains/login.keychain-db
if grep -q "$N" <<<"$(security find-identity -v -p codesigning)"; then echo "Certificate \"$N\" already exists"; exit 0; fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
if security find-certificate -c "$N" -p "$K" > "$T/cert.pem" 2>/dev/null && [ -s "$T/cert.pem" ]; then
  echo "The certificate is already in the keychain but not trusted: only trusting it is missing."
else
  cat > "$T/cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $N
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CFG
  /usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes -keyout "$T/key.pem" -out "$T/cert.pem" -config "$T/cfg" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$T/key.pem" -in "$T/cert.pem" -out "$T/cert.p12" -passout pass:tacito -name "$N"
  security import "$T/cert.p12" -k "$K" -P tacito -T /usr/bin/codesign -T /usr/bin/security
fi
echo "macOS will ask for your login password in a window to trust the certificate."
security add-trusted-cert -r trustRoot -p codeSign -k "$K" "$T/cert.pem"
security find-identity -v -p codesigning | grep "$N" && echo "Certificate ready. Next: scripts/build-app.sh"
