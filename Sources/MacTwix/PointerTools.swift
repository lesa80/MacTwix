import AppKit
import IOKit.hidsystem
import UtilityCore

// Use only the mouse parameter. Do not change global preferences or trackpad acceleration.
@MainActor
struct MouseAcceleration {
    private let savedKey = "originalMouseAcceleration"
    private let key = "HIDMouseAcceleration" as CFString
    private let defaults = UserDefaults.standard
    private var applied = false

    mutating func setLinear(_ enabled: Bool) -> Bool {
        let saved = defaults.object(forKey: savedKey) as? Double
        if enabled == applied && (enabled || saved == nil) { return true }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 1, &port) == KERN_SUCCESS else { return false }
        defer { IOServiceClose(port) }
        var current = 0.0
        guard IOHIDGetAccelerationWithKey(port, key, &current) == KERN_SUCCESS else { return false }
        if enabled && current >= 0 {
            defaults.set(current, forKey: savedKey)
            guard IOHIDSetAccelerationWithKey(port, key, -1) == KERN_SUCCESS,
                  IOHIDGetAccelerationWithKey(port, key, &current) == KERN_SUCCESS,
                  current < 0 else { return false }
        } else if !enabled {
            // Respect changes made by the user or another mouse driver.
            if current == -1, let saved,
               IOHIDSetAccelerationWithKey(port, key, saved) != KERN_SUCCESS { return false }
            defaults.removeObject(forKey: savedKey)
        }
        applied = enabled
        return true
    }
}

@MainActor
final class DockClick {
    private var press: DockPress?

    func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .leftMouseDragged { press = nil; return }
        let start = press
        press = nil
        guard event.flags.intersection([.maskCommand, .maskControl, .maskShift, .maskAlternate]).isEmpty,
              event.getIntegerValueField(.mouseEventClickState) == 1,
              let app = NSWorkspace.shared.frontmostApplication, let url = app.bundleURL else { return }
        let pid = app.processIdentifier
        let point = event.location
        if type == .leftMouseDown {
            press = DockPress(pid: pid, point: point, time: event.timestamp)
            return
        }
        guard start?.matches(pid: pid, point: point, time: event.timestamp) == true else { return }
        // All AX calls happen outside the event tap. Leave normal Dock behavior intact.
        DispatchQueue.main.async { [weak self] in
            guard self != nil, app.isActive,
                  let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
            let dockAX = AXUIElementCreateApplication(dock.processIdentifier)
            AXUIElementSetMessagingTimeout(dockAX, 0.1)
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(dockAX, Float(point.x), Float(point.y), &hit) == .success,
                  let hit, let role: String = axValue(hit, kAXSubroleAttribute), role == "AXApplicationDockItem",
                  let itemURL: URL = axValue(hit, kAXURLAttribute),
                  itemURL.standardizedFileURL.path == url.standardizedFileURL.path else { return }
            let target = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(target, 0.2)
            guard let window: AXUIElement = axValue(target, kAXFocusedWindowAttribute),
                  let subrole: String = axValue(window, kAXSubroleAttribute), subrole == kAXStandardWindowSubrole,
                  axValue(window, "AXFullScreen") != true, axValue(window, kAXMinimizedAttribute) == false,
                  app.isActive else { return }
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
    }
}
