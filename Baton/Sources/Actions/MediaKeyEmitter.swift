import AppKit

/// Posts the same system-defined events a real media key on the keyboard
/// sends. Nothing here scripts Music, Spotify or any other app: whichever
/// application currently owns media focus receives these, exactly as it would
/// receive a press of the physical key. Volume steps therefore move by the
/// system's own increment and raise the system's own volume HUD.
enum MediaKeyEmitter {

    /// Key types from IOKit's ev_keymap.h.
    private enum KeyType: Int32 {
        case soundUp   = 0
        case soundDown = 1
        case mute      = 7
        case play      = 16
        case next      = 17
        case previous  = 18
    }

    private static func keyType(for action: MediaAction) -> KeyType? {
        switch action {
        case .playPause:     return .play
        case .nextTrack:     return .next
        case .previousTrack: return .previous
        case .volumeUp:      return .soundUp
        case .volumeDown:    return .soundDown
        case .mute:          return .mute
        case .none:          return nil
        }
    }

    /// Send a media key as a down/up pair. Must be called on the main thread.
    @MainActor
    static func post(_ action: MediaAction) {
        guard let key = keyType(for: action) else { return }
        send(key, down: true)
        send(key, down: false)
    }

    @MainActor
    private static func send(_ key: KeyType, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = (Int(key.rawValue) << 16) | ((down ? 0xA : 0xB) << 8)

        guard let event = NSEvent.otherEvent(with: .systemDefined,
                                             location: .zero,
                                             modifierFlags: flags,
                                             timestamp: 0,
                                             windowNumber: 0,
                                             context: nil,
                                             subtype: 8,
                                             data1: data1,
                                             data2: -1),
              let cgEvent = event.cgEvent else {
            Log.write("could not build media key event for \(key)")
            return
        }
        cgEvent.post(tap: .cghidEventTap)
    }
}
