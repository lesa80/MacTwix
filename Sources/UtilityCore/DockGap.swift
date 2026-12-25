import Foundation

/// Window frames use Accessibility coordinates (origin at the primary screen's top left).
public struct DockGap: Equatable {
    public let display: UInt32
    public let frame: CGRect
    public let visible: CGRect
    public let restored: CGRect
    public let bottom: CGRect

    public init?(display: UInt32, frame: CGRect, visible area: CGRect, primaryTop: CGFloat) {
        let gap = area.minY - frame.minY
        // Ignore thin system margins, sidebars and large reserved areas.
        guard frame.contains(area), area.width == frame.width, area.height > 0,
              gap >= 24, gap <= min(180, frame.height / 4) else { return nil }
        self.display = display
        self.frame = frame
        visible = Self.ax(area, primaryTop: primaryTop)
        restored = CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: visible.height + gap)
        bottom = CGRect(x: visible.minX, y: visible.maxY, width: visible.width, height: gap)
    }

    public static func ax(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    public func fills(_ rect: CGRect) -> Bool {
        abs(rect.minX - visible.minX) < 1 && abs(rect.minY - visible.minY) < 1 &&
            abs(rect.width - visible.width) < 1 && abs(rect.height - visible.height) < 1
    }
}

public struct DockRepairGate {
    public init() {}
    private var nextAttempt = 0.0
    private var blocked = Set<UInt32>()

    public mutating func recovered(_ display: UInt32) {
        blocked.remove(display)
    }

    public func allows(_ display: UInt32, now: Double) -> Bool {
        !blocked.contains(display) && now >= nextAttempt
    }

    public mutating func attempted(_ display: UInt32, now: Double) {
        blocked.insert(display)
        nextAttempt = now + 600
    }
}
