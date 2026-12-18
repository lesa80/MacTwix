import CoreGraphics
import Foundation
import Synchronization

private let contacts = Mutex(Contacts())

// MultitouchSupport is private. Resolve symbols at runtime so an incompatible
// OS can disable just this utility. The opaque touch data is never read.
private typealias Device = UnsafeRawPointer
private typealias Frame = @convention(c) (Device, UnsafeRawPointer?, Int32, Double, Int32) -> Void
private let frame: Frame = { device, _, count, _, _ in
    contacts.withLock {
        $0.update(device: UInt(bitPattern: device), count: Int(count), at: DispatchTime.now().uptimeNanoseconds)
    }
}

private struct Multitouch {
    typealias List = @convention(c) () -> Unmanaged<CFArray>?
    typealias Start = @convention(c) (Device, Int32) -> Int32
    typealias Stop = @convention(c) (Device) -> Int32
    typealias Running = @convention(c) (Device) -> Bool
    typealias Dimensions = @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    typealias Register = @convention(c) (Device, Frame) -> Void
    let list: List
    let register: Register
    let unregister: Register
    let start: Start
    let stop: Stop
    let running: Running
    let dimensions: Dimensions

    static let shared: Multitouch? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                                   RTLD_NOW | RTLD_LOCAL),
              let list = dlsym(library, "MTDeviceCreateList"),
              let register = dlsym(library, "MTRegisterContactFrameCallback"),
              let unregister = dlsym(library, "MTUnregisterContactFrameCallback"),
              let start = dlsym(library, "MTDeviceStart"),
              let stop = dlsym(library, "MTDeviceStop"),
              let running = dlsym(library, "MTDeviceIsRunning"),
              let dimensions = dlsym(library, "MTDeviceGetSensorSurfaceDimensions") else { return nil }
        return Multitouch(list: unsafeBitCast(list, to: List.self),
                          register: unsafeBitCast(register, to: Register.self),
                          unregister: unsafeBitCast(unregister, to: Register.self),
                          start: unsafeBitCast(start, to: Start.self),
                          stop: unsafeBitCast(stop, to: Stop.self),
                          running: unsafeBitCast(running, to: Running.self),
                          dimensions: unsafeBitCast(dimensions, to: Dimensions.self))
    }()
}

@MainActor
public final class TrackpadMonitor {
    public enum State { case off, unavailable, noDevice, noAccess, active }
    public private(set) var state = State.off
    private var tap: CFMachPort?
    private var deviceList: CFArray?
    private var devices: [Device] = []
    private var button = MiddleButton()

    public init() {}

    public func start() {
        if let tap, CGEvent.tapIsEnabled(tap: tap), let api = Multitouch.shared,
           devices.allSatisfy({ api.running($0) }) { return }
        stop()
        guard let api = Multitouch.shared else { state = .unavailable; return }
        guard let list = api.list()?.takeRetainedValue() else { state = .noDevice; return }
        deviceList = list
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            var width: Int32 = 0, height: Int32 = 0
            // Exclude narrow sensors such as Magic Mouse and Touch Bar.
            guard api.dimensions(device, &width, &height) == 0, width >= 8000, height >= 5000 else { continue }
            api.register(device, frame)
            _ = api.start(device, 0)
            if api.running(device) {
                devices.append(device)
            } else {
                api.unregister(device, frame)
            }
        }
        guard !devices.isEmpty else { stop(); state = .noDevice; return }
        let events: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                     .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                let owner = Unmanaged<TrackpadMonitor>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { owner.handle(type, event) }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { stop(); state = .noAccess; return }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        state = .active
    }

    public func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        if !devices.isEmpty, let api = Multitouch.shared {
            for device in devices {
                api.unregister(device, frame)
                _ = api.stop(device)
            }
        }
        devices.removeAll()
        deviceList = nil
        contacts.withLock { $0 = Contacts() }
        button = MiddleButton()
        state = .off
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let active = (type == .leftMouseDown || type == .rightMouseDown) &&
            contacts.withLock { $0.hasThree(at: DispatchTime.now().uptimeNanoseconds) }
        button.transform(event, threeFingers: active)
    }
}
