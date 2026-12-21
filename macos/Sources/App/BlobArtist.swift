import AppKit

/// v3 "Dynamic Island" capsule metrics. The window is a little larger than
/// the capsule itself so the soft shadow has room to fall.
enum WidgetMetrics {
    /// Window is wider than the resting capsule so a long copy line can
    /// stretch the capsule to the right (Dynamic-Island style) without
    /// resizing the window mid-animation. The extra strip is transparent
    /// and click-through; only the capsule itself is interactive.
    static let size = NSSize(width: 480, height: 72)
    static let capsuleInset: CGFloat = 10
    static let baseCapsuleWidth: CGFloat = 300
    static let maxCapsuleWidth: CGFloat = 460
    static func capsuleRect(width: CGFloat) -> NSRect {
        NSRect(x: capsuleInset, y: capsuleInset,
               width: width, height: size.height - capsuleInset * 2)
    }
    static var capsuleRect: NSRect { capsuleRect(width: baseCapsuleWidth) }
    static var capsuleRadius: CGFloat { capsuleRect.height / 2 }
    static let dotCenter = CGPoint(x: 38, y: 36)
    static let dotRadius: CGFloat = 5
    static let valueX: CGFloat = 58
    static func amountRightX(capsuleWidth: CGFloat) -> CGFloat {
        capsuleInset + capsuleWidth - 22
    }
    static var amountRightX: CGFloat { amountRightX(capsuleWidth: baseCapsuleWidth) }
}

/// Status-dot colours, restrained Apple system palette.
enum Palette {
    static func color(_ accent: Accent) -> NSColor {
        let hex: UInt32
        switch accent {
        case .notIn: hex = 0x8E8E93       // not started yet: grey
        case .working: hex = 0x30D158     // working: green
        case .lunch: hex = 0xFF9F0A       // lunch: orange
        case .lastHour: hex = 0x30D158    // still working: green
        case .quota: hex = 0x30D158
        case .celebrate: hex = 0x0A84FF   // off work: blue
        case .overdue: hex = 0xFF9F0A     // overtime, not clocked out: orange
        case .clockedOut: hex = 0x0A84FF  // clocked out: blue
        case .rest: hex = 0x8E8E93
        case .weekend: hex = 0x8E8E93     // rest / weekend: grey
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

enum TextDraw {
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded),
           let font = NSFont(descriptor: descriptor, size: size) {
            return font
        }
        return base
    }

    /// Plain text on the black capsule: no stroke, no shadow -- both only
    /// greyed the glyphs. `baselineLeft` is in the flipped view's coords.
    static func string(
        _ text: String,
        baselineLeft: CGPoint,
        font: NSFont,
        alpha: CGFloat = 1,
        color: NSColor = .white
    ) {
        guard !text.isEmpty, alpha > 0.01 else { return }
        let drawn = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color.withAlphaComponent(alpha),
        ])
        let size = drawn.size()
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
