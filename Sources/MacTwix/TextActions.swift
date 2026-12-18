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

    func perform(_ action: HotKeys.Action) {
        guard !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app != .current else { return }
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.25)
        let focused: AXUIElement? = axValue(target, kAXFocusedUIElementAttribute)
        if let focused, let role: String = axValue(focused, kAXSubroleAttribute), role == kAXSecureTextFieldSubrole { return }
        switch action {
        case .layout:
            guard let focused,
                  let text: String = axValue(focused, kAXSelectedTextAttribute),
                  !text.isEmpty, text.utf8.count <= 256_000 else { NSSound.beep(); return }
            let result = LayoutFix.convert(text)
            guard result != text, app.isActive,
                  let current: String = axValue(focused, kAXSelectedTextAttribute), current == text,
                  AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString,
                                               result as CFString) == .success else { NSSound.beep(); return }
        case .paste:
            guard app.isActive, let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false),
                  clipboard.stagePlainText() else { NSSound.beep(); return }
            guard app.isActive else { clipboard.restore(); return }
            for event in [down, up] {
                event.flags = .maskCommand
                event.postToPid(app.processIdentifier)
            }
            clipboard.restoreAfterPaste()
        }
    }
}
