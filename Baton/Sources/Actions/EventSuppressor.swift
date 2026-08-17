import AppKit
import CoreGraphics

// =============================================================================
//  THE EVENT TAP
//
//  ***  The event mask must never contain keyDown, keyUp or flagsChanged.  ***
//
//  This is an architectural requirement, not a preference. Baton asks for
//  Accessibility, which is a broad and permanent grant, so the app is built so
//  that observing keystrokes is impossible by construction rather than merely
//  not currently done. Every mask below is enumerated by hand, and
//  `EventSuppressor.containsKeyboardTypes` refuses to create a tap from a mask
//  that carries any of the three keyboard types — so widening one of these
//  constants later does not quietly grant a keylogger, it fails to start.
//
//  If you are auditing this app, these three constants and that one guard are
//  the whole story.
// =============================================================================

/// The tap's Mach port, reachable from the C callback so it can re-enable
/// itself the moment macOS disables it.
nonisolated(unsafe) private var activeTapPort: CFMachPort?

/// Undocumented CGEvent types that carry trackpad gesture data. macOS does not
/// name them; these are the raw values.
private let kBatonGestureEventType: UInt32 = 29
private let kBatonMagnifyEventType: UInt32 = 30
/// NSEventTypePressure. It has no CGEventType case.
private let kBatonPressureEventType: UInt32 = 34

private func batonEventTapCallback(proxy: CGEventTapProxy,
                                   type: CGEventType,
                                   event: CGEvent,
                                   refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // No allocation, no logging, no dispatch, no Swift strings below this
    // line. macOS kills a tap whose callback runs slow, and a silently dead
    // tap means gestures stop with no error.

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = activeTapPort { CGEvent.tapEnable(tap: port, enable: true) }
        BatonIncrementTapDisabledCount()
        return Unmanaged.passUnretained(event)
    }

    guard BatonGetSuppressionEnabled() else { return Unmanaged.passUnretained(event) }

    let raw = type.rawValue
    let fingers = BatonGetFingerCount()

    // The cheap early-out. The tap is installed once at launch and left
    // enabled for the app's lifetime — enabling it per gesture leaks the first
    // scroll event of every swipe — so this branch is taken for essentially
    // every event the machine produces. One relaxed atomic read.
    //
    // Exactly three, never "three or more": four- and five-finger gestures
    // belong to macOS, and are where Baton asks the user to move the native
    // ones. Swallowing events at four fingers would break the gestures Baton
    // itself told them to relocate.
    if fingers != 3 {
        if raw == CGEventType.scrollWheel.rawValue {
            // Momentum scroll outlives the gesture. Swallow only events that
            // are actually in a momentum phase, so a deliberate two-finger
            // scroll started right after a swipe still scrolls.
            let deadline = BatonGetMomentumDeadline()
            if deadline != 0, BatonNowNanos() < deadline,
               event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 {
                return nil
            }
        }
        return Unmanaged.passUnretained(event)
    }

    switch raw {
    case CGEventType.scrollWheel.rawValue,
         kBatonGestureEventType,
         kBatonMagnifyEventType,
         kBatonPressureEventType:
        return nil

    case CGEventType.mouseMoved.rawValue,
         CGEventType.leftMouseDragged.rawValue,
         CGEventType.rightMouseDragged.rawValue,
         CGEventType.otherMouseDragged.rawValue:
        // "Freeze pointer during gestures". Turning the preference off removes
        // the suppression rather than merely ignoring it.
        return BatonGetPointerFreezeEnabled() ? nil : Unmanaged.passUnretained(event)

    default:
        return Unmanaged.passUnretained(event)
    }
}

/// Installs and owns the CGEvent tap that stops three-finger gestures from
/// scrolling whatever is underneath.
final class EventSuppressor {

    enum Tier: Int, CustomStringConvertible {
        case preferred = 1
        case withoutGestureTypes = 2
        case enumeratedPointerTypes = 3

