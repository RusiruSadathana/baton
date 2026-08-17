import Foundation
import AppKit

/// One validated frame of touch data, reduced to what the recognizer needs.
/// Deliberately a value type with no heap storage: it is built inside the
/// framework's callback, tens of thousands of times a minute.
struct TouchFrame {
    var timestamp: Double
    var touchingCount: Int
    /// Mean position of the touching contacts, normalized 0...1 with the
    /// origin at the bottom-left of the trackpad. Only meaningful when
    /// `touchingCount > 0`.
    var centroidX: Double
    var centroidY: Double
}

/// Result of the struct-layout plausibility guard described in the README's
/// security notes. A mismatched layout does not throw — it yields believable
/// garbage — so nothing is acted on until the data has proved itself.
enum LayoutValidation: Equatable {
    case unvalidated
    case valid
    case invalid
}

enum TouchStreamStatus: Equatable {
    case stopped
    case unsupported(String)   /// framework or symbols unavailable
    case noDevice
    case validating
    case running
    case layoutMismatch        /// the guard tripped; we refuse to read further
}

/// The C callback cannot capture context, so the live stream is reachable
/// through this. Written once during setup, read on the framework's thread.
nonisolated(unsafe) private weak var activeStream: TouchStream?

private func batonContactFrameCallback(device: BatonDeviceRef?,
                                       contacts: UnsafeMutablePointer<BatonContact>?,
                                       contactCount: Int32,
                                       timestamp: Double,
                                       frameNumber: Int32) -> Int32 {
    activeStream?.handleFrame(contacts: contacts,
                              contactCount: contactCount,
                              timestamp: timestamp)
    return 0
}

/// Owns the multitouch devices, validates their data, and publishes frames.
final class TouchStream {

    /// Called on the multitouch framework's own thread for every validated
    /// frame. Keep the work here short.
    var onFrame: ((TouchFrame) -> Void)?
    /// Called on the main queue whenever `status` changes.
    var onStatusChange: ((TouchStreamStatus) -> Void)?

    /// Status is written from both the main queue (start/stop) and the
    /// framework's callback thread (validation outcome), so it is guarded.
    private let statusLock = NSLock()
    private var storedStatus: TouchStreamStatus = .stopped

    var status: TouchStreamStatus {
        statusLock.lock()
        defer { statusLock.unlock() }
        return storedStatus
    }

    private func setStatus(_ new: TouchStreamStatus) {
        statusLock.lock()
        let changed = storedStatus != new
        storedStatus = new
        statusLock.unlock()
        guard changed else { return }
        Log.write("touch stream status: \(new)")
        DispatchQueue.main.async { [weak self] in self?.onStatusChange?(new) }
    }

    private var bridge: MultitouchBridge?
    private var devices: [BatonDeviceRef] = []
    private var reconcileTimer: Timer?

    // --- Layout validation state (touched only on the callback thread) ---
    private var validation: LayoutValidation = .unvalidated
    private var cleanFrameRun = 0
    private static let requiredCleanFrames = 10
    private static let plausibleCoordinate = -0.05...1.05
    private static let plausibleContactCount = 0...16

    private let contactStride = MemoryLayout<BatonContact>.stride

