import AppKit

/// Reads the handful of macOS trackpad settings that either break Baton
/// outright or collide with it, so that "Baton just doesn't work" turns into a
/// sentence naming the switch to flip.
///
/// Baton never writes any of these. Changing a user's system preferences from
/// an app is invasive, and an app that disables trackpad gestures and is then
/// deleted leaves a broken trackpad with no way to find out why.
@MainActor
final class SystemCheck: ObservableObject {

    enum Outcome: Equatable {
        case ok
        /// Baton cannot work until this is changed.
        case blocking
        /// Both Baton and macOS will act on the same gesture.
        case conflict
        /// The key was not present in either trackpad domain, so its state
        /// cannot be read. Reported as-is rather than as a pass.
        case undetermined
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let outcome: Outcome
        let detail: String
        let settingsURL: String?
        let settingsPath: String
    }

    @Published private(set) var items: [Item] = []

    private static let builtInDomain = "com.apple.AppleMultitouchTrackpad"
    private static let magicDomain   = "com.apple.driver.AppleBluetoothMultitouch.trackpad"
    private static let dockDomain    = "com.apple.dock"

    var blockingItems: [Item] { items.filter { $0.outcome == .blocking } }
    var conflictItems: [Item] { items.filter { $0.outcome == .conflict } }
    var hasBlockingProblem: Bool { !blockingItems.isEmpty }

    func refresh() {
        items = [threeFingerDrag(), lookUpTap(), horizontalSwipeConflict(), verticalSwipeConflict()]
        Log.write("system check: " + items.map { "\($0.id)=\($0.outcome)" }.joined(separator: " "))
    }

    // MARK: - Individual checks

    private func threeFingerDrag() -> Item {
        let key = "TrackpadThreeFingerDrag"
        let values = readBool(key, domains: [Self.builtInDomain, Self.magicDomain])
        let outcome: Outcome
        let detail: String

        if values.isEmpty {
            outcome = .undetermined
            detail = "Baton could not read this setting on this Mac. "
                + "If swipes do nothing, check it by hand — it is the usual cause."
        } else if values.contains(true) {
            outcome = .blocking
            detail = "Three Finger Drag is on. macOS consumes three-finger movement "
                + "before Baton ever sees it, so every swipe stops working. "
                + "There is no way for the two to coexist — you have to pick one."
        } else {
            outcome = .ok
            detail = "Off, which is what Baton needs."
        }
        return Item(id: key,
                    title: "Three Finger Drag",
                    outcome: outcome,
                    detail: detail,
                    settingsURL: SettingsPane.accessibilityPointerControl,
                    settingsPath: "Accessibility → Pointer Control → Trackpad Options → Enable dragging")
    }

    private func lookUpTap() -> Item {
        let key = "TrackpadThreeFingerTapGesture"
        let values = readInt(key, domains: [Self.builtInDomain, Self.magicDomain])
        let outcome: Outcome
        let detail: String

        if values.isEmpty {
            outcome = .undetermined
            detail = "Baton could not read this setting on this Mac. "
                + "If a dictionary panel appears when you tap, this is why."
        } else if values.contains(2) {
            outcome = .blocking
            detail = "\"Look up & data detectors\" is set to Tap with Three Fingers. "
                + "It collides head-on with the play/pause tap: both fire, and a "
                + "dictionary panel opens over whatever you were doing."
        } else {
            outcome = .ok
            detail = "Not bound to a three-finger tap."
        }
        return Item(id: key,
                    title: "Look up & data detectors",
                    outcome: outcome,
                    detail: detail,
                    settingsURL: SettingsPane.trackpadMoreGestures,
                    settingsPath: "Trackpad → Point & Click → Look up & data detectors")
    }

    private func horizontalSwipeConflict() -> Item {
        let key = "TrackpadThreeFingerHorizSwipeGesture"
        let values = readInt(key, domains: [Self.builtInDomain, Self.magicDomain])
        let outcome: Outcome
        let detail: String

        if values.isEmpty {
            outcome = .undetermined
            detail = "Could not read whether horizontal three-finger swipes are claimed by macOS."
        } else if values.contains(2) {
            outcome = .conflict
            detail = "\"Swipe between full-screen applications\" is still set to three fingers, "
                + "so a left/right swipe may also change space. Move it to Four Fingers."
        } else {
            outcome = .ok
            detail = "Not claimed by macOS at three fingers."
        }
        return Item(id: key,
                    title: "Swipe between full-screen applications",
                    outcome: outcome,
                    detail: detail,
                    settingsURL: SettingsPane.trackpadMoreGestures,
                    settingsPath: "Trackpad → More Gestures → Swipe between full-screen applications")
    }

    private func verticalSwipeConflict() -> Item {
        let key = "TrackpadThreeFingerVertSwipeGesture"
        let trackpadValues = readInt(key, domains: [Self.builtInDomain, Self.magicDomain])
        // Mission Control and App Exposé are gated by the Dock in addition to
        // the trackpad domain, and the Dock only re-reads these after a
        // restart — so a vertical swipe can keep triggering them even when the
        // trackpad domain looks clear.
        let missionControl = readBool("showMissionControlGestureEnabled", domains: [Self.dockDomain])
        let appExpose = readBool("showAppExposeGestureEnabled", domains: [Self.dockDomain])

        let outcome: Outcome
        let detail: String

        if trackpadValues.isEmpty {
            outcome = .undetermined
            detail = "Could not read whether vertical three-finger swipes are claimed by macOS."
        } else if trackpadValues.contains(2) || missionControl.contains(true) || appExpose.contains(true) {
            outcome = .conflict
            detail = "Mission Control and/or App Exposé are still set to three fingers, so an "
                + "up/down swipe may also trigger them. Move both to Four Fingers. "
                + "These two are gated by the Dock as well as the trackpad, so the change "
                + "only takes full effect after the Dock restarts (logging out is enough)."
        } else {
            outcome = .ok
            detail = "Not claimed by macOS at three fingers."
        }
        return Item(id: key,
                    title: "Mission Control and App Exposé",
                    outcome: outcome,
                    detail: detail,
                    settingsURL: SettingsPane.trackpadMoreGestures,
                    settingsPath: "Trackpad → More Gestures → Mission Control / App Exposé")
    }

    // MARK: - Reading other applications' preference domains

    /// Values found for `key`, one per domain in which it is actually present.
    /// An empty result means "not set anywhere we looked", which is reported to
    /// the user as undetermined rather than silently treated as a pass.
    private func rawValues(_ key: String, domains: [String]) -> [CFPropertyList] {
        domains.compactMap { domain in
            CFPreferencesAppSynchronize(domain as CFString)
            return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
        }
    }

    private func readBool(_ key: String, domains: [String]) -> [Bool] {
        rawValues(key, domains: domains).compactMap { value in
            if let number = value as? NSNumber { return number.boolValue }
            return nil
        }
    }

    private func readInt(_ key: String, domains: [String]) -> [Int] {
        rawValues(key, domains: domains).compactMap { value in
            if let number = value as? NSNumber { return number.intValue }
            return nil
        }
    }
}
