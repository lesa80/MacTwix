import SwiftUI

/// Decorative examples only. No real input, clipboard contents or windows are used.
struct LaptopDemo: View {
    enum Scene {
        case login, access, updates, media, trackpad, keyboard, wheel, linear
        case layout, paste, clean, browser, dock, gap, quit, hold
    }

    let scene: Scene
    let running: Bool
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduced || !running)) { clock in
            let time = max(0, clock.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: 4)
            Canvas { context, size in
                let scale = min(size.width / 200, size.height / 116)
                context.translateBy(x: (size.width - scale * 200) / 2, y: 0)
                context.scaleBy(x: scale, y: scale)
                draw(context, reduced ? stillTime : time)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var stillTime: CGFloat {
        switch scene {
        case .hold, .quit: 1.15
        case .dock: 1.48
        default: 1.85
        }
    }

    private func draw(_ canvas: GraphicsContext, _ t: CGFloat) {
        let dark = scheme == .dark
        let ink = dark ? Color.white : Color(white: 0.12)
        let paper = dark ? Color(white: 0.17) : .white
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
            canvas.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r),
                        with: .color(color))
        }
        func glyph(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Color) {
            let symbol = Text(Image(systemName: name)).font(.system(size: size, weight: .semibold))
            canvas.draw(symbol.foregroundColor(color), at: CGPoint(x: x, y: y))
        }
        func text(_ value: String, _ y: CGFloat, _ size: CGFloat, _ color: Color) {
            let label = Text(verbatim: value).font(.system(size: size, weight: .semibold, design: .rounded))
            canvas.draw(label.foregroundColor(color), at: CGPoint(x: 100, y: y))
        }
        func ramp(_ start: CGFloat, _ length: CGFloat) -> CGFloat {
            min(1, max(0, (t - start) / length))
        }
        let p = ramp(1, 0.8) * (1 - ramp(3.4, 0.5))
        let changed = p >= 0.5
        func cursor(_ x: CGFloat, _ y: CGFloat) {
            glyph("cursorarrow", x, y, 15, .white)
            glyph("cursorarrow", x, y, 12, .black)
        }
        func window(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            box(x, y + 2, w, h, 6, .black.opacity(0.15))
            box(x, y, w, h, 6, paper)
            for (i, color) in [Color.red, .orange, .green].enumerated() {
                box(x + 6 + CGFloat(i) * 8, y + 5, 5, 5, 2.5, color)
            }
        }

        box(13, 1, 174, 110, 9, Color(white: 0.6))
        box(14, 2, 172, 108, 8, Color(white: 0.08))
        let display = Path(roundedRect: CGRect(x: 18, y: 6, width: 164, height: 98), cornerRadius: 5)
        canvas.fill(display, with: .linearGradient(Gradient(colors: [.indigo, .blue, .mint]),
                    startPoint: CGPoint(x: 50, y: 4), endPoint: CGPoint(x: 145, y: 108)))
        box(84, 4, 32, 7, 3, Color(white: 0.08))
        box(2, 110, 196, 5, 3, Color(white: 0.57))
        box(1, 109, 198, 4, 2, Color(white: 0.83))
        box(81, 109, 38, 2, 1, Color(white: 0.62))

        switch scene {
        case .dock, .quit, .hold:
            let gone = scene == .hold ? ramp(1.8, 0.25) : ramp(1.25, 0.45)
            if gone < 1 {
                if scene == .hold { window(55, 25, 105, 59) }
                window(41 + 52 * gone, 17 + 69 * gone, 115 - 101 * gone, 60 - 45 * gone)
            }
            box(60, 85, 80, 18, 6, .white.opacity(0.55))
            for (i, color) in [Color.blue, .purple, .orange, .green, .pink].enumerated() {
                box(65 + 15 * CGFloat(i), 87, 10, 10, 3, color)
            }
            if scene == .dock || gone < 1 { box(98, 98, 3, 3, 1.5, .black) }
            if scene == .dock {
                if gone == 1 { box(144, 88, 17, 11, 2, paper) }
                cursor(105, 73 + ramp(0.4, 0.8) * 21)
            } else if gone == 0 {
                if scene == .hold || reduced {
                    var ring = Path()
                    ring.addArc(center: CGPoint(x: 49.5, y: 24.5), radius: 8, startAngle: .degrees(-90),
                                endAngle: .degrees(-90 + 360 * (reduced ? (scene == .quit ? 1 : 0.8) : ramp(1, 0.8))), clockwise: false)
                    canvas.stroke(ring, with: .color(.red), lineWidth: 2)
                }
                cursor(55 + (1 - ramp(0.25, 0.75)) * 45, 31)
            }
        case .gap:
            let h = 67 + p * 24
            window(20, 11, 160, h)
            glyph("arrow.down.to.line", 100, h - 6, 16, .blue)
        case .login:
            glyph("person.crop.circle.fill", 100, 55, 28, .white.opacity(1 - p))
            if changed {
                box(126, 9, 51, 13, 6, .black.opacity(0.35))
                glyph("bandage.fill", 137, 15, 10, .white)
                glyph("wifi", 153, 15, 9, .white)
                glyph("battery.100", 168, 15, 9, .white)
            }
        default:
            window(32, 19, 136, 72)
            switch scene {
            case .layout, .paste, .clean:
                if scene == .layout {
                    box(69, 38, 62 * (1 - p), 18, 3, .blue.opacity(0.19))
                    text(changed ? "Привет" : "Ghbdtn", 47, 14, ink)
                    text("⌃⌘R", 72, 12, .blue)
                } else if scene == .paste {
                    text("Aa", 48, 20 - p * 6, changed ? ink : .pink)
                    text("⌃⌘V", 73, 13, .blue)
                } else {
                    text("site.com", 46, 14, ink)
                    if changed { glyph("checkmark.circle.fill", 100, 72, 16, .green) }
                    else { text("?utm_source=…", 68, 13, .orange) }
                }
            case .wheel:
                glyph("arrow.up", 65, 59 - p * 12, 17, .blue)
                for i in 0..<4 { box(86, 37 + CGFloat(i) * 10 + p * 14, 56, 5, 2, ink.opacity(0.24)) }
            case .linear:
                for i in 0...4 { box(58 + CGFloat(i) * 20, 68, 4, 4, 2, .blue) }
                cursor(60 + 80 * p, 53)
            case .keyboard:
                glyph("keyboard", 100, 48, 22, ink)
                glyph(changed ? "lock.fill" : "lock.open", 100, 73, 14, .orange)
            case .trackpad:
                if changed { box(102, 23, 57, 10, 4, .blue.opacity(0.35)) }
                box(66, 23, 33, 10, 4, ink.opacity(0.12))
                glyph("link", 100, 51, 16, .blue)
                for i in 0..<3 { box(83 + CGFloat(i) * 12, 72 - p * 7, 9, 9, 5, .teal) }
            case .browser:
                glyph("link", 100, 44, 15, ink)
                if p > 0 {
                    box(57, 54, 86, 28, 8, ink.opacity(0.08))
                    for (i, color) in [Color.blue, .orange, .purple].enumerated() {
                        glyph("globe", 75 + CGFloat(i) * 25, 68, 16, color)
                    }
                    cursor(85 + 25 * p, 76)
                }
            case .media:
                glyph(changed ? "music.note" : "playpause.fill", 100, 51, 20, .purple)
                box(63, 72, 74, 4, 2, ink.opacity(0.12))
                box(63, 72, 74 * ramp(1.4, 2), 4, 2, .purple)
            case .access:
                glyph("accessibility", 71, 57, 23, .blue)
                box(106, 48, 34, 18, 9, changed ? .green : .gray)
                box(108 + 16 * p, 50, 14, 14, 7, .white)
            case .updates:
                glyph(changed ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath", 100, 57, 26,
                      changed ? .green : .indigo)
            default: break
            }
        }
    }
}
