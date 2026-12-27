import AppKit

func makeStatusIcon(updateAvailable: Bool = false) -> NSImage {
    // Same 12° clockwise tilt as the app icon. Omit perforations at menu bar size.
    let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { bounds in
        NSGraphicsContext.saveGraphicsState()

        let transform = NSAffineTransform()
        transform.translateX(by: bounds.midX, yBy: bounds.midY)
        transform.rotate(byDegrees: 33)
        transform.scale(by: bounds.height / 80)
        transform.concat()
        NSColor.black.setFill()
        for size in [NSSize(width: 80, height: 22.5), NSSize(width: 22.5, height: 80)] {
            let rect = NSRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
            NSBezierPath(roundedRect: rect, xRadius: 7.5, yRadius: 7.5).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        if updateAvailable {
            let dot = NSRect(x: 16, y: 13, width: 5, height: 5)
            NSGraphicsContext.current?.cgContext.clear(dot.insetBy(dx: -1, dy: -1))
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "MacTwix"
    return image
}
