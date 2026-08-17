import SwiftUI
import AppKit

/// Shown once on first launch, and reachable from the menu afterwards.
/// It does three things: gets Accessibility granted, explains which native
/// gestures collide, and shows live which of them are still on three fingers.
struct OnboardingView: View {
    @EnvironmentObject private var core: BatonCore
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Divider()
                permissionStep
                Divider()
                conflictStep
                Divider()
                gestureMap
                Divider()
                finishStep
            }
            .padding(20)
        }
        .onAppear { core.systemCheck.refresh() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Baton").font(.largeTitle.bold())
                Text("Three-finger trackpad gestures for music control.")
                    .foregroundStyle(.secondary)
                Text("Windows laptops let you bind three-finger gestures to media keys. "
                     + "macOS doesn't. That gap is the whole app.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("1. Give Baton Accessibility access").font(.headline)
            Text("It is the only permission Baton asks for, and it needs it both to notice "
                 + "gestures and to send the media keys. Baton does not ask for Input "
                 + "Monitoring, Screen Recording, Full Disk Access or Apple Events.")
                .font(.callout).foregroundStyle(.secondary)

            switch core.permissions.state {
            case .granted:
                Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .staleGrant:
                Label("The grant is stale and needs repairing",
                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Button("Repair Permissions…") { WindowManager.shared.showRepairPanel() }
            case .denied:
                Label("Not granted yet", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                HStack {
                    Button("Ask Again") { core.permissions.requestWithPrompt() }
                    Button("Open Accessibility Settings") {
                        core.permissions.openAccessibilitySettings()
                    }
                    Button("Relaunch Baton") { core.permissions.relaunch() }
                }
                Text("macOS often keeps reporting the grant as denied inside an app that was "
                     + "already running when you granted it. Relaunching clears that.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var conflictStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("2. Move the native three-finger gestures to four fingers").font(.headline)
            Text("macOS claims three-finger swipes in all four directions. Baton stops them "
                 + "reaching the app underneath, but macOS itself still acts on them, so both "
                 + "fire. Under System Settings → Trackpad → More Gestures, set all three of "
                 + "these to Four Fingers:")
                .font(.callout).foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(core.systemCheck.items.filter { $0.id.contains("SwipeGesture") }) { item in
                    checklistRow(item)
                }
            }

            Button("Open Trackpad Settings") {
                if let url = URL(string: SettingsPane.trackpadMoreGestures) {
                    NSWorkspace.shared.open(url)
                }
            }
            Text("Mission Control and App Exposé are also gated by the Dock, which only "
                 + "re-reads the setting after it restarts — log out and back in if a "
                 + "vertical swipe still opens them.")
                .font(.caption).foregroundStyle(.secondary)

            Text("Two other settings stop Baton outright:")
                .font(.callout).padding(.top, 6)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(core.systemCheck.items.filter { !$0.id.contains("SwipeGesture") }) { item in
                    checklistRow(item)
                }
            }
            Button("Re-check") { core.systemCheck.refresh() }
        }
    }

    private func checklistRow(_ item: SystemCheck.Item) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.outcome == .ok ? "checkmark.circle.fill"
                  : item.outcome == .undetermined ? "questionmark.circle.fill"
                  : "circle")
                .foregroundStyle(item.outcome == .ok ? Color.green
                                 : item.outcome == .blocking ? Color.red : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                Text(item.settingsPath).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var gestureMap: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("3. The gestures").font(.headline)
            ForEach(Gesture.allCases) { gesture in
                HStack {
                    Text(gesture.displayName)
                    Spacer()
                    Text(prefs.action(for: gesture).displayName).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            Button("Change these in Preferences…") { WindowManager.shared.showPreferences() }
                .padding(.top, 4)
        }
    }

    private var finishStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("4. That's everything").font(.headline)
            Text("Baton lives in the menu bar and has no Dock icon. Put on some music and "
                 + "try a three-finger tap.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Done") {
                    prefs.data.hasCompletedOnboarding = true
                    NSApp.keyWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
                Button("Open Baton's Preferences") { WindowManager.shared.showPreferences() }
            }
        }
    }
}
