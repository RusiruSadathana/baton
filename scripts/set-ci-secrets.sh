#!/bin/bash
#
# Pushes the code signing certificate into the repository's Actions secrets so
# releases carry the same identity as local builds.
#
#   ./scripts/set-ci-secrets.sh
#
# The certificate is exported to a temporary file, piped straight into
# `gh secret set`, and deleted. Neither the key nor its password is ever
# printed, so running this in a shared terminal or with a transcript open does
# not leak them.
#
# Run it again to rotate: it overwrites both secrets. Note that rotating the
# certificate changes the app's designated requirement, so users will have to
# grant Accessibility once more after the next release.
#
set -euo pipefail
cd "$(dirname "$0")/.."

CERT_NAME="${BATON_CERT_NAME:-Baton Self-Signed}"
KEYCHAIN="${BATON_CERT_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

command -v gh >/dev/null || { echo "error: the GitHub CLI (gh) is not installed." >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "error: gh is not logged in. Run 'gh auth login'." >&2; exit 1; }

if ! security find-identity -p codesigning "$KEYCHAIN" | grep -q "$CERT_NAME"; then
	echo "error: no '$CERT_NAME' certificate in $KEYCHAIN." >&2
	echo "       Run ./scripts/make-signing-cert.sh first." >&2
	exit 1
fi

# Exporting a keychain exports every identity in it. Baton's certificate is
# expected to be the only one; refuse rather than quietly hand somebody's
# unrelated private key to GitHub.
IDENTITY_COUNT=$(security find-identity "$KEYCHAIN" | grep -cE '^ +[0-9]+\)' || true)
if [ "$IDENTITY_COUNT" != "1" ]; then
	echo "error: $KEYCHAIN holds $IDENTITY_COUNT identities, not just Baton's." >&2
	echo "       Exporting it would include the others. Move Baton's certificate" >&2
	echo "       into a keychain of its own and set BATON_CERT_KEYCHAIN to it." >&2
	exit 1
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
P12="$WORKDIR/BatonSigning.p12"
PASSWORD=$(openssl rand -base64 24)

echo "==> Exporting '$CERT_NAME' (macOS may ask you to allow keychain access)"
security export -k "$KEYCHAIN" -t identities -f pkcs12 -P "$PASSWORD" -o "$P12"

echo "==> Setting BATON_CERT_P12"
base64 < "$P12" | gh secret set BATON_CERT_P12

echo "==> Setting BATON_CERT_PASSWORD"
printf '%s' "$PASSWORD" | gh secret set BATON_CERT_PASSWORD

echo
echo "Done. Secrets configured:"
gh secret list
echo
echo "Releases will now be signed with the same identity as your local builds,"
echo "so a user's Accessibility grant survives updates."
