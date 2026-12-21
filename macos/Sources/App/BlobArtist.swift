import AppKit

struct BlobPose {
    enum Eye: Equatable {
        case capsules(length: CGFloat, slant: CGFloat)
        case lunch
        case surprise
        case happy
        case sleep
    }

    var tilt: CGFloat
    var squashX: CGFloat
    var squashY: CGFloat
    var hop: CGFloat
    var shakeX: CGFloat
    var eye: Eye
    var eyeOpen: CGFloat
    var ringRadius: CGFloat?
    var ringAlpha: CGFloat
    var showZzz: Bool
}

enum WidgetMetrics {
    /// Compact card. The blob sits in the top-left, about the size of a chat avatar.
    /// The countdown is to its right, not centered against a large circle.
    static let size = NSSize(width: 420, height: 146)
    /// Widest visible content (copy line at full jelly scale ends near x=335).
    /// The transparent strip right of this must not intercept clicks.
    static let interactiveWidth: CGFloat = 352
    static let blobRadius: CGFloat = 16
    static let blob = CGPoint(x: 32, y: 40)
    static let hitRadius: CGFloat = 26
    /// Eyes and the body were drawn for a 62 pt radius. Drawing scales down to `blobRadius`.
    static let designRadius: CGFloat = 62
    static let leftValueX: CGFloat = 68
    static let leftLabelX: CGFloat = 80
    static let labelBaseline: CGFloat = 32
    static let timeBaseline: CGFloat = 70
    static let phraseBaseline: CGFloat = 66
    static let workedBaseline: CGFloat = 108
    static let copyBaseline: CGFloat = 134
    static let weekendBaseline: CGFloat = 58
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
        let scale = WidgetMetrics.blobRadius / WidgetMetrics.designRadius
        if let radius = pose.ringRadius {
            let shown = radius * scale
            let ring = NSBezierPath(ovalIn: CGRect(
                x: center.x - shown, y: center.y - shown, width: shown * 2, height: shown * 2
            ))
            NSColor.white.withAlphaComponent(pose.ringAlpha).setStroke()
            ring.lineWidth = 1.4
            ring.stroke()
        }

        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x + pose.shakeX * scale, y: center.y - pose.hop * scale)
        ctx.rotate(by: pose.tilt * .pi / 180)
        ctx.scaleBy(x: pose.squashX * scale, y: pose.squashY * scale)

        let radius = WidgetMetrics.designRadius
        let body = NSBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        NSColor(hex: 0x0A0A0A).setFill()
        body.fill()
        drawEyes(pose.eye, open: pose.eyeOpen)
        ctx.restoreGState()

        if pose.showZzz {
            drawZzz(around: CGPoint(x: center.x + pose.shakeX * scale, y: center.y - pose.hop * scale), time: time)
        }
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
        let font = NSFont.systemFont(ofSize: 11, weight: .bold)
        let radius = WidgetMetrics.blobRadius
        for i in 0..<3 {
            let phase = (time * 0.42 + Double(i) * 0.28).truncatingRemainder(dividingBy: 1)
            let alpha = sin(phase * .pi)
            let size = 8 + CGFloat(i) * 2
            let x = center.x + radius * 0.15 + CGFloat(i) * 7 + CGFloat(phase) * 3
            let y = center.y - radius - 4 - CGFloat(phase) * 6 - CGFloat(i) * 2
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
    private static let textShadow: NSShadow = {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 1.2
        shadow.shadowOffset = NSSize(width: 0, height: 1)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        return shadow
    }()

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
        let shadow = textShadow
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white.withAlphaComponent(alpha),
            // Design review: the old black stroke + shadow greyed the thin
            // strokes and made small text look fuzzy. Keep only a hairline
            // edge for light wallpapers; font sizes and positions unchanged.
            .strokeColor: NSColor.black.withAlphaComponent(0.35 * alpha),
            .strokeWidth: -stroke * 0.35,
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

