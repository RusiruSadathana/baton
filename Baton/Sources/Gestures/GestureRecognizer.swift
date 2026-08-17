import Foundation

/// Turns validated touch frames into gestures.
///
/// Runs entirely on the multitouch framework's callback thread. It allocates
/// nothing per frame and holds no reference to AppKit; recognized gestures are
/// handed to `onGesture`, which is responsible for hopping to the main queue.
final class GestureRecognizer {

    struct Tuning {
        var swipeThreshold: Double
        var volumeStepDistance: Double
        var tapMaxDuration: Double
        var tapMovementSlop: Double
        var skipDebounce: Double
        var invertVertical: Bool

        init(_ prefs: PreferencesData) {
            swipeThreshold = prefs.swipeThreshold
            volumeStepDistance = max(0.005, prefs.volumeStepDistance)
            tapMaxDuration = prefs.tapMaxDuration
            tapMovementSlop = prefs.tapMovementSlop
            skipDebounce = prefs.skipDebounce
            invertVertical = prefs.invertVerticalSwipes
        }
    }

    private enum Axis { case horizontal, vertical }

    /// Called on the touch thread for every recognized gesture. For volume it
    /// fires repeatedly during a single swipe, by design.
    var onGesture: ((Gesture) -> Void)?
    /// Called once when a gesture finishes without producing anything, so the
    /// permission watchdog can notice a tap that went nowhere.
    var onGestureEnded: (() -> Void)?

    /// Volume steps are emitted from a moving finger, so they need a floor to
    /// stay smooth without flooding the event system. This is deliberately not
    /// the skip debounce, which would cripple the gesture.
    private static let volumeMinimumInterval: Double = 0.030
    /// Momentum scroll keeps arriving after the fingers lift.
    private static let momentumSwallowWindow: Double = 0.6
    /// How long a single lingering contact must persist before Baton accepts
    /// that the hand has left and a new gesture may begin.
    private static let releaseSettleTime: Double = 0.15

    private let tuningLock = NSLock()
    private var storedTuning: Tuning

    init(preferences: PreferencesData) {
        storedTuning = Tuning(preferences)
    }

    func update(preferences: PreferencesData) {
        tuningLock.lock()
        storedTuning = Tuning(preferences)
        tuningLock.unlock()
    }

    private func tuning() -> Tuning {
        tuningLock.lock()
        defer { tuningLock.unlock() }
        return storedTuning
    }

    // MARK: - Gesture state (touch thread only)

    private var isTracking = false
    /// Set when a fourth finger lands. Baton's gestures are three-finger
    /// gestures and nothing else — four and five finger swipes belong to
    /// macOS, and are in fact where Baton asks the user to move the native
    /// ones. So once a gesture has been contaminated it stays dead until every
    /// finger has left the trackpad, rather than resuming as the extra fingers
    /// lift back through three.
    private var blockedUntilRelease = false
    private var startX = 0.0
    private var startY = 0.0
    private var startTime = 0.0
    private var maxDisplacement = 0.0
    private var axis: Axis?
    private var volumeAnchor = 0.0
    private var lastVolumeTime = 0.0
    private var lastDiscreteTime = 0.0
    private var lowCountSince = 0.0

    /// Last thing recognized, for the diagnostics panel. Diagnostics only.
    private(set) var lastRecognized: Gesture?

    func reset() {
        isTracking = false
        axis = nil
        blockedUntilRelease = false
        BatonSetFingerCount(0)
    }