        var description: String {
            switch self {
            case .preferred:
                return "Tier 1 — scroll, gesture (29/30) and pressure"
            case .withoutGestureTypes:
                return "Tier 2 — scroll and pressure (gesture types filtered in the callback)"
            case .enumeratedPointerTypes:
                return "Tier 3 — explicitly enumerated pointer and scroll types"
            }
        }
    }

    private(set) var tier: Tier?
    private var tapPort: CFMachPort?
    private var tapThread: Thread?
    /// Written on the tap thread, read on the main thread during teardown.
    private let loopLock = NSLock()
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var reportedDisableCount: UInt64 = 0
    private var watchdog: Timer?

    // MARK: - Masks

    /// Pointer motion, needed by the "Freeze pointer during gestures" fix.
    /// Present in every tier's mask; whether these events are swallowed is the
    /// preference's business, not the mask's.
    private static let pointerMotionMask: CGEventMask =
        (1 << CGEventType.mouseMoved.rawValue) |
        (1 << CGEventType.leftMouseDragged.rawValue) |
        (1 << CGEventType.rightMouseDragged.rawValue) |
        (1 << CGEventType.otherMouseDragged.rawValue)

    private static let scrollMask: CGEventMask = 1 << CGEventType.scrollWheel.rawValue
    private static let pressureMask: CGEventMask = 1 << CGEventMask(kBatonPressureEventType)

    private static func mask(for tier: Tier) -> CGEventMask {
        switch tier {
        case .preferred:
            return scrollMask
                | (1 << CGEventMask(kBatonGestureEventType))
                | (1 << CGEventMask(kBatonMagnifyEventType))
                | pressureMask
                | pointerMotionMask
        case .withoutGestureTypes:
            // Some macOS versions make tapCreate return nil, silently, when
            // the undocumented gesture types are requested. Drop them here and
            // filter for raw 29/30 in the callback instead: they still arrive
            // under this broader mask on the versions where it matters.
            return scrollMask | pressureMask | pointerMotionMask
        case .enumeratedPointerTypes:
            return scrollMask
                | pressureMask
                | pointerMotionMask
                | (1 << CGEventType.leftMouseDown.rawValue)
                | (1 << CGEventType.leftMouseUp.rawValue)
        }
    }

