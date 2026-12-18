import CoreGraphics
import Testing
@testable import Trackpad

@Test func exactCountOnOneSurface() {
    var contacts = Contacts()
    contacts.update(device: 1, count: 2, at: 10)
    contacts.update(device: 2, count: 1, at: 12)
    #expect(!contacts.hasThree(at: 13))
    contacts.update(device: 1, count: 3, at: 14)
    #expect(contacts.hasThree(at: 15))
    #expect(!contacts.hasThree(at: 200_000_000))
    for count in [4, 2, 0] {
        contacts.update(device: 1, count: 3, at: 20)
        contacts.update(device: 1, count: count, at: 21)
        #expect(!contacts.hasThree(at: 22))
    }
}

private func mouse(_ type: CGEventType, _ button: CGMouseButton) -> CGEvent {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .init(x: 75, y: 30),
                        mouseButton: button)!
    event.flags = [.maskShift]
    return event
}

@Test func middleClickKeepsDragAndRelease() {
    for right in [false, true] {
        var state = MiddleButton()
        let button: CGMouseButton = right ? .right : .left
        let down = mouse(right ? .rightMouseDown : .leftMouseDown, button)
        let drag = mouse(right ? .rightMouseDragged : .leftMouseDragged, button)
        let up = mouse(right ? .rightMouseUp : .leftMouseUp, button)
        state.transform(down, threeFingers: true)
        state.transform(drag, threeFingers: false)
        state.transform(up, threeFingers: false)
        #expect(down.type == .otherMouseDown)
        #expect(drag.type == .otherMouseDragged)
        #expect(up.type == .otherMouseUp)
        for event in [down, drag, up] {
            #expect(event.getIntegerValueField(.mouseEventButtonNumber) == 2)
            #expect(event.flags.contains(.maskShift))
            #expect(event.location.x == 75)
        }
        let normal = mouse(.leftMouseDown, .left)
        state.transform(normal, threeFingers: false)
        #expect(normal.type == .leftMouseDown)
    }
}

@Test func noSwitchMidPress() {
    var state = MiddleButton()
    let down = mouse(.leftMouseDown, .left)
    let up = mouse(.leftMouseUp, .left)
    state.transform(down, threeFingers: false)
    state.transform(up, threeFingers: true)
    #expect(down.type == .leftMouseDown)
    #expect(up.type == .leftMouseUp)
}
