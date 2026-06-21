#!/usr/bin/env bash
# Create a stable, local, self-signed code-signing identity in the login
# keychain. Signing the app with a STABLE identity (instead of ad-hoc) means its
# TCC permission grants (Accessibility / Screen Recording) survive rebuilds -
# ad-hoc signing changes the code hash every build and silently invalidates them.
#
# Local-only and reversible: delete it later with
#   security delete-certificate -c "VirtualVNC Local Signing"
set -euo pipefail

NAME="VirtualVNC Local Signing"
KEYCHAIN="$(security default-keychain | tr -d ' "')"

if security find-identity -p codesigning -v 2>/dev/null | grep -q "$NAME"; then
  echo "Identity already present: $NAME"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/req.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/req.cnf" >/dev/null 2>&1

# Import cert and key separately as PEM - avoids the OpenSSL-3/macOS PKCS12 MAC
# incompatibility. -A lets codesign use the key without prompting each build.
security import "$TMP/cert.pem" -k "$KEYCHAIN" -A -T /usr/bin/codesign >/dev/null
security import "$TMP/key.pem"  -k "$KEYCHAIN" -A -T /usr/bin/codesign >/dev/null

echo "Created identity: $NAME (in $KEYCHAIN)"
