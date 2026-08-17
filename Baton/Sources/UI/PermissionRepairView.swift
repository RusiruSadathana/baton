import SwiftUI
import AppKit

/// The single most confusing failure this app can produce, and its cure.
///
/// Baton is ad-hoc signed, so its code signature — and therefore its identity
/// as far as macOS privacy is concerned — changes with every release. After an
/// update, macOS treats Baton as a different app and quietly ignores the grant,
/// while System Settings still shows the checkbox ticked.
struct PermissionRepairView: View {
    @EnvironmentObject private var core: BatonCore
    @State private var showManualSteps = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Baton's permission needs repairing after the update")
                    .font(.title2.bold())

                Text("The Accessibility checkbox next to Baton in System Settings may look "
                     + "perfectly correct. It is stale. Baton is signed with an ad-hoc "
                     + "signature, so each release has a different identity, and macOS is "
                     + "still holding the permission for the previous one. Nothing is wrong "
                     + "with your Mac and nothing is wrong with the checkbox — it just no "
                     + "longer applies to this copy of Baton.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                GroupBox("What Baton sees") {
                    VStack(alignment: .leading, spacing: 4) {
                        row("macOS reports Baton as trusted",
                            core.permissions.isTrusted ? "yes" : "no")
                        row("Event tap created", core.suppressor.hasTap ? "yes" : "no")
                        row("Event tap alive", core.suppressor.isAlive ? "yes" : "no")
                    }
                    .padding(4)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("One-click repair").font(.headline)
                    Text("This resets Baton's Accessibility entry, asks for it again, and "
                         + "relaunches — the new grant does not take effect inside a process "
                         + "that was already running when it was made.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Repair Permissions") { core.permissions.repairPermissions() }
                        .keyboardShortcut(.defaultAction)
                }

                DisclosureGroup("If that doesn't work", isExpanded: $showManualSteps) {
                    VStack(alignment: .leading, spacing: 6) {
                        step(1, "Open System Settings → Privacy & Security → Accessibility.")
                        step(2, "Select Baton in the list and click the minus (−) button to "
                                + "remove it entirely.")
                        step(3, "Click the plus (+) button and add Baton back from your "
                                + "Applications folder.")
                        step(4, "Make sure its switch is on, then quit and reopen Baton.")
                        Text("Removing and re-adding matters — simply toggling the switch off "
                             + "and on again reuses the same stale entry.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Open Accessibility Settings") {
                            core.permissions.openAccessibilitySettings()
                        }
                        .controlSize(.small)
                    }
                    .padding(.top, 6)
                }

                HStack {
                    Button("Relaunch Baton") { core.permissions.relaunch() }
                    Button("Close") { NSApp.keyWindow?.close() }
                }
            }
            .padding(20)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).").monospacedDigit().foregroundStyle(.secondary)
            Text(text)
            Spacer()
        }
        .font(.callout)
    }
}
