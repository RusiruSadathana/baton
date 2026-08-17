import AppKit
import ApplicationServices

/// Accessibility is the only permission Baton asks for. It is needed both to
/// create the event tap and to post media keys. Baton deliberately does not
/// request Input Monitoring, Screen Recording, Full Disk Access or Apple
/// Events — none of them is necessary for anything in scope.
@MainActor
final class PermissionsManager: ObservableObject {

    enum State: Equatable {
        case granted
        case denied
        /// `AXIsProcessTrusted()` says yes but the event tap could not be
        /// created or will not stay alive. Baton is ad-hoc signed, so every
        /// build has a different code signature and macOS treats an updated
        /// Baton as a different app — while System Settings still shows the
        /// checkbox ticked.
        case staleGrant
    }

    @Published private(set) var state: State = .denied

    /// True once the user has been shown the prompt in this launch, so we do
    /// not nag on every re-check.
    private var hasPrompted = false

    var isTrusted: Bool { AXIsProcessTrusted() }

    /// Recompute from the two signals that actually matter: what macOS claims,
    /// and whether the tap really works.
    func refresh(tapExists: Bool, tapAlive: Bool) {
        let trusted = isTrusted
        let new: State
        if !trusted {
            new = .denied
        } else if !tapExists || !tapAlive {
            new = .staleGrant
        } else {
            new = .granted
        }
        if new != state {
            Log.write("permission state: \(state) -> \(new) "
                      + "(trusted: \(trusted), tap: \(tapExists), alive: \(tapAlive))")
            state = new
        }
    }

    /// Ask macOS to show the Accessibility prompt.
    @discardableResult
    func requestWithPrompt() -> Bool {
        hasPrompted = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: SettingsPane.privacyAccessibility) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Repairing a stale grant

    /// Resets Baton's Accessibility entry, re-requests it, and relaunches.
    /// The fresh grant does not take effect inside a process that was already
    /// running when it was made, so the relaunch is not optional.
    func repairPermissions() {
        let bundleID = AppInfo.bundleIdentifier
        Log.write("repairing accessibility permission for \(bundleID)")

        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", bundleID]
        do {
            try reset.run()
            reset.waitUntilExit()
            Log.write("tccutil exited with status \(reset.terminationStatus)")
        } catch {
            Log.write("tccutil could not be run: \(error) — falling back to a plain re-request")
        }

        _ = requestWithPrompt()
        relaunch()
    }

    /// Spawns a detached shell that reopens the bundle after this process has
    /// gone, then quits.
    func relaunch() {
        let bundlePath = Bundle.main.bundlePath
        let escaped = bundlePath.replacingOccurrences(of: "'", with: "'\\''")

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-c", "sleep 0.5; open '\(escaped)'"]
        do {
            try task.run()
        } catch {
            Log.write("relaunch failed: \(error)")
            return
        }
        NSApp.terminate(nil)
    }
}
