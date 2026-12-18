#!/bin/bash
set -euo pipefail
umask 077

name="F8Play Local Code Signing"
keychain=$(security default-keychain -d user | sed -E 's/^ *"(.+)"$/\1/')
if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    echo "The local signing certificate already exists. Keep using the existing key."
    exit 0
fi

# Temporary private directory, never inside the project. No changes to trust settings.
work=$(mktemp -d "${TMPDIR:-/tmp}/f8play-sign.XXXXXXXX")
trap 'rm -f "$work/key.pem" "$work/cert.pem" "$work/identity.pem" "$work/profile"; rmdir "$work"' EXIT
cat > "$work/profile" <<'PROFILE'
[req]
distinguished_name=dn
prompt=no
x509_extensions=extensions
[dn]
CN=F8Play Local Code Signing
[extensions]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
subjectKeyIdentifier=hash
PROFILE
openssl req -new -x509 -newkey rsa:3072 -nodes -sha256 -days 3650 \
    -config "$work/profile" -keyout "$work/key.pem" -out "$work/cert.pem"
cat "$work/key.pem" "$work/cert.pem" > "$work/identity.pem"
security import "$work/identity.pem" -f pemseq -k "$keychain" -x -T /usr/bin/codesign
security find-identity -p codesigning "$keychain" | grep -F "$name"
