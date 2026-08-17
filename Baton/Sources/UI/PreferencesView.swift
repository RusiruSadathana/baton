import SwiftUI
import AppKit

enum PreferencesTab: Hashable {
    case gestures, feel, system, advanced
}

struct PreferencesView: View {
    @EnvironmentObject private var core: BatonCore
    @EnvironmentObject private var prefs: Preferences
    @State private var tab: PreferencesTab

    init(initialTab: PreferencesTab = .gestures) {
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $tab) {
            GesturesTab().tabItem { Label("Gestures", systemImage: "hand.draw") }
                .tag(PreferencesTab.gestures)
            FeelTab().tabItem { Label("Feel", systemImage: "slider.horizontal.3") }
                .tag(PreferencesTab.feel)
            SystemTab().tabItem { Label("System", systemImage: "checkmark.shield") }
                .tag(PreferencesTab.system)
            AdvancedTab().tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
                .tag(PreferencesTab.advanced)
        }
        .padding(16)
        .onReceive(NotificationCenter.default.publisher(for: .batonSelectPreferencesTab)) { note in
            if let requested = note.object as? PreferencesTab { tab = requested }
        }
    }
}

// MARK: - Gestures

private struct GesturesTab: View {
    @EnvironmentObject private var core: BatonCore
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Each gesture takes effect the moment you change it.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Form {
                ForEach(Gesture.allCases) { gesture in
                    Picker(gesture.displayName, selection: binding(for: gesture)) {
                        ForEach(MediaAction.allCases) { action in
                            Text(action.displayName).tag(action)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Restore Defaults") {
                    for gesture in Gesture.allCases {
                        prefs.setAction(gesture.defaultAction, for: gesture)
                    }
                }
                Spacer()
                Text("Last gesture: \(core.lastGesture)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func binding(for gesture: Gesture) -> Binding<MediaAction> {
        Binding(get: { prefs.action(for: gesture) },
                set: { prefs.setAction($0, for: gesture) })
    }
}

// MARK: - Feel

private struct FeelTab: View {
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("The defaults are meant to work without adjustment. "
                     + "Distances are fractions of the trackpad's width.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                slider("Swipe distance",
                       value: $prefs.data.swipeThreshold,
                       range: 0.02...0.25,
                       format: { String(format: "%.0f%% of the trackpad", $0 * 100) },
                       help: "How far three fingers must travel before a swipe counts.")

                slider("Volume step distance",
                       value: $prefs.data.volumeStepDistance,
                       range: 0.01...0.12,
                       format: { String(format: "%.1f%% per step", $0 * 100) },
                       help: "One volume step per this much travel, so a short swipe nudges "
                           + "and a long one sweeps.")

                slider("Tap time limit",
                       value: $prefs.data.tapMaxDuration,
                       range: 0.10...0.60,
                       format: { String(format: "%.0f ms", $0 * 1000) },
                       help: "Three fingers down and up within this window count as a tap.")

                slider("Tap movement tolerance",
                       value: $prefs.data.tapMovementSlop,
                       range: 0.005...0.06,
                       format: { String(format: "%.1f%%", $0 * 100) },
                       help: "How much drift a tap is allowed before it is treated as a swipe.")

                slider("Track skip debounce",
                       value: $prefs.data.skipDebounce,
                       range: 0.10...0.80,
                       format: { String(format: "%.0f ms", $0 * 1000) },
                       help: "Minimum gap between track skips, so one physical swipe cannot "
                           + "skip two tracks. Volume is deliberately not debounced.")

                Divider()

                Toggle("Invert vertical swipes", isOn: $prefs.data.invertVerticalSwipes)
                Text("Normally swiping up (away from you) raises the volume. "
                     + "Turn this on if you want it the other way round.")
                    .font(.caption).foregroundStyle(.secondary)

                Toggle("Show a glyph when an action fires", isOn: $prefs.data.showFeedbackHUD)
                Toggle("Haptic tap on recognition", isOn: $prefs.data.hapticFeedback)

                Button("Reset all tuning to defaults") { prefs.resetToDefaults() }
            }
            .padding(.trailing, 4)
        }
    }

    @ViewBuilder
    private func slider(_ title: String,
                        value: Binding<Double>,
                        range: ClosedRange<Double>,
                        format: (Double) -> String,
                        help: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value.wrappedValue))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - System

private struct SystemTab: View {
    @EnvironmentObject private var core: BatonCore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                permissionCard

                Text("System check")
                    .font(.headline)
                Text("Baton never changes these for you. Turning trackpad gestures off from "
                     + "inside an app leaves a broken trackpad behind if the app is ever "
                     + "deleted, so Baton points and you decide.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(core.systemCheck.items) { item in
                    SystemCheckRow(item: item)
                }

