import CoreGraphics
import Foundation

/// The face's outlines for a pose. The head is a striped ball, so it can be seen from any angle.
/// Measured on the icon's 100 by 100 grid, with the head's center at (0, 0) and the Y axis pointing down.
struct Shapes {
    static let radius = 37.0
    /// The height of each stripe around the head: at the front, and at 45, 90, 135 and 180 degrees.
    private static let crownLine = [-17, -19.3, -13.5, -10, -9]
    private static let maskTop = [-5, -7.6, -1, 1, 1]
    private static let maskBottom = [9, 14.5, 12, 11, 11]

    struct Eye { var x: Double, y: Double, rx: Double, ry: Double }

    let crown: [CGPoint], mask: [CGPoint], upperBeak: [CGPoint], lowerBeak: [CGPoint], mouth: [CGPoint]
    let feathers: [[CGPoint]], flash: [[CGPoint]]
    let eyes: [Eye]
    /// The stroke that closes the chin in the single-color version, only sideways.
    let chin: [CGPoint], chinWidth: Double
    let center: CGPoint, scale: Double, roll: Double

    init(_ pose: Pose) {
        let r = Self.radius
        let yaw = radians(79 * pose.turn)
        let side = clamp(pose.turn)
        let count = 36

        func line(_ values: [Double]) -> [CGPoint] {
            (0...count).map { i in
                let angle = -Double.pi / 2 + .pi * Double(i) / Double(count)
                let y = Self.height(values, longitude: (angle - yaw) * 180 / .pi)
                return CGPoint(x: (r * r - y * y).squareRoot() * sin(angle), y: y)
            }
        }
        /// Points on the head's edge between two others, the short way around.
        func edge(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
            // Spelled out as Double: with CGFloat in the mix, Xcode 16 can't choose between two `cos`.
            let start = atan2(Double(a.y), Double(a.x))
            var end = atan2(Double(b.y), Double(b.x))
            if end - start > .pi { end -= 2 * .pi }
            if start - end > .pi { end += 2 * .pi }
            return (1...23).map {
                let k = start + (end - start) * Double($0) / 24
                return CGPoint(x: r * cos(k), y: r * sin(k))
            }
        }
        let c = line(Self.crownLine)
        let top = line(Self.maskTop)
        let bottom = line(Self.maskBottom)
        let over = CGPoint(x: 0, y: -r)
        crown = c + edge(c[count], over) + [over] + edge(over, c[0])
        mask = top + edge(top[count], bottom[count]) + bottom.reversed() + edge(bottom[0], top[0])

        // The beak is a cone on the front of the head. Facing you it points down; sideways, where the bird sings.
        func at(_ depth: Double, _ y: Double, _ z: Double = 0) -> CGPoint {
            CGPoint(x: depth * sin(yaw) + z * cos(yaw), y: y)
        }
        func tip(_ angle: Double, _ length: Double) -> CGPoint {
            at(29 + length * cos(radians(angle)), 5 + length * sin(radians(angle)))
        }
        let down = mix(50, 4, side) - 9 * pose.nod
        let length = mix(34, 31, side)
        let left = at(30, 7, -14)
        let right = at(30, 7, 14)
        let up = tip(down - 13 * pose.open, length)
        let low = tip(down + 29 * pose.open, length - 3)
        upperBeak = Self.hull([at(33, mix(-1, -5.5, side)), left, right, up])
        lowerBeak = Self.hull([left, right, at(31, 15), low])
        func inside(_ p: CGPoint) -> CGPoint {
            CGPoint(x: mix((left.x + right.x) / 2, p.x, 0.62), y: mix(7, p.y, 0.62))
        }
        mouth = pose.open > 0.05 ? Self.hull([left, right, inside(up), inside(low)]) : []

        eyes = [-32.7, 32.7].compactMap { longitude in
            let angle = radians(longitude) + yaw
            let wide = 4.5 * clamp(1.55 * cos(angle))
            guard wide > 0.4 else { return nil }
            return Eye(x: (r * r - 4).squareRoot() * sin(angle), y: 2, rx: wide, ry: 4.5 * max(0.12, 1 - pose.blink))
        }

        // Feathers that only rise on the "vi". The real great kiskadee also hides a bright color there.
        func feather(_ x0: Double, _ x1: Double, _ tx: Double, _ ty: Double) -> [CGPoint] {
            let a = CGPoint(x: x0, y: -(r * r - x0 * x0).squareRoot() + 5)
            let b = CGPoint(x: x1, y: -(r * r - x1 * x1).squareRoot() + 5)
            let h = min(1.15, pose.crest)
            let m = (x0 + x1) / 2
            let z = CGPoint(x: m + (tx - m) * h, y: -r + 6 + (ty + r - 6) * h)
            let c1 = CGPoint(x: a.x + (z.x - a.x) * 0.25, y: a.y + (z.y - a.y) * 0.75)
            let c2 = CGPoint(x: b.x + (z.x - b.x) * 0.15, y: b.y + (z.y - b.y) * 0.8)
            func bend(_ p: CGPoint, _ c: CGPoint, _ q: CGPoint, _ t: Double) -> CGPoint {
                let u = 1 - t
                return CGPoint(
                    x: u * u * p.x + 2 * t * u * c.x + t * t * q.x, y: u * u * p.y + 2 * t * u * c.y + t * t * q.y)
            }
            return (0...8).map { bend(a, c1, z, Double($0) / 8) } + (1...8).map { bend(z, c2, b, Double($0) / 8) }
        }
        let raised = pose.crest > 0.04
        feathers = raised ? [feather(-22, -8, -33, -42), feather(-14, 3, -23, -51), feather(-5, 12, -9, -54)] : []
        flash = raised ? [feather(-12, -5, -19, -44), feather(-3, 5, -8, -46)] : []

        let width = 6.5 * clamp((pose.turn - 0.45) / 0.4)
        chinWidth = width
        chin =
            width > 0.3
            ? (0...32).map {
                let k = radians(mix(17, 163, Double($0) / 32))
                return CGPoint(x: (r - width / 2) * cos(k), y: (r - width / 2) * sin(k))
            } : []

        scale = mix(1, 0.8, pose.turn)
        center = CGPoint(x: mix(50, 40, pose.turn), y: mix(48, 55, pose.turn) - 2.2 * pose.nod)
        roll = pose.roll
    }

    /// A smooth curve through a stripe's five measures. The peak on the forehead is the deliberate corner at 0 degrees.
    private static func height(_ v: [Double], longitude: Double) -> Double {
        var turn = (longitude + 180).truncatingRemainder(dividingBy: 360)
        if turn < 0 { turn += 360 }
        let p = min(abs(turn - 180) / 45, 3.9999)
        let i = Int(p)
        let t = p - Double(i)
        func slope(_ j: Int) -> Double { j == 0 ? v[1] - v[0] : j == 4 ? 0 : (v[j + 1] - v[j - 1]) / 2 }
        let t2 = t * t
        let t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * v[i] + (t3 - 2 * t2 + t) * slope(i) + (3 * t2 - 2 * t3) * v[i + 1] + (t3 - t2)
            * slope(i + 1)
    }

    /// The smallest outline around the points.
    private static func hull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var out: [CGPoint] = []
            for p in points {
                while out.count > 1 {
                    let o = out[out.count - 2]
                    let a = out[out.count - 1]
                    guard (a.x - o.x) * (p.y - o.y) - (a.y - o.y) * (p.x - o.x) <= 0 else { break }
                    out.removeLast()
                }
                out.append(p)
            }
            return Array(out.dropLast())
        }
        return half(sorted) + half(sorted.reversed())
    }
}
