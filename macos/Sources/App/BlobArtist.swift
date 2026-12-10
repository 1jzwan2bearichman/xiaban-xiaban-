import AppKit

struct BlobPose {
    enum Eye {
        case capsules(length: CGFloat, slant: CGFloat)
        case lunch
        case surprise
        case happy
        case sleep
    }

    var tilt: CGFloat
    var breath: CGFloat
    var squashX: CGFloat
    var squashY: CGFloat
    var hop: CGFloat
    var shakeX: CGFloat
    var eye: Eye
    var eyeOpen: CGFloat
    var ringRadius: CGFloat?
    var ringAlpha: CGFloat
    var showZzz: Bool
    var highlightAngle: CGFloat
}

enum WidgetMetrics {
    static let size = NSSize(width: 512, height: 176)
    static let blob = CGPoint(x: 86, y: 90)
    static let blobRadius: CGFloat = 62
    static let hitRadius: CGFloat = 70
    static let leftValueX: CGFloat = 172
    static let leftLabelX: CGFloat = 184
    static let rightValueX: CGFloat = 340
    static let rightLabelX: CGFloat = 352
    static let labelBaseline: CGFloat = 30
    static let timeBaseline: CGFloat = 70
    static let phraseBaseline: CGFloat = 66
    static let workedBaseline: CGFloat = 127
    static let copyBaseline: CGFloat = 158
    static let pillY: CGFloat = 112
    static let pillH: CGFloat = 20
    static let weekendBaseline: CGFloat = 64
}

enum Palette {
    static func color(_ accent: Accent) -> NSColor {
        let hex: UInt32
        switch accent {
        case .notIn: hex = 0xC9CDD3
        case .working: hex = 0x9FB3C8
        case .lunch: hex = 0xE8C27A
        case .lastHour: hex = 0xF2A94E
        case .quota: hex = 0xF08A7A
        case .celebrate: hex = 0xFF7A66
        case .overdue: hex = 0xFFD166
        case .clockedOut: hex = 0xB7AEE6
        case .rest: hex = 0xA7B8A0
        case .weekend: hex = 0xA9A3E0
        }
        return NSColor(hex: hex)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

enum BlobArtist {
    static func draw(center: CGPoint, pose: BlobPose, time: TimeInterval) {
        if let radius = pose.ringRadius {
            let ring = NSBezierPath(ovalIn: CGRect(
                x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
            ))
            NSColor.white.withAlphaComponent(pose.ringAlpha).setStroke()
            ring.lineWidth = 2.4
            ring.stroke()
        }

        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x + pose.shakeX, y: center.y - pose.hop)
        ctx.rotate(by: pose.tilt * .pi / 180)
        ctx.scaleBy(x: pose.breath * pose.squashX, y: pose.breath * pose.squashY)

        let radius = WidgetMetrics.blobRadius
        let body = NSBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        NSColor.white.withAlphaComponent(0.22).setStroke()
        let glow = NSBezierPath(ovalIn: CGRect(x: -radius - 2, y: -radius - 2, width: (radius + 2) * 2, height: (radius + 2) * 2))
        glow.lineWidth = 7
        glow.stroke()
        NSColor(hex: 0x0A0A0A).setFill()
        body.fill()
        NSColor.white.withAlphaComponent(0.55).setStroke()
        body.lineWidth = 1.5
        body.stroke()

        drawHighlight(angle: pose.highlightAngle, radius: radius)
        drawEyes(pose.eye, open: pose.eyeOpen)
        ctx.restoreGState()

        if pose.showZzz {
            drawZzz(around: CGPoint(x: center.x + pose.shakeX, y: center.y - pose.hop), time: time)
        }
    }

    private static func drawHighlight(angle: CGFloat, radius: CGFloat) {
        let orbit = radius * 0.42
        let x = cos(angle) * orbit
        let y = sin(angle) * orbit - radius * 0.08
        let spot = NSBezierPath(ovalIn: CGRect(x: x - 11, y: y - 7, width: 22, height: 14))
        NSColor.white.withAlphaComponent(0.16).setFill()
        spot.fill()
        let core = NSBezierPath(ovalIn: CGRect(x: x - 5, y: y - 3, width: 10, height: 6))
        NSColor.white.withAlphaComponent(0.28).setFill()
        core.fill()
    }

    private static func drawEyes(_ eye: BlobPose.Eye, open: CGFloat) {
        let open = max(0.08, min(1, open))
        switch eye {
        case .capsules(let length, let slant):
            capsuleEye(center: CGPoint(x: -16, y: -14), width: 13, height: 27 * length * open, slant: slant)
            capsuleEye(center: CGPoint(x: 16, y: -10), width: 13, height: 27 * length * open, slant: slant)
        case .lunch:
            capsuleEye(center: CGPoint(x: -15, y: -10), width: 18, height: 11 * open, slant: 18)
            capsuleEye(center: CGPoint(x: 16, y: -6), width: 18, height: 11 * open, slant: 18)
        case .surprise:
            capsuleEye(center: CGPoint(x: -16, y: -16), width: 20, height: 26 * open, slant: -8)
            capsuleEye(center: CGPoint(x: 18, y: -12), width: 20, height: 26 * open, slant: 8)
        case .happy:
            happyEye(center: CGPoint(x: -15, y: -10), radius: 11 * (0.55 + 0.45 * open))
            happyEye(center: CGPoint(x: 16, y: -6), radius: 11 * (0.55 + 0.45 * open))
        case .sleep:
            sleepLine()
        }
    }

    private static func capsuleEye(center: CGPoint, width: CGFloat, height: CGFloat, slant: CGFloat) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: slant * .pi / 180)
        let h = max(height, width * 0.45)
        let rect = CGRect(x: -width / 2, y: -h / 2, width: width, height: h)
        let path = NSBezierPath(roundedRect: rect, xRadius: width / 2, yRadius: width / 2)
        NSColor.white.setFill()
        path.fill()
        ctx.restoreGState()
    }

    private static func happyEye(center: CGPoint, radius: CGFloat) {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: center.x - radius, y: center.y + radius * 0.15))
        path.curve(
            to: CGPoint(x: center.x + radius, y: center.y + radius * 0.15),
            controlPoint1: CGPoint(x: center.x - radius * 0.15, y: center.y - radius * 1.15),
            controlPoint2: CGPoint(x: center.x + radius * 0.15, y: center.y - radius * 1.15)
        )
        path.lineWidth = max(6, radius * 0.7)
        path.lineCapStyle = .round
        NSColor.white.setStroke()
        path.stroke()
    }

    private static func sleepLine() {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: -26, y: -12))
        path.curve(
            to: CGPoint(x: -2, y: -22),
            controlPoint1: CGPoint(x: -18, y: -24),
            controlPoint2: CGPoint(x: -12, y: -24)
        )
        path.curve(
            to: CGPoint(x: 24, y: -10),
            controlPoint1: CGPoint(x: 8, y: -18),
            controlPoint2: CGPoint(x: 14, y: -4)
        )
        path.lineWidth = 7
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        NSColor.white.setStroke()
        path.stroke()
    }

    private static func drawZzz(around center: CGPoint, time: TimeInterval) {
        let font = NSFont.systemFont(ofSize: 14, weight: .bold)
        for i in 0..<3 {
            let phase = (time * 0.42 + Double(i) * 0.28).truncatingRemainder(dividingBy: 1)
            let alpha = sin(phase * .pi)
            let size = 13 + CGFloat(i) * 5
            let x = center.x + 28 + CGFloat(i) * 12 + CGFloat(phase) * 6
            let y = center.y - 44 - CGFloat(phase) * 12 - CGFloat(i) * 4
            let face = NSFont(descriptor: font.fontDescriptor, size: size) ?? font
            TextDraw.string(
                "z",
                baselineLeft: CGPoint(x: x, y: y),
                font: face,
                alpha: alpha,
                stroke: 1.2
            )
        }
    }
}

