import AppKit

/// The status item. Its icon is the app's whole status display, so it carries
/// three states: running, working-but-needs-attention, and blocked.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {

    private let statusItem: NSStatusItem
    private let core = BatonCore.shared

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refresh()
    }

    func refresh() {
        let summary = core.summary
        guard let button = statusItem.button else { return }

        switch summary.icon {
        case .baton:
            let glyph = BatonGlyph.menuBarImage()
            glyph.accessibilityDescription = summary.title
            button.image = glyph
        case .symbol(let name):
            let image = NSImage(systemSymbolName: name, accessibilityDescription: summary.title)
            image?.isTemplate = true
            button.image = image
        }
        // Paused keeps the baton, dimmed: the app is installed and fine, it is
        // just not listening, and a different glyph would overstate that.
        button.alphaValue = core.isPaused ? 0.45 : 1.0
        button.toolTip = "Baton — \(summary.title)"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        core.systemCheck.refresh()
        menu.removeAllItems()

        let summary = core.summary
        let header = NSMenuItem(title: summary.title, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if !summary.detail.isEmpty {
            let detail = NSMenuItem(title: summary.detail, action: nil, keyEquivalent: "")
            detail.isEnabled = false
            detail.attributedTitle = NSAttributedString(
                string: summary.detail,
                attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                             .foregroundColor: NSColor.secondaryLabelColor])
            menu.addItem(detail)
        }

        menu.addItem(.separator())

        switch core.permissions.state {
        case .staleGrant:
            add(menu, "Repair Permissions…", #selector(repairPermissions))
        case .denied:
            add(menu, "Grant Accessibility Access…", #selector(grantAccess))
        case .granted:
            break
        }

        if case .layoutMismatch = core.touchStatus {
            add(menu, "Report This on GitHub…", #selector(openIssues))
        }
        if case .unsupported = core.touchStatus {
            add(menu, "Report This on GitHub…", #selector(openIssues))
        }

        if core.systemCheck.hasBlockingProblem {
            add(menu, "Open System Check…", #selector(openSystemCheck))
        }

        let pause = NSMenuItem(title: core.isPaused ? "Resume Gestures" : "Pause Gestures",
                               action: #selector(togglePause),
                               keyEquivalent: "")
        pause.target = self
        menu.addItem(pause)

        menu.addItem(.separator())
        add(menu, "Preferences…", #selector(openPreferences), key: ",")
        add(menu, "System Check…", #selector(openSystemCheck))
        add(menu, "Setup Guide…", #selector(openOnboarding))

        menu.addItem(.separator())
        if let version = core.updates.availableVersion {
            add(menu, "Version \(version) is available…", #selector(openReleases))
        } else {
            add(menu, "Check for Updates…", #selector(checkForUpdates))
        }
        add(menu, "Report an Issue…", #selector(openIssues))

        menu.addItem(.separator())
        add(menu, "Quit Baton", #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    // MARK: - Actions

    @objc private func repairPermissions() { WindowManager.shared.showRepairPanel() }
    @objc private func grantAccess() {
        core.permissions.requestWithPrompt()
        core.permissions.openAccessibilitySettings()
    }
    @objc private func openPreferences() { WindowManager.shared.showPreferences() }
    @objc private func openSystemCheck() { WindowManager.shared.showPreferences(selecting: .system) }
    @objc private func openOnboarding() { WindowManager.shared.showOnboarding() }
    @objc private func togglePause() { core.isPaused.toggle(); refresh() }
    @objc private func checkForUpdates() { core.updates.check(userInitiated: true) }
    @objc private func openReleases() { core.updates.openReleasesPage() }
    @objc private func openIssues() {
        if let url = URL(string: Links.issues) { NSWorkspace.shared.open(url) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
