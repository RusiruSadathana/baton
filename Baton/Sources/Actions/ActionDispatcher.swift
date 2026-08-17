import AppKit

/// Maps a recognized gesture to its bound action and performs it.
///
/// Recognition happens on the multitouch thread; everything here happens on
/// the main queue, which is the boundary the architecture depends on.
@MainActor
final class ActionDispatcher {

    private let hud = FeedbackHUD()
    private var preferences: PreferencesData
    private let haptics = NSHapticFeedbackManager.defaultPerformer

    init(preferences: PreferencesData) {
        self.preferences = preferences
    }

    func update(preferences: PreferencesData) {
        self.preferences = preferences
        if !preferences.showFeedbackHUD { hud.hideImmediately() }
    }

    func perform(_ gesture: Gesture) {
        let action = preferences.bindings[gesture.rawValue] ?? gesture.defaultAction
        guard action != .none else { return }

        MediaKeyEmitter.post(action)

        if preferences.showFeedbackHUD {
            // Volume already draws the system's own HUD; a second overlay on
            // top of it is noise.
            if !action.isContinuous { hud.show(action) }
        }
        if preferences.hapticFeedback && !action.isContinuous {
            haptics.perform(.levelChange, performanceTime: .now)
        }
    }
}
