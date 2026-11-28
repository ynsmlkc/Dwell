import AppKit

enum Mode: String, CaseIterable {
    case rest       // closed: the pod is exactly the notch, invisible
    case peek       // closed, but the lantern dangles below the notch for a moment
    case working    // Claude is working: the anglerfish holds the sponsored line in its light
    case approval   // Claude needs the user: the lantern blinks amber
    case done       // the turn ended: a short summary, then back to rest
    case hover      // pointer over the notch: today's numbers
}

/// The deep-sea scene that grows out of the notch.
final class OceanView: NSView {
    override var isFlipped: Bool { true }

    // Geometry of the physical notch (points).
    var notchW: CGFloat = 190
    var notchH: CGFloat = 32

    // Inputs.
    var mode: Mode = .rest { didSet { if mode != oldValue { modeChanged(from: oldValue) } } }
    var adLine = "Acme CI · builds 3x faster" { didSet { if adLine != oldValue { modeStart = t } } }
    var adIsDemo = true
    var viewsToday = 0
    var statusText = ""

    // Animation state.
    private var t: CFTimeInterval = 0
    private var curW: CGFloat = 0, curH: CGFloat = 0, velW: CGFloat = 0, velH: CGFloat = 0
    private var fishX: CGFloat = -80          // relative to the pod's left edge
    private var textAlpha: CGFloat = 0
    private var modeStart: CFTimeInterval = 0
    private var bubbles: [Bubble] = []
    private var snow: [Snow] = (0..<46).map { _ in Snow.random() }
    private var nextBubble: CFTimeInterval = 0

    private struct Bubble { var x, y, r, phase: CGFloat }
    private struct Snow {
        var x, y, speed, alpha: CGFloat
        static func random() -> Snow {
            Snow(x: .random(in: 0...1), y: .random(in: 0...1), speed: .random(in: 0.01...0.04), alpha: .random(in: 0.08...0.3))
        }
    }

    private let px: CGFloat = 2               // points per sprite pixel
    private var fishW: CGFloat { CGFloat(Sprites.fishA.width) * px }
    private var fishH: CGFloat { CGFloat(Sprites.fishA.height) * px }

    // MARK: - Layout targets

    private func target(for m: Mode) -> CGSize {
        switch m {
        case .rest: return CGSize(width: notchW, height: notchH)
        case .peek: return CGSize(width: notchW, height: notchH + 18)
        // Slim wings either side of the notch, menu-bar height: the fish on the left, the line on the right.
        case .working, .approval, .done: return CGSize(width: notchW + 2 * wing, height: notchH)
        // The full ocean only when the pointer asks for it.
        case .hover: return CGSize(width: max(notchW + 150, 340), height: notchH + 48)
        }
    }

    private let wing: CGFloat = 84
    private var compact: Bool { mode == .working || mode == .approval || mode == .done }

    private var closingFrom: Mode = .rest

    private func modeChanged(from old: Mode) {
        modeStart = t
        if mode == .rest { closingFrom = old }
        if mode == .working || mode == .approval {
            if old != .working && old != .approval { fishX = -fishW - 30; textAlpha = 0 }
        }
        if mode == .done {
            for _ in 0..<10 { spawnBubble(burst: true) }
        }
    }

    // MARK: - Tick

    func step(dt: CFTimeInterval) {
        t += dt
        let goal = target(for: mode)
        if curW == 0 { curW = notchW; curH = notchH }
        // Critically damped-ish spring with a little overshoot.
        let k: CGFloat = 170, damp: CGFloat = 20
        velW += (k * (goal.width - curW) - damp * velW) * CGFloat(dt)
        velH += (k * (goal.height - curH) - damp * velH) * CGFloat(dt)
        curW += velW * CGFloat(dt)
        curH += velH * CGFloat(dt)

        let open = mode == .working || mode == .approval || mode == .done || mode == .hover
        let fishGoal: CGFloat = compact ? 14 : 18
        if open {
            fishX += (fishGoal - fishX) * min(1, CGFloat(dt) * 2.2)
            let arrived = abs(fishX - fishGoal) < 14
            textAlpha = min(1, max(0, textAlpha + CGFloat(dt) * (arrived ? 2.5 : -4)))
        } else {
            fishX += (-fishW - 40 - fishX) * min(1, CGFloat(dt) * 3)
            textAlpha = max(0, textAlpha - CGFloat(dt) * 5)
        }

        // Marine snow drifts down and wraps.
        for i in snow.indices {
            snow[i].y += snow[i].speed * CGFloat(dt)
            snow[i].x += sin(CGFloat(t) * 0.6 + CGFloat(i)) * 0.0008
            if snow[i].y > 1 { snow[i] = Snow.random(); snow[i].y = 0 }
        }

        // Bubbles from the fish's mouth while it is out.
        if open && !compact && t > nextBubble && fishX > 0 {
            spawnBubble(burst: false)
            nextBubble = t + .random(in: 0.7...1.8)
        }
        for i in bubbles.indices {
            bubbles[i].y -= CGFloat(dt) * (14 + bubbles[i].r * 4)
            bubbles[i].phase += CGFloat(dt) * 4
        }
        bubbles.removeAll { $0.y < notchH + 2 }

        needsDisplay = true
    }

