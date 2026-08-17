<img src="assets/icon-512.png" alt="" width="128" align="left" hspace="16" vspace="4">

# Baton

**Three-finger trackpad gestures for music control on macOS.**

<br clear="left">


Windows Precision Touchpads let you bind three-finger gestures straight to media
controls. macOS doesn't. Baton fills exactly that gap, and nothing else.

| Gesture | Default action |
|---|---|
| Three-finger tap | Play / Pause |
| Three-finger swipe left | Previous track |
| Three-finger swipe right | Next track |
| Three-finger swipe up | Volume up |
| Three-finger swipe down | Volume down |

All five are remappable to any of Play/Pause, Next Track, Previous Track, Volume
Up, Volume Down, Mute, or None, and there is an **Invert vertical swipes** toggle
if you want up to mean quieter.

Horizontal swipes are discrete — exactly one track skip per physical swipe,
never a second on the return motion. Vertical swipes are continuous — one volume
step per increment of travel, so a short swipe nudges and a long one sweeps. A
diagonal swipe locks to one axis and can never fire both.

It works with whatever currently holds media focus — Music, Spotify, a YouTube
tab, a podcast app — because it posts the same system events a real media key
sends rather than scripting any particular application. Volume moves by the
system's own increment and raises the system's own volume HUD.

Baton lives in the menu bar, has no Dock icon, and asks for one permission.

---

## Installing

