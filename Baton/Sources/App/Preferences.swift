import Foundation
import Combine

/// Plain-data preferences. Persisted as JSON under Application Support.
/// Nothing in this file is executable content — it is bindings and numbers.
struct PreferencesData: Codable, Equatable {
    var bindings: [String: MediaAction]
    var swipeThreshold: Double        /// normalized trackpad units, 0...1
    var volumeStepDistance: Double    /// normalized units per volume step
    var tapMaxDuration: Double        /// seconds
    var tapMovementSlop: Double       /// normalized units
    var skipDebounce: Double          /// seconds between discrete actions
    var freezePointerDuringGestures: Bool
    var suppressUnderlyingScroll: Bool
    var showFeedbackHUD: Bool
    var hapticFeedback: Bool
    var launchAtLogin: Bool
    var checkForUpdates: Bool
    var verboseLogging: Bool
    var hasCompletedOnboarding: Bool

    static let defaults = PreferencesData(
        bindings: Dictionary(uniqueKeysWithValues:
            Gesture.allCases.map { ($0.rawValue, $0.defaultAction) }),
        swipeThreshold: 0.08,
        volumeStepDistance: 0.035,
        tapMaxDuration: 0.30,
        tapMovementSlop: 0.02,
        skipDebounce: 0.30,
        freezePointerDuringGestures: true,
        suppressUnderlyingScroll: true,
        showFeedbackHUD: true,
        hapticFeedback: true,
        launchAtLogin: false,
        checkForUpdates: true,
        verboseLogging: false,
        hasCompletedOnboarding: false
    )
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    @Published var data: PreferencesData {
        didSet {
            guard data != oldValue else { return }
            Log.isEnabled = data.verboseLogging
                || ProcessInfo.processInfo.environment["BATON_DEBUG"] == "1"
            BatonSetPointerFreezeEnabled(data.freezePointerDuringGestures)
            BatonSetSuppressionEnabled(data.suppressUnderlyingScroll)
            save()
            onChange?(data)
        }
    }

    /// Called after every mutation so the recognizer picks up new tuning and
    /// new bindings immediately, with no restart.
    var onChange: ((PreferencesData) -> Void)?

    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("Baton", isDirectory: true)
    }

    static var fileURL: URL { directory.appendingPathComponent("preferences.json") }

    private init() {
        data = Preferences.load() ?? .defaults
        Log.isEnabled = data.verboseLogging
            || ProcessInfo.processInfo.environment["BATON_DEBUG"] == "1"
        BatonSetPointerFreezeEnabled(data.freezePointerDuringGestures)
        BatonSetSuppressionEnabled(data.suppressUnderlyingScroll)
    }

    func action(for gesture: Gesture) -> MediaAction {
        data.bindings[gesture.rawValue] ?? gesture.defaultAction
    }

    func setAction(_ action: MediaAction, for gesture: Gesture) {
        data.bindings[gesture.rawValue] = action
    }

    func resetToDefaults() {
        var fresh = PreferencesData.defaults
        // Onboarding state is not a tuning value; don't make the user redo it.
        fresh.hasCompletedOnboarding = data.hasCompletedOnboarding
        fresh.launchAtLogin = data.launchAtLogin
        data = fresh
    }

    private static func load() -> PreferencesData? {
        guard let bytes = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try JSONDecoder().decode(PreferencesData.self, from: bytes)
        } catch {
            Log.write("preferences unreadable, falling back to defaults: \(error)")
            return nil
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: Preferences.directory,
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(data).write(to: Preferences.fileURL, options: .atomic)
        } catch {
            Log.write("could not save preferences: \(error)")
        }
    }
}
