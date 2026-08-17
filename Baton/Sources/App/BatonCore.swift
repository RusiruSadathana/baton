import AppKit
import Combine

/// Owns the pipeline and the boundaries between its three stages:
/// touch input → gesture recognition → action execution.
@MainActor
final class BatonCore: ObservableObject {

    static let shared = BatonCore()

    let preferences = Preferences.shared
    let permissions = PermissionsManager()
    let systemCheck  = SystemCheck()
    let updates      = UpdateChecker()

    let suppressor = EventSuppressor()
    let touchStream = TouchStream()
    let recognizer: GestureRecognizer
    let dispatcher: ActionDispatcher

    @Published private(set) var touchStatus: TouchStreamStatus = .stopped
    @Published private(set) var lastGesture: String = "none yet"
    @Published private(set) var liveFingerCount: Int = 0
    /// Runtime-only pause, deliberately not persisted: Baton should never come
    /// back from a restart silently doing nothing.
    @Published var isPaused = false {
        didSet {
            BatonSetSuppressionEnabled(!isPaused && preferences.data.suppressUnderlyingScroll)
            onStateChange?()
        }
    }

    /// Fired whenever anything the menu bar item renders has changed.
    var onStateChange: (() -> Void)?

    private var pollTimer: Timer?
    private var pollTick: UInt64 = 0
    private var cancellables = Set<AnyCancellable>()

    private init() {
        recognizer = GestureRecognizer(preferences: Preferences.shared.data)
        dispatcher = ActionDispatcher(preferences: Preferences.shared.data)
    }

    // MARK: - Start-up

    func start() {
        Log.write("Baton \(AppInfo.version) (\(AppInfo.build)) starting, bundle \(AppInfo.bundleIdentifier)")

        preferences.onChange = { [weak self] data in
            guard let self else { return }
            self.recognizer.update(preferences: data)
            self.dispatcher.update(preferences: data)
            BatonSetSuppressionEnabled(!self.isPaused && data.suppressUnderlyingScroll)
            self.onStateChange?()
        }

        recognizer.onGesture = { [weak self] gesture in
            // Hop off the multitouch thread. Everything downstream of here is
            // main-queue work.
            DispatchQueue.main.async {
                guard let self, !self.isPaused else { return }
                let action = self.preferences.action(for: gesture)
                self.dispatcher.perform(gesture)
                self.lastGesture = gesture.displayName + " → " + action.displayName
                Log.write("gesture \(gesture.rawValue) -> \(action.rawValue)")
            }
        }

        touchStream.onFrame = { [weak self] frame in
            self?.recognizer.process(frame)
        }
        touchStream.onStatusChange = { [weak self] status in
            self?.touchStatus = status
            self?.onStateChange?()
        }
        touchStream.observeSystemEvents()

        // Accessibility first: without it neither the tap nor the media keys
        // work, and the prompt is the only thing that gets the user moving.
        if !permissions.isTrusted {
            permissions.requestWithPrompt()
        }

        installTap()
        touchStream.start()
        systemCheck.refresh()
        permissions.refresh(tapExists: suppressor.hasTap, tapAlive: suppressor.isAlive)

        if preferences.data.checkForUpdates {
            updates.check()
        }

        startPolling()
    }

    /// `quiet` suppresses the log line for the periodic retry, which would
    /// otherwise print once every few seconds for as long as the user has not
    /// granted Accessibility.
    @discardableResult
    func installTap(quiet: Bool = false) -> Bool {
        let created = suppressor.install(quiet: quiet)
        if !quiet || created != lastTapInstallSucceeded {
            Log.write("event tap installed: \(created), tier: "
                      + (suppressor.tier.map(String.init(describing:)) ?? "none"))
        }
        lastTapInstallSucceeded = created
        permissions.refresh(tapExists: suppressor.hasTap, tapAlive: suppressor.isAlive)
        onStateChange?()
        return created
    }

    private var lastTapInstallSucceeded: Bool?

    func shutdown() {
        Log.write("shutting down; restoring the system to how it was found")
        pollTimer?.invalidate()
        pollTimer = nil
        touchStream.stop()
        suppressor.uninstall()
        BatonSetFingerCount(0)
        BatonSetMomentumDeadline(0)
    }

