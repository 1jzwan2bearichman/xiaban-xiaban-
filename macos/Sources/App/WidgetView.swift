import AppKit

final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class WidgetView: NSView {
    var session: Session?
    var onMoved: ((NSPoint) -> Void)?

    private var dragScreen: NSPoint?
    private var frameOrigin: NSPoint?
    private var dragged = false

    /// True between mouseDown and mouseUp, so click-through is not turned on mid-drag.
    var isInteracting: Bool { dragScreen != nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    func blobContains(_ point: NSPoint) -> Bool {
        let c = WidgetMetrics.blob
        let dx = point.x - c.x
        let dy = point.y - c.y
        return dx * dx + dy * dy <= WidgetMetrics.hitRadius * WidgetMetrics.hitRadius
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return blobContains(local) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        dragScreen = NSEvent.mouseLocation
        frameOrigin = window?.frame.origin
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragScreen, let origin = frameOrigin, let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x
        let dy = now.y - start.y
        if hypot(dx, dy) > 4 { dragged = true }
        if dragged {
            window.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragged, let origin = window?.frame.origin {
            onMoved?(origin)
        } else {
            session?.tap(now: Date())
            needsDisplay = true
        }
        dragScreen = nil
        frameOrigin = nil
        dragged = false
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(bounds)
        guard let session else { return }
        let now = Date()
        let time = now.timeIntervalSinceReferenceDate
        let pose = makePose(session: session, now: now, time: time)
        BlobArtist.draw(center: WidgetMetrics.blob, pose: pose, time: time)
        drawReadout(session.presentation, pop: session.pop, now: now)
    }

    private func makePose(session: Session, now: Date, time: TimeInterval) -> BlobPose {
        let stage = session.presentation.stage
        var eye = eyeShape(stage)
        var tilt = baseTilt(stage)
        var hop: CGFloat = 0
        var shakeX: CGFloat = 0
        var eyeOpen: CGFloat = 1
        var squashX: CGFloat = 1
        var squashY: CGFloat = 1
        var ringRadius: CGFloat?
        var ringAlpha: CGFloat = 0

        let breath = 1 + 0.018 * CGFloat(sin(time * 2.05))
        tilt += CGFloat(sin(time * 1.15)) * 3

        if stage == .celebrate {
            hop = CGFloat(abs(sin(time * .pi / 0.42))) * 9
        }
        if stage == .quotaFull || stage == .overdue {
            tilt += CGFloat(sin(time * 17)) * 1.15
            shakeX = CGFloat(sin(time * 23)) * 0.8
        }

        let blink = time.truncatingRemainder(dividingBy: 4.4)
        if blink > 0.12 && blink < 0.26 && eyeOpenCases(stage) {
            let u = (blink - 0.12) / 0.14
            eyeOpen = u < 0.5 ? CGFloat(1 - u * 2) : CGFloat((u - 0.5) * 2)
            eyeOpen = max(0.12, eyeOpen)
        }

        if let click = session.click {
            let age = click.age(now)
            let squash = squashScale(age)
            squashX = squash.0
            squashY = squash.1
            if let ring = ringStyle(age) {
                ringRadius = ring.0
                ringAlpha = ring.1
            }
            switch click.kind {
            case .pokeSleep, .pokeRelax:
                if age >= 0.12 && age < 0.72 {
                    eye = .surprise
                    tilt = -8 + CGFloat(sin(time * 16)) * 1.2
                    eyeOpen = 1
                }
            case .makeup:
                eyeOpen = makeupBlink(age, base: eyeOpen)
            case .tap:
                break
            }
        }

        let showZzz = stage == .weekendSleep && eye == .sleep
        return BlobPose(
            tilt: tilt,
            breath: breath,
            squashX: squashX,
            squashY: squashY,
            hop: hop,
            shakeX: shakeX,
            eye: eye,
            eyeOpen: eyeOpen,
            ringRadius: ringRadius,
            ringAlpha: ringAlpha,
            showZzz: showZzz,
            highlightAngle: CGFloat(time) * 0.72
        )
    }

    private func eyeOpenCases(_ stage: Stage) -> Bool {
        switch stage {
        case .celebrate, .weekendSleep: return false
        default: return true
        }
    }

    private func eyeShape(_ stage: Stage) -> BlobPose.Eye {
        switch stage {
        case .notClockedIn, .working:
            return .capsules(length: 1, slant: -16)
        case .lastHour:
            return .capsules(length: 1.16, slant: -14)
        case .clockedOut:
            return .capsules(length: 0.80, slant: -10)
        case .missedDayRest:
            return .capsules(length: 0.60, slant: -6)
        case .lunch:
            return .lunch
        case .quotaFull, .overdue:
            return .surprise
        case .celebrate:
            return .happy
        case .weekendSleep:
            return .sleep
        }
    }

    private func baseTilt(_ stage: Stage) -> CGFloat {
        switch stage {
        case .notClockedIn: return -6
        case .working: return -4
        case .lastHour: return -3
        case .lunch: return 8
        case .quotaFull, .overdue: return -10
        case .celebrate: return 0
        case .clockedOut: return 6
        case .missedDayRest: return -6
        case .weekendSleep: return -4
        }
    }

    /// 0–0.08s squash to (1.12, 0.82), 0.08–0.15s back. From the make-up spec.
    private func squashScale(_ age: TimeInterval) -> (CGFloat, CGFloat) {
        guard age >= 0, age < 0.15 else { return (1, 1) }
        if age < 0.08 {
            let t = CGFloat(age / 0.08)
            return (1 + 0.12 * t, 1 - 0.18 * t)
        }
        let t = CGFloat((age - 0.08) / 0.07)
        return (1.12 - 0.12 * t, 0.82 + 0.18 * t)
    }

    private func ringStyle(_ age: TimeInterval) -> (CGFloat, CGFloat)? {
        guard age >= 0, age < 0.60 else { return nil }
        let t = CGFloat(age / 0.60)
        return (64 + 40 * t, 0.85 * (1 - t))
    }

    /// Eyes shut across the 0.15s moment when the make-up numbers switch.
    private func makeupBlink(_ age: TimeInterval, base: CGFloat) -> CGFloat {
        if age < 0.08 { return base }
        if age < 0.15 {
            let t = CGFloat((age - 0.08) / 0.07)
            return base * (1 - t)
        }
        if age < 0.25 {
            let t = CGFloat((age - 0.15) / 0.10)
            return max(0.12, t)
        }
        return base
    }

    private func drawReadout(_ presentation: Presentation, pop: CopyPop?, now: Date) {
        if let title = presentation.weekendTitle {
            TextDraw.string(
                title,
                baselineLeft: CGPoint(x: WidgetMetrics.leftValueX, y: WidgetMetrics.weekendBaseline),
                font: TextDraw.rounded(32, .semibold),
                stroke: 2.4
            )
            drawPill(
                presentation.pill,
                x: WidgetMetrics.leftValueX,
                accent: Palette.color(presentation.accent),
                kind: presentation.pillKind
            )
        } else {
            let labelFont = NSFont.systemFont(ofSize: 12, weight: .medium)
            let timeFont = TextDraw.rounded(32, .semibold)
            let phraseFont = TextDraw.rounded(24, .semibold)
            let maxLeft = WidgetMetrics.rightValueX - WidgetMetrics.leftValueX - 10
            drawColumn(
                label: presentation.hoursLabel,
                value: presentation.hoursValue,
                numeric: presentation.hoursNumeric,
                labelX: WidgetMetrics.leftLabelX,
                valueX: WidgetMetrics.leftValueX,
                dot: Palette.color(presentation.accent),
                labelFont: labelFont,
                timeFont: timeFont,
                phraseFont: phraseFont,
                maxWidth: maxLeft
            )
            drawColumn(
                label: presentation.offLabel,
                value: presentation.offValue,
                numeric: presentation.offNumeric,
                labelX: WidgetMetrics.rightLabelX,
                valueX: WidgetMetrics.rightValueX,
                dot: .white,
                labelFont: labelFont,
                timeFont: timeFont,
                phraseFont: phraseFont,
                maxWidth: WidgetMetrics.size.width - WidgetMetrics.rightValueX - 8
            )
            let workedFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
            TextDraw.string(
                presentation.workedLine,
                baselineLeft: CGPoint(x: WidgetMetrics.leftValueX, y: WidgetMetrics.workedBaseline),
                font: workedFont,
                stroke: 1.4
            )
            let workedWidth = TextDraw.width(presentation.workedLine, font: workedFont)
            drawPill(
                presentation.pill,
                x: max(WidgetMetrics.leftValueX + workedWidth + 14, 286),
                accent: Palette.color(presentation.accent),
                kind: presentation.pillKind
            )
        }

        if let pop, let jelly = jellyScale(now.timeIntervalSince(pop.start)) {
            drawJelly(pop.text, scale: jelly.0, alpha: jelly.1)
        }
    }

    private func drawColumn(
        label: String,
        value: String,
        numeric: Bool,
        labelX: CGFloat,
        valueX: CGFloat,
        dot: NSColor,
        labelFont: NSFont,
        timeFont: NSFont,
        phraseFont: NSFont,
        maxWidth: CGFloat
    ) {
        let dotRect = CGRect(x: labelX - 12, y: 22.5, width: 7, height: 7)
        NSColor(hex: 0x000000, alpha: 0.25).setFill()
        NSBezierPath(ovalIn: dotRect.insetBy(dx: -1, dy: -1)).fill()
        dot.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
        TextDraw.string(
            label,
            baselineLeft: CGPoint(x: labelX, y: WidgetMetrics.labelBaseline),
            font: labelFont,
            alpha: 0.95,
            stroke: 1.3
        )
        let base = numeric ? timeFont : phraseFont
        let font = TextDraw.fitted(value, base: base, maxWidth: maxWidth)
        let baseline = numeric ? WidgetMetrics.timeBaseline : WidgetMetrics.phraseBaseline
        TextDraw.string(
            value,
            baselineLeft: CGPoint(x: valueX, y: baseline),
            font: font,
            stroke: numeric ? 2.6 : 2.0
        )
    }

    private func drawPill(_ text: String, x: CGFloat, accent: NSColor, kind: PillKind) {
        guard !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let textW = TextDraw.width(text, font: font)
        let width = textW + 28
        let rect = CGRect(x: x, y: WidgetMetrics.pillY, width: width, height: WidgetMetrics.pillH)
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSColor.black.withAlphaComponent(0.34).setFill()
        path.fill()
        accent.withAlphaComponent(0.95).setStroke()
        path.lineWidth = 1.2
        if kind == .dashed {
            var dashes: [CGFloat] = [3, 2.5]
            path.setLineDash(&dashes, count: 2, phase: 0)
        }
        path.stroke()

        let markX = rect.minX + 8
        let markY = rect.midY
        switch kind {
        case .solid:
            accent.setFill()
            NSBezierPath(ovalIn: CGRect(x: markX, y: markY - 3.5, width: 7, height: 7)).fill()
        case .dashed:
            accent.setStroke()
            let hole = NSBezierPath(ovalIn: CGRect(x: markX, y: markY - 3.2, width: 6.4, height: 6.4))
            hole.lineWidth = 1.4
            hole.stroke()
        case .check:
            let check = NSBezierPath()
            check.move(to: CGPoint(x: markX, y: markY - 0.5))
            check.line(to: CGPoint(x: markX + 2.6, y: markY + 3))
            check.line(to: CGPoint(x: markX + 8, y: markY - 3.5))
            check.lineWidth = 1.8
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            accent.setStroke()
            check.stroke()
        }
        let baseline = rect.midY + (font.ascender + font.descender) / 2
        TextDraw.string(
            text,
            baselineLeft: CGPoint(x: rect.minX + 18, y: baseline),
            font: font,
            stroke: 1.1
        )
    }

    private func drawJelly(_ text: String, scale: CGFloat, alpha: CGFloat) {
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let width = TextDraw.width(text, font: font)
        let x = WidgetMetrics.leftValueX
        let baseline = WidgetMetrics.copyBaseline
        let center = CGPoint(x: x + width / 2, y: baseline - font.capHeight / 2)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -center.x, y: -center.y)
        TextDraw.string(text, baselineLeft: CGPoint(x: x, y: baseline), font: font, alpha: alpha, stroke: 1.4)
        ctx.restoreGState()
    }

    /// 0–0.45s 30%→112%, 0.45–0.72s →100%, hold 3s, 0.35s down to 55% and fade.
    private func jellyScale(_ elapsed: TimeInterval) -> (CGFloat, CGFloat)? {
        if elapsed < 0 { return nil }
        let grow = 0.45
        let settle = 0.72
        let holdEnd = 3.72
        let end = 4.07
        if elapsed >= end { return nil }
        if elapsed < grow {
            let t = easeOut(elapsed / grow)
            return (CGFloat(0.30 + (1.12 - 0.30) * t), 1)
        }
        if elapsed < settle {
            let t = easeInOut((elapsed - grow) / (settle - grow))
            return (CGFloat(1.12 + (1.0 - 1.12) * t), 1)
        }
        if elapsed < holdEnd { return (1, 1) }
        let t = (elapsed - holdEnd) / 0.35
        return (CGFloat(1 + (0.55 - 1) * t), CGFloat(1 - t))
    }

    private func easeOut(_ t: Double) -> Double { 1 - (1 - t) * (1 - t) }

    private func easeInOut(_ t: Double) -> Double {
        t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
    }
}

enum WidgetWindow {
    static func make(session: Session) -> NSPanel {
        let size = WidgetMetrics.size
        let origin = defaultOrigin(size: size, saved: session.savedOrigin())
        let panel = WidgetPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Desktop-icon level: behind normal windows, and not over a fullscreen app.
        // fullScreenAuxiliary is intentionally absent.
        panel.isFloatingPanel = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none

        let view = WidgetView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layerContentsRedrawPolicy = .onSetNeedsDisplay
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.actions = ["contents": NSNull()]
        view.session = session
        view.onMoved = { [weak session] point in
            session?.setOrigin(x: point.x, y: point.y)
        }
        panel.contentView = view
        panel.orderFrontRegardless()
        return panel
    }

    /// Left side, just under the menu bar. Saved positions that have left the screen are dropped.
    static func defaultOrigin(size: NSSize, saved: (x: Double, y: Double)?) -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        if let saved {
            let rect = NSRect(x: saved.x, y: saved.y, width: size.width, height: size.height)
            if visible.intersects(rect.insetBy(dx: 40, dy: 40)) {
                return NSPoint(x: saved.x, y: saved.y)
            }
        }
        return NSPoint(x: visible.minX + 36, y: visible.maxY - size.height - 28)
    }
}
