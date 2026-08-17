import Foundation
import ServiceManagement

/// Thin wrapper over SMAppService. Off by default; nothing is registered
/// unless the user asks for it, and quitting or unregistering leaves no trace.
@MainActor
enum LaunchAtLogin {

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns the state actually achieved, so the UI can correct itself if
    /// macOS refuses (for instance when the app is not in /Applications).
    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            Log.write("launch at login \(enabled ? "register" : "unregister") failed: \(error)")
        }
        return isEnabled
    }
}
