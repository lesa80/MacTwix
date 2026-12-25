import AppKit
import UtilityCore

@MainActor
final class DockGapGuard {
    private struct DockAPI {
        let hidden: @convention(c) () -> UInt8
        let setHidden: @convention(c) (UInt8) -> Void
        let orientation: @convention(c) (UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Void

        init?() {
            let path = "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices"
            guard let library = dlopen(path, RTLD_LAZY),
                  let get = dlsym(library, "CoreDockGetAutoHideEnabled"),
                  let set = dlsym(library, "CoreDockSetAutoHideEnabled"),
                  let side = dlsym(library, "CoreDockGetOrientationAndPinning") else { return nil }
            hidden = unsafeBitCast(get, to: (@convention(c) () -> UInt8).self)
            setHidden = unsafeBitCast(set, to: (@convention(c) (UInt8) -> Void).self)
            orientation = unsafeBitCast(side, to: (@convention(c) (UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Void).self)
        }

        var bottomAutoHide: Bool {
            var side: Int32 = 0, pin: Int32 = 0
            orientation(&side, &pin)
            return side == 2 && hidden() != 0
        }
    }

    private lazy var api = DockAPI()
    private var gate = DockRepairGate()
    private var timer: Timer?
    private var events: WindowEvents?
    private var pending: Task<Void, Never>?
    private var repair: Task<Void, Never>?
    private var restoring = false

    func monitor(_ enabled: Bool) -> Bool {
        guard enabled else {
            timer?.invalidate()
            timer = nil
            events?.stop()
            events = nil
            pending?.cancel()
            pending = nil
            repair?.cancel()
            repair = nil
            restore()
            return true
        }
        guard api != nil else { return false }
        if timer == nil {
            events = WindowEvents { [weak self] in self?.schedule() }
            timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.events?.follow()
                    self?.schedule()
                }
            }
            timer?.tolerance = 2
            schedule()
        } else {
            events?.follow()
        }
        return true
    }

    private func restore() {
        if restoring { api?.setHidden(1); restoring = false }
    }

    private func available(_ screen: NSScreen, _ id: CGDirectDisplayID) -> Bool {
        let cursor = NSEvent.mouseLocation
        guard CGDisplayIsAsleep(id) == 0, NSEvent.pressedMouseButtons == 0,
              !screen.frame.contains(cursor) || cursor.y > screen.frame.minY + 12,
              let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey] as? Bool == true,
              session[kCGSessionLoginDoneKey] as? Bool == true,
              session["CGSSessionScreenIsLocked"] as? Bool != true else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: "local.dockgap.guard").isEmpty
    }

    private func dockHidden(_ gap: DockGap) -> Bool {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        var valid = DarwinBoolean(false)
        guard CFPreferencesGetAppBooleanValue("autohide" as CFString, domain, &valid), valid.boolValue,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]],
              !windows.isEmpty else { return false }
        for window in windows where window[kCGWindowOwnerName as String] as? String == "Dock" {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), !rect.intersects(gap.bottom) else { return false }
        }
        return true
    }

    private func focused(_ gap: DockGap) -> AXUIElement? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication, app != .current else { return nil }
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.15)
        guard let window: AXUIElement = axValue(target, kAXFocusedWindowAttribute),
              events?.manuallyAdjusted(window) != true else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.15)
        var rect = CGRect.zero
        guard axValue(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
              axValue(window, "AXFullScreen") != true, axValue(window, kAXMinimizedAttribute) == false,
              let p: AXValue = axValue(window, kAXPositionAttribute),
              let s: AXValue = axValue(window, kAXSizeAttribute),
              AXValueGetValue(p, .cgPoint, &rect.origin), AXValueGetValue(s, .cgSize, &rect.size),
              gap.fills(rect), app.isActive else { return nil }
        return window
    }

    private func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private struct Candidate: Equatable {
        let gap: DockGap
        let window: AXUIElement?
    }

    private func candidate() -> Candidate? {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return nil }
        for screen in screens {
            guard let id = displayID(screen) else { continue }
            if screen.visibleFrame.minY == screen.frame.minY { gate.recovered(id); continue }
            guard gate.allows(id, now: ProcessInfo.processInfo.systemUptime),
                  let gap = DockGap(display: id, frame: screen.frame, visible: screen.visibleFrame, primaryTop: top),
                  api?.bottomAutoHide == true, available(screen, id) else { continue }
            let window = focused(gap)
            // Without AX, keep the original single-screen workspace-only fallback.
            guard window != nil || (!AXIsProcessTrusted() && screens.count == 1),
                  dockHidden(gap) else { continue }
            return Candidate(gap: gap, window: window)
        }
        return nil
    }

    private func schedule() {
        pending?.cancel()
        guard repair == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let first = self?.candidate() else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, self?.candidate() == first else { return }
            self?.fix(first)
        }
    }

    private func fix(_ match: Candidate) {
        guard let api else { return }
        let gap = match.gap
        gate.attempted(gap.display, now: ProcessInfo.processInfo.systemUptime)
        restoring = true
        api.setHidden(0)
        repair = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            restore()
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            defer { repair = nil }
            guard api.bottomAutoHide, let top = NSScreen.screens.first?.frame.maxY,
                  let screen = NSScreen.screens.first(where: { displayID($0) == gap.display }),
                  screen.frame == gap.frame, available(screen, gap.display),
                  DockGap.ax(screen.visibleFrame, primaryTop: top) == gap.restored else { return }
            gate.recovered(gap.display)
            guard let window = match.window, focused(gap) == window else { return }
            var size = gap.restored.size
            if let value = AXValueCreate(.cgSize, &size) {
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
            }
        }
    }
}
