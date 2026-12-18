import AppKit
import Playback

@MainActor
final class SessionMonitor {
    private var process: Process?
    private var reader: Task<Void, Never>?
    var onAvailabilityChange: (Bool) -> Void = { _ in }
    private var latest = Session.unknown {
        didSet {
            if (latest == .unknown) != (oldValue == .unknown) {
                onAvailabilityChange(latest != .unknown)
            }
        }
    }
    var session: Session { process?.isRunning == true ? latest : .unknown }

    func start() {
        guard reader == nil, let resources = Bundle.main.resourceURL,
              let frameworks = Bundle.main.privateFrameworksURL else { return }
        reader = Task {
            while !Task.isCancelled {
                let child = Process()
                child.executableURL = URL(filePath: "/usr/bin/perl")
                child.arguments = [
                    resources.appending(path: "mediaremote-adapter.pl").path,
                    frameworks.appending(path: "MediaRemoteAdapter.framework").path,
                    "stream", "--no-diff", "--no-artwork", "--allow-missing-title"
                ]
                let pipe = Pipe()
                child.standardOutput = pipe
                child.standardInput = FileHandle.nullDevice
                process = child
                do {
                    try child.run()
                    for try await line in pipe.fileHandleForReading.bytes.lines {
                        guard !Task.isCancelled else { return }
                        latest = Session(snapshot: line) { pid in
                            // Signal zero probes liveness without sending a signal.
                            kill(pid, 0) == 0 || errno != ESRCH
                        }
                    }
                } catch {
                    if Task.isCancelled { return }
                    NSLog("MacTwix: %@", error.localizedDescription)
                }
                guard !Task.isCancelled else { return }
                latest = .unknown
                if child.isRunning { child.terminate() }
                process = nil
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func stop() {
        latest = .unknown
        reader?.cancel()
        reader = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
    }
}

@MainActor
final class MediaKeyMonitor {
    let monitor = SessionMonitor()
    private var key = PlayKey()
    private var tap: CFMachPort?
    var onPress: () -> Void = {}
    var isActive: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func start() {
        guard tap == nil else { return }
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                // The run loop source is installed exclusively on the main thread.
                let owner = Unmanaged<MediaKeyMonitor>.fromOpaque(context!).takeUnretainedValue()
                let consumed = MainActor.assumeIsolated { owner.consume(type, event) }
                return consumed ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        monitor.start()
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        key = PlayKey()
        monitor.stop()
    }

    private func consume(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let native = NSEvent(cgEvent: event), native.type == .systemDefined else { return false }
        switch key.handle(subtype: Int(native.subtype.rawValue), data: native.data1, session: monitor.session) {
        case .forward: return false
        case .consume: return true
        case .launch:
            DispatchQueue.main.async { self.onPress() }
            return true
        }
    }
}