    private func spawnBubble(burst: Bool) {
        let mouth = CGPoint(x: fishX + fishW - 2, y: notchH + fishTopOffset + 18)
        bubbles.append(Bubble(
            x: mouth.x + (burst ? .random(in: -30...60) : .random(in: -2...4)),
            y: mouth.y + (burst ? .random(in: -6...10) : 0),
            r: .random(in: 1.2...(burst ? 3.4 : 2.6)),
            phase: .random(in: 0...6)))
    }

    private var fishTopOffset: CGFloat { 14 }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard curW > notchW + 0.5 || curH > notchH + 0.5 else { return }
        NSGraphicsContext.current?.imageInterpolation = .none

        let shake: CGFloat = mode == .approval && (t - modeStart).truncatingRemainder(dividingBy: 2.2) < 0.5
            ? sin(CGFloat(t) * 48) * 1.6 : 0
        let x0 = (bounds.width - curW) / 2 + shake
        let x1 = x0 + curW
        let h = curH
        let pod = podPath(x0: x0, x1: x1, h: h)

        NSColor.black.setFill()
        pod.fill()

        NSGraphicsContext.saveGraphicsState()
        pod.addClip()

        // Water: pure black where it meets the notch, deep blue at the bottom.
        let water = NSGradient(colors: [.black, Palette.rgb(4, 10, 28), Palette.rgb(8, 18, 46)],
                               atLocations: [0, 0.55, 1], colorSpace: .sRGB)
        water?.draw(in: NSRect(x: x0, y: notchH * 0.6, width: curW, height: h - notchH * 0.6), angle: 90)

