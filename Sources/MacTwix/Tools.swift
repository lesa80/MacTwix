import AppKit
import Carbon
import Observation
import UtilityCore

enum Feature: String, CaseIterable {
    case layout, paste, links, dock, dockGap, autoQuit, holdQuit, wheel, linear
    var key: String { "tool." + rawValue }
    var requiresAccess: Bool { self != .links && self != .linear && self != .dockGap }
}

@MainActor @Observable
final class Tools {
    private(set) var enabled = Set(Feature.allCases.filter { UserDefaults.standard.bool(forKey: $0.key) })
    private(set) var remaining = 0
    private(set) var failed: Set<Feature> = []
    private(set) var trusted = false
    private(set) var cleaningFailed = false
    @ObservationIgnored private let hotKeys = HotKeys()
    @ObservationIgnored private let text = TextActions()
    @ObservationIgnored private var mouse = MouseAcceleration()
    let autoQuit = AutoQuit()
    let browsers = BrowserChoice()
    @ObservationIgnored private let gap = DockGapGuard()
    @ObservationIgnored private var hold: HoldToQuit?
    @ObservationIgnored private var dock: DockClick?
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var mask: CGEventMask = 0
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    @ObservationIgnored private var countdown: Timer?

    init() {
        hotKeys.perform = { [weak self] action in
            guard let self, remaining == 0, trusted else { return }
            text.perform(action)
        }
    }

    var needsAccess: Bool { !trusted && enabled.contains(where: \.requiresAccess) }

    func toggle(_ feature: Feature) {
        if enabled.contains(feature) { enabled.remove(feature) }
        else { enabled.insert(feature) }
        UserDefaults.standard.set(enabled.contains(feature), forKey: feature.key)
        configure(trusted: AXIsProcessTrusted())
    }

    func configure(trusted: Bool) {
        self.trusted = trusted
        failed = []
        if !trusted { cancelTimer() }
        let active: Set<Feature> = trusted ? enabled : []
        text.clipboard.watchLinks(enabled.contains(.links))
        if !mouse.setLinear(enabled.contains(.linear)) {
            failed.insert(.linear)
            if enabled.remove(.linear) != nil {
                UserDefaults.standard.set(false, forKey: Feature.linear.key)
                _ = mouse.setLinear(false)
            }
        }
        if !hotKeys.set(.layout, enabled: active.contains(.layout)) { failed.insert(.layout) }
        if !hotKeys.set(.paste, enabled: active.contains(.paste)) { failed.insert(.paste) }
        if !gap.monitor(enabled.contains(.dockGap)) { failed.insert(.dockGap) }
        autoQuit.monitor(active.contains(.autoQuit))
        hold = active.contains(.holdQuit) ? (hold ?? HoldToQuit()) : nil
        browsers.reload()
        dock = active.contains(.dock) ? (dock ?? DockClick()) : nil
        updateTap()
    }

    func clean() {
        if remaining > 0 { finishCleaning(); return }
        guard trusted, NSApp.isActive, !IsSecureEventInputEnabled() else { cleaningFailed = true; return }
        remaining = 30
        deadline = .now + .seconds(30)
        cleaningFailed = false
        updateTap()
        guard remaining > 0 else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        countdown = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tick() {
        guard let deadline else { return }
        if deadline <= .now || !NSApp.isActive { finishCleaning(); return }
        let seconds = Int(ContinuousClock.now.duration(to: deadline).components.seconds) + 1
        if remaining != seconds { remaining = seconds }
    }

    private func cancelTimer() {
        countdown?.invalidate()
        countdown = nil
        deadline = nil
        remaining = 0
    }

    func finishCleaning() {
        guard deadline != nil else { return }
        cancelTimer()
        updateTap()
    }

    func stop() {
        cancelTimer()
        _ = gap.monitor(false)
        autoQuit.monitor(false)
        hold?.cancel()
        hold = nil
        dock = nil
        invalidateTap()
        for action in HotKeys.Action.allCases { _ = hotKeys.set(action, enabled: false) }
        text.clipboard.watchLinks(false)
        text.stop()
        _ = mouse.setLinear(false)
    }

    private func invalidateTap() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        mask = 0
    }

    private func updateTap() {
        var events = [CGEventType]()
        if dock != nil || hold != nil { events += [.leftMouseDown, .leftMouseDragged, .leftMouseUp] }
        if trusted && enabled.contains(.wheel) { events.append(.scrollWheel) }
        if deadline != nil { events += [.keyDown, .keyUp, .flagsChanged] }
        let requested = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        if mask == requested, let tap, CGEvent.tapIsEnabled(tap: tap) { return }
        invalidateTap()
        guard requested != 0 else { return }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
            options: .defaultTap, eventsOfInterest: requested, callback: { _, type, event, context in
                let owner = Unmanaged<Tools>.fromOpaque(context!).takeUnretainedValue()
                let block = MainActor.assumeIsolated { owner.consume(type, event) }
                return block ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            failed.formUnion(enabled.intersection([.wheel, .dock, .holdQuit]))
            if deadline != nil { cancelTimer(); cleaningFailed = true }
            return
        }
        tap = port
        mask = requested
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func consume(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            hold?.cancel()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            if deadline != nil {
                DispatchQueue.main.async {
                    self.finishCleaning()
                    self.cleaningFailed = true
                }
            }
        case .scrollWheel: MouseWheel.reverse(event)
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            hold?.handle(type, event)
            dock?.handle(type, event)
        case .keyDown, .keyUp, .flagsChanged:
            // Always fail open even if the timer callback is delayed.
            if let deadline, deadline > .now, NSApp.isActive { return true }
        default: break
        }
        return false
    }
}
