import AppKit

@MainActor
final class HoldToQuit {
    private var pending: Task<Void, Never>?
    private var start: CGPoint?

    func cancel() {
        pending?.cancel()
        pending = nil
        start = nil
    }

    func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .leftMouseDragged, let start, hypot(start.x-event.location.x, start.y-event.location.y) <= 4 {
            return
        }
        cancel()
        guard type == .leftMouseDown,
              event.flags.intersection([.maskCommand, .maskControl, .maskShift, .maskAlternate]).isEmpty else { return }
        let point = event.location
        start = point
        let deadline = ContinuousClock.now + .milliseconds(800)
        pending = Task { [weak self] in
            // Short clicks pass through without any AX queries or synthetic input.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let first = self?.button(at: point) else { return }
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, CGEventSource.buttonState(.combinedSessionState, button: .left),
                  let current = CGEvent(source: nil)?.location,
                  hypot(point.x-current.x, point.y-current.y) <= 4,
                  let last = self?.button(at: current), first == last,
                  let app = NSRunningApplication(processIdentifier: last.pid),
                  AutoQuit.identifier(app) != nil, !app.isHidden else { return }
            // This is an explicit quit, separate from the last-window exceptions.
            _ = app.terminate()
        }
    }

    private struct Target: Equatable {
        let pid: pid_t
        let window: AXUIElement
        let button: AXUIElement
    }

    private func button(at point: CGPoint) -> Target? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.12)
        defer { AXUIElementSetMessagingTimeout(system, 0) }
        var hit: AXUIElement?
        var pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &pid) == .success else { return nil }
        AXUIElementSetMessagingTimeout(hit, 0.12)
        guard axValue(hit, kAXSubroleAttribute) == kAXCloseButtonSubrole,
              axValue(hit, kAXEnabledAttribute) == true,
              let window: AXUIElement = axValue(hit, kAXWindowAttribute),
              axValue(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
              axValue(window, kAXCloseButtonAttribute) == hit else { return nil }
        return Target(pid: pid, window: window, button: hit)
    }
}