    func process(_ frame: TouchFrame) {
        let now = Double(BatonNowNanos()) / 1_000_000_000.0
        let t = tuning()

        if frame.touchingCount > 3 {
            if isTracking { abortGesture() }
            blockedUntilRelease = true
            lowCountSince = 0
            return
        }

        if frame.touchingCount < 3 {
            if isTracking { finishGesture(at: now, tuning: t) }
            // The gate reopens when the hand has really left, not on the
            // momentary dip that closed it. No contacts at all clears it
            // immediately; a single lingering contact has to persist, so a
            // flicker through 3 → 1 → 3 in the middle of a swipe cannot
            // reopen it. Waiting for zero alone would be fragile — a frame
            // with no contacts is not guaranteed to arrive.
            if frame.touchingCount == 0 {
                blockedUntilRelease = false
                lowCountSince = 0
            } else if lowCountSince == 0 {
                lowCountSince = now
            } else if now - lowCountSince > GestureRecognizer.releaseSettleTime {
                blockedUntilRelease = false
            }
            return
        }

        // Exactly three fingers from here down.
        lowCountSince = 0
        guard !blockedUntilRelease else { return }

        if !isTracking {
            isTracking = true
            startX = frame.centroidX
            startY = frame.centroidY
            startTime = now
            maxDisplacement = 0
            axis = nil
            volumeAnchor = 0
            return
        }

        let dx = frame.centroidX - startX
        let dy = frame.centroidY - startY
        maxDisplacement = max(maxDisplacement, (dx * dx + dy * dy).squareRoot())

        if axis == nil {
            // Lock to whichever axis crosses the threshold first and dominates.
            // Once locked, the other axis is ignored for the rest of the
            // gesture, so a diagonal swipe can never fire two actions.
            let ax = abs(dx), ay = abs(dy)
            if ax >= t.swipeThreshold && ax >= ay {
                axis = .horizontal
                fireDiscrete(dx < 0 ? .swipeLeft : .swipeRight, at: now, tuning: t)
            } else if ay >= t.swipeThreshold && ay > ax {
                axis = .vertical
                volumeAnchor = frame.centroidY
                fireVolume(verticalGesture(goingUp: dy > 0, t), at: now)
            }
            return
        }

        // Horizontal is discrete: exactly one action per physical swipe, and
        // nothing at all on the return motion.
        guard axis == .vertical else { return }

        // Vertical is continuous: one step per increment of distance travelled,
        // so a short swipe nudges the volume and a long one sweeps it.
        var travelled = frame.centroidY - volumeAnchor
        while abs(travelled) >= t.volumeStepDistance {
            let goingUp = travelled > 0
            guard now - lastVolumeTime >= GestureRecognizer.volumeMinimumInterval else { break }
            fireVolume(verticalGesture(goingUp: goingUp, t), at: now)
            volumeAnchor += goingUp ? t.volumeStepDistance : -t.volumeStepDistance
            travelled = frame.centroidY - volumeAnchor
        }
    }

    // MARK: -

    /// Abandon the gesture without producing anything. The momentum window is
    /// still armed, because suppression was live for the frames where exactly
    /// three fingers were down and macOS will keep sending momentum for them.
    private func abortGesture() {
        isTracking = false
        axis = nil
        armMomentumWindow()
    }

    /// Which gesture an upward movement of the fingers means. Normally up is
    /// up; "Invert vertical swipes" in Preferences flips it for people whose
    /// mental model runs the other way.
    private func verticalGesture(goingUp: Bool, _ t: Tuning) -> Gesture {
        let up = t.invertVertical ? !goingUp : goingUp
        return up ? .swipeUp : .swipeDown
    }

    private func armMomentumWindow() {
        BatonSetMomentumDeadline(
            BatonNowNanos() &+ UInt64(GestureRecognizer.momentumSwallowWindow * 1_000_000_000))
    }

    private func finishGesture(at now: Double, tuning t: Tuning) {
        let wasSwipe = axis != nil
        let duration = now - startTime

        isTracking = false
        axis = nil

        // Momentum scroll outlives the fingers. Arm the window on the way out
        // of every three-finger gesture, swipe or not.
        armMomentumWindow()

        // One physical placement of three fingers produces at most one gesture.
        //
        // This is load-bearing, not tidiness. During a fast horizontal swipe
        // the third finger frequently reads as lifted for a frame or two.
        // Without this, the gesture ends (firing the skip, correctly), the
        // count returns to three, a brand-new gesture starts, and the short
        // almost-motionless tail of the same physical swipe satisfies every
        // condition for a tap — so a track skip also fired play/pause.
        blockedUntilRelease = true

        if !wasSwipe && duration <= t.tapMaxDuration && maxDisplacement <= t.tapMovementSlop {
            fireDiscrete(.tap, at: now, tuning: t)
            return
        }
        onGestureEnded?()
    }

    private func fireDiscrete(_ gesture: Gesture, at now: Double, tuning t: Tuning) {
        guard now - lastDiscreteTime >= t.skipDebounce else { return }
        lastDiscreteTime = now
        lastRecognized = gesture
        onGesture?(gesture)
    }

    private func fireVolume(_ gesture: Gesture, at now: Double) {
        lastVolumeTime = now
        lastRecognized = gesture
        onGesture?(gesture)
    }
}
