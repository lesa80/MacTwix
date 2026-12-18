import CoreGraphics

public enum MouseWheel {
    public static func reverse(_ event: CGEvent) {
        guard event.type == .scrollWheel,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else { return }
        // Quartz recomputes the point and fixed-point fields when the line delta changes.
        for (line, fixed, point) in Self.axes {
            let lines = event.getIntegerValueField(line)
            let fraction = event.getIntegerValueField(fixed)
            let pixels = event.getIntegerValueField(point)
            event.setIntegerValueField(line, value: 0 &- lines)
            event.setIntegerValueField(fixed, value: 0 &- fraction)
            event.setIntegerValueField(point, value: 0 &- pixels)
        }
    }

    private static let axes: [(CGEventField, CGEventField, CGEventField)] = [
        (.scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1),
        (.scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2)
    ]
}

public struct DockPress {
    public let pid: Int32
    public let point: CGPoint
    public let time: UInt64

    public init(pid: Int32, point: CGPoint, time: UInt64) {
        self.pid = pid
        self.point = point
        self.time = time
    }

    public func matches(pid: Int32, point: CGPoint, time: UInt64) -> Bool {
        self.pid == pid && time >= self.time && time - self.time < 500_000_000 &&
            abs(point.x - self.point.x) < 4 && abs(point.y - self.point.y) < 4
    }
}