        // While closing, keep drawing whatever is closing.
        let shown = mode == .rest ? closingFrom : mode
        if shown == .peek {
            drawDanglingLantern(cx: bounds.midX, x0: x0)
        } else if shown == .working || shown == .approval || shown == .done {
            drawWings(x0: x0, x1: x1, h: h)
        } else {
            drawScene(x0: x0, x1: x1, h: h)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The pod: square top that merges into the notch, small concave "ears", round bottom corners.
    private func podPath(x0: CGFloat, x1: CGFloat, h: CGFloat) -> NSBezierPath {
        let ear: CGFloat = min(8, max(0, (curW - notchW) / 2))
        let r: CGFloat = min(20, max(0, (h - notchH) * 0.9 + 6))
        let p = NSBezierPath()
        p.move(to: CGPoint(x: x0 - ear, y: 0))
        p.curve(to: CGPoint(x: x0, y: ear), controlPoint1: CGPoint(x: x0 - ear * 0.2, y: 0), controlPoint2: CGPoint(x: x0, y: ear * 0.2))
        p.line(to: CGPoint(x: x0, y: h - r))
        p.curve(to: CGPoint(x: x0 + r, y: h), controlPoint1: CGPoint(x: x0, y: h - r * 0.45), controlPoint2: CGPoint(x: x0 + r * 0.45, y: h))
        p.line(to: CGPoint(x: x1 - r, y: h))
        p.curve(to: CGPoint(x: x1, y: h - r), controlPoint1: CGPoint(x: x1 - r * 0.45, y: h), controlPoint2: CGPoint(x: x1, y: h - r * 0.45))
        p.line(to: CGPoint(x: x1, y: ear))
        p.curve(to: CGPoint(x: x1 + ear, y: 0), controlPoint1: CGPoint(x: x1, y: ear * 0.2), controlPoint2: CGPoint(x: x1 + ear * 0.2, y: 0))
        p.close()
        return p
    }

    private var lanternColor: NSColor {
        if mode == .approval {
            let on = sin(CGFloat(t) * 7) > -0.2
            return on ? Palette.lanternWarn : Palette.lanternWarn.withAlphaComponent(0.35)
        }
        return Palette.lanternCore
    }

    private func drawGlow(at c: CGPoint, radius: CGFloat, color: NSColor, strength: CGFloat) {
        let g = NSGradient(colors: [color.withAlphaComponent(0.55 * strength),
                                    color.withAlphaComponent(0.16 * strength),
                                    color.withAlphaComponent(0)],
                           atLocations: [0, 0.35, 1], colorSpace: .sRGB)
        g?.draw(fromCenter: c, radius: 0, toCenter: c, radius: radius, options: [])
    }

    private func drawDanglingLantern(cx: CGFloat, x0: CGFloat) {
        // Something lives in the notch: only its lantern shows, swaying on its stalk.
        let sway = sin(CGFloat(t) * 1.8) * 3
        let bottom = curH - 7
        Sprites.colorStalk.setFill()
        var y = notchH - 2
        while y < bottom - 3 {
            let k = (y - notchH) / max(1, bottom - notchH)
            NSRect(x: (cx + sway * k).rounded(), y: y, width: px, height: px).fill()
            y += px
        }
        let c = CGPoint(x: cx + sway + 1, y: bottom)
        let flicker = 0.85 + 0.15 * sin(CGFloat(t) * 9)
        drawGlow(at: c, radius: 26, color: Palette.lanternCore, strength: flicker)
        Palette.lanternCore.setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)).fill()
    }

    private func drawScene(x0: CGFloat, x1: CGFloat, h: CGFloat) {
        let bob = sin(CGFloat(t) * 1.7) * 2
        let fx = (x0 + fishX).rounded()
        let fy = (notchH + fishTopOffset + bob).rounded()
        let lantern = CGPoint(x: fx + Sprites.lantern.x * px + 1, y: fy + Sprites.lantern.y * px + 1)
        let flicker = 0.88 + 0.12 * sin(CGFloat(t) * 11) * sin(CGFloat(t) * 3.1)

        // Marine snow, brighter near the lantern.
        for s in snow {
            let p = CGPoint(x: x0 + s.x * curW, y: notchH + s.y * (h - notchH))
            let d = hypot(p.x - lantern.x, p.y - lantern.y)
            let lit = max(0, 1 - d / 70)
            Palette.dim.withAlphaComponent(min(0.9, s.alpha + lit * 0.6)).setFill()
            NSRect(x: p.x.rounded(), y: p.y.rounded(), width: 1.5, height: 1.5).fill()
        }

        // Jellyfish drift on the right once the day has a few views.
        if viewsToday >= 5 || mode == .done {
            let jf = Int(t / 0.55) % 2 == 0 ? Sprites.jellyA : Sprites.jellyB
            let jx = x1 - 34 - sin(CGFloat(t) * 0.5) * 6
            let jy = notchH + 10 + sin(CGFloat(t) * 1.1) * 4
            drawGlow(at: CGPoint(x: jx + 10, y: jy + 8), radius: 22, color: Palette.rgb(200, 120, 255), strength: 0.5)
            jf.draw(at: CGPoint(x: jx.rounded(), y: jy.rounded()), px: px, alpha: 0.9)
        }

        // Light first, so the fish sits inside it.
        drawGlow(at: lantern, radius: 62, color: lanternColor, strength: flicker)

        // Stalk and fish.
        Sprites.colorStalk.setFill()
        for (sx, sy) in Sprites.stalk {
            NSRect(x: fx + CGFloat(sx) * px, y: fy + CGFloat(sy) * px, width: px, height: px).fill()
        }
        let frame = Int(t / 0.32) % 2 == 0 ? Sprites.fishA : Sprites.fishB
        frame.draw(at: CGPoint(x: fx, y: fy), px: px)
        lanternColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: lantern.x - 3.5, y: lantern.y - 3.5, width: 7, height: 7)).fill()

        // Bubbles.
        for b in bubbles {
            let bx = x0 + b.x + sin(b.phase) * 1.5
            Palette.teal.withAlphaComponent(0.55).setStroke()
            let p = NSBezierPath(ovalIn: NSRect(x: bx - b.r, y: b.y - b.r, width: b.r * 2, height: b.r * 2))
            p.lineWidth = 1
            p.stroke()
        }

        drawText(x: fx + fishW + 16, right: x1 - (viewsToday >= 5 || mode == .done ? 46 : 14), fishY: fy)
    }

    /// Compact layout: the notch grows two slim wings. The fish lives in the left one and its
    /// movement tells the state: swimming = Claude is working, bouncing amber = it needs you,
    /// a happy leap = done. No ad here: the line stays in the status line, where it is counted.
    private func drawWings(x0: CGFloat, x1: CGFloat, h: CGFloat) {
        let wingW = (x1 - x0 - notchW) / 2
        guard wingW > 20 else { return }
        let p: CGFloat = 1
        let fw = CGFloat(Sprites.fishA.width) * p, fh = CGFloat(Sprites.fishA.height) * p
        let since = CGFloat(t - modeStart)
        let left = x0 + 6, right = x0 + wingW - 6 - fw

        var fx: CGFloat, fy = ((notchH - fh) / 2 + 3).rounded()
        var facingRight = true
        var tail: CGFloat = 0.32
        switch mode {
        case .approval:
            // Stops at the notch edge, faces it, and hops.
            fx = right
            fy -= abs(sin(since * 6)) * 4
            tail = 0.12
        case .done:
            // One leap, then a slow drift.
            fx = left + (right - left) * 0.5
            let leap = max(0, 1 - since / 0.9)
            fy -= sin(min(1, since / 0.9) * .pi) * 7 * (leap > 0 ? 1 : 0)
            facingRight = Int(since / 0.45) % 2 == 0
            tail = 0.2
        default:
            // Swims back and forth across the wing.
            let phase = since * 0.9
            fx = left + (right - left) * (0.5 - 0.5 * cos(phase))
            facingRight = sin(phase) >= 0
            fy += sin(since * 3.2) * 1
        }
        fx = fx.rounded(); fy = fy.rounded()

        let w = CGFloat(Sprites.fishA.width)
        let mx: (CGFloat) -> CGFloat = { x in facingRight ? x : (w - 1 - x) }
        let lantern = CGPoint(x: fx + mx(Sprites.lantern.x) * p + 0.5, y: fy + Sprites.lantern.y * p + 0.5)
        let flicker = 0.88 + 0.12 * sin(CGFloat(t) * 11) * sin(CGFloat(t) * 3.1)

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: x0 - 8, y: 0, width: wingW + 8, height: h)).addClip()
        drawGlow(at: lantern, radius: 26, color: lanternColor, strength: flicker * 0.85 * max(0.3, textAlpha))
        Sprites.colorStalk.setFill()
        for (sx, sy) in Sprites.stalk {
            NSRect(x: fx + mx(CGFloat(sx)) * p, y: fy + CGFloat(sy) * p, width: p, height: p).fill()
        }
        let frame = Int(t / Double(tail)) % 2 == 0 ? Sprites.fishA : Sprites.fishB
        frame.draw(at: CGPoint(x: fx, y: fy), px: p, mirrored: !facingRight)
        lanternColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: lantern.x - 2, y: lantern.y - 2, width: 4, height: 4)).fill()

        // Bubbles: small and steady while working, a green burst when done.
        if mode == .working || mode == .done {
            let mouth = CGPoint(x: facingRight ? fx + fw : fx, y: fy + 9)
            let n = mode == .done ? 6 : 3
            for i in 0..<n {
                let ph = (CGFloat(t) * (mode == .done ? 1.4 : 0.8) + CGFloat(i) / CGFloat(n)).truncatingRemainder(dividingBy: 1)
                let bx = mouth.x + (facingRight ? 1 : -1) * (2 + ph * 4) + sin(ph * 9 + CGFloat(i)) * 1.5 + (mode == .done ? CGFloat(i - n / 2) * 3 : 0)
                let by = mouth.y - ph * 16
                let r: CGFloat = mode == .done ? 1.6 : 1.1
                (mode == .done ? Palette.teal : Palette.dim).withAlphaComponent(0.7 * (1 - ph)).setStroke()
                let bp = NSBezierPath(ovalIn: NSRect(x: bx - r, y: by - r, width: r * 2, height: r * 2))
                bp.lineWidth = 0.8
                bp.stroke()
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        // Right wing: today's count only.
        guard textAlpha > 0.01 else { return }
        let count = Labels.get(mode == .done ? "+\(viewsToday) today" : "\(viewsToday) today", Fonts.small,
                               mode == .done ? Palette.teal : Palette.dim, glow: false)
        let rx = x1 - wingW + max(8, (wingW - count.width) / 2)
        count.draw(at: CGPoint(x: rx.rounded(), y: (notchH / 2 - 7).rounded()), alpha: textAlpha)
    }

    private func drawText(x: CGFloat, right: CGFloat, fishY: CGFloat) {
        guard textAlpha > 0.01, right - x > 40 else { return }
        let a = textAlpha
        let line1Y = notchH + 16
        let line2Y = notchH + 35

        // Both lines are clipped to the space right of the fish.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: x - 4, y: notchH, width: right - x + 4, height: bounds.height)).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }

        switch mode {
        case .working:
            let tagRect = NSRect(x: x, y: line1Y + 1.5, width: 19, height: 12)
            Palette.text.withAlphaComponent(0.55 * a).setStroke()
            let tp = NSBezierPath(roundedRect: tagRect, xRadius: 3, yRadius: 3)
            tp.lineWidth = 1
            tp.stroke()
            Labels.get("AD", Fonts.tag, Palette.text, glow: false).draw(at: CGPoint(x: x + 3.5, y: line1Y + 1.5), alpha: 0.8 * a)
            Labels.get(adLine, Fonts.monoLarge, Palette.text, glow: true).draw(at: CGPoint(x: tagRect.maxX + 7, y: line1Y - 1), alpha: a)
            let sub = adIsDemo ? "demo line · \(viewsToday) views today" : "\(viewsToday) views today · dwell"
            Labels.get(sub, Fonts.small, Palette.dim, glow: false).draw(at: CGPoint(x: x, y: line2Y), alpha: a)
        case .approval:
            Labels.get("Claude needs your OK", Fonts.monoLarge, Palette.lanternWarn, glow: true).draw(at: CGPoint(x: x, y: line1Y - 1), alpha: a)
            Labels.get("waiting in your terminal", Fonts.small, Palette.dim, glow: false).draw(at: CGPoint(x: x, y: line2Y), alpha: a)
        case .done:
            Labels.get("run finished", Fonts.monoLarge, Palette.teal, glow: true).draw(at: CGPoint(x: x, y: line1Y - 4), alpha: a)
            Labels.get("\(viewsToday) views today", Fonts.small, Palette.dim, glow: false).draw(at: CGPoint(x: x, y: line2Y - 6), alpha: a)
        case .hover:
            Labels.get("dwell", Fonts.monoLarge, Palette.text, glow: true).draw(at: CGPoint(x: x, y: line1Y - 4), alpha: a)
            let s = statusText.isEmpty ? "\(viewsToday) views today" : "\(viewsToday) views today · \(statusText)"
            Labels.get(s, Fonts.small, Palette.dim, glow: false).draw(at: CGPoint(x: x, y: line2Y - 6), alpha: a)
        case .rest, .peek:
            break
        }
    }
}

