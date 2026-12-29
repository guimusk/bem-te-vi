import Foundation

/// How the bird moves with each sound. The song has a performance of its own; the others are short gestures.
public enum Act: CaseIterable, Sendable {
    case song, started, passed, failed, pull, merge

    /// How long the movement takes, until the bird is looking at you again.
    public var length: Double {
        switch self {
        case .song: Performance.length
        case .started: 1.2
        case .failed, .pull: 2.4
        case .passed: 1.9
        case .merge: 1.1
        }
    }

    /// Silence at the start of the sound file, while the bird turns its face.
    var lead: Double { self == .song ? Performance.sing : self == .pull ? 0.14 : 0 }

    /// The moment that tells the most, for people who use Reduce Motion.
    public var still: Pose {
        switch self {
        case .song: .still
        case .started: pose(at: 0.26)
        case .passed: pose(at: 0.46)
        case .failed: pose(at: 0.6)
        case .pull: pose(at: 0.42)
        case .merge: pose(at: 0.74)
        }
    }

    /// The times are the ones of the notes in `tools/sounds.py`.
    public func pose(at t: Double) -> Pose {
        guard t > 0, t < length else { return .rest }
        switch self {
        case .song: return Performance.pose(at: t)
        case .started:
            // It lands: the weight goes to one foot, then to the other, and it settles with a blink.
            let (one, two) = (bell(t, 0, 0.2), bell(t, 0.095, 0.45))
            return Pose(nod: 0.7 * one + 0.9 * two, roll: 4 * two - 5 * one, blink: bell(t, 0.55, 0.72))
        case .passed:
            let (one, two) = (bell(t, 0, 0.14), bell(t, 0.14, 0.27))
            // Half sideways: facing you, the raised crest wouldn't fit the icon.
            return Pose(
                turn: 0.75 * (spring(t, 2.6, 0.7) - spring(t - 0.85, 2.2, 0.75)),
                open: 0.6 * one + 0.7 * two + bell(t, 0.27, 0.66),
                nod: 0.5 * one + 0.7 * two + bell(t, 0.27, 0.8),
                crest: clamp(spring(t - 0.26, 3, 0.5) - spring(t - 0.75, 2.4, 0.8), 0, 1))
        case .failed:
            // The twig snaps and it loses its footing, eyes half shut while the note falls.
            return Pose(
                roll: -17 * (spring(t - 0.03, 2.2, 0.35) - spring(t - 1.1, 1.8, 0.7)),
                blink: max(bell(t, 0, 0.16), 0.5 * bell(t, 0.3, 1.2)))
        case .pull:
            // Sideways, one knock for each of the sound's.
            let s = t - lead
            let knocks = 17 * (bell(s, 0, 0.09) + bell(s, 0.11, 0.2) + bell(s, 0.23, 0.33))
            return Pose(
                turn: spring(t, 3, 0.7) - spring(s - 0.95, 2, 0.7),
                roll: knocks + 9 * (bell(s, 0.44, 0.52) + bell(s, 0.52, 0.61)))
        case .merge:
            // It leans to one bird, then to the other, and sings where both notes meet.
            return Pose(
                open: 0.5 * bell(t, 0, 0.3) + 0.9 * bell(t, 0.56, 0.92), nod: 1.3 * bell(t, 0.56, 1.05),
                roll: 13 * (bell(t, 0, 0.36) - bell(t, 0.24, 0.62)))
        }
    }

    private func spring(_ t: Double, _ frequency: Double, _ damping: Double) -> Double {
        Performance.spring(t, frequency, damping)
    }
    private func bell(_ t: Double, _ from: Double, _ to: Double) -> Double { Performance.bell(t, from, to) }
}
