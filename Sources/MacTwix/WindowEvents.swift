import AppKit

/// Follow only the frontmost process. AX delivers callbacks on the main run loop.
@MainActor
final class WindowEvents: NSObject {
    private var retry: Task<Void, Never>?
    private var observer: AXObserver?
    private var pid: pid_t?
    private let changed: () -> Void
    private var dragged: AXUIElement?

    init(changed: @escaping () -> Void) {
        self.changed = changed
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activated),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        activated()
    }

    func stop() {
        retry?.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        detach()
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        pid = nil
        dragged = nil
    }

    @objc private func activated() {
        retry?.cancel()
        follow()
        changed()
        // Activation can precede the new process accepting AX registrations.
        if pid == nil && AXIsProcessTrusted() {
            retry = Task { [weak self] in
                for delay in [300, 900] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled, let self, pid == nil else { return }
                    follow()
                    if pid != nil { changed(); return }
                }
            }
        }
    }

    func follow() {
        let app = NSWorkspace.shared.frontmostApplication
        let next = AXIsProcessTrusted() && app != .current ? app?.processIdentifier : nil
        guard pid != next else { return }
        detach()
        guard let next else { return }
        var created: AXObserver?
        let result = AXObserverCreate(next, { _, element, name, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let owner = Unmanaged<WindowEvents>.fromOpaque(context).takeUnretainedValue()
                owner.receive(element, name as String)
            }
        }, &created)
        guard result == .success, let created else { return }
        let target = AXUIElementCreateApplication(next)
        AXUIElementSetMessagingTimeout(target, 0.1)
        let names = [kAXWindowResizedNotification, kAXWindowMovedNotification,
                     kAXFocusedWindowChangedNotification, kAXWindowDeminiaturizedNotification]
        var registered = false
        for name in names {
            if AXObserverAddNotification(created, target, name as CFString,
                                         Unmanaged.passUnretained(self).toOpaque()) == .success {
                registered = true
            }
        }
        guard registered else { return }
        pid = next
        observer = created
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
    }

    private func receive(_ element: AXUIElement, _ name: String) {
        let resized = name == kAXWindowResizedNotification
        if resized || name == kAXWindowMovedNotification {
            let recentDrag = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                       eventType: .leftMouseDragged) < 0.35
            if NSEvent.pressedMouseButtons != 0 || recentDrag { dragged = element }
            else if dragged == element && resized { dragged = nil }
        }
        changed()
    }

    func manuallyAdjusted(_ window: AXUIElement) -> Bool { dragged == window }
}
