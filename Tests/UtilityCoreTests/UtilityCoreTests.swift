import Foundation
import CoreGraphics
import Testing
@testable import UtilityCore

@Test func bothDirections() {
    #expect(LayoutFix.convert("Ghbdtn! 👋") == "Привет! 👋")
    #expect(LayoutFix.convert("Руддщ цщкдв") == "Hello world")
    #expect(LayoutFix.convert("Qwerty[\\]") == "Йцукенхёъ")
    #expect(LayoutFix.convert("Ёж") == "|;")
    #expect(LayoutFix.convert("Ghbdtn^ vbh!") == "Привет, мир!")
}

@Test func preserveURLBytes() {
    #expect(LinkCleaner.cleaned("https://a.ru/a%2Fb?%75tm_test=1&id=5&id=A+B%20C&YCLID=foo#ok?x") == "https://a.ru/a%2Fb?id=5&id=A+B%20C#ok?x")
    #expect(LinkCleaner.cleaned("https://a.ru/?fbclid=1#hello") == "https://a.ru/#hello")
    #expect(LinkCleaner.cleaned("https://a.ru/?ref=keep&next=https%3A%2F%2Fb.com%3Futm_x%3D3&utm_source=abc") == "https://a.ru/?ref=keep&next=https%3A%2F%2Fb.com%3Futm_x%3D3")
}

@Test func skipUnsafeAndNonURLs() {
    for text in ["file:///a?utm_id=2", "text https://a.ru/?utm_id=2", "https://b.ru/#x?utm_foo=5",
                 "https://a.ru/?utm_x=1&X-Amz-Signature=a", "https://a.ru/?sig=abc&gclid=2",
                 "https://a.ru/?token=x&utm_medium=z", "https://a.ru/?ref=foo", "https://a:b@a.ru/?gclid=1"] {
        #expect(LinkCleaner.cleaned(text) == nil)
    }
}

@Test func wheelOnly() throws {
    let e = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 2, wheel2: -1, wheel3: 0))
    e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.25)
    let pixels = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
    MouseWheel.reverse(e)
    #expect(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -pixels)
    #expect(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -2)
    #expect(e.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 1)
    #expect(e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -2.25)
    for field: CGEventField in [.scrollWheelEventIsContinuous, .scrollWheelEventScrollPhase, .scrollWheelEventMomentumPhase] {
        e.setIntegerValueField(field, value: 1)
        MouseWheel.reverse(e)
        #expect(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -2)
        e.setIntegerValueField(field, value: 0)
    }
}

@Test func dockClickFilter() {
    let click = DockPress(pid: 12, point: .zero, time: 100)
    #expect(click.matches(pid: 12, point: .zero, time: 110))
    #expect(!click.matches(pid: 13, point: .zero, time: 110))
    #expect(!click.matches(pid: 12, point: CGPoint(x: 5, y: 0), time: 110))
    #expect(!click.matches(pid: 12, point: .zero, time: 600_000_000))
}

@Test func wordAtInsertionPoint() {
    let text = "🙂 Ghbdtn,  Руддщ!"
    for offset in [3, 6, 9] {
        #expect(LayoutFix.word(in: text, at: offset) == NSRange(location: 3, length: 6))
    }
    #expect(LayoutFix.word(in: text, at: 14) == NSRange(location: 12, length: 5))
    for offset in [-1, 0, 10, 11, 18, 19] {
        #expect(LayoutFix.word(in: text, at: offset) == nil)
    }
    #expect(LayoutFix.word(in: "Ghbdtn", at: 6) == NSRange(location: 0, length: 6))
    #expect(LayoutFix.word(in: "", at: 0) == nil)
}
