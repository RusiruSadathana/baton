import Foundation

/// The one place the repository is named.
///
/// CHANGE `owner` BEFORE THE FIRST RELEASE. Until it points at a repository
/// that exists, the update check simply gets a 404 and stays quiet, which is
/// the correct behaviour for an unreleased build.
enum Links {
    private static let owner = "OWNER"
    private static let repo  = "baton"

    static let repository = "https://github.com/\(owner)/\(repo)"
    static let issues     = "https://github.com/\(owner)/\(repo)/issues"
    static let releases   = "https://github.com/\(owner)/\(repo)/releases"
    static let latestReleaseAPI =
        "https://api.github.com/repos/\(owner)/\(repo)/releases/latest"
}

/// Deep links into the System Settings panes Baton talks about, so the user
/// never has to go hunting for them.
enum SettingsPane {
    static let trackpadMoreGestures =
        "x-apple.systempreferences:com.apple.Trackpad-Settings.extension"
    static let accessibilityPointerControl =
        "x-apple.systempreferences:com.apple.preference.universalaccess?Pointer"
    static let privacyAccessibility =
        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
}

enum AppInfo {
    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.baton.Baton"
    }
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }
}

/// stdout logging behind a debug toggle. Off unless BATON_DEBUG=1 is set in
/// the environment or "Verbose logging" is switched on in Preferences.
enum Log {
    nonisolated(unsafe) static var isEnabled: Bool =
        ProcessInfo.processInfo.environment["BATON_DEBUG"] == "1"

    /// Recent lines, shown verbatim in the Preferences diagnostics area.
    nonisolated(unsafe) private static var ring: [String] = []
    private static let ringLock = NSLock()
    private static let ringCapacity = 200

    static func write(_ message: String) {
        let stamped = "[\(timestamp())] \(message)"
        ringLock.lock()
        ring.append(stamped)
        if ring.count > ringCapacity { ring.removeFirst(ring.count - ringCapacity) }
        ringLock.unlock()
        if isEnabled { print("baton: \(stamped)") }
    }

    static func recent() -> [String] {
        ringLock.lock()
        defer { ringLock.unlock() }
        return ring
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: Date())
    }
}
