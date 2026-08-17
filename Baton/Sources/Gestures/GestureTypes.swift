import Foundation

/// The five gestures Baton recognizes. This list is the entire feature set.
enum Gesture: String, CaseIterable, Codable, Identifiable {
    case tap
    case swipeLeft
    case swipeRight
    case swipeUp
    case swipeDown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tap:        return "Three-finger tap"
        case .swipeLeft:  return "Three-finger swipe left"
        case .swipeRight: return "Three-finger swipe right"
        case .swipeUp:    return "Three-finger swipe up"
        case .swipeDown:  return "Three-finger swipe down"
        }
    }

    var defaultAction: MediaAction {
        switch self {
        case .tap:        return .playPause
        case .swipeLeft:  return .previousTrack
        case .swipeRight: return .nextTrack
        case .swipeUp:    return .volumeUp
        case .swipeDown:  return .volumeDown
        }
    }
}

/// Every action a gesture may be bound to. Nothing here executes code, opens a
/// shell, or talks to a specific music app: each case is one media key.
enum MediaAction: String, CaseIterable, Codable, Identifiable {
    case playPause
    case nextTrack
    case previousTrack
    case volumeUp
    case volumeDown
    case mute
    case none

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .playPause:     return "Play / Pause"
        case .nextTrack:     return "Next Track"
        case .previousTrack: return "Previous Track"
        case .volumeUp:      return "Volume Up"
        case .volumeDown:    return "Volume Down"
        case .mute:          return "Mute"
        case .none:          return "None"
        }
    }

    /// SF Symbol used by the feedback HUD.
    var symbolName: String {
        switch self {
        case .playPause:     return "playpause.fill"
        case .nextTrack:     return "forward.end.fill"
        case .previousTrack: return "backward.end.fill"
        case .volumeUp:      return "speaker.wave.3.fill"
        case .volumeDown:    return "speaker.wave.1.fill"
        case .mute:          return "speaker.slash.fill"
        case .none:          return "circle.slash"
        }
    }

    /// Volume actions repeat while the fingers keep travelling; track skips and
    /// play/pause fire exactly once per gesture.
    var isContinuous: Bool {
        self == .volumeUp || self == .volumeDown
    }
}