                Button("Re-run checks") { core.systemCheck.refresh() }
            }
            .padding(.trailing, 4)
        }
        .onAppear { core.systemCheck.refresh() }
    }

    @ViewBuilder
    private var permissionCard: some View {
        let summary = core.summary
        GroupBox {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: summary.icon.symbolName)
                    .foregroundStyle(summary.isProblem ? Color.orange : Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.title).font(.headline)
                    Text(summary.detail).font(.caption).foregroundStyle(.secondary)
                    if core.permissions.state == .staleGrant {
                        Button("Repair Permissions…") { WindowManager.shared.showRepairPanel() }
                    } else if core.permissions.state == .denied {
                        Button("Open Accessibility Settings") {
                            core.permissions.requestWithPrompt()
                            core.permissions.openAccessibilitySettings()
                        }
                    }
                }
                Spacer()
            }
            .padding(4)
        }
    }
}

private struct SystemCheckRow: View {
    let item: SystemCheck.Item

    var body: some View {
        GroupBox {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.headline)
                    Text(item.detail).font(.caption).foregroundStyle(.secondary)
                    Text(item.settingsPath).font(.caption2).foregroundStyle(.tertiary)
                    if let urlString = item.settingsURL, item.outcome != .ok {
                        Button("Open in System Settings") {
                            if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
                        }
                        .controlSize(.small)
                    }
                }
                Spacer()
            }
            .padding(4)
        }
    }

    private var symbol: String {
        switch item.outcome {
        case .ok: return "checkmark.circle.fill"
        case .blocking: return "xmark.octagon.fill"
        case .conflict: return "exclamationmark.triangle.fill"
        case .undetermined: return "questionmark.circle.fill"
        }
    }

    private var tint: Color {
        switch item.outcome {
        case .ok: return .green
        case .blocking: return .red
        case .conflict: return .orange
        case .undetermined: return .secondary
        }
    }
}

// MARK: - Advanced

private struct AdvancedTab: View {
    @EnvironmentObject private var core: BatonCore
    @EnvironmentObject private var prefs: Preferences
    @State private var launchAtLogin = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Launch Baton at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { wanted in
                        let achieved = LaunchAtLogin.set(wanted)
                        if achieved != wanted { launchAtLogin = achieved }
                        prefs.data.launchAtLogin = achieved
                    }

                Toggle("Suppress scrolling under three-finger gestures",
                       isOn: $prefs.data.suppressUnderlyingScroll)
                Text("Off means a swipe will also scroll whatever is behind it.")
                    .font(.caption).foregroundStyle(.secondary)

                Toggle("Freeze pointer during gestures",
                       isOn: $prefs.data.freezePointerDuringGestures)
                Text("Some macOS versions drag the cursor along with a three-finger swipe. "
                     + "This stops it. Turning it off removes the suppression entirely.")
                    .font(.caption).foregroundStyle(.secondary)

                Toggle("Check for updates on launch", isOn: $prefs.data.checkForUpdates)
                Toggle("Verbose logging to stdout", isOn: $prefs.data.verboseLogging)

                Divider()
                diagnostics
            }
            .padding(.trailing, 4)
        }
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Diagnostics").font(.headline)
            grid("Version", "\(AppInfo.version) (\(AppInfo.build))")
            grid("Bundle ID", AppInfo.bundleIdentifier)
            grid("Touch stream", String(describing: core.touchStatus))
            grid("Fingers down", "\(core.liveFingerCount)")
            grid("Event tap tier", core.suppressor.tier.map(String.init(describing:)) ?? "no tap")
            grid("Tap mask", core.suppressor.maskDescription)
            grid("Tap alive", core.suppressor.isAlive ? "yes" : "no")
            grid("Accessibility", String(describing: core.permissions.state))

            Text("The mask never contains keyDown, keyUp or flagsChanged — see "
                 + "Sources/Actions/EventSuppressor.swift.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack {
                Button("Reinstall Event Tap") { core.installTap() }
                Button("Restart Touch Stream") { core.touchStream.restart(reason: "user request") }
                Button("Copy Diagnostics") { copyDiagnostics() }
            }
            .controlSize(.small)
        }
    }

    private func grid(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).frame(width: 130, alignment: .leading).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
            Spacer()
        }
        .font(.caption)
    }

    private func copyDiagnostics() {
        var lines = [
            "Baton \(AppInfo.version) (\(AppInfo.build)) — \(AppInfo.bundleIdentifier)",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "touch stream: \(core.touchStatus)",
            "event tap tier: \(core.suppressor.tier.map(String.init(describing:)) ?? "no tap")",
            "tap mask: \(core.suppressor.maskDescription)",
            "tap alive: \(core.suppressor.isAlive)",
            "accessibility: \(core.permissions.state)",
            "",
            "system check:",
        ]
        lines += core.systemCheck.items.map { "  \($0.title): \($0.outcome)" }
        lines += ["", "recent log:"]
        lines += Log.recent().suffix(60).map { "  " + $0 }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
