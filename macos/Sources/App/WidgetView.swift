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

    private var downLocal: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The visible card is the drag handle; the transparent strip on the
        // right is not. Clock-in stays on the blob, decided in mouseUp.
        let local = convert(point, from: superview)
        let interactive = NSRect(x: 0, y: 0, width: WidgetMetrics.interactiveWidth, height: bounds.height)
        return interactive.contains(local) ? self : nil
    }

    /// Safety net if a mouseUp is ever missed: without it isInteracting stays
    /// true and click-through never turns back on.
    func cancelInteraction() {
        dragScreen = nil
        frameOrigin = nil
        downLocal = nil
        dragged = false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(NSRect(x: 0, y: 0, width: WidgetMetrics.interactiveWidth, height: bounds.height), cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        dragScreen = NSEvent.mouseLocation
        frameOrigin = window?.frame.origin
        downLocal = convert(event.locationInWindow, from: nil)
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragScreen, let origin = frameOrigin, let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x
        let dy = now.y - start.y
        let distance = hypot(dx, dy)
        // 6pt threshold: a click on the blob that wobbles a few points is a
        // tap, not a drag. Past the threshold, subtract it so the card does
        // not jump by the threshold amount when the drag starts.
        if distance > 3 { dragged = true }
        if dragged, distance > 0 {
            let excess = distance - 3
            let target = NSPoint(
                x: origin.x + dx / distance * excess,
                y: origin.y + dy / distance * excess
            )
            window.setFrameOrigin(WidgetWindow.clampedOrigin(target, size: window.frame.size))
        }
    }

    override func mouseUp(with event: NSEvent) {
        let wasDrag = dragged
        // A tap must also end on the blob; pressing the blob and releasing
        // elsewhere (without dragging) is a cancelled tap, not a clock toggle.
        let upLocal = convert(event.locationInWindow, from: nil)
        let onBlob = (downLocal.map(blobContains) ?? false) && blobContains(upLocal)
        dragScreen = nil
        frameOrigin = nil
        downLocal = nil
        dragged = false
        if wasDrag, let origin = window?.frame.origin {
            onMoved?(origin)
        } else if onBlob {
            session?.tap(now: Date())
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(bounds)
        guard let session else { return }
        let now = Date()
        let time = now.timeIntervalSinceReferenceDate
        let pose = makePose(session: session, now: now, time: time)
        drawCard(accent: session.presentation.accent)
        BlobArtist.draw(center: WidgetMetrics.blob, pose: pose, time: time)
        drawReadout(session.presentation, pop: session.pop, now: now, session: session)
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
            squashX: squashX,
            squashY: squashY,
            hop: hop,
            shakeX: shakeX,
            eye: eye,
            eyeOpen: eyeOpen,
            ringRadius: ringRadius,
            ringAlpha: ringAlpha,
            showZzz: showZzz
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

    /// Frosted dark card: soft shadow, hairline border, subtle top sheen.
    /// Restraint is the style -- one accent colour, lots of air.
    private func drawCard(accent: Accent) {
        let rect = bounds.insetBy(dx: WidgetMetrics.cardInset, dy: WidgetMetrics.cardInset)
        let path = NSBezierPath(roundedRect: rect, xRadius: WidgetMetrics.cardRadius, yRadius: WidgetMetrics.cardRadius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.set()
        NSColor(hex: 0x14161A, alpha: 0.82).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        // Vertical sheen, clipped to the card.
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if let gradient = NSGradient(colors: [
            NSColor.white.withAlphaComponent(0.10),
            NSColor.white.withAlphaComponent(0.0),
        ]) {
            gradient.draw(in: NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.55), angle: -90)
        }
        NSGraphicsContext.restoreGraphicsState()
        Palette.color(accent).withAlphaComponent(0.22).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawReadout(_ presentation: Presentation, pop: CopyPop?, now: Date, session: Session) {
        let accent = Palette.color(presentation.accent)
        let x = WidgetMetrics.leftValueX
        if let title = presentation.weekendTitle {
            TextDraw.string(
                title,
                baselineLeft: CGPoint(x: x, y: WidgetMetrics.weekendBaseline),
                font: TextDraw.rounded(30, .semibold), stroke: 0
            )
            TextDraw.string(
                presentation.pill,
                baselineLeft: CGPoint(x: x, y: WidgetMetrics.weekendBaseline + 28),
                font: NSFont.systemFont(ofSize: 12, weight: .medium),
                alpha: 0.55, stroke: 0
            )
        } else {
            // Eyebrow label with a small accent dot.
            let dot = NSRect(x: x, y: WidgetMetrics.labelBaseline - 8, width: 6, height: 6)
            accent.setFill()
            NSBezierPath(ovalIn: dot).fill()
            TextDraw.string(
                presentation.offLabel,
                baselineLeft: CGPoint(x: x + 12, y: WidgetMetrics.labelBaseline),
                font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                alpha: 0.55, stroke: 0
            )
            // Hero number: countdown, big and monospaced.
            let heroFont = NSFont.monospacedDigitSystemFont(ofSize: 38, weight: .semibold)
            let fitted = TextDraw.fitted(presentation.offValue, base: heroFont, maxWidth: bounds.width - x - 24)
            TextDraw.string(
                presentation.offValue,
                baselineLeft: CGPoint(x: x, y: WidgetMetrics.timeBaseline),
                font: fitted, stroke: 0
            )
            // Earned: label quiet, amount in accent, four decimals ticking.
            let amount = ClockFormat.earnedText(amount: presentation.earnedAmount, currency: session.schedule.currency)
            TextDraw.string(
                "今日已赚",
                baselineLeft: CGPoint(x: x, y: WidgetMetrics.workedBaseline),
                font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                alpha: 0.55, stroke: 0
            )
            TextDraw.string(
                amount,
                baselineLeft: CGPoint(x: x + 52, y: WidgetMetrics.workedBaseline + 2),
                font: NSFont.monospacedDigitSystemFont(ofSize: 19, weight: .semibold),
                stroke: 0, color: accent
            )
            // Thin progress bar across the card foot.
            let barX = WidgetMetrics.cardInset + 20
            let barW = bounds.width - (WidgetMetrics.cardInset + 20) * 2
            let track = NSBezierPath(
                roundedRect: NSRect(x: barX, y: WidgetMetrics.progressY, width: barW, height: 3),
                xRadius: 1.5, yRadius: 1.5
            )
            NSColor.white.withAlphaComponent(0.12).setFill()
            track.fill()
            if presentation.progress > 0 {
                let fill = NSBezierPath(
                    roundedRect: NSRect(x: barX, y: WidgetMetrics.progressY, width: max(3, barW * CGFloat(presentation.progress)), height: 3),
                    xRadius: 1.5, yRadius: 1.5
                )
                accent.withAlphaComponent(0.9).setFill()
                fill.fill()
            }
        }
        if let pop, let jelly = jellyScale(now.timeIntervalSince(pop.start)) {
            drawJelly(pop.text, scale: jelly.0, alpha: jelly.1)
        }
    }

    private func drawJelly(_ text: String, scale: CGFloat, alpha: CGFloat) {
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let width = TextDraw.width(text, font: font)
        let x = WidgetMetrics.cardInset + 20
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
        // One step above desktop icons (so Finder icons cannot swallow the
        // drag), still far below normal windows.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        // Borderless: AppKit's own window drag never starts. mouseDragged moves the frame.
        // isMovableByWindowBackground would also drag a click and steal the blob's clock-in tap.
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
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

    /// Left side, just under the menu bar. A saved position is kept when it is
    /// still on any connected screen (not just the main one), so a widget
    /// parked on a second display survives relaunch.
    static func defaultOrigin(size: NSSize, saved: (x: Double, y: Double)?) -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        if let saved, saved.x.isFinite, saved.y.isFinite {
            let rect = NSRect(x: saved.x, y: saved.y, width: size.width, height: size.height)
            let onSomeScreen = NSScreen.screens.contains {
                $0.visibleFrame.intersects(rect.insetBy(dx: 40, dy: 40))
            }
            if onSomeScreen {
                return clampedOrigin(NSPoint(x: saved.x, y: saved.y), size: size)
            }
        }
        return NSPoint(x: visible.minX + 36, y: visible.maxY - size.height - 28)
    }

    /// Keep at least the blob end of the card reachable: the interactive part
    /// must overlap some screen's visible frame by 80x48 or more. Prevents
    /// dragging (or a display change) from parking the widget fully offscreen.
    static func clampedOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
        let screens = NSScreen.screens.map(\.visibleFrame)
        guard !screens.isEmpty else { return origin }
        let interactive = NSSize(width: WidgetMetrics.interactiveWidth, height: size.height)
        func overlapArea(_ point: NSPoint) -> CGFloat {
            let rect = NSRect(origin: point, size: interactive)
            return screens.map { screen in
                let hit = screen.intersection(rect)
                return hit.isNull ? 0 : hit.width * hit.height
            }.max() ?? 0
        }
        if overlapArea(origin) >= 80 * 48 { return origin }
        // Pull toward the nearest screen until enough of the card is visible.
        var best = origin
        var bestArea = overlapArea(origin)
        for screen in screens {
            let candidate = NSPoint(
                x: min(max(origin.x, screen.minX - interactive.width + 80), screen.maxX - 80),
                y: min(max(origin.y, screen.minY - size.height + 48), screen.maxY - 48)
            )
            let area = overlapArea(candidate)
            if area > bestArea {
                best = candidate
                bestArea = area
            }
        }
        return best
    }
}