    /// Test hook. `BATON_FORCE_BAD_STRIDE=1` makes Baton read the frame with a
    /// deliberately wrong layout — as if the struct had gained a field at the
    /// top — so the guard can be exercised on a healthy machine. See
    /// "Verifying the layout guard" in the README.
    ///
    /// The misreading is done out of a scratch buffer Baton owns rather than
    /// off the framework's own, because the whole point is to prove the guard
    /// catches a bad layout *without* crashing, and reading a real buffer at
    /// the wrong stride would run off the end of it.
    private let forceLayoutMismatch =
        ProcessInfo.processInfo.environment["BATON_FORCE_BAD_STRIDE"] == "1"
    private static let scratchCapacity = 2048
    private lazy var scratch: UnsafeMutableRawPointer? = {
        guard forceLayoutMismatch else { return nil }
        Log.write("BATON_FORCE_BAD_STRIDE set — misreading the contact layout on purpose")
        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: TouchStream.scratchCapacity, alignment: 16)
        buffer.initializeMemory(as: UInt8.self, repeating: 0,
                                count: TouchStream.scratchCapacity)
        return buffer
    }()

    // --- Diagnostics surfaced in Preferences ---
    private(set) var framesSeen: UInt64 = 0
    private(set) var lastContactCount: Int = 0

    // MARK: - Lifecycle

    func start() {
        stop(resetValidation: false)

        if bridge == nil {
            do {
                bridge = try MultitouchBridge()
            } catch {
                let message = (error as? MultitouchBridge.LoadFailure)?.description
                    ?? "The system multitouch framework could not be loaded."
                setStatus(.unsupported(message))
                return
            }
        }
        guard let bridge else { return }

        if validation == .invalid {
            setStatus(.layoutMismatch)
            return
        }

        devices = bridge.allDevices()
        guard !devices.isEmpty else {
            setStatus(.noDevice)
            scheduleReconcile()
            return
        }

        activeStream = self
        for device in devices {
            bridge.registerCallback(device, batonContactFrameCallback)
            bridge.startDevice(device, 0)
        }
        setStatus(validation == .valid ? .running : .validating)
        Log.write("started \(devices.count) multitouch device(s); contact stride \(contactStride) bytes")
        scheduleReconcile()
    }

    func stop(resetValidation: Bool = true) {
        if let bridge {
            for device in devices {
                bridge.stopDevice(device)
                bridge.unregisterCallback?(device, batonContactFrameCallback)
            }
        }
        devices.removeAll()
        BatonSetFingerCount(0)
        if resetValidation {
            reconcileTimer?.invalidate()
            reconcileTimer = nil
            activeStream = nil
            setStatus(.stopped)
        }
    }

    /// Full teardown and restart. Used after wake from sleep, where the
    /// trackpad hardware reinitializes and silently drops our registration.
    func restart(reason: String) {
        Log.write("restarting touch stream: \(reason)")
        stop(resetValidation: false)
        start()
    }

    func observeSystemEvents() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didWakeNotification,
                           object: nil, queue: .main) { [weak self] _ in
            // The hardware needs a moment to come back before it will accept
            // a fresh registration.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self?.restart(reason: "wake from sleep")
            }
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                           object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self?.restart(reason: "displays woke")
            }
        }
    }

    /// Catches a Magic Trackpad being paired or unpaired mid-session. Device
    /// handles are opaque and not comparable across calls, so a change in the
    /// device count is the signal we can trust.
    private func scheduleReconcile() {
        reconcileTimer?.invalidate()
        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            guard let self, let bridge = self.bridge else { return }
            guard self.validation != .invalid else { return }
            let current = bridge.deviceCount()
            if current != self.devices.count {
                self.restart(reason: "trackpad count changed \(self.devices.count) -> \(current)")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        reconcileTimer = timer
    }

    // MARK: - Frame handling (multitouch framework thread)

    fileprivate func handleFrame(contacts: UnsafeMutablePointer<BatonContact>?,
                                 contactCount: Int32,
                                 timestamp: Double) {
        guard validation != .invalid else { return }

        let count = Int(contactCount)
        var frameIsClean = TouchStream.plausibleContactCount.contains(count)

        var touching = 0
        var sumX = 0.0
        var sumY = 0.0

        if frameIsClean, count > 0, let base = contacts {
            var raw = UnsafeRawPointer(base)
            var skew = 0
            if forceLayoutMismatch, let scratch {
                let copied = min(count * contactStride, TouchStream.scratchCapacity - 64)
                scratch.copyMemory(from: base, byteCount: copied)
                raw = UnsafeRawPointer(scratch)
                skew = 4
            }
            for index in 0..<count {
                // Read through a raw pointer at an explicit stride so the
                // layout guard can be exercised with a deliberately wrong one.
                // Unaligned because the test hook shifts the base by four bytes.
                let contact = raw.loadUnaligned(fromByteOffset: skew + index * contactStride,
                                                as: BatonContact.self)
                let x = Double(contact.normalized.position.x)
                let y = Double(contact.normalized.position.y)

                guard x.isFinite, y.isFinite,
                      TouchStream.plausibleCoordinate.contains(x),
                      TouchStream.plausibleCoordinate.contains(y) else {
                    frameIsClean = false
                    break
                }
                if contact.state == BatonTouchStateMakeTouch.rawValue
                    || contact.state == BatonTouchStateTouching.rawValue {
                    touching += 1
                    sumX += x
                    sumY += y
                }
            }
        }

        if validation == .unvalidated {
            if !frameIsClean {
                failValidation()
                return
            }
            // Empty frames are trivially plausible, so they must not count
            // toward the run — a wrong layout would sail through while the
            // trackpad sat idle. Only frames carrying real contacts prove
            // anything about the struct offsets.
            if count > 0 {
                cleanFrameRun += 1
                if cleanFrameRun >= TouchStream.requiredCleanFrames {
                    validation = .valid
                    setStatus(.running)
                    Log.write("contact layout validated after \(cleanFrameRun) frames")
                }
            }
            // Nothing is acted on until the layout has proved itself.
            BatonSetFingerCount(0)
            return
        }

        guard frameIsClean else {
            // A single bad frame on an already-validated device is treated as
            // noise, not as a layout problem: drop it and carry on.
            return
        }

        framesSeen &+= 1
        lastContactCount = touching

        // Suppression must be armed the instant the third finger lands, long
        // before any swipe is recognized.
        BatonSetFingerCount(Int32(touching))

        let frame = TouchFrame(timestamp: timestamp,
                               touchingCount: touching,
                               centroidX: touching > 0 ? sumX / Double(touching) : 0,
                               centroidY: touching > 0 ? sumY / Double(touching) : 0)
        onFrame?(frame)
    }

    private func failValidation() {
        validation = .invalid
        cleanFrameRun = 0
        BatonSetFingerCount(0)
        Log.write("contact layout guard tripped — refusing to read this trackpad")
        if let bridge {
            for device in devices { bridge.stopDevice(device) }
        }
        setStatus(.layoutMismatch)
    }
}
