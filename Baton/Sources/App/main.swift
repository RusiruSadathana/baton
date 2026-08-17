import AppKit

/// Baton is a menu bar app with no Dock icon and no main window, so it is set
/// up by hand rather than through a SwiftUI App scene.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let core = BatonCore.shared
        let menuBar = MenuBarController()
        self.menuBar = menuBar

        core.onStateChange = { [weak menuBar] in menuBar?.refresh() }
        core.start()

        if !core.preferences.data.hasCompletedOnboarding {
            WindowManager.shared.showOnboarding()
        } else if core.permissions.state == .staleGrant {
            WindowManager.shared.showRepairPanel()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Quitting must leave the system exactly as it was found: the tap is
        // removed, the devices are stopped, and nothing about the user's
        // settings was ever written.
        BatonCore.shared.shutdown()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

// Top-level code runs on the main thread but is not statically main-actor
// isolated, so the isolation is asserted once here rather than sprinkled
// through the app.
MainActor.assumeIsolated {
    // Debug logging is only useful if it appears as it happens, including when
    // stdout is a pipe rather than a terminal.
    setvbuf(stdout, nil, _IOLBF, 0)

    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    // LSUIElement in Info.plist already does this; setting it explicitly means
    // a binary run straight from the command line behaves the same way.
    application.setActivationPolicy(.accessory)
    // Keep the delegate alive for the process's lifetime.
    withExtendedLifetime(delegate) { application.run() }
}
