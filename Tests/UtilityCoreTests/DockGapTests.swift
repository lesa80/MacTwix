import Foundation
import Testing
@testable import UtilityCore

@Test func dockGeometry() throws {
    let frame = CGRect(x: 0, y: 0, width: 2056, height: 1329)
    let visible = CGRect(x: 0, y: 74, width: 2056, height: 1216)
    let gap = try #require(DockGap(display: 1, frame: frame, visible: visible, primaryTop: 1329))
    #expect(gap.fills(CGRect(x: 0, y: 39, width: 2056, height: 1216)))
    #expect(gap.restored == CGRect(x: 0, y: 39, width: 2056, height: 1290))
    #expect(!gap.fills(frame))
    #expect(!gap.fills(CGRect(x: 0, y: 39, width: 1028, height: 1216)))
    #expect(!gap.fills(gap.visible.insetBy(dx: 2, dy: 2)))
    for area in [frame, visible.offsetBy(dx: 5, dy: 0), frame.insetBy(dx: 0, dy: 4),
                 frame.insetBy(dx: 0, dy: 200)] {
        #expect(DockGap(display: 1, frame: frame, visible: area, primaryTop: 1329) == nil)
    }
}

@Test func externalDisplays() throws {
    for origin in [CGPoint(x: -1920, y: -100), CGPoint(x: 100, y: 1329), CGPoint(x: 2056, y: -500)] {
        let frame = CGRect(origin: origin, size: CGSize(width: 1920, height: 1080))
        let area = CGRect(x: origin.x, y: origin.y + 52, width: 1920, height: 1004)
        let gap = try #require(DockGap(display: 2, frame: frame, visible: area, primaryTop: 1329))
        #expect(gap.fills(CGRect(x: origin.x, y: 273-origin.y, width: 1920, height: 1004)))
        #expect(gap.restored.maxY == 1329-origin.y)
        #expect(gap.bottom.height == 52)
    }
}

@Test func dockGapCooldown() {
    var gate = DockRepairGate()
    gate.attempted(1, now: 10)
    #expect(!gate.allows(2, now: 609))
    #expect(gate.allows(2, now: 610))
    gate.recovered(2)
    #expect(!gate.allows(1, now: 900))
    gate.recovered(1)
    #expect(gate.allows(1, now: 900))
}
