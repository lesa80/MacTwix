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
        var range: AXValue? = focused.flatMap { axValue($0, kAXSelectedTextRangeAttribute) }
        var selection: String? = focused.flatMap { axValue($0, kAXSelectedTextAttribute) }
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

        if let focused, let role: String = axValue(focused, kAXRoleAttribute),
           [kAXStaticTextRole, kAXButtonRole, kAXMenuItemRole, kAXRowRole].contains(role) { return false }

        var originalCaret: AXValue?
        var committed = false
        defer {
            if !committed, let focused, let originalCaret, stillFocused() {
                AXUIElementSetAttributeValue(focused, kAXSelectedTextRangeAttribute as CFString, originalCaret)
            }
        }
        // Never ask an editor to copy at an empty caret. Some copy the entire line.
        if let focused, let current = range {
            var span = CFRange()
            guard AXValueGetType(current) == .cfRange, AXValueGetValue(current, .cfRange, &span),
                  span.location >= 0, span.length >= 0 else { return false }
            if span.length == 0 {
                guard selection == nil, let word = wordAtCaret(focused, span.location),
                      LayoutFix.convert(word.text) != word.text, stillFocused(),
                      AXUIElementSetAttributeValue(focused, kAXSelectedTextRangeAttribute as CFString,
                                                   word.range) == .success else { return false }
                originalCaret = current
                // Web editors can publish the new selection asynchronously.
                for _ in 0..<12 {
                    guard !Task.isCancelled, app.isActive else { return false }
                    let currentRange: AXValue? = axValue(focused, kAXSelectedTextRangeAttribute)
                    guard currentRange == current || currentRange == word.range else { return false }
                    if currentRange == word.range,
                       axValue(focused, kAXSelectedTextAttribute) == word.text { break }
                    try? await Task.sleep(for: .milliseconds(15))
                }
                range = word.range
                guard stillFocused() else { return false }
                selection = axValue(focused, kAXSelectedTextAttribute)
                guard selection == word.text else { return false }
            }
        }

        if let focused, let selection {
            guard selection.utf8.count <= 256_000 else { return false }
            let changed = LayoutFix.convert(selection)
            guard selection != changed, stillFocused() else { return false }
            var writable: DarwinBoolean = false
            let key = kAXSelectedTextAttribute as CFString
            if AXUIElementIsAttributeSettable(focused, key, &writable) == .success && writable.boolValue {
                let result = AXUIElementSetAttributeValue(focused, key, changed as CFString)
                if result == .success {
                    // Some editors acknowledge the AX write but leave the original
                    // selection intact. Retry via paste only if nothing has changed.
                    if range == nil { committed = true; return true }
                    for _ in 0..<5 {
                        try? await Task.sleep(for: .milliseconds(35))
                        if !stillFocused() {
                            committed = true
                            return true
                        }
                    }
                }
                // A timeout can mean the editor is still applying the edit.
                if result == .cannotComplete { return false }
            }
        }

        guard await clipboard.stageCorrection(selection: selection, requestCopy: {
            self.sendCommand(kVK_ANSI_C, to: app)
        }, stillFocused: stillFocused) else { return false }
        guard stillFocused() else { clipboard.restore(); return false }
        committed = paste(in: app)
        return committed
    }

    private func wordAtCaret(_ field: AXUIElement, _ caret: Int) -> (range: AXValue, text: String)? {
        let count: Int? = axValue(field, kAXNumberOfCharactersAttribute)
        let start: Int
        let text: String
        if let count, caret <= count,
           let context = contextAroundCaret(field, caret, count: count) {
            start = max(0, caret - 512)
            text = context
        } else {
            guard (count ?? 0) <= 256_000, let value: String = axValue(field, kAXValueAttribute),
                  value.utf16.count <= 256_000, count == nil || count == value.utf16.count else { return nil }
            start = 0
            text = value
        }
        // Reject words clipped by the context window.
        guard let word = LayoutFix.word(in: text, at: caret - start),
              start == 0 || word.location > 0,
              NSMaxRange(word) < text.utf16.count || start + text.utf16.count == (count ?? text.utf16.count)
        else { return nil }
        var span = CFRange(location: start + word.location, length: word.length)
        guard let range = AXValueCreate(.cfRange, &span) else { return nil }
        return (range, (text as NSString).substring(with: word))
    }

    private func contextAroundCaret(_ field: AXUIElement, _ caret: Int, count: Int) -> String? {
        let start = max(0, caret - 512)
        var span = CFRange(location: start, length: caret - start + min(512, count - caret))
        var result: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &span),
              AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                        parameter, &result) == .success,
              let context = result as? String, context.utf16.count == span.length else { return nil }
        return context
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
