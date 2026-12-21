import AppKit

final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class WidgetView: NSView {
    var session: Session?
    var onMoved: ((NSPoint) -> Void)?

    /// Animated capsule width: stretches for a long copy line, eases back.
    private(set) var capsuleWidth: CGFloat = WidgetMetrics.baseCapsuleWidth
    private var lastDrawAt: Date?

    private var dragScreen: NSPoint?
    private var frameOrigin: NSPoint?
    private var dragged = false

    /// True between mouseDown and mouseUp, so click-through is not turned on mid-drag.
    var isInteracting: Bool { dragScreen != nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    /// The whole capsule is the tap target (clock in/out, undo within 15s).
    func capsuleContains(_ point: NSPoint) -> Bool {
        let r = WidgetMetrics.capsuleRect(width: capsuleWidth)
        let radius = WidgetMetrics.capsuleRadius
        let cx = min(max(point.x, r.minX + radius), r.maxX - radius)
        let dx = point.x - cx
        let dy = point.y - r.midY
        return dx * dx + dy * dy <= radius * radius
    }

    private var downLocal: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The visible card is the drag handle; the transparent strip on the
        // right is not. Clock-in is a tap anywhere on the capsule, decided in mouseUp.
        let local = convert(point, from: superview)
        let interactive = NSRect(x: 0, y: 0, width: capsuleWidth + WidgetMetrics.capsuleInset * 2, height: bounds.height)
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
        addCursorRect(NSRect(x: 0, y: 0, width: capsuleWidth + WidgetMetrics.capsuleInset * 2, height: bounds.height), cursor: .openHand)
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
        // 6pt threshold: a tap that wobbles a few points is a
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
        // A tap must also end on the capsule; pressing it and releasing
        // elsewhere (without dragging) is a cancelled tap, not a clock toggle.
        let upLocal = convert(event.locationInWindow, from: nil)
        let onCapsule = (downLocal.map(capsuleContains) ?? false) && capsuleContains(upLocal)
        dragScreen = nil
        frameOrigin = nil
        downLocal = nil
        dragged = false
        if wasDrag, let origin = window?.frame.origin {
            onMoved?(origin)
        } else if onCapsule {
            session?.tap(now: Date())
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(bounds)
        guard let session else { return }
        let now = Date()
        let time = now.timeIntervalSinceReferenceDate
        // Ease the capsule width toward its target (copy line or resting).
        let target = targetCapsuleWidth(session: session, now: now)
        let dt = lastDrawAt.map { now.timeIntervalSince($0) } ?? 1.0 / 30
        lastDrawAt = now
        let step = 1 - exp(-max(0, dt) * 10)
        capsuleWidth += (target - capsuleWidth) * CGFloat(step)
        if abs(target - capsuleWidth) < 0.5 { capsuleWidth = target }
        drawCapsule()
        drawReadout(session.presentation, time: time, session: session, now: now)
    }

    /// Copy phase 0...1 in, 1 held, back to 0; nil when no line is showing.
    private func copyPhase(session: Session, now: Date) -> (text: String, phase: CGFloat)? {
        guard let pop = session.capsuleCopy else { return nil }
        let age = now.timeIntervalSince(pop.start)
        let tr = CapsuleCopyTiming.transition
        guard age >= 0, age <= CapsuleCopyTiming.total else { return nil }
        let raw: Double
        if age < tr { raw = age / tr }
        else if age > tr + CapsuleCopyTiming.hold { raw = 1 - (age - tr - CapsuleCopyTiming.hold) / tr }
        else { raw = 1 }
        // Smoothstep so the flip settles instead of stopping abruptly.
        let eased = raw * raw * (3 - 2 * raw)
        return (pop.text, CGFloat(min(1, max(0, eased))))
    }

    private func copyFont() -> NSFont { NSFont.systemFont(ofSize: 15, weight: .medium) }

    private func targetCapsuleWidth(session: Session, now: Date) -> CGFloat {
        guard let copy = copyPhase(session: session, now: now) else {
            return WidgetMetrics.baseCapsuleWidth
        }
        // Dot + copy + amount + padding; only as wide as the line needs.
        let textW = TextDraw.width(copy.text, font: copyFont())
        let needed = WidgetMetrics.valueX + textW + 92
        return min(WidgetMetrics.maxCapsuleWidth, max(WidgetMetrics.baseCapsuleWidth, needed))
    }

    /// Black Dynamic-Island capsule: full radius, soft shadow, hairline rim.
    private func drawCapsule() {
        let rect = WidgetMetrics.capsuleRect(width: capsuleWidth)
        let path = NSBezierPath(roundedRect: rect, xRadius: WidgetMetrics.capsuleRadius, yRadius: WidgetMetrics.capsuleRadius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.40)
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -5)
        shadow.set()
        NSColor.black.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawReadout(_ presentation: Presentation, time: TimeInterval, session: Session, now: Date) {
        let accent = Palette.color(presentation.accent)
        let midY = WidgetMetrics.capsuleRect(width: capsuleWidth).midY
        let copy = copyPhase(session: session, now: now)

        // Status dot; gently breathing while working.
        var dotAlpha: CGFloat = 1
        if presentation.stage == .working || presentation.stage == .lastHour {
            dotAlpha = 0.72 + 0.28 * CGFloat(0.5 + 0.5 * sin(time * 2.2))
        }
        let r = WidgetMetrics.dotRadius
        let c = WidgetMetrics.dotCenter
        accent.withAlphaComponent(dotAlpha).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)).fill()

        if presentation.weekendTitle != nil {
            // Rest day / weekend: title flips to a rest copy line now and then.
            let title = presentation.isRestDay ? "休息日" : "周末"
            let font = NSFont.systemFont(ofSize: 19, weight: .semibold)
            drawFlip(copy: copy, midY: midY) { alpha, dy in
                TextDraw.string(title, baselineLeft: CGPoint(x: WidgetMetrics.valueX, y: midY + font.capHeight / 2 + dy), font: font, alpha: alpha)
            }
            let note = "不用打卡"
            let noteFont = NSFont.systemFont(ofSize: 13, weight: .regular)
            let w = TextDraw.width(note, font: noteFont)
            TextDraw.string(note, baselineLeft: CGPoint(x: WidgetMetrics.amountRightX(capsuleWidth: capsuleWidth) - w, y: midY + noteFont.capHeight / 2),
                            font: noteFont, color: NSColor(hex: 0x98989F))
            return
        }

        // Hero: countdown, big monospaced digits. After clock-out the
        // engine's "已到点" becomes a plain "已下班".
        let hero = presentation.offNumeric ? presentation.offValue : "已下班"
        let heroFont = NSFont.monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
        let fitted = TextDraw.fitted(hero, base: heroFont, maxWidth: 150)
        drawFlip(copy: copy, midY: midY) { alpha, dy in
            TextDraw.string(hero, baselineLeft: CGPoint(x: WidgetMetrics.valueX, y: midY + fitted.capHeight / 2 + dy), font: fitted, alpha: alpha)
        }

        // Earned amount, right-aligned, grey, two decimals ticking.
        let amount = ClockFormat.earnedText(amount: presentation.earnedAmount, currency: session.schedule.currency)
        let amountFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        let aw = TextDraw.width(amount, font: amountFont)
        TextDraw.string(amount, baselineLeft: CGPoint(x: WidgetMetrics.amountRightX(capsuleWidth: capsuleWidth) - aw, y: midY + amountFont.capHeight / 2),
                        font: amountFont, color: NSColor(hex: 0x98989F))

        // Day progress as a hairline along the capsule's bottom edge.
        if presentation.progress > 0 {
            let rect = WidgetMetrics.capsuleRect(width: capsuleWidth)
            let inset = WidgetMetrics.capsuleRadius
            let trackW = rect.width - inset * 2
            let y = rect.maxY - 5
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX + inset, y: y, width: trackW, height: 2),
                         xRadius: 1, yRadius: 1).fill()
            accent.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX + inset, y: y,
                                             width: max(2, trackW * CGFloat(presentation.progress)), height: 2),
                         xRadius: 1, yRadius: 1).fill()
        }
    }

    /// Countdown/title slides up and fades as the copy line slides in from
    /// below; the reverse on the way out. Amount and dot stay put.
    private func drawFlip(copy: (text: String, phase: CGFloat)?, midY: CGFloat,
                          hero: (CGFloat, CGFloat) -> Void) {
        guard let copy else { hero(1, 0); return }
        let phase = copy.phase
        hero(1 - phase, -10 * phase)
        let font = copyFont()
        let maxW = capsuleWidth - WidgetMetrics.valueX - 92
        let fitted = TextDraw.fitted(copy.text, base: font, maxWidth: max(60, maxW))
        TextDraw.string(copy.text,
                        baselineLeft: CGPoint(x: WidgetMetrics.valueX,
                                              y: midY + fitted.capHeight / 2 + 10 * (1 - phase)),
                        font: fitted, alpha: phase)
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
        // isMovableByWindowBackground would also drag a click and steal the capsule's clock-in tap.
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
            // Inset proportionally: the capsule window is only 72pt tall, so a
            // fixed 40pt vertical inset made the rect empty and every saved
            // position looked offscreen (widget reset on relaunch).
            let probe = rect.insetBy(dx: min(40, size.width / 4), dy: min(16, size.height / 4))
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let onSomeScreen = NSScreen.screens.contains {
                $0.visibleFrame.intersects(probe) || $0.visibleFrame.contains(center)
            }
            if onSomeScreen {
                return clampedOrigin(NSPoint(x: saved.x, y: saved.y), size: size)
            }
        }
        return NSPoint(x: visible.minX + 36, y: visible.maxY - size.height - 28)
    }

    /// Keep at least part of the capsule reachable: the interactive part
    /// must overlap some screen's visible frame by 80x48 or more. Prevents
    /// dragging (or a display change) from parking the widget fully offscreen.
    static func clampedOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
        let screens = NSScreen.screens.map(\.visibleFrame)
        guard !screens.isEmpty else { return origin }
        let interactive = NSSize(width: WidgetMetrics.baseCapsuleWidth + WidgetMetrics.capsuleInset * 2, height: size.height)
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
