#!/bin/bash
#
# Builds Baton.app as a universal (arm64 + x86_64) binary, and optionally a DMG.
#
#   ./build.sh            build Baton.app into build/
#   ./build.sh --dmg      also produce build/Baton-<version>.dmg
#   ./build.sh --run      build, then launch the app
#
# There is no Xcode project on purpose: swiftc and clang are driven directly,
# so a clean checkout builds with nothing but the Command Line Tools.
#
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Baton"
BUNDLE_ID="com.baton.Baton"
DEPLOYMENT_TARGET="13.0"
SRC="Baton/Sources"
BUILD="build"
APP="$BUILD/$APP_NAME.app"

MAKE_DMG=0
RUN_AFTER=0
for arg in "$@"; do
	case "$arg" in
		--dmg) MAKE_DMG=1 ;;
		--run) RUN_AFTER=1 ;;
		-h|--help) sed -n '2,12p' "$0"; exit 0 ;;
		*) echo "unknown option: $arg" >&2; exit 2 ;;
	esac
done

# BATON_STRICT=1 turns compiler warnings into errors. CI sets it, so a warning
# that creeps in fails the build there rather than accumulating unnoticed.
STRICT_FLAGS=""
if [ "${BATON_STRICT:-0}" = "1" ]; then
	STRICT_FLAGS="-warnings-as-errors"
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Baton/Info.plist)
echo "==> Building $APP_NAME $VERSION"

SDK=$(xcrun --show-sdk-path --sdk macosx)
echo "    SDK: $SDK"

rm -rf "$BUILD"
mkdir -p "$BUILD/obj"

SWIFT_SOURCES=$(find "$SRC" -name '*.swift' | sort)
BRIDGING_HEADER="$SRC/Multitouch/include/BatonBridging.h"

build_slice() {
	local arch="$1"
	local target="${arch}-apple-macos${DEPLOYMENT_TARGET}"
	echo "==> Compiling for $arch"

	xcrun clang -c "$SRC/Multitouch/BatonAtomics.c" \
		-o "$BUILD/obj/BatonAtomics-$arch.o" \
		-target "$target" -isysroot "$SDK" \
		-I "$SRC/Multitouch/include" \
		-O2 -fno-objc-arc -Wall

	# shellcheck disable=SC2086
	xcrun swiftc $SWIFT_SOURCES "$BUILD/obj/BatonAtomics-$arch.o" \
		-o "$BUILD/obj/$APP_NAME-$arch" \
		-target "$target" -sdk "$SDK" \
		-swift-version 5 \
		$STRICT_FLAGS \
		-O -whole-module-optimization \
		-import-objc-header "$BRIDGING_HEADER" \
		-I "$SRC/Multitouch/include" \
		-framework AppKit -framework SwiftUI -framework Combine \
		-framework ServiceManagement -framework CoreGraphics \
		-framework ApplicationServices
}

build_slice arm64
build_slice x86_64

echo "==> Creating universal binary"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun lipo -create \
	"$BUILD/obj/$APP_NAME-arm64" \
	"$BUILD/obj/$APP_NAME-x86_64" \
	-output "$APP/Contents/MacOS/$APP_NAME"
xcrun lipo -info "$APP/Contents/MacOS/$APP_NAME"

cp Baton/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The icon is committed rather than generated on every build, so a clean
# checkout needs no extra step. Regenerate it with:  swift assets/make-icon.swift
if [ -f Baton/Resources/AppIcon.icns ]; then
	cp Baton/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
	echo "    note: Baton/Resources/AppIcon.icns is missing; building without an icon."
fi

# ---------------------------------------------------------------------------
# Signing.
#
# Three tiers, best first. A missing certificate is never an error and there is
# no notarization step at any tier.
#
#   1. Developer ID, if one happens to be in the keychain.
#   2. Baton's own self-signed certificate, if it has been created — see
#      scripts/make-signing-cert.sh.
#   3. Ad-hoc.
#
# The difference between 2 and 3 is the one users feel. An ad-hoc signature has
# no certificate, so the designated requirement macOS records is the binary's
# own hash, and every release is a different app as far as privacy permissions
# are concerned — Accessibility silently stops working after each update.
# Signing with any certificate moves the requirement onto the certificate, so
# the identity is stable across rebuilds and the grant survives.
#
# Neither tier 2 nor tier 3 satisfies Gatekeeper: both still need "Open Anyway"
# on first launch, because neither is notarized.
# ---------------------------------------------------------------------------
SIGN_TIER=""
IDENTITY=""
STABLE_CERT_NAME="${BATON_CERT_NAME:-Baton Self-Signed}"

