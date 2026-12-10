import AppKit
import CoreText

/// Menu-bar digits only. The previous blob was drawn in a bitmap whose pixel size
/// was easy to treat as points, so the circle stuck out of the menu bar and the
/// system showed an overflow chevron beside it. This image is the text's own
/// point size, short enough to sit inside the menu bar, with no arrow of our own.
enum MenuBarDigits {
    private static let fontSize: CGFloat = 12
    /// Shorter than the menu bar (about 24 pt) so the glyphs are not clipped.
    static let imageHeight: CGFloat = 16

    static func image(_ text: String) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: NSColor.black]
        ))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let textWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let width = max(ceil(textWidth) + 6, 1)
        let size = NSSize(width: width, height: imageHeight)
        let image = NSImage(size: size)
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((width * scale).rounded()),
            pixelsHigh: Int((imageHeight * scale).rounded()),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return image
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let ctx = NSGraphicsContext.current?.cgContext
        ctx?.scaleBy(x: scale, y: scale)
        ctx?.clear(CGRect(origin: .zero, size: size))
        let baseline = (imageHeight - ascent - descent) / 2 + descent
        ctx?.textPosition = CGPoint(x: 3, y: baseline)
        if let ctx {
            CTLineDraw(line, ctx)
        }
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(rep)
        image.size = size
        image.isTemplate = true
        return image
    }
}
