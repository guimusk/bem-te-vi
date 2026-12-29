import AppKit

/// Draws the menu bar icon in a context with the Y axis pointing down.
/// Measured on a grid 26 units high, the same for the four styles.
public enum BarDrawing {
    public struct Palette: Sendable {
        public var ink: CGColor, good: CGColor, bad: CGColor
        public init(ink: CGColor, good: CGColor, bad: CGColor) {
            self.ink = ink
            self.good = good
            self.bad = bad
        }

        /// A single color: macOS paints it light or dark to match the menu bar.
        public static let template = Palette(ink: .black, good: .black, bad: .black)
        /// A green and a red that read well on light and on dark.
        public static func colors(dark: Bool) -> Palette {
            func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor {
                CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
            }
            return dark
                ? Palette(ink: .white, good: rgb(62, 212, 107), bad: rgb(255, 98, 89))
                : Palette(ink: .black, good: rgb(26, 127, 55), bad: rgb(207, 34, 46))
        }
        func color(_ mark: BarMark?) -> CGColor { mark == .passed ? good : mark == .failed ? bad : ink }
    }

    static let grid = 26.0
    private static let middle = 13.0, slot = 12.0, textSize = 15.4

    // MARK: - Size

    public static func size(_ frame: BarFrame, height: Double) -> CGSize {
        CGSize(width: (width(frame) * height / grid).rounded(.up), height: height)
    }

    /// The width changes at once, not on every frame: each change makes macOS lay out the whole menu bar again.
    static func width(_ frame: BarFrame) -> Double {
        iconWidth(frame) + (title(frame).isEmpty ? 0 : 3 + textWidth(title(frame), textSize))
    }

    private static func iconWidth(_ frame: BarFrame) -> Double {
        guard frame.shown > 0 else { return grid }
        switch frame.style {
        case .ring: return grid
        case .glance: return frame.mark == nil ? grid : grid + 14
        case .side: return grid + 25
        case .eggs: return grid + slot * Double(max(1, frame.runs.count))
        }
    }

    private static func title(_ frame: BarFrame) -> String {
        guard frame.shown > 0 else { return frame.title }
        switch frame.style {
        case .glance where frame.title.isEmpty && frame.mark == nil && frame.count > 0: return "\(frame.count)"
        case .ring where frame.title.isEmpty && frame.extra > 0 && frame.count > 0: return "\(frame.count)"
        case .eggs where frame.extra > 0: return "+\(frame.extra)"
        default: return frame.title
        }
    }

    // MARK: - Drawing

    /// `pose` replaces the face's position during the song.
    public static func draw(
        _ frame: BarFrame, in context: CGContext, height: Double, palette: Palette, pose: Pose? = nil
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: height / grid, y: height / grid)
        context.setAlpha(frame.alpha)
        // A single layer: holes and transparency apply to the icon, not to whatever is behind it.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        let inside = frame.style == .ring ? frame.shown : 0
        let side = mix(22, 17.4, inside)
        var face = frame.pose
        if let pose {
            face = pose
            // Picks up from where the face was, without a jump.
            face.turn = max(pose.turn, frame.pose.turn)
            face.roll += frame.pose.roll
        }
        context.saveGState()
        context.translateBy(x: middle - side / 2, y: middle - side / 2)
        BirdDrawing.glyph(face, in: context, side: side, color: palette.ink)
        context.restoreGState()