enum Fonts {
    static let mono = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
    static let monoLarge = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
    static let small = NSFont.systemFont(ofSize: 10, weight: .regular)
    static let tag = NSFont.systemFont(ofSize: 7.5, weight: .bold)
}

/// A line of text rendered once into a bitmap. Drawing text through CoreText on every
/// frame (60 a second) crashed the app inside CoreText; a cached image is drawn instead.
struct Label {
    let image: NSImage
    let width: CGFloat
    static let pad: CGFloat = 6

    func draw(at p: CGPoint, alpha: CGFloat) {
        let r = NSRect(x: p.x - Label.pad, y: p.y - Label.pad, width: image.size.width, height: image.size.height)
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: max(0, min(1, alpha)),
                   respectFlipped: true, hints: nil)
    }
}

enum Labels {
    private static var cache: [String: Label] = [:]

    static func get(_ text: String, _ font: NSFont, _ color: NSColor, glow: Bool) -> Label {
        let key = "\(text)|\(font.fontName)|\(font.pointSize)|\(color.description)|\(glow)"
        if let hit = cache[key] { return hit }
        if cache.count > 64 { cache.removeAll() }

        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if glow {
            let sh = NSShadow()
            sh.shadowColor = color.withAlphaComponent(0.5)
            sh.shadowBlurRadius = 5
            sh.shadowOffset = .zero
            attrs[.shadow] = sh
        }
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let pad = Label.pad
        // Rasterise once at 2x into a bitmap, so CoreText never runs again for this line.
        let pts = NSSize(width: ceil(size.width) + pad * 2, height: ceil(size.height) + pad * 2)
        let img = NSImage(size: pts)
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pts.width * 2), pixelsHigh: Int(pts.height * 2),
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = pts
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            str.draw(at: CGPoint(x: pad, y: pad))
            NSGraphicsContext.restoreGraphicsState()
            img.addRepresentation(rep)
        }
        let label = Label(image: img, width: ceil(size.width))
        cache[key] = label
        return label
    }
}

extension Sprites {
    static var colorStalk: NSColor { Palette.colors["s"]! }
}
