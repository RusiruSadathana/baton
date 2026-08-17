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
# Ad-hoc by design. There is no paid Apple Developer account behind Baton, so
# if a Developer ID certificate happens to be in the keychain it is used, and
# otherwise the build falls back to `--sign -`. A missing certificate is not an
# error and there is no notarization step; the consequence — macOS treating
# each release as a different app for privacy purposes — is handled inside the
# app by the Repair Permissions flow.
# ---------------------------------------------------------------------------
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
	| grep "Developer ID Application" | head -n1 | awk -F'"' '{print $2}' || true)

if [ -n "$IDENTITY" ]; then
	echo "==> Signing with: $IDENTITY"
	codesign --force --deep --options runtime --timestamp \
		--entitlements Baton/Baton.entitlements \
		--sign "$IDENTITY" "$APP"
else
	echo "==> No Developer ID certificate in the keychain; signing ad-hoc."
	codesign --force --deep \
		--entitlements Baton/Baton.entitlements \
		--sign - "$APP"
fi
codesign --verify --verbose=2 "$APP" 2>&1 | sed 's/^/    /'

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