        if frame.shown > 0 {
            context.saveGState()
            context.setAlpha(frame.shown)
            switch frame.style {
            case .ring:
                ring(frame, x: middle, radius: 11.2, width: 2.1, context, palette)
                if let mark = frame.mark { badge(mark, scale: frame.pop * frame.shown, context, palette) }
            case .glance:
                if let mark = frame.mark {
                    scaled(context, x: grid + 6, y: middle, by: frame.pop) {
                        symbol(mark, x: grid + 6, y: middle, size: 4.6, width: 2.3, context, palette.color(mark))
                    }
                }
            case .side:
                let x = grid + 12.5
                ring(frame, x: x, radius: 10, width: 2.2, context, palette)
                if let mark = frame.mark {
                    scaled(context, x: x, y: middle, by: frame.pop) {
                        symbol(mark, x: x, y: middle, size: 3.9, width: 2.1, context, palette.color(mark))
                    }
                } else {
                    let number = frame.count > 9 ? "9+" : "\(frame.count)"
                    let size = frame.count > 9 ? 9.0 : 12.0
                    text(number, x: x - textWidth(number, size) / 2, size: size, context, palette.ink)
                }
            case .eggs: eggs(frame, context, palette)
            }
            context.restoreGState()
        }
        let words = title(frame)
        if !words.isEmpty {
            context.setAlpha(frame.style == .glance ? frame.lit : 1)
            text(words, x: iconWidth(frame) + 3, size: textSize, context, palette.ink)
        }
    }

    // MARK: - Ring

    /// One stretch per run. The solid part is the steps that are done; the current step breathes.
    private static func ring(
        _ frame: BarFrame, x: Double, radius: Double, width: Double, _ context: CGContext, _ palette: Palette
    ) {
        context.setLineWidth(width)
        context.setLineCap(.round)
        func arc(_ from: Double, _ to: Double, _ alpha: Double, _ color: CGColor) {
            guard to > from else { return }
            context.setStrokeColor(color.copy(alpha: alpha) ?? color)
            // With the Y axis pointing down, growing angles go clockwise. Zero is the top.
            if to - from > 2 * .pi - 0.001 {
                context.strokeEllipse(
                    in: CGRect(x: x - radius, y: middle - radius, width: 2 * radius, height: 2 * radius))
            } else {
                context.addArc(
                    center: CGPoint(x: x, y: middle), radius: radius, startAngle: from - .pi / 2,
                    endAngle: to - .pi / 2, clockwise: false)
                context.strokePath()
            }
        }
        guard !frame.runs.isEmpty else {
            guard let mark = frame.mark else { return }
            if mark == .unknown {
                // Dashed: there is no progress to show here.
                for i in 0..<8 { arc(Double(i) * .pi / 4 + 0.12, Double(i + 1) * .pi / 4 - 0.3, 1, palette.ink) }
            } else {
                arc(0, 2 * .pi, 1, palette.color(mark))
            }
            return
        }
        let total = max(0.001, frame.runs.reduce(0) { $0 + $1.presence })
        let largest = frame.runs.map { $0.presence / total }.max() ?? 1
        // The gap between stretches grows along with the second one, without a jump.
        let gap = (width / radius + 0.22) * min(1, 2 * (1 - largest))
        var start = 0.0
        for run in frame.runs {
            let share = run.presence / total * 2 * .pi
            let length = max(0, share - gap)
            let from = start + gap / 2
            start += share
            guard run.mark == nil else {
                arc(from, from + length, 1, palette.color(run.mark))
                continue
            }
            arc(from, from + length, run.running ? 0.26 : mix(0.2, 0.42, (frame.pulse - 0.45) / 0.4), palette.ink)
            // Even with the current step, a gap stays open: closed means it is over.
            let now = min(0.94, run.done + run.step)
            if run.step > 0 { arc(from + length * run.done, from + length * now, frame.pulse, palette.ink) }
            if run.done > 0.004 { arc(from, from + length * run.done, 1, palette.ink) }
        }
    }

    /// The result in the corner of the ring: a solid button with the sign cut out.
    private static func badge(_ mark: BarMark, scale: Double, _ context: CGContext, _ palette: Palette) {
        let x = 19.9
        let y = 19.9
        scaled(context, x: x, y: y, by: scale) {
            hole(context) { disc(x, y, 6.7, context, .black) }
            disc(x, y, 5.2, context, palette.color(mark))
            hole(context) { symbol(mark, x: x, y: y, size: 2.5, width: 1.7, context, .black) }
        }
    }

    // MARK: - Eggs

    private static func eggs(_ frame: BarFrame, _ context: CGContext, _ palette: Palette) {
        guard !frame.runs.isEmpty else {
            if let mark = frame.mark {
                egg(
                    .init(presence: 1, done: 1, step: 0, running: false, mark: mark), x: grid + slot / 2, frame,
                    context, palette)
            }
            return
        }
        for (i, run) in frame.runs.enumerated() {
            egg(run, x: grid + slot * (Double(i) + 0.5), frame, context, palette)
        }
    }

    private static func egg(_ run: BarFrame.Run, x: Double, _ frame: BarFrame, _ context: CGContext, _ palette: Palette)
    {
        let y = 13.2
        let top = y - 6.6
        let bottom = y + 6.6
        let half = 4.7
        let belly = y + 1.4
        let shell = CGMutablePath()
        shell.move(to: CGPoint(x: x, y: top))
        shell.addCurve(
            to: CGPoint(x: x + half, y: belly), control1: CGPoint(x: x + 2.8, y: top),
            control2: CGPoint(x: x + half, y: y - 2))
        shell.addCurve(
            to: CGPoint(x: x, y: bottom), control1: CGPoint(x: x + half, y: y + 4.6),
            control2: CGPoint(x: x + 2.6, y: bottom))
        shell.addCurve(
            to: CGPoint(x: x - half, y: belly), control1: CGPoint(x: x - 2.6, y: bottom),
            control2: CGPoint(x: x - half, y: y + 4.6))
        shell.addCurve(
            to: CGPoint(x: x, y: top), control1: CGPoint(x: x - half, y: y - 2), control2: CGPoint(x: x - 2.8, y: top))
        shell.closeSubpath()
        let color = palette.color(run.mark)
        let full = run.mark == .passed || run.mark == .failed
        context.saveGState()
        defer { context.restoreGState() }
        // It rocks on its base, like a real egg.
        context.translateBy(x: x, y: bottom)
        context.rotate(by: radians(run.tilt))
        context.scaleBy(x: run.presence, y: run.presence)
        context.translateBy(x: -x, y: -bottom)

        context.saveGState()
        context.addPath(shell)
        context.clip()
        context.setFillColor(color)
        if full {
            context.fill(CGRect(x: x - 6, y: top - 1, width: 12, height: 16))
        } else if run.mark == nil, run.running || run.done > 0 {
            // Always a little in sight: it has started, even with no step done.
            let level = mix(bottom - 3, top + 1.6, run.done)
            context.fill(CGRect(x: x - 6, y: level, width: 12, height: bottom - level + 1))
        }
        context.restoreGState()

        context.setStrokeColor(color)
        context.setLineWidth(1.5)
        context.setLineCap(.round)
        // Dotted while it waits in the queue.
        if run.mark == nil, !run.running {
            context.setLineDash(phase: 0, lengths: [1.8, 2.7])
        }
        context.addPath(shell)
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])

        guard let mark = run.mark else { return }
        if mark == .failed {
            hole(context) {
                context.setLineWidth(1.7)
                context.setLineJoin(.miter)
                context.addLines(between: [
                    CGPoint(x: x - 6, y: y - 0.6), CGPoint(x: x - 2.6, y: y + 1.6), CGPoint(x: x - 0.6, y: y - 1.8),
                    CGPoint(x: x + 1.6, y: y + 1.6), CGPoint(x: x + 3.4, y: y - 1), CGPoint(x: x + 6, y: y + 0.6),
                ])
                context.strokePath()
            }
        } else if mark == .passed {
            hole(context) { symbol(mark, x: x, y: y + 0.8, size: 2.5, width: 1.7, context, .black) }
        } else {
            symbol(mark, x: x, y: y + (mark == .unknown ? 0.3 : 0.8), size: 2.1, width: 1.5, context, color)
        }
    }

    // MARK: - Parts

    private static func symbol(
        _ mark: BarMark, x: Double, y: Double, size s: Double, width: Double, _ context: CGContext, _ color: CGColor
    ) {
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        func line(_ points: (Double, Double)...) {
            context.addLines(between: points.map { CGPoint(x: x + $0.0 * s, y: y + $0.1 * s) })
            context.strokePath()
        }
        switch mark {
        case .passed: line((-1, 0.08), (-0.3, 0.78), (1, -0.76))
        case .failed:
            line((-0.8, -0.8), (0.8, 0.8))
            line((0.8, -0.8), (-0.8, 0.8))
        case .cancelled: line((-0.8, 0.8), (0.8, -0.8))
        case .ended: line((-0.9, 0), (0.9, 0))
        case .unknown:
            context.move(to: CGPoint(x: x - 0.68 * s, y: y - 0.62 * s))
            context.addCurve(
                to: CGPoint(x: x + 0.68 * s, y: y - 0.55 * s), control1: CGPoint(x: x - 0.6 * s, y: y - 1.5 * s),
                control2: CGPoint(x: x + 0.68 * s, y: y - 1.45 * s))
            context.addCurve(
                to: CGPoint(x: x, y: y + 0.35 * s), control1: CGPoint(x: x + 0.68 * s, y: y - 0.05 * s),
                control2: CGPoint(x: x, y: y - 0.1 * s))
            context.strokePath()
            disc(x, y + 1.15 * s, width * 0.58, context, color)
        }
    }

    private static func disc(_ x: Double, _ y: Double, _ r: Double, _ context: CGContext, _ color: CGColor) {
        context.setFillColor(color)
        context.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private static func hole(_ context: CGContext, _ draw: () -> Void) {
        context.saveGState()
        context.setAlpha(1)
        context.setBlendMode(.clear)
        draw()
        context.restoreGState()
    }

    private static func scaled(_ context: CGContext, x: Double, y: Double, by k: Double, _ draw: () -> Void) {
        guard k > 0.01 else { return }
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: k, y: k)
        context.translateBy(x: -x, y: -y)
        draw()
        context.restoreGState()
    }

    // MARK: - Text

    private static func font(_ size: Double) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .semibold) }

    private static func textWidth(_ text: String, _ size: Double) -> Double {
        ceil(NSAttributedString(string: text, attributes: [.font: font(size)]).size().width)
    }

    private static func text(_ words: String, x: Double, size: Double, _ context: CGContext, _ color: CGColor) {
        let font = font(size)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: words,
                attributes: [
                    .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
                ]))
        context.saveGState()
        // Centers by the height of the digits, and undoes the flipped axis so the letters are not upside down.
        context.translateBy(x: x, y: middle + font.capHeight / 2)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
