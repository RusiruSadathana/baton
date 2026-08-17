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

        init(_ prefs: PreferencesData) {
            swipeThreshold = prefs.swipeThreshold
            volumeStepDistance = max(0.005, prefs.volumeStepDistance)
            tapMaxDuration = prefs.tapMaxDuration
            tapMovementSlop = prefs.tapMovementSlop
            skipDebounce = prefs.skipDebounce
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
    private var startX = 0.0
    private var startY = 0.0
    private var startTime = 0.0
    private var maxDisplacement = 0.0
    private var axis: Axis?
    private var volumeAnchor = 0.0
    private var lastVolumeTime = 0.0
    private var lastDiscreteTime = 0.0

    /// Last thing recognized, for the diagnostics panel. Diagnostics only.
    private(set) var lastRecognized: Gesture?

    func reset() {
        isTracking = false
        axis = nil
        BatonSetFingerCount(0)
    }

    func process(_ frame: TouchFrame) {
        let now = Double(BatonNowNanos()) / 1_000_000_000.0
        let t = tuning()

        guard frame.touchingCount >= 3 else {
            if isTracking { finishGesture(at: now, tuning: t) }
            return
        }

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
                fireVolume(dy > 0 ? .swipeUp : .swipeDown, at: now)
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
            fireVolume(goingUp ? .swipeUp : .swipeDown, at: now)
            volumeAnchor += goingUp ? t.volumeStepDistance : -t.volumeStepDistance
            travelled = frame.centroidY - volumeAnchor
        }
    }

    // MARK: -

    private func finishGesture(at now: Double, tuning t: Tuning) {
        let wasSwipe = axis != nil
        let duration = now - startTime

        isTracking = false
        axis = nil

        // Momentum scroll outlives the fingers. Arm the window on the way out
        // of every three-finger gesture, swipe or not.
        BatonSetMomentumDeadline(
            BatonNowNanos() &+ UInt64(GestureRecognizer.momentumSwallowWindow * 1_000_000_000))

        if !wasSwipe {
            if duration <= t.tapMaxDuration && maxDisplacement <= t.tapMovementSlop {
                fireDiscrete(.tap, at: now, tuning: t)
                return
            }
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