    /// The guard that makes the security property structural.
    /// CGEventMask.max is never acceptable at any tier, and neither is any
    /// mask carrying a keyboard type.
    static func containsKeyboardTypes(_ mask: CGEventMask) -> Bool {
        let keyboard: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)
        return (mask & keyboard) != 0 || mask == CGEventMask.max
    }

    // MARK: - Lifecycle

    /// Returns true when a tap was created at some tier.
    ///
    /// `quiet` is used by the periodic retry that runs while Accessibility has
    /// not been granted, which would otherwise print the whole ladder every
    /// few seconds for as long as the app is open.
    @discardableResult
    func install(quiet: Bool = false) -> Bool {
        uninstall()

        // Test hook: BATON_FORCE_TAP_TIER=2 (or 3) pins the ladder to a single
        // tier, so the fallback masks can be exercised on a machine where tier
        // 1 works. See "Verifying the mask ladder" in the README.
        var ladder: [Tier] = [.preferred, .withoutGestureTypes, .enumeratedPointerTypes]
        if let raw = ProcessInfo.processInfo.environment["BATON_FORCE_TAP_TIER"],
           let value = Int(raw), let forced = Tier(rawValue: value) {
            if !quiet { Log.write("BATON_FORCE_TAP_TIER set — pinned to tier \(value)") }
            ladder = [forced]
        }

        for candidate in ladder {
            let m = EventSuppressor.mask(for: candidate)

            guard !EventSuppressor.containsKeyboardTypes(m) else {
                // Unreachable with the masks above; present so that it stays
                // unreachable if somebody edits them.
                Log.write("refusing tier \(candidate.rawValue): mask contains keyboard types")
                continue
            }

            guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                               place: .headInsertEventTap,
                                               options: .defaultTap,
                                               eventsOfInterest: m,
                                               callback: batonEventTapCallback,
                                               userInfo: nil) else {
                if !quiet { Log.write("event tap tier \(candidate.rawValue) returned nil, trying next") }
                continue
            }

            tapPort = port
            activeTapPort = port
            tier = candidate
            Log.write("event tap created at tier \(candidate.rawValue): \(candidate)")
            startTapThread(port: port)
            startWatchdog()
            return true
        }

        if !quiet { Log.write("no event tap could be created at any tier") }
        tier = nil
        return false
    }

    func uninstall() {
        watchdog?.invalidate()
        watchdog = nil
        if let port = tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        loopLock.lock()
        let loop = tapRunLoop
        let source = runLoopSource
        runLoopSource = nil
        tapRunLoop = nil
        loopLock.unlock()

        if let loop {
            if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
            CFRunLoopStop(loop)
        }
        tapThread = nil
        tapPort = nil
        activeTapPort = nil
        tier = nil
    }

    /// True when a tap exists and macOS still has it enabled. A tap that was
    /// created but is not enabled, or that never got created despite
    /// Accessibility being granted, is the signature of a stale TCC grant.
    var isAlive: Bool {
        guard let port = tapPort else { return false }
        return CGEvent.tapIsEnabled(tap: port)
    }

    var hasTap: Bool { tapPort != nil }

    /// The tap runs its own run loop on a dedicated thread so that a busy main
    /// thread can never cause macOS to disable it for being slow.
    private func startTapThread(port: CFMachPort) {
        let thread = Thread { [weak self] in
            guard let self else { return }
            let loop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            self.loopLock.lock()
            self.runLoopSource = source
            self.tapRunLoop = loop
            self.loopLock.unlock()
            CFRunLoopRun()
        }
        thread.name = "baton.eventtap"
        thread.qualityOfService = .userInteractive
        thread.start()
        tapThread = thread
    }

    /// The callback may not log, so it bumps a counter instead and this
    /// reports changes. It also re-enables a tap that somehow stayed off.
    private func startWatchdog() {
        watchdog?.invalidate()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self, let port = self.tapPort else { return }
            let disables = BatonGetTapDisabledCount()
            if disables != self.reportedDisableCount {
                Log.write("macOS disabled the event tap \(disables - self.reportedDisableCount) "
                          + "time(s); re-enabled from the callback")
                self.reportedDisableCount = disables
            }
            if !CGEvent.tapIsEnabled(tap: port) {
                Log.write("event tap found disabled by the watchdog; re-enabling")
                CGEvent.tapEnable(tap: port, enable: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// Human-readable mask description for the Preferences diagnostics area.
    var maskDescription: String {
        guard let tier else { return "no tap installed" }
        let m = EventSuppressor.mask(for: tier)
        var names: [String] = []
        let known: [(UInt32, String)] = [
            (CGEventType.leftMouseDown.rawValue, "leftMouseDown"),
            (CGEventType.leftMouseUp.rawValue, "leftMouseUp"),
            (CGEventType.mouseMoved.rawValue, "mouseMoved"),
            (CGEventType.leftMouseDragged.rawValue, "leftMouseDragged"),
            (CGEventType.rightMouseDragged.rawValue, "rightMouseDragged"),
            (CGEventType.otherMouseDragged.rawValue, "otherMouseDragged"),
            (CGEventType.scrollWheel.rawValue, "scrollWheel"),
            (kBatonGestureEventType, "gesture(29)"),
            (kBatonMagnifyEventType, "magnify(30)"),
            (kBatonPressureEventType, "pressure(34)"),
        ]
        for (bit, name) in known where (m & (1 << CGEventMask(bit))) != 0 {
            names.append(name)
        }
        return names.joined(separator: ", ")
    }
}
