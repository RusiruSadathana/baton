import Foundation

/// Runtime binding to the private multitouch framework.
///
/// The framework is opened by absolute path with `dlopen` and every symbol is
/// resolved with `dlsym`. Baton never links against it, so a version of macOS
/// that moves, renames or removes it produces a message in the menu bar rather
/// than a process that refuses to launch.
final class MultitouchBridge {

    enum LoadFailure: Error, CustomStringConvertible {
        case frameworkMissing(String)
        case symbolMissing(String)

        var description: String {
            switch self {
            case .frameworkMissing(let detail):
                return "The system multitouch framework could not be opened (\(detail))."
            case .symbolMissing(let name):
                return "The system multitouch framework is missing '\(name)'."
            }
        }
    }

    private static let frameworkPath =
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    private let handle: UnsafeMutableRawPointer

    let createDefaultDevice: BatonDeviceCreateDefaultFn
    let createDeviceList: BatonDeviceCreateListFn?
    let registerCallback: BatonRegisterCallbackFn
    let unregisterCallback: BatonUnregisterCallbackFn?
    let startDevice: BatonDeviceStartFn
    let stopDevice: BatonDeviceStopFn

    init() throws {
        guard let handle = dlopen(MultitouchBridge.frameworkPath, RTLD_LAZY) else {
            let detail = dlerror().map { String(cString: $0) } ?? "not found"
            throw LoadFailure.frameworkMissing(detail.isEmpty ? "not found" : detail)
        }
        self.handle = handle

        func symbol(_ name: String) throws -> UnsafeMutableRawPointer {
            guard let sym = dlsym(handle, name) else { throw LoadFailure.symbolMissing(name) }
            return sym
        }
        func optionalSymbol(_ name: String) -> UnsafeMutableRawPointer? {
            dlsym(handle, name)
        }

        createDefaultDevice = unsafeBitCast(try symbol("MTDeviceCreateDefault"),
                                            to: BatonDeviceCreateDefaultFn.self)
        registerCallback    = unsafeBitCast(try symbol("MTRegisterContactFrameCallback"),
                                            to: BatonRegisterCallbackFn.self)
        startDevice         = unsafeBitCast(try symbol("MTDeviceStart"),
                                            to: BatonDeviceStartFn.self)
        stopDevice          = unsafeBitCast(try symbol("MTDeviceStop"),
                                            to: BatonDeviceStopFn.self)

        // These two are conveniences. Their absence costs us multi-device
        // support and tidy teardown, neither of which is worth failing over.
        createDeviceList = optionalSymbol("MTDeviceCreateList").map {
            unsafeBitCast($0, to: BatonDeviceCreateListFn.self)
        }
        unregisterCallback = optionalSymbol("MTUnregisterContactFrameCallback").map {
            unsafeBitCast($0, to: BatonUnregisterCallbackFn.self)
        }

        Log.write("multitouch framework loaded; "
                  + "device list \(createDeviceList == nil ? "unavailable" : "available"), "
                  + "unregister \(unregisterCallback == nil ? "unavailable" : "available")")
    }

    /// The device array returned by the framework owns the device handles it
    /// contains. Releasing it leaves every handle we copied out dangling — and
    /// a dangling device registers a callback that is never called, which looks
    /// exactly like a trackpad that emits nothing. So the array is held for as
    /// long as the handles are in use.
    private var retainedDeviceList: CFMutableArray?

    /// Every attached multitouch device, or just the built-in one if the list
    /// symbol was not available.
    func allDevices() -> [BatonDeviceRef] {
        if let createList = createDeviceList, let list = createList()?.takeRetainedValue() {
            retainedDeviceList = list
            let count = CFArrayGetCount(list)
            var devices: [BatonDeviceRef] = []
            devices.reserveCapacity(count)
            for index in 0..<count {
                if let raw = CFArrayGetValueAtIndex(list, index) {
                    devices.append(UnsafeMutableRawPointer(mutating: raw))
                }
            }
            if !devices.isEmpty { return devices }
        }
        if let device = createDefaultDevice() { return [device] }
        return []
    }

    /// How many devices are attached right now, without disturbing the handles
    /// currently registered. Used by the reconcile timer that notices a Magic
    /// Trackpad being paired or unpaired mid-session.
    func deviceCount() -> Int {
        guard let createList = createDeviceList,
              let list = createList()?.takeRetainedValue() else {
            return retainedDeviceList.map { CFArrayGetCount($0) } ?? 1
        }
        return CFArrayGetCount(list)
    }
}
