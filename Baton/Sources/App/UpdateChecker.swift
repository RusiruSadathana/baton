import AppKit

/// One GET against the GitHub releases API, comparing tags.
///
/// This is deliberately *not* a self-updater. An app that downloads and swaps
/// its own bundle turns a compromise of the repository into code execution on
/// every user's machine. Baton compares version strings and opens the releases
/// page in the browser; the decision to install stays with the user.
@MainActor
final class UpdateChecker: ObservableObject {

    @Published private(set) var availableVersion: String?
    @Published private(set) var lastCheck: Date?
    @Published private(set) var lastError: String?

    private var isChecking = false

    func check(userInitiated: Bool = false) {
        guard !isChecking, let url = URL(string: Links.latestReleaseAPI) else { return }
        isChecking = true

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Baton/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            Task { @MainActor in
                guard let self else { return }
                self.isChecking = false
                self.lastCheck = Date()

                if let error {
                    self.lastError = error.localizedDescription
                    if userInitiated { Log.write("update check failed: \(error)") }
                    return
                }
                guard let data,
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = object["tag_name"] as? String else {
                    self.lastError = "Unexpected response from GitHub."
                    return
                }
                self.lastError = nil
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                if UpdateChecker.isNewer(latest, than: AppInfo.version) {
                    self.availableVersion = latest
                    Log.write("update available: \(latest) (running \(AppInfo.version))")
                    if userInitiated { self.openReleasesPage() }
                } else {
                    self.availableVersion = nil
                    if userInitiated { self.presentUpToDate() }
                }
            }
        }.resume()
    }

    func openReleasesPage() {
        if let url = URL(string: Links.releases) { NSWorkspace.shared.open(url) }
    }

    private func presentUpToDate() {
        let alert = NSAlert()
        alert.messageText = "Baton is up to date."
        alert.informativeText = "You are running version \(AppInfo.version)."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Numeric component comparison; anything unparseable sorts as older so a
    /// malformed tag can never nag the user.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let b = current.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let lhs = index < a.count ? a[index] : 0
            let rhs = index < b.count ? b[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }
}
