import Foundation

/// The face's position at a given moment. At rest it looks at you.
public struct Pose: Sendable, Equatable {
    /// 0 facing you, 1 sideways. The spring overshoots a little.
    public var turn = 0.0
    /// Beak: 0 closed, 1 open.
    public var open = 0.0
    /// How far the head is thrown back on each note.
    public var nod = 0.0
    /// Raised crest.
    public var crest = 0.0
    /// Tilt, in degrees.
    public var roll = 0.0
    public var blink = 0.0

    public init(
        turn: Double = 0, open: Double = 0, nod: Double = 0, crest: Double = 0, roll: Double = 0, blink: Double = 0
    ) {
        self.turn = turn
        self.open = open
        self.nod = nod
        self.crest = crest
        self.roll = roll
        self.blink = blink
    }

    public static let rest = Pose()
    /// For people who use Reduce Motion: the bird appears sideways, singing, without moving.
    public static let still = Pose(turn: 1, open: 1, nod: 0.6, crest: 1)
}

/// The full performance: notices, turns sideways, sings "bem-te-vi" and looks back at you.
public enum Performance {
    public static let length = 2.7
    /// When the first note may start. The sound file begins with this same silence.
    public static let sing = 0.52
    /// Each note's start, as in `tools/song.py`, and its audible length, without the fading end.
    static let notes: [(start: Double, length: Double)] = [(0.02, 0.17), (0.25, 0.10), (0.40, 0.42)]

    public static func pose(at t: Double) -> Pose {
        guard t > 0, t < length else { return .rest }
        let s = t - sing
        let back = sing + 1.12
        var open = 0.0
        for note in notes {
            let u = s - note.start
            guard u > -0.03, u < note.length + 0.09 else { continue }
            let o = clamp((u + 0.03) / 0.05) * clamp((note.length + 0.09 - u) / 0.12)
            open = max(open, o * o * (3 - 2 * o))
        }
        return Pose(
            turn: spring(t - 0.26, 2.3, 0.62) - spring(t - back, 2, 0.6),
            open: open * (s > 0.36 ? 1 : 0.72),
            nod: bell(s, 0, 0.22) * 0.5 + bell(s, 0.23, 0.40) * 0.35 + bell(s, 0.38, 0.95),
            crest: clamp(spring(s - 0.36, 3, 0.5) - spring(s - 0.86, 2.4, 0.8), 0, 1.25),
            roll: -13 * (spring(t, 2.4, 0.6) - spring(t - 0.30, 2.2, 0.7)) + 5 * bell(t, back, back + 0.55),
            blink: max(bell(t, 0.06, 0.22), bell(t, back - 0.02, back + 0.20), bell(t, back + 0.42, back + 0.56)))
    }

    /// Goes from 0 to 1 like a loose spring, overshooting a little before it stops.
    static func spring(_ t: Double, _ frequency: Double, _ damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * Double.pi * frequency
        let d = w * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w * t) * (cos(d * t) + damping * w / d * sin(d * t))
    }

    static func bell(_ t: Double, _ from: Double, _ to: Double) -> Double {
        guard t > from, t < to else { return 0 }
        let s = sin(.pi * (t - from) / (to - from))
        return s * s
    }
}

func clamp(_ v: Double, _ low: Double = 0, _ high: Double = 1) -> Double { min(high, max(low, v)) }
func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