# Signs $APP with $IDENTITY, passing through any extra flags. Written as a
# function with two explicit branches rather than an array of optional
# arguments because macOS still ships bash 3.2, where expanding an empty array
# under `set -u` is an error rather than nothing.
sign_app() {
	if [ -n "${BATON_SIGN_KEYCHAIN:-}" ]; then
		codesign --force --deep \
			--entitlements Baton/Baton.entitlements \
			--keychain "$BATON_SIGN_KEYCHAIN" \
			"$@" --sign "$IDENTITY" "$APP"
	else
		codesign --force --deep \
			--entitlements Baton/Baton.entitlements \
			"$@" --sign "$IDENTITY" "$APP"
	fi
}
DEV_ID=$(security find-identity -v -p codesigning 2>/dev/null \
	| grep "Developer ID Application" | head -n1 | awk -F'"' '{print $2}' || true)

if [ -n "${BATON_SIGN_KEYCHAIN:-}" ]; then
	AVAILABLE=$(security find-identity -p codesigning "$BATON_SIGN_KEYCHAIN" 2>/dev/null || true)
else
	AVAILABLE=$(security find-identity -p codesigning 2>/dev/null || true)
fi

if [ -n "${BATON_SIGN_IDENTITY:-}" ]; then
	IDENTITY="$BATON_SIGN_IDENTITY"; SIGN_TIER="explicit"
elif [ -n "$DEV_ID" ]; then
	IDENTITY="$DEV_ID"; SIGN_TIER="developer-id"
elif printf '%s' "$AVAILABLE" | grep -q "$STABLE_CERT_NAME"; then
	IDENTITY="$STABLE_CERT_NAME"; SIGN_TIER="stable"
fi

case "$SIGN_TIER" in
	developer-id)
		echo "==> Signing with Developer ID: $IDENTITY"
		sign_app --options runtime --timestamp
		;;
	explicit|stable)
		echo "==> Signing with stable identity: $IDENTITY"
		# No hardened runtime and no timestamp: the runtime hardening is only
		# meaningful alongside notarization, and the timestamp server is Apple's.
		sign_app --timestamp=none
		;;
	*)
		echo "==> No signing certificate found; signing ad-hoc."
		echo "    Run ./scripts/make-signing-cert.sh to get an identity that"
		echo "    survives updates, so users need not re-grant Accessibility."
		codesign --force --deep \
			--entitlements Baton/Baton.entitlements \
			--sign - "$APP"
		;;
esac
# Never ship an unsigned bundle. codesign resolves an identity by name through
# the keychain *search list*, so pointing --keychain at a keychain that is not
# in that list (or is locked) finds the certificate during detection and then
# fails to sign with it. Catch that here rather than producing a bundle that
# looks built and is not signed at all.
if ! codesign --verify --deep --strict "$APP" 2>/dev/null; then
	echo "error: $APP did not end up signed." >&2
	if [ -n "${BATON_SIGN_KEYCHAIN:-}" ]; then
		echo "       BATON_SIGN_KEYCHAIN must be unlocked and in the keychain" >&2
		echo "       search list — 'security unlock-keychain' and" >&2
		echo "       'security list-keychains -d user -s ... <keychain>'." >&2
	fi
	exit 1
fi

codesign --verify --verbose=2 "$APP" 2>&1 | sed 's/^/    /'
echo "    designated requirement:"
codesign -d -r- "$APP" 2>&1 | grep designated | sed 's/^/      /'

echo "==> Built $APP"

if [ "$MAKE_DMG" = "1" ]; then
	echo "==> Creating DMG"
	DMG_ROOT="$BUILD/dmg"
	DMG="$BUILD/$APP_NAME-$VERSION.dmg"
	rm -rf "$DMG_ROOT" "$DMG"
	mkdir -p "$DMG_ROOT"
	cp -R "$APP" "$DMG_ROOT/"
	ln -s /Applications "$DMG_ROOT/Applications"
	cp packaging/READ\ ME\ -\ How\ to\ Install.txt "$DMG_ROOT/"

	hdiutil create -volname "$APP_NAME $VERSION" \
		-srcfolder "$DMG_ROOT" -ov -format UDZO "$DMG" >/dev/null
	rm -rf "$DMG_ROOT"
	echo "==> Built $DMG"
fi

if [ "$RUN_AFTER" = "1" ]; then
	echo "==> Launching"
	open "$APP"
fi
