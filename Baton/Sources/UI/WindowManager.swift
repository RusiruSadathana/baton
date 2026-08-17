import AppKit
import SwiftUI

/// Baton has no Dock icon, so its windows are created and focused by hand.
@MainActor
final class WindowManager {

    static let shared = WindowManager()

    private var preferencesWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var repairWindow: NSWindow?

    func showPreferences(selecting tab: PreferencesTab = .gestures) {
        if let window = preferencesWindow {
            NotificationCenter.default.post(name: .batonSelectPreferencesTab, object: tab)
            present(window)
            return
        }
        let window = makeWindow(title: "Baton Preferences",
                                size: NSSize(width: 560, height: 520),
                                content: PreferencesView(initialTab: tab))
        preferencesWindow = window
        present(window)
    }

    func showOnboarding() {
        if let window = onboardingWindow { present(window); return }
        let window = makeWindow(title: "Setting up Baton",
                                size: NSSize(width: 560, height: 600),
                                content: OnboardingView())
        onboardingWindow = window
        present(window)
    }

    func showRepairPanel() {
        if let window = repairWindow { present(window); return }
        let window = makeWindow(title: "Repair Baton's Permission",
                                size: NSSize(width: 520, height: 470),
                                content: PermissionRepairView())
        repairWindow = window
        present(window)
    }

    private func makeWindow<Content: View>(title: String,
                                           size: NSSize,
                                           content: Content) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView:
            content
                .environmentObject(BatonCore.shared)
                .environmentObject(Preferences.shared)
                .frame(minWidth: size.width, minHeight: size.height)
        )
        return window
    }

    private func present(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

extension Notification.Name {
    static let batonSelectPreferencesTab = Notification.Name("baton.selectPreferencesTab")
}
