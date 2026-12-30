import AppKit

/// Draws the menu bar icon in a context with the Y axis pointing down.
/// Measured on a grid 26 units high, the same for every style.
public enum BarDrawing {
    public struct Palette: Sendable {
        public var ink: CGColor, good: CGColor, bad: CGColor
        /// For the rail, the only one with color before the result: what is done, and the wait in the queue.
        public var run: CGColor, wait: CGColor
        public init(ink: CGColor, good: CGColor, bad: CGColor, run: CGColor, wait: CGColor) {
            self.ink = ink
            self.good = good
            self.bad = bad
            self.run = run
            self.wait = wait
        }

        /// A single color: macOS paints it light or dark to match the menu bar.
        public static let template = Palette(ink: .black, good: .black, bad: .black, run: .black, wait: .black)
        /// Colors that read well on light and on dark.
        public static func colors(dark: Bool) -> Palette {
            func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor {
                CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
            }
            return dark
                ? Palette(
                    ink: .white, good: rgb(62, 212, 107), bad: rgb(255, 98, 89), run: rgb(74, 163, 255),
                    wait: rgb(255, 176, 74))
                : Palette(
                    ink: .black, good: rgb(26, 127, 55), bad: rgb(207, 34, 46), run: rgb(0, 98, 209),
                    wait: rgb(168, 98, 0))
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
        case .rail: return grid + 52
        case .glance: return frame.mark == nil ? grid : grid + 14
        case .side: return grid + 25
        case .eggs: return grid + slot * Double(max(1, frame.runs.count))
        }
    }

    private static func title(_ frame: BarFrame) -> String {
        guard frame.shown > 0 else { return frame.title }
        switch frame.style {
        case .glance where frame.title.isEmpty && frame.mark == nil && frame.count > 0: return "\(frame.count)"
        case .ring where summedUp(frame), .rail where summedUp(frame): return "\(frame.count)"
        case .eggs where frame.extra > 0: return "+\(frame.extra)"
        default: return frame.title
        }
    }

    private static func summedUp(_ frame: BarFrame) -> Bool {
        frame.title.isEmpty && frame.extra > 0 && frame.count > 0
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
            case .rail: rail(frame, context, palette)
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

    /// The result, in the corner of the ring or at the end of the rail: a solid button with the sign cut out.
    private static func badge(
        _ mark: BarMark, x: Double = 19.9, y: Double = 19.9, scale: Double, _ context: CGContext, _ palette: Palette
    ) {
        scaled(context, x: x, y: y, by: scale) {
            hole(context) { disc(x, y, 6.7, context, .black) }
            disc(x, y, 5.2, context, palette.color(mark))
            hole(context) { symbol(mark, x: x, y: y, size: 2.5, width: 1.7, context, .black) }
        }
    }

    // MARK: - Rail

    private static let railStart = grid + 2, railLength = 46.0

    /// One bar per run, split by its steps. The joints close as the bar goes by, and the handle says where it is.
    private static func rail(_ frame: BarFrame, _ context: CGContext, _ palette: Palette) {
        let end = railStart + railLength
        if frame.runs.isEmpty, let mark = frame.mark {
            if mark == .unknown {
                // Dashed: there is no progress to show here.
                for i in 0..<5 { pill(railStart + Double(i) * 9, middle - 2, 5, 4, palette.ink, 1, context) }
            } else {
                pill(railStart, middle - 4, railLength, 8, palette.ink, 0.45, context)
            }
        }
        let crowd = frame.runs.reduce(0) { $0 + $1.presence }
        // Alone it is thick. Each one that arrives makes the others thinner, without a jump.
        let height = crowd <= 2 ? mix(8, 5.6, clamp(crowd - 1)) : mix(5.6, 4, clamp(crowd - 2))
        let gap = 3.0
        var y = middle - (crowd * (height + gap) - gap) / 2
        for run in frame.runs {
            context.saveGState()
            context.setAlpha(frame.shown * run.presence)
            bar(run, y: y, height: height, frame, context, palette)
            context.restoreGState()
            y += run.presence * (height + gap)
        }
        if let mark = frame.mark {
            badge(mark, x: end - 4, y: middle, scale: frame.pop * frame.shown, context, palette)
        }
    }

    private static func bar(
        _ run: BarFrame.Run, y: Double, height: Double, _ frame: BarFrame, _ context: CGContext, _ palette: Palette
    ) {
        guard run.mark == nil else {
            pill(railStart, y, railLength, height, palette.color(run.mark), 1, context)
            return
        }
        // Everything stays inside the round ends.
        context.saveGState()
        let whole = CGRect(x: railStart, y: y, width: railLength, height: height)
        context.addPath(CGPath(roundedRect: whole, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
        context.clip()
        func fill(_ from: Double, _ to: Double, _ color: CGColor, _ alpha: Double) {
            guard to > from else { return }
            context.setFillColor(color.copy(alpha: alpha) ?? color)
            let x = railStart + from * railLength
            context.fill(CGRect(x: x, y: y, width: (to - from) * railLength, height: height))
        }
        fill(0, 1, palette.ink, 0.3)
        let now = min(0.94, run.done + run.step)
        if run.running {
            fill(run.done, now, palette.run, frame.pulse)
            fill(0, run.done, palette.run, 1)
        } else {
            // In the queue only the tip of the bar has color, and it breathes.
            fill(0, 0.16, palette.wait, frame.pulse + 0.15)
        }
        if frame.light > 0 {
            let at = mix(-0.2, now + 0.05, frame.light)
            fill(max(0, at), min(now, at + 0.13), .white, 0.55)
        }
        // With too many steps the joints would only be noise.
        if (2...8).contains(run.steps) {
            hole(context) {
                for i in 1..<run.steps {
                    let joint = Double(i) / Double(run.steps)
                    let width = 1.7 * clamp((joint - run.done) / 0.05)
                    let x = railStart + joint * railLength - width / 2
                    context.fill(CGRect(x: x, y: y, width: width, height: height))
                }
            }
        }
        context.restoreGState()
        guard run.running else { return }
        let x = railStart + max(0.03, run.done) * railLength
        let reach = height > 7 ? 3.0 : 1.2
        hole(context) { pill(x - 3, y - reach, 6, height + 2 * reach, .black, 1, context) }
        pill(x - 1.5, y - reach, 3, height + 2 * reach, palette.ink, 1, context)
    }

    private static func pill(
        _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: CGColor, _ alpha: Double,
        _ context: CGContext
    ) {
        let round = min(width, height) / 2
        context.setFillColor(color.copy(alpha: alpha) ?? color)
        context.addPath(
            CGPath(
                roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: round, cornerHeight: round,
                transform: nil))
        context.fillPath()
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
        context.setFillColor(.black)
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
