import CoreGraphics

// A frame only arms the gesture. No mouse event is produced until a real
// button-down arrives. Never add contacts across different surfaces.
struct Contacts: Sendable {
    private var lastThree: [UInt: UInt64] = [:]

    mutating func update(device: UInt, count: Int, at time: UInt64) {
        if count == 3 { lastThree[device] = time }
        else { lastThree.removeValue(forKey: device) }
    }

    func hasThree(at now: UInt64) -> Bool {
        lastThree.values.contains { now >= $0 && now - $0 < 150_000_000 }
    }
}

struct MiddleButton {
    private var held: CGEventType?

    // Keep down, drag and up paired even when fingers lift before mouse-up.
    mutating func transform(_ event: CGEvent, threeFingers: Bool) {
        let replacement: CGEventType
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            guard threeFingers, held == nil else { return }
            held = event.type
            replacement = .otherMouseDown
        case .leftMouseDragged where held == .leftMouseDown,
             .rightMouseDragged where held == .rightMouseDown:
            replacement = .otherMouseDragged
        case .leftMouseUp where held == .leftMouseDown,
             .rightMouseUp where held == .rightMouseDown:
            held = nil
            replacement = .otherMouseUp
        default:
            return
        }
        event.type = replacement
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(CGMouseButton.center.rawValue))
    }
}
