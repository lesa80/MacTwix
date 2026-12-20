import AppKit
import Carbon
import UtilityCore

@MainActor
final class HotKeys {
    enum Action: UInt32, CaseIterable {
        case layout = 1, paste
        var code: Int { self == .layout ? kVK_ANSI_R : kVK_ANSI_V }
    }
    private var registered = [Action: EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4D545758
    var perform: (Action) -> Void = { _ in }

    func set(_ action: Action, enabled: Bool) -> Bool {
        if !enabled {
            if let ref = registered.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
            if registered.isEmpty, let handler {
                RemoveEventHandler(handler)
                self.handler = nil
            }
            return true
        }
        if registered[action] != nil { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    let action = Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
                let signature = id.signature
                return MainActor.assumeIsolated {
                    guard signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
                    owner.perform(action)
                    return noErr
                }
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return false }
        }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        guard RegisterEventHotKey(UInt32(action.code), UInt32(controlKey | cmdKey), id,
                                  GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return false }
        registered[action] = ref
        return true
    }
}

@MainActor
func axValue<T>(_ element: AXUIElement, _ attribute: String) -> T? {
    var object: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &object) == .success else { return nil }
    return object as? T
}

@MainActor
final class TextActions {
    let clipboard = ClipboardTools()

    private var correction: Task<Void, Never>?

    func stop() {
        correction?.cancel()
        clipboard.restore()
    }

    func perform(_ action: HotKeys.Action) {
        guard !IsSecureEventInputEnabled(), correction == nil,
              let app = NSWorkspace.shared.frontmostApplication, app != .current else { return }
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.25)
        let focused: AXUIElement? = axValue(target, kAXFocusedUIElementAttribute)
        if let focused, let role: String = axValue(focused, kAXSubroleAttribute), role == kAXSecureTextFieldSubrole { return }
        switch action {
        case .layout:
            correction = Task { [weak self] in
                guard let self else { return }
                defer { correction = nil }
                if !Task.isCancelled, !(await correct(app: app, target: target, focused: focused)),
                   !Task.isCancelled { NSSound.beep() }
            }
        case .paste:
            guard app.isActive, clipboard.stagePlainText() else { NSSound.beep(); return }
            if !paste(in: app) { NSSound.beep() }
        }
    }

    private func correct(app: NSRunningApplication, target: AXUIElement, focused: AXUIElement?) async -> Bool {
        let window: AXUIElement? = axValue(target, kAXFocusedWindowAttribute)
        let range: AXValue? = focused.flatMap { axValue($0, kAXSelectedTextRangeAttribute) }
        let selection: String? = focused.flatMap { axValue($0, kAXSelectedTextAttribute) }
            .flatMap { (value: String) in value.isEmpty ? nil : value }

        func stillFocused() -> Bool {
            guard app.isActive, !IsSecureEventInputEnabled(), !Task.isCancelled else { return false }
            if let window, axValue(target, kAXFocusedWindowAttribute) != window { return false }
            if let focused {
                guard axValue(target, kAXFocusedUIElementAttribute) == focused,
                      axValue(focused, kAXSubroleAttribute) != kAXSecureTextFieldSubrole else { return false }
                if let range, axValue(focused, kAXSelectedTextRangeAttribute) != range { return false }
                if let selection, axValue(focused, kAXSelectedTextAttribute) != selection { return false }
            }
            return true
        }

        // An editor can copy a whole line when nothing is selected.
        if let range, AXValueGetType(range) == .cfRange {
            var span = CFRange()
            if AXValueGetValue(range, .cfRange, &span), span.length == 0 { return false }
        }
        if let focused, let role: String = axValue(focused, kAXRoleAttribute),
           [kAXStaticTextRole, kAXButtonRole, kAXMenuItemRole, kAXRowRole].contains(role) { return false }

        if let focused, let selection {
            guard selection.utf8.count <= 256_000 else { return false }
            let changed = LayoutFix.convert(selection)
            guard selection != changed, stillFocused() else { return false }
            var writable: DarwinBoolean = false
            let key = kAXSelectedTextAttribute as CFString
            if AXUIElementIsAttributeSettable(focused, key, &writable) == .success && writable.boolValue {
                let result = AXUIElementSetAttributeValue(focused, key, changed as CFString)
                if result == .success { return true }
                // A timeout can mean the editor is still applying the edit.
                if result == .cannotComplete { return false }
            }
        }

        guard await clipboard.stageCorrection(selection: selection, requestCopy: {
            self.sendCommand(kVK_ANSI_C, to: app)
        }, stillFocused: stillFocused) else { return false }
        guard stillFocused() else { clipboard.restore(); return false }
        return paste(in: app)
    }

    private func paste(in app: NSRunningApplication) -> Bool {
        guard sendCommand(kVK_ANSI_V, to: app) else { clipboard.restore(); return false }
        clipboard.restoreAfterPaste()
        return true
    }

    private func sendCommand(_ code: Int, to app: NSRunningApplication) -> Bool {
        guard app.isActive, !IsSecureEventInputEnabled(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.postToPid(app.processIdentifier)
        }
        return true
    }
}
