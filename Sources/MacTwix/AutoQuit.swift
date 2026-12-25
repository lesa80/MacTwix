import AppKit
import Observation

@MainActor @Observable
final class AutoQuit: NSObject {
    struct Entry: Identifiable {
        let id: String
        let name: String
        let icon: NSImage?
        var windows: [String]
    }

    private static let key = "autoQuit.exceptions"
    private(set) var exceptions = UserDefaults.standard.dictionary(forKey: AutoQuit.key) as? [String: String] ?? [:]
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var observers: [pid_t: CloseObserver] = [:]

    static func identifier(_ app: NSRunningApplication) -> String? {
        guard app.activationPolicy == .regular, app != .current, !app.isTerminated,
              let id = app.bundleIdentifier, !id.isEmpty, let url = app.bundleURL,
              !url.path.hasPrefix("/System/Library/"),
              !["com.apple.finder", "com.apple.dock", "com.apple.loginwindow",
                "com.apple.systemuiserver", "app.f8play.f8play"].contains(id.lowercased()) else { return nil }
        return id
    }

    func setExcluded(_ excluded: Bool, entry: Entry) {
        exceptions[entry.id] = excluded ? entry.name : nil
        UserDefaults.standard.set(exceptions, forKey: Self.key)
        if watching {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: entry.id) {
                update(app)
            }
        }
    }

    func entries() async -> [Entry] {
        var rows = [String: Entry]()
        if AXIsProcessTrusted() {
            for app in NSWorkspace.shared.runningApplications {
                guard !Task.isCancelled else { return [] }
                guard let id = Self.identifier(app) else { continue }
                await Task.yield()
                let target = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(target, 0.12)
                guard let windows: [AXUIElement] = axValue(target, kAXWindowsAttribute) else { continue }
                for window in windows where CloseObserver.standard(window) {
                    if rows[id] == nil {
                        rows[id] = Entry(id: id, name: app.localizedName ?? id, icon: app.icon, windows: [])
                    }
                    let title: String = axValue(window, kAXTitleAttribute) ?? ""
                    rows[id]?.windows.append(title.isEmpty ? (app.localizedName ?? id) : title)
                }
            }
        }
        for (id, name) in exceptions where rows[id] == nil {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            rows[id] = Entry(id: id, name: name, icon: url.map { NSWorkspace.shared.icon(forFile: $0.path) }, windows: [])
        }
        return rows.values.sorted {
            if $0.windows.isEmpty != $1.windows.isEmpty { return !$0.windows.isEmpty }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func monitor(_ enabled: Bool) {
        guard enabled != watching else { return }
        watching = enabled
        let center = NSWorkspace.shared.notificationCenter
        guard enabled else {
            center.removeObserver(self)
            for observer in observers.values { observer.stop() }
            observers.removeAll()
            return
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
        for app in NSWorkspace.shared.runningApplications { update(app) }
    }

    @objc private func changed(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if note.name == NSWorkspace.didTerminateApplicationNotification {
            observers.removeValue(forKey: app.processIdentifier)?.stop()
        } else { update(app) }
    }

    private func update(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard let id = Self.identifier(app), exceptions[id] == nil else {
            observers.removeValue(forKey: pid)?.stop()
            return
        }
        if let existing = observers[pid] {
            existing.retryIfNeeded()
            return
        }
        let observer = CloseObserver(app)
        observers[pid] = observer
        observer.start()
    }
}

@MainActor
private final class CloseObserver {
    private let app: NSRunningApplication
    private let target: AXUIElement
    private var observer: AXObserver?
    private var tracked: [AXUIElement] = []
    private var startup: Task<Void, Never>?
    private var pending: Task<Void, Never>?

    init(_ app: NSRunningApplication) {
        self.app = app
        target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.15)
    }

    static func standard(_ window: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(window, 0.15)
        return axValue(window, kAXSubroleAttribute) == kAXStandardWindowSubrole
    }

    func retryIfNeeded() {
        if observer == nil && startup == nil { start() }
    }

    func start() {
        startup = Task { [weak self] in
            defer { self?.startup = nil }
            for delay in [0, 400, 1500] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, let self, !app.isTerminated else { return }
                if attach() { return }
            }
        }
    }

    func stop() {
        startup?.cancel()
        pending?.cancel()
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        tracked.removeAll()
    }

    private func attach() -> Bool {
        var result: AXObserver?
        let error = AXObserverCreate(app.processIdentifier, { _, window, name, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let owner = Unmanaged<CloseObserver>.fromOpaque(context).takeUnretainedValue()
                owner.receive(window, name as String)
            }
        }, &result)
        guard error == .success, let result else { return false }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverAddNotification(result, target, kAXWindowCreatedNotification as CFString, context) == .success
        else { return false }
        _ = AXObserverAddNotification(result, target, kAXFocusedWindowChangedNotification as CFString, context)
        observer = result
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(result), .commonModes)
        scan()
        return true
    }

    private func scan() {
        guard let observer, let windows: [AXUIElement] = axValue(target, kAXWindowsAttribute) else { return }
        for window in windows where !tracked.contains(window) && Self.standard(window) {
            if AXObserverAddNotification(observer, window, kAXUIElementDestroyedNotification as CFString,
                                         Unmanaged.passUnretained(self).toOpaque()) == .success {
                tracked.append(window)
            }
        }
    }

    private func receive(_ window: AXUIElement, _ name: String) {
        guard name == kAXUIElementDestroyedNotification else {
            // A focus change can also happen just after the last window closes.
            if name == kAXWindowCreatedNotification { pending?.cancel() }
            scan()
            return
        }
        guard let index = tracked.firstIndex(of: window) else { return }
        tracked.remove(at: index)
        pending?.cancel()
        pending = Task { [weak self] in
            // Give the app time to present a replacement window or save dialog.
            for delay in [550, 250] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, self?.canQuit() == true else { return }
            }
            _ = self?.app.terminate()
        }
    }

    private func canQuit() -> Bool {
        guard observer != nil, AXIsProcessTrusted(), !app.isHidden,
              AutoQuit.identifier(app) != nil,
              let windows: [AXUIElement] = axValue(target, kAXWindowsAttribute) else { return false }
        return windows.isEmpty
    }
}
