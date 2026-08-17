#!/bin/bash
#
# Fails if Baton could ever observe keyboard input.
#
# Baton asks for Accessibility, which is a broad and permanent grant, so the
# promise that its event tap cannot see keystrokes has to be enforced by
# something other than good intentions. This runs in CI before every release.
#
# It checks three things:
#   1. No keyboard event type appears in the masks the tap is created from.
#   2. CGEventMask.max is not used to build a mask at any tier.
#   3. The guard that rejects such a mask still exists and is still called.
#
set -euo pipefail
cd "$(dirname "$0")/.."

SOURCE="Baton/Sources/Actions/EventSuppressor.swift"
FAILED=0

# The masks themselves: everything inside mask(for:).
MASK_BODY=$(awk '/private static func mask\(for tier: Tier\)/,/^    \}$/' "$SOURCE")

if [ -z "$MASK_BODY" ]; then
	echo "error: could not find mask(for:) in $SOURCE — has it been renamed?"
	exit 1
fi

if echo "$MASK_BODY" | grep -nE 'keyDown|keyUp|flagsChanged|CGEventMask\.max'; then
	echo "error: a keyboard event type or CGEventMask.max appears in mask(for:)."
	echo "       Baton's event tap must never be able to observe keyboard input."
	FAILED=1
fi

# The guard must still exist...
if ! grep -q 'static func containsKeyboardTypes' "$SOURCE"; then
	echo "error: containsKeyboardTypes has been removed from $SOURCE."
	FAILED=1
fi

# ...and must still be consulted before a tap is created.
if ! grep -q 'containsKeyboardTypes(m)' "$SOURCE"; then
	echo "error: containsKeyboardTypes is no longer called before creating the tap."
	FAILED=1
fi

# tapCreate must only ever be reached through that guard.
TAP_CREATE_COUNT=$(grep -c 'CGEvent.tapCreate' "$SOURCE" || true)
if [ "$TAP_CREATE_COUNT" != "1" ]; then
	echo "error: expected exactly one CGEvent.tapCreate call site, found $TAP_CREATE_COUNT."
	FAILED=1
fi

# And nowhere else in the app may create one.
OTHER=$(grep -rl 'CGEvent.tapCreate' Baton/Sources | grep -v "^$SOURCE$" || true)
if [ -n "$OTHER" ]; then
	echo "error: CGEvent.tapCreate appears outside $SOURCE:"
	echo "$OTHER"
	FAILED=1
fi

if [ "$FAILED" != "0" ]; then
	exit 1
fi

echo "Event mask check passed: no keyboard event types, guard intact, one tap call site."
