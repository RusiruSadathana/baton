#!/bin/bash
#
# Creates the self-signed code signing certificate Baton uses to keep a stable
# identity across releases, and prints what CI needs to reuse it.
#
#   ./scripts/make-signing-cert.sh
#
# Why this exists
# ---------------
# An ad-hoc signature (`codesign --sign -`) has no certificate, so the
# designated requirement macOS records is the binary's own hash:
#
#   designated => cdhash H"c319f1..." or cdhash H"079b68..."
#
# Change one byte and that is a different app as far as privacy permissions are
# concerned, which is why Accessibility silently stops working after every
# update. Signing with a certificate — any certificate, including one you make
# yourself — moves the requirement onto the certificate instead:
#
#   designated => identifier "com.baton.Baton" and certificate root = H"bb7736..."
#
# That is stable across rebuilds, so the grant survives an update.
#
# What this does NOT do
# ---------------------
# It does not help with Gatekeeper. A self-signed certificate is not trusted by
# Apple and this build is still not notarized, so the first launch of a new
# install still needs "Open Anyway". Only a paid Developer ID plus notarization
# fixes that. This fixes the re-granting, which is the part users actually
# complain about.
#
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="${BATON_CERT_NAME:-Baton Self-Signed}"
DAYS="${BATON_CERT_DAYS:-3650}"
KEYCHAIN="${BATON_CERT_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
OUTDIR="${BATON_CERT_OUTDIR:-$(mktemp -d)}"
P12_PASSWORD="${BATON_CERT_PASSWORD:-$(openssl rand -base64 24)}"

if security find-identity -p codesigning | grep -q "$NAME"; then
	echo "A certificate named '$NAME' is already in your keychains."
	echo "Delete it in Keychain Access first if you want to start over."
	echo
	echo "Baton will pick it up automatically on the next ./build.sh"
	exit 0
fi

echo "==> Generating a self-signed code signing certificate: $NAME"
openssl req -x509 -newkey rsa:2048 \
	-keyout "$OUTDIR/key.pem" -out "$OUTDIR/cert.pem" \
	-days "$DAYS" -nodes \
	-subj "/CN=$NAME/O=Baton" \
	-addext "basicConstraints=critical,CA:false" \
	-addext "keyUsage=critical,digitalSignature" \
	-addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null

openssl pkcs12 -export \
	-inkey "$OUTDIR/key.pem" -in "$OUTDIR/cert.pem" \
	-out "$OUTDIR/BatonSigning.p12" \
	-passout "pass:$P12_PASSWORD" 2>/dev/null

echo "==> Importing into $KEYCHAIN"
security import "$OUTDIR/BatonSigning.p12" \
	-k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign -A

# Without this, codesign puts up a keychain prompt on every build.
security set-key-partition-list \
	-S apple-tool:,apple:,codesign: -s -k "" "$KEYCHAIN" >/dev/null 2>&1 || \
	echo "    (could not set the key partition list; codesign may prompt once)"

echo
echo "Done. ./build.sh will now sign with '$NAME' automatically."
echo
echo "The certificate is untrusted as far as the system is concerned, which is"
echo "expected and fine — codesign signs with it regardless, and the point is"
echo "the stable identity, not Gatekeeper trust."
echo
echo "-----------------------------------------------------------------------"
echo "To let GitHub Actions sign releases with the SAME identity, add these two"
echo "repository secrets. Without them CI falls back to ad-hoc, which still"
echo "builds fine — it just loses the stable identity for that release."
echo
echo "  BATON_CERT_P12       (base64 of the .p12 below)"
echo "  BATON_CERT_PASSWORD  $P12_PASSWORD"
echo
echo "base64 of the .p12:"
echo
base64 < "$OUTDIR/BatonSigning.p12"
echo
echo "-----------------------------------------------------------------------"
echo "Keep the .p12 and this password somewhere safe and out of the repository."
echo "Anyone holding both can produce a build that inherits your users'"
echo "Accessibility grants. They still cannot get past Gatekeeper with it, so"
echo "the user would have to Open Anyway a build they did not download from you."
echo
echo "  p12: $OUTDIR/BatonSigning.p12"