enum TextDraw {
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded),
           let font = NSFont(descriptor: descriptor, size: size) {
            return font
        }
        return base
    }

    static func string(
        _ text: String,
        baselineLeft: CGPoint,
        font: NSFont,
        alpha: CGFloat = 1,
        stroke: CGFloat = 2
    ) {
        guard !text.isEmpty, alpha > 0.01 else { return }
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 2.4
        shadow.shadowOffset = NSSize(width: 0, height: 1)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white.withAlphaComponent(alpha),
            .strokeColor: NSColor.black.withAlphaComponent(0.55 * alpha),
            .strokeWidth: -stroke,
            .shadow: shadow,
        ]
        let drawn = NSAttributedString(string: text, attributes: attributes)
        let size = drawn.size()
        // Flipped view: the rect origin is the top-left of the line.
        let rect = CGRect(
            x: baselineLeft.x,
            y: baselineLeft.y - font.ascender,
            width: ceil(size.width) + 8,
            height: ceil(size.height) + 4
        )
        drawn.draw(with: rect, options: [.usesLineFragmentOrigin], context: nil)
    }

    static func width(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    static func fitted(_ text: String, base: NSFont, maxWidth: CGFloat) -> NSFont {
        var size = base.pointSize
        var font = base
        while size > 15 {
            if width(text, font: font) <= maxWidth { return font }
            size -= 1
            font = NSFont(descriptor: base.fontDescriptor, size: size) ?? base
        }
        return font
    }
}

enum MenuBarIcon {
    /// Black-blob silhouette. Replaced when `MenuBarIcon.png` or `.pdf` is in the bundle.
    static func image() -> NSImage {
        if let bundled = bundled() { return bundled }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSColor.black.setFill()
            NSBezierPath(roundedRect: CGRect(x: 5.2, y: 8.8, width: 2.3, height: 5.2), xRadius: 1.1, yRadius: 1.1).fill()
            NSBezierPath(roundedRect: CGRect(x: 10.2, y: 8.8, width: 2.3, height: 5.2), xRadius: 1.1, yRadius: 1.1).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func bundled() -> NSImage? {
        let bundle = Bundle.main
        let url = bundle.url(forResource: "MenuBarIcon", withExtension: "png")
            ?? bundle.url(forResource: "MenuBarIcon", withExtension: "pdf")
        guard let url, let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
    }
}