    // MARK: - Watchdog

    /// Re-checks the two things that silently go wrong: the tap dying, and a
    /// grant that macOS reports as present but no longer honours.
    private func startPolling() {
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            // Added to the main run loop below, so this body is on the main
            // thread by construction.
            MainActor.assumeIsolated {
            guard let self else { return }
            let count = Int(BatonGetFingerCount())
            if count != self.liveFingerCount { self.liveFingerCount = count }

            let before = self.permissions.state
            self.permissions.refresh(tapExists: self.suppressor.hasTap,
                                     tapAlive: self.suppressor.isAlive)
            if self.permissions.state != before { self.onStateChange?() }

            // Anything other than a live tap is worth retrying periodically:
            // a tap that died, and a tap that was never created because
            // Accessibility had not been granted yet. The retry is what lets
            // Baton start working the moment permission is given, instead of
            // sitting inert until the next launch.
            self.pollTick &+= 1
            if !self.suppressor.isAlive && self.pollTick % 5 == 0 {
                self.installTap(quiet: true)
            }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    // MARK: - Menu bar summary

    /// What the status item draws. The baton mark is the app's own, so it is
    /// used for the states where Baton is simply doing its job. Anything the
    /// user has to act on deliberately switches to a system symbol, because a
    /// warning triangle is recognized instantly and a stylised baton is not.
    enum StatusIcon: Equatable {
        case baton
        case symbol(String)

        /// System symbol equivalent, for the places that render a plain symbol.
        var symbolName: String {
            switch self {
            case .baton: return "music.note"
            case .symbol(let name): return name
            }
        }
    }

    struct Summary {
        var icon: StatusIcon
        var title: String
        var detail: String
        var isProblem: Bool
    }

    var summary: Summary {
        if isPaused {
            // Dimmed rather than a different glyph: Baton is installed and
            // healthy, it is just not listening. The menu and the tooltip say
            // so in words.
            return Summary(icon: .baton,
                           title: "Gestures paused",
                           detail: "Baton is not acting on anything.",
                           isProblem: false)
        }
        switch permissions.state {
        case .denied:
            return Summary(icon: .symbol("exclamationmark.triangle"),
                           title: "Accessibility permission needed",
                           detail: "Baton cannot read gestures or send media keys without it.",
                           isProblem: true)
        case .staleGrant:
            return Summary(icon: .symbol("exclamationmark.triangle"),
                           title: "Permission needs repairing",
                           detail: "macOS shows the checkbox as ticked, but the grant is stale.",
                           isProblem: true)
        case .granted:
            break
        }
        switch touchStatus {
        case .unsupported(let message):
            return Summary(icon: .symbol("exclamationmark.triangle"),
                           title: "Trackpad unavailable",
                           detail: message,
                           isProblem: true)
        case .layoutMismatch:
            return Summary(icon: .symbol("exclamationmark.triangle"),
                           title: "Baton can't read this trackpad on this macOS version",
                           detail: "The touch data did not look like anything Baton understands, "
                                 + "so it stopped rather than act on it.",
                           isProblem: true)
        case .noDevice:
            return Summary(icon: .symbol("exclamationmark.triangle"),
                           title: "No trackpad found",
                           detail: "Baton needs a built-in trackpad or a Magic Trackpad.",
                           isProblem: true)
        case .stopped:
            return Summary(icon: .symbol("exclamationmark.triangle"),
                           title: "Not running",
                           detail: "The touch stream is stopped.",
                           isProblem: true)
        case .validating:
            return Summary(icon: .symbol("hand.point.up.left"),
                           title: "Checking the trackpad…",
                           detail: "Rest three fingers on the trackpad to finish the check.",
                           isProblem: false)
        case .running:
            if systemCheck.hasBlockingProblem {
                return Summary(icon: .symbol("exclamationmark.triangle"),
                               title: "A macOS setting is blocking Baton",
                               detail: systemCheck.blockingItems.first?.title ?? "",
                               isProblem: true)
            }
            return Summary(icon: .baton,
                           title: "Baton is running",
                           detail: "Three-finger gestures are active.",
                           isProblem: false)
        }
    }
}
