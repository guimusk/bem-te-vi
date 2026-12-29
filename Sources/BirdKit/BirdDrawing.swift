import CoreGraphics

/// Draws the bird in a context whose Y axis points down, inside a square of side `side` at the origin.
public enum BirdDrawing {
    private static func rgb(_ hex: Int) -> CGColor {
        CGColor(
            srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
            alpha: 1)
    }
    private static let black = rgb(0x16181A), white = rgb(0xFFFFFF), yellow = rgb(0xF7C325), mouth = rgb(0xE4573D),
        flash = rgb(0xFF8A1C)

    /// The color icon, on a yellow background.
    public static func icon(_ pose: Pose, in context: CGContext, side: Double, corner: Double = 0.23) {
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: side / 100, y: side / 100)
        context.addPath(
            CGPath(
                roundedRect: CGRect(x: 0, y: 0, width: 100, height: 100), cornerWidth: corner * 100,
                cornerHeight: corner * 100, transform: nil))
        context.clip()
        fill(context, yellow) { $0.addRect(CGRect(x: 0, y: 0, width: 100, height: 100)) }
        let s = Shapes(pose)
        place(s, context)
        fill(context, white) {
            $0.addEllipse(
                in: CGRect(x: -Shapes.radius, y: -Shapes.radius, width: 2 * Shapes.radius, height: 2 * Shapes.radius))
        }
        fill(context, black) {
            $0.addLines(between: s.crown)
            $0.closeSubpath()
        }
        // After the crown, so no light line is left between the two.
        for feather in s.feathers { solid(context, feather, black) }
        for feather in s.flash {
            fill(context, flash) {
                $0.addLines(between: feather)
                $0.closeSubpath()
            }
        }
        fill(context, black) {
            $0.addLines(between: s.mask)
            $0.closeSubpath()
        }
        if !s.mouth.isEmpty { solid(context, s.mouth, mouth) }
        solid(context, s.lowerBeak, black)
        solid(context, s.upperBeak, black)
        fill(context, white) { path in for eye in s.eyes { path.addEllipse(in: rect(eye)) } }
    }

    /// The single-color version, for the menu bar. macOS paints it light or dark.
    public static func glyph(_ pose: Pose, in context: CGContext, side: Double, color: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: side / 82, y: side / 82)
        context.translateBy(x: -9, y: -6)
        let s = Shapes(pose)
        place(s, context)
        if !s.chin.isEmpty {
            context.setStrokeColor(color)
            context.setLineWidth(s.chinWidth)
            context.addLines(between: s.chin)
            context.strokePath()
        }
        for feather in s.feathers { solid(context, feather, color) }
        fill(context, color) {
            $0.addLines(between: s.crown)
            $0.closeSubpath()
        }
        // The eyes are holes in the mask.
        fill(context, color) { path in
            path.addLines(between: s.mask)
            path.closeSubpath()
            for eye in s.eyes { path.addEllipse(in: rect(eye)) }
        }
        solid(context, s.lowerBeak, color)
        solid(context, s.upperBeak, color)
    }

    private static func place(_ s: Shapes, _ context: CGContext) {
        context.translateBy(x: s.center.x, y: s.center.y)
        context.rotate(by: radians(s.roll))
        context.scaleBy(x: s.scale, y: s.scale)
    }

    private static func rect(_ e: Shapes.Eye) -> CGRect {
        CGRect(x: e.x - e.rx, y: e.y - e.ry, width: 2 * e.rx, height: 2 * e.ry)
    }

    private static func fill(_ context: CGContext, _ color: CGColor, _ draw: (CGMutablePath) -> Void) {
        let path = CGMutablePath()
        draw(path)
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath(using: .evenOdd)
    }

    /// A solid shape with slightly rounded corners.
    private static func solid(_ context: CGContext, _ points: [CGPoint], _ color: CGColor) {
        context.addLines(between: points)
        context.closePath()
        context.setFillColor(color)
        context.setStrokeColor(color)
        context.setLineWidth(1.6)
        context.setLineJoin(.round)
        context.drawPath(using: .fillStroke)
    }
}
