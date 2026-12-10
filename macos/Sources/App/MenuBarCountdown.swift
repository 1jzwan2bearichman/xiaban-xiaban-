import AppKit
import CoreText

/// Menu bar status image, order 2: blob on the left, HH:MM until clock-out on the right.
/// One template image: black ink, hollow eyes. macOS tints it for light and dark menu bars.
enum MenuBarCountdown {
    static let canvasWidth: CGFloat = 59.19
    static let canvasHeight: CGFloat = 18
    /// Blob diameter 16 pt, left inset 1 pt. Digit ink starts 4 pt after the blob.
    private static let blobCenter = CGPoint(x: 9, y: 9)
    private static let blobRadius: CGFloat = 8
    private static let digitX: CGFloat = 21
    private static let digitWidth: CGFloat = 37.19

    /// Rasterized once per minute. A drawing-handler image would be executed again
    /// on every menu-bar layout, which can stall the status bar.
    static func image(_ countdown: String) -> NSImage {
        let scale: CGFloat = 2
        let size = NSSize(width: canvasWidth, height: canvasHeight)
        let image = NSImage(size: size)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((canvasWidth * scale).rounded()),
            pixelsHigh: Int((canvasHeight * scale).rounded()),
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
        draw(countdown)
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }

    private static func draw(_ countdown: String) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        drawBlob()
        drawDigits(countdown, in: ctx)
    }

    private static func drawBlob() {
        let center = blobCenter
        let radius = blobRadius
        let circle = NSBezierPath(ovalIn: CGRect(
            x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
        ))
        NSColor.black.setFill()
        circle.fill()
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        NSColor.black.setFill()
        eyePath(leftEye, center: center).fill()
        eyePath(rightEye, center: center).fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
    }

    /// Caps are centered on the canvas midline so the digits line up with the blob.
    private static func drawDigits(_ countdown: String, in ctx: CGContext) {
        let font = fittedFont(for: countdown)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: countdown, attributes: attrs))
        ctx.saveGState()
        let baseline = canvasHeight / 2 - font.capHeight / 2
        ctx.textPosition = CGPoint(x: digitX, y: baseline)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// Tabular figures keep every HH:MM the same width, so the status item does not jump.
    private static func fittedFont(for countdown: String) -> NSFont {
        var size: CGFloat = 13
        var font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        while size > 10 {
            let width = (countdown as NSString).size(withAttributes: [.font: font]).width
            if width <= digitWidth { return font }
            size -= 0.25
            font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        }
        return font
    }

    private static func eyePath(_ points: [CGPoint], center: CGPoint) -> NSBezierPath {
        let path = NSBezierPath()
        guard let first = points.first else { return path }
        // Stored offsets use the template's y-down axis. The image draws y-up.
        path.move(to: CGPoint(x: center.x + first.x, y: center.y - first.y))
        for point in points.dropFirst() {
            path.line(to: CGPoint(x: center.x + point.x, y: center.y - point.y))
        }
        path.close()
        return path
    }

    /// Outlines from the menu-bar template, relative to the blob center. Tops lean left about 23°.
    private static let leftEye: [CGPoint] = [
        CGPoint(x: -0.960, y: -3.059),
        CGPoint(x: -0.986, y: -3.126),
        CGPoint(x: -1.008, y: -3.195),
        CGPoint(x: -1.024, y: -3.265),
        CGPoint(x: -1.037, y: -3.336),
        CGPoint(x: -1.044, y: -3.407),
        CGPoint(x: -1.047, y: -3.479),
        CGPoint(x: -1.046, y: -3.551),
        CGPoint(x: -1.039, y: -3.623),
        CGPoint(x: -1.028, y: -3.694),
        CGPoint(x: -1.012, y: -3.764),
        CGPoint(x: -0.992, y: -3.833),
        CGPoint(x: -0.967, y: -3.901),
        CGPoint(x: -0.938, y: -3.967),
        CGPoint(x: -0.905, y: -4.030),
        CGPoint(x: -0.867, y: -4.092),
        CGPoint(x: -0.826, y: -4.151),
        CGPoint(x: -0.781, y: -4.207),
        CGPoint(x: -0.732, y: -4.260),
        CGPoint(x: -0.680, y: -4.309),
        CGPoint(x: -0.625, y: -4.356),
        CGPoint(x: -0.567, y: -4.398),
        CGPoint(x: -0.506, y: -4.436),
        CGPoint(x: -0.443, y: -4.471),
        CGPoint(x: -0.377, y: -4.501),
        CGPoint(x: -0.310, y: -4.527),
        CGPoint(x: -0.241, y: -4.549),
        CGPoint(x: -0.172, y: -4.566),
        CGPoint(x: -0.101, y: -4.578),
        CGPoint(x: -0.029, y: -4.586),
        CGPoint(x: 0.043, y: -4.589),
        CGPoint(x: 0.115, y: -4.587),
        CGPoint(x: 0.187, y: -4.581),
        CGPoint(x: 0.258, y: -4.569),
        CGPoint(x: 0.328, y: -4.554),
        CGPoint(x: 0.397, y: -4.533),
        CGPoint(x: 0.465, y: -4.509),
        CGPoint(x: 0.530, y: -4.479),
        CGPoint(x: 0.594, y: -4.446),
        CGPoint(x: 0.656, y: -4.409),
        CGPoint(x: 0.714, y: -4.367),
        CGPoint(x: 0.771, y: -4.322),
        CGPoint(x: 0.823, y: -4.273),
        CGPoint(x: 0.873, y: -4.221),
        CGPoint(x: 0.919, y: -4.166),
        CGPoint(x: 0.962, y: -4.108),
        CGPoint(x: 1.000, y: -4.047),
        CGPoint(x: 1.035, y: -3.984),
        CGPoint(x: 1.065, y: -3.919),
        CGPoint(x: 2.159, y: -1.341),
        CGPoint(x: 2.185, y: -1.274),
        CGPoint(x: 2.207, y: -1.205),
        CGPoint(x: 2.223, y: -1.135),
        CGPoint(x: 2.236, y: -1.064),
        CGPoint(x: 2.243, y: -0.993),
        CGPoint(x: 2.246, y: -0.921),
        CGPoint(x: 2.245, y: -0.849),
        CGPoint(x: 2.238, y: -0.777),
        CGPoint(x: 2.227, y: -0.706),
        CGPoint(x: 2.211, y: -0.636),
        CGPoint(x: 2.191, y: -0.567),
        CGPoint(x: 2.166, y: -0.499),
        CGPoint(x: 2.137, y: -0.433),
        CGPoint(x: 2.104, y: -0.370),
        CGPoint(x: 2.066, y: -0.308),
        CGPoint(x: 2.025, y: -0.249),
        CGPoint(x: 1.980, y: -0.193),
        CGPoint(x: 1.931, y: -0.140),
        CGPoint(x: 1.879, y: -0.091),
        CGPoint(x: 1.824, y: -0.044),
        CGPoint(x: 1.766, y: -0.002),
        CGPoint(x: 1.705, y: 0.036),
        CGPoint(x: 1.642, y: 0.071),
        CGPoint(x: 1.576, y: 0.101),
        CGPoint(x: 1.509, y: 0.127),
        CGPoint(x: 1.440, y: 0.149),
        CGPoint(x: 1.371, y: 0.166),
        CGPoint(x: 1.300, y: 0.178),
        CGPoint(x: 1.228, y: 0.186),
        CGPoint(x: 1.156, y: 0.189),
        CGPoint(x: 1.084, y: 0.187),
        CGPoint(x: 1.012, y: 0.181),
        CGPoint(x: 0.941, y: 0.169),
        CGPoint(x: 0.871, y: 0.154),
        CGPoint(x: 0.802, y: 0.133),
        CGPoint(x: 0.734, y: 0.109),
        CGPoint(x: 0.669, y: 0.079),
        CGPoint(x: 0.605, y: 0.046),
        CGPoint(x: 0.543, y: 0.009),
        CGPoint(x: 0.485, y: -0.033),
        CGPoint(x: 0.428, y: -0.078),
        CGPoint(x: 0.376, y: -0.127),
        CGPoint(x: 0.326, y: -0.179),
        CGPoint(x: 0.280, y: -0.234),
        CGPoint(x: 0.237, y: -0.292),
        CGPoint(x: 0.199, y: -0.353),
        CGPoint(x: 0.164, y: -0.416),
        CGPoint(x: 0.134, y: -0.481),
    ]

    private static let rightEye: [CGPoint] = [
        CGPoint(x: 3.240, y: -3.059),
        CGPoint(x: 3.214, y: -3.126),
        CGPoint(x: 3.192, y: -3.195),
        CGPoint(x: 3.176, y: -3.265),
        CGPoint(x: 3.163, y: -3.336),
        CGPoint(x: 3.156, y: -3.407),
        CGPoint(x: 3.153, y: -3.479),
        CGPoint(x: 3.154, y: -3.551),
        CGPoint(x: 3.161, y: -3.623),
        CGPoint(x: 3.172, y: -3.694),
        CGPoint(x: 3.188, y: -3.764),
        CGPoint(x: 3.208, y: -3.833),
        CGPoint(x: 3.233, y: -3.901),
        CGPoint(x: 3.262, y: -3.967),
        CGPoint(x: 3.295, y: -4.030),
        CGPoint(x: 3.333, y: -4.092),
        CGPoint(x: 3.374, y: -4.151),
        CGPoint(x: 3.419, y: -4.207),
        CGPoint(x: 3.468, y: -4.260),
        CGPoint(x: 3.520, y: -4.309),
        CGPoint(x: 3.575, y: -4.356),
        CGPoint(x: 3.633, y: -4.398),
        CGPoint(x: 3.694, y: -4.436),
        CGPoint(x: 3.757, y: -4.471),
        CGPoint(x: 3.823, y: -4.501),
        CGPoint(x: 3.890, y: -4.527),
        CGPoint(x: 3.959, y: -4.549),
        CGPoint(x: 4.028, y: -4.566),
        CGPoint(x: 4.099, y: -4.578),
        CGPoint(x: 4.171, y: -4.586),
        CGPoint(x: 4.243, y: -4.589),
        CGPoint(x: 4.315, y: -4.587),
        CGPoint(x: 4.387, y: -4.581),
        CGPoint(x: 4.458, y: -4.569),
        CGPoint(x: 4.528, y: -4.554),
        CGPoint(x: 4.597, y: -4.533),
        CGPoint(x: 4.665, y: -4.509),
        CGPoint(x: 4.730, y: -4.479),
        CGPoint(x: 4.794, y: -4.446),
        CGPoint(x: 4.856, y: -4.409),
        CGPoint(x: 4.914, y: -4.367),
        CGPoint(x: 4.971, y: -4.322),
        CGPoint(x: 5.023, y: -4.273),
        CGPoint(x: 5.073, y: -4.221),
        CGPoint(x: 5.119, y: -4.166),
        CGPoint(x: 5.162, y: -4.108),
        CGPoint(x: 5.200, y: -4.047),
        CGPoint(x: 5.235, y: -3.984),
        CGPoint(x: 5.265, y: -3.919),
        CGPoint(x: 6.359, y: -1.341),
        CGPoint(x: 6.385, y: -1.274),
        CGPoint(x: 6.407, y: -1.205),
        CGPoint(x: 6.423, y: -1.135),
        CGPoint(x: 6.436, y: -1.064),
        CGPoint(x: 6.443, y: -0.993),
        CGPoint(x: 6.446, y: -0.921),
        CGPoint(x: 6.445, y: -0.849),
        CGPoint(x: 6.438, y: -0.777),
        CGPoint(x: 6.427, y: -0.706),
        CGPoint(x: 6.411, y: -0.636),
        CGPoint(x: 6.391, y: -0.567),
        CGPoint(x: 6.366, y: -0.499),
        CGPoint(x: 6.337, y: -0.433),
        CGPoint(x: 6.304, y: -0.370),
        CGPoint(x: 6.266, y: -0.308),
        CGPoint(x: 6.225, y: -0.249),
        CGPoint(x: 6.180, y: -0.193),
        CGPoint(x: 6.131, y: -0.140),
        CGPoint(x: 6.079, y: -0.091),
        CGPoint(x: 6.024, y: -0.044),
        CGPoint(x: 5.966, y: -0.002),
        CGPoint(x: 5.905, y: 0.036),
        CGPoint(x: 5.842, y: 0.071),
        CGPoint(x: 5.776, y: 0.101),
        CGPoint(x: 5.709, y: 0.127),
        CGPoint(x: 5.640, y: 0.149),
        CGPoint(x: 5.571, y: 0.166),
        CGPoint(x: 5.500, y: 0.178),
        CGPoint(x: 5.428, y: 0.186),
        CGPoint(x: 5.356, y: 0.189),
        CGPoint(x: 5.284, y: 0.187),
        CGPoint(x: 5.212, y: 0.181),
        CGPoint(x: 5.141, y: 0.169),
        CGPoint(x: 5.071, y: 0.154),
        CGPoint(x: 5.002, y: 0.133),
        CGPoint(x: 4.934, y: 0.109),
        CGPoint(x: 4.869, y: 0.079),
        CGPoint(x: 4.805, y: 0.046),
        CGPoint(x: 4.743, y: 0.009),
        CGPoint(x: 4.685, y: -0.033),
        CGPoint(x: 4.628, y: -0.078),
        CGPoint(x: 4.576, y: -0.127),
        CGPoint(x: 4.526, y: -0.179),
        CGPoint(x: 4.480, y: -0.234),
        CGPoint(x: 4.437, y: -0.292),
        CGPoint(x: 4.399, y: -0.353),
        CGPoint(x: 4.364, y: -0.416),
        CGPoint(x: 4.334, y: -0.481),
    ]
}