1. Download the DMG from the [releases page](https://github.com/RusiruSadathana/baton/releases).
2. Drag **Baton** onto **Applications**.
3. Open it.

### "macOS cannot verify this app is free from malware"

You will see this on first launch, and it does not mean anything is wrong.
Baton has no paid Apple Developer certificate behind it, so it is signed with a
plain ad-hoc signature and is not notarized. macOS shows this warning for every
app in that position regardless of what the app does. Nothing is damaged.

* Try to open Baton once and dismiss the warning.
* Open **System Settings → Privacy & Security** and scroll down. There is a line
  about Baton being blocked, with an **Open Anyway** button. Click it.
* On older versions of macOS, or if that button never appears, run
  `xattr -cr /Applications/Baton.app` in Terminal and open Baton again.

You only have to do this once per version.

### Accessibility

Baton asks for Accessibility on first launch. It needs it for two things:
noticing three-finger gestures, and posting media keys.

That is the only permission it asks for. Not Input Monitoring, not Screen
Recording, not Full Disk Access, not Apple Events. Fewer permissions is a
feature.

macOS often keeps reporting the grant as denied inside a process that was
already running when the grant was made, so Baton offers a **Relaunch** button
after you grant it.

---

## Clearing the native gestures

macOS claims three-finger swipes in **all four directions** by default:

| Direction | What macOS does with it |
|---|---|
| Up | Mission Control |
| Down | App Exposé |
| Left / Right | Swipe between full-screen applications |

Baton stops those swipes reaching the app underneath, but macOS itself still
acts on them, so both fire until you move them out of the way. Under
**System Settings → Trackpad → More Gestures**, set all three of these to
**Four Fingers**:

- Mission Control
- App Exposé
- Swipe between full-screen applications

Baton's **Setup Guide** (in the menu bar) shows this as a checklist and detects
which of them are still on three fingers, so you can see what is left to do.

Baton acts on **exactly three fingers**, never three or more, and its event tap
only suppresses while exactly three are down. Four- and five-finger gestures are
left entirely alone — which they have to be, since four fingers is where this
page just asked you to put them. If a fourth finger joins a swipe in progress,
Baton abandons that gesture rather than firing something you didn't mean.

Relatedly, one physical placement of three fingers produces at most one discrete
gesture. Fingers are not perfectly synchronous, and during a fast swipe the
third one often reads as briefly lifted; without that rule the tail of a swipe
gets treated as a fresh gesture and a track skip also fires play/pause.

Mission Control and App Exposé are gated by the Dock as well as by the trackpad,
and the Dock only re-reads the setting when it restarts — log out and back in if
a vertical swipe still opens them.

**Baton never changes any of these for you.** Disabling a user's trackpad
gestures from inside an app is invasive, and if the app is later deleted while
they are still disabled it leaves a trackpad that behaves oddly with no way to
find out why. Baton points; you decide.

---

## Updating Baton

Baton is ad-hoc signed, which means every release has a different code
signature. macOS ties permission grants to the signature, so after an update it
treats Baton as a different application: **Accessibility silently stops working
while System Settings still shows the checkbox as ticked.**

This is the single most confusing thing Baton can do, so there is a one-click
cure. Open Baton's menu and choose **Repair Permissions**. It resets Baton's
Accessibility entry, asks for it again, and relaunches — the fresh grant does
not take effect inside a process that was already running when it was made.

If `tccutil` is blocked on your machine, the same panel gives the manual route:
in **System Settings → Privacy & Security → Accessibility**, select Baton, click
the **minus (−)** button to remove it, then **plus (+)** to add it back from
Applications. Removing and re-adding matters — toggling the switch off and on
reuses the same stale entry.

---

## Troubleshooting

### 1. Gestures stopped working after I updated Baton

The most common report by a wide margin, and it is the stale-grant problem
above. Open Baton's menu and choose **Repair Permissions**. The System Settings
checkbox looking correct is not evidence that it is — after an update, it isn't.

### 2. Swipes do nothing (taps might still work)

**Three Finger Drag** is on. Find it under **System Settings → Accessibility →
Pointer Control → Trackpad Options → Enable dragging**, and set it to something
other than Three Finger Drag.

When it is on, macOS consumes three-finger movement before Baton ever sees it,
so every swipe stops working. There is no workaround and no clever fix: Baton
and three-finger drag cannot coexist, and you have to pick one. Baton's System
Check detects this and says so directly.

### 3. A dictionary panel opens when I tap

**Look up & data detectors** is set to *Tap with Three Fingers*, under
**System Settings → Trackpad → Point & Click**. It collides head-on with the
play/pause tap — both fire. Set it to *Force Click with One Finger*, or off.

### 4. Swipes also trigger Mission Control, App Exposé or space switching

Those three native gestures are still on three fingers. See
[Clearing the native gestures](#clearing-the-native-gestures) above. If vertical
swipes in particular keep opening Mission Control after you have changed the
setting, log out and back in — the Dock caches it.

### 5. macOS says Baton is damaged and can't be opened

It isn't damaged. That is Gatekeeper's wording for an app that is neither
notarized nor signed with a paid Developer ID certificate, and it says the same
thing about every such app. Use the **Open Anyway** button in
**System Settings → Privacy & Security**, or run
`xattr -cr /Applications/Baton.app`.

### Anything else

Preferences → **Advanced** has a diagnostics panel showing the event tap tier,
the exact event mask in use, the touch stream state and a live finger count,
plus a **Copy Diagnostics** button. Paste that into an
[issue](https://github.com/RusiruSadathana/baton/issues).

---

## Privacy and security

Baton asks for Accessibility, which is a broad and permanent grant. You are
right to be suspicious of anything that does. The honest answer is that this is
verifiable, so here is exactly where to look.

- **The event tap never observes keyboard input.** Its mask contains scroll,
  gesture and pointer event types only. The three masks are defined in
  [`Baton/Sources/Actions/EventSuppressor.swift`](Baton/Sources/Actions/EventSuppressor.swift)
  in `mask(for:)` (around **line 139**), and the guard that refuses to create a
  tap from any mask carrying `keyDown`, `keyUp`, `flagsChanged` or
  `CGEventMask.max` is `containsKeyboardTypes` just below it (around
  **line 165**). Reading those
  two functions is the whole audit. `CGEventMask.max` is never used, at any
  fallback tier. The release workflow fails the build if a keyboard event type
  appears outside that guard.
- **No network access** except one optional GET to the GitHub releases API to
  compare version numbers. It is switchable off in Preferences. Baton is
  deliberately **not** a self-updater: it opens the releases page in your
  browser and leaves the decision to you, because an app that downloads and
  swaps its own bundle turns a compromise of this repository into code execution
  on every user's machine.
- **No analytics, no telemetry, no crash reporting**, of any kind.
- **All preferences are stored locally**, as plain JSON at
  `~/Library/Application Support/Baton/preferences.json`. Nothing in that file
  is executable content — it is bindings and numbers.
- **Baton never writes your system settings.** It reads a handful of trackpad
  preference keys to tell you which ones are in its way, and that is all.
- **Quitting Baton leaves the system as it found it.** The event tap is removed
  and the multitouch devices are stopped.
- **No third-party dependencies.** The whole app is in this repository.

Baton reads raw touch data through `MultitouchSupport.framework`, a private
system framework — there is no public API for finger positions. It is opened
with `dlopen` by absolute path at runtime and never linked at build time, so a
macOS release that moves or removes it produces a message in the menu bar rather
than an app that will not launch.

---

## Building from source

Requires the Xcode Command Line Tools. There is no Xcode project and no package
manifest; `build.sh` drives `swiftc` and `clang` directly.

```bash
./build.sh          # build build/Baton.app (universal: arm64 + x86_64)
./build.sh --dmg    # also produce build/Baton-<version>.dmg
./build.sh --run    # build, then launch
```

`build.sh` signs with a Developer ID certificate if one happens to be in your
keychain, and otherwise falls back to ad-hoc `--sign -`. A missing certificate
is not an error.

### Continuous integration

Two workflows, and **neither one uses a secret or a signing certificate**.

[`ci.yml`](.github/workflows/ci.yml) runs on every push and pull request. It
checks the event tap mask first — a mask regression should fail in seconds, not
after a full build — then builds the universal app with warnings promoted to
errors (`BATON_STRICT=1`), and asserts the result is actually shippable: both
architectures present, signature verifies, `LSUIElement` still true, icon
present, and no entitlement beyond leaving the sandbox. The DMG is attached to
the run as an artifact.

[`release.yml`](.github/workflows/release.yml) runs on a `v*` tag. It stamps the
version into Info.plist from the tag, builds, re-runs the same verification, and
publishes a GitHub release with the DMG and its SHA-256. Publishing goes through
the preinstalled `gh` CLI rather than a third-party action, so nothing sits
between the tag and the download that isn't GitHub or this repository.

Building the released binary in CI from tagged source is the point: it lets
somebody who is reasonably suspicious of an app that asks for Accessibility
check that the download corresponds to code they can read.

**On signing.** There is no paid Apple Developer account behind Baton, so there
is nothing to keep in a secret. A GitHub runner's keychain is empty, so CI
always takes the ad-hoc branch — releases are signed exactly as your own
`./build.sh --dmg` would sign them. There is no notarization step. The cost of
this is the stale-grant problem described under
[Updating Baton](#updating-baton), which is why the Repair Permissions flow
exists.

### The icon

`Baton/Resources/AppIcon.icns` is committed so a clean checkout builds without
an extra step, but it is drawn in code rather than by hand — a conductor's baton
with three motion streaks, one per finger. Regenerate it with:

```bash
swift assets/make-icon.swift
```

### Layout

```
Baton/Sources/
  App/          entry point, menu bar, preferences store, permissions, system checks
  Multitouch/   dlopen bridge, C struct shim, raw touch stream and its layout guard
  Gestures/     recognizer: taps and directional swipes from touch frames
  Actions/      media key emitter, event suppression tap
  UI/           preferences, onboarding, permission repair, feedback HUD
```

The separation between touch input, gesture recognition and action execution is
what makes the security property above auditable — the tap is confined to
`Actions/`, and nothing in `Gestures/` can widen it.

### Verifying the layout guard

The contact struct that the private framework fills in is undocumented, and its
layout has differed across macOS releases. A mismatch does not throw — it yields
plausible-looking garbage, or crashes on a machine the author does not own. So
Baton validates before it acts: normalized coordinates must fall within
`-0.05...1.05`, the contact count within `0...16`, and **ten consecutive clean
frames carrying real contacts** are required before any gesture is acted on. If
a frame fails while unvalidated, Baton stops the device and puts a message in
the menu bar instead of guessing.

To exercise that path on a healthy Mac, run with a deliberately wrong stride:

```bash
BATON_FORCE_BAD_STRIDE=1 BATON_DEBUG=1 ./build/Baton.app/Contents/MacOS/Baton
```

Touch the trackpad and the menu bar should read *"Baton can't read this trackpad
on this macOS version"* with a link to the issues page — no crash, and nothing
acted on.

`BATON_DEBUG=1` on its own turns on verbose logging to stdout, including which
event tap tier was created.

### Verifying the mask ladder

Requesting the undocumented gesture event types reportedly makes
`CGEvent.tapCreate` return nil, silently, on some macOS versions — which would
make suppression fail entirely with no error. So Baton tries three masks in
order and stops at the first that works, and reports which one it got in
Preferences → Advanced. To exercise the fallbacks on a machine where the first
tier works:

```bash
BATON_FORCE_TAP_TIER=2 BATON_DEBUG=1 ./build/Baton.app/Contents/MacOS/Baton
BATON_FORCE_TAP_TIER=3 BATON_DEBUG=1 ./build/Baton.app/Contents/MacOS/Baton
```

Suppression should behave the same at each tier. None of the three masks
contains a keyboard event type, and `scripts/check-event-mask.sh` enforces that.

---

## Scope

Baton does one thing. It is not going to grow window management, app switching,
four- and five-finger gestures, pinch or rotate, custom gesture recording, shell
or AppleScript actions, scheduled automations, brightness control, or cloud
sync. If you want a general-purpose gesture engine, this is the wrong app, and
that is on purpose — the small permission surface above is only defensible
because the app is small.

## License

MIT. See [LICENSE](LICENSE).
