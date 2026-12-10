#!/usr/bin/env bash
#
# Creates a self-signed code-signing identity in your login keychain.
#
# ---------------------------------------------------------------------------
# READ THIS FIRST: signing Hark with this identity breaks calendar access.
#
#   tccd evaluates code signatures as root, and `security add-trusted-cert`
#   without -d writes to the *user* trust domain, which root never sees. From
#   tccd's side the chain is untrusted, so it silently declines to create a TCC
#   entry: no prompt, no error, requestFullAccessToEvents just returns false.
#   `codesign --verify -R='anchor trusted'` passes as your user, which hides
#   the problem until the app cannot read a calendar.
#
#   Ad-hoc signing does not have this problem, and TCC has been observed to
#   keep Hark's grant across repeated rebuilds, so bundle.sh defaults to it.
#
#   To use this identity anyway, also trust it in the admin domain:
#     security find-certificate -c "Hark Dev" -p > /tmp/hark-dev.pem
#     sudo security add-trusted-cert -d -r trustRoot -p codeSign \
#       -k /Library/Keychains/System.keychain /tmp/hark-dev.pem
#   That path is untested.
# ---------------------------------------------------------------------------
#
# This creates a local development certificate only. It is not a Developer ID,
# it will not let you distribute Hark to anyone else, and it is trusted only on
# this machine for this user.
#
# What it changes on your system:
#   1. Adds a private key + certificate to ~/Library/Keychains/login.keychain-db
#   2. Marks that certificate as trusted for code signing, for your user only
#
# Both prompt for your login password. To undo, delete the "Hark Dev"
# certificate in Keychain Access.
#
# Usage:  Scripts/make-signing-cert.sh ["Identity Name"]

set -euo pipefail

IDENTITY="${1:-Hark Dev}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$IDENTITY"; then
  echo "Identity '$IDENTITY' already exists — nothing to do."
  echo
  echo "Build with it:  HARK_SIGN_IDENTITY='$IDENTITY' Scripts/bundle.sh release"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
TRANSIENT_PW="$(openssl rand -hex 16)"

echo "==> Generating a code-signing certificate for '$IDENTITY'"
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -subj "/CN=$IDENTITY" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null

# macOS's Security framework cannot read the PKCS#12 that OpenSSL 3+ writes by
# default -- it uses AES-256 with a SHA-256 MAC, and the import fails with
# "MAC verification failed during PKCS12 import (wrong password?)", which reads
# like a password problem but isn't. Pinning the older PBE algorithms produces
# a container macOS accepts. Both LibreSSL and OpenSSL understand these flags.
#
# The password is transient: it exists only to get the key from this file into
# the keychain, and the file is deleted on exit.
openssl pkcs12 -export -out "$TMP/identity.p12" \
  -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -passout pass:"$TRANSIENT_PW" \
  -macalg sha1 -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES 2>/dev/null

echo "==> Importing into your login keychain (will prompt)"
security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$TRANSIENT_PW" \
  -T /usr/bin/codesign -T /usr/bin/security >/dev/null

echo "==> Trusting it for code signing (will prompt)"
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"

echo
echo "==> Verifying"
if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$IDENTITY"; then
  echo "    '$IDENTITY' is present and valid for code signing."
else
  echo "    WARNING: '$IDENTITY' did not come out valid." >&2
  echo "    It may be imported but untrusted. Check with:" >&2
  echo "      security find-identity -p codesigning" >&2
  exit 1
fi
echo
echo "Now build a stably signed app:"
echo "  HARK_SIGN_IDENTITY='$IDENTITY' Scripts/bundle.sh release"
echo "  Scripts/install.sh"
echo
echo "The first codesign run may ask for keychain access — choose Always Allow"
echo "so later builds don't prompt."
