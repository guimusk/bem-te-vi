import AVFoundation
import CoreGraphics
import Foundation
import Testing

@testable import BirdKit

/// Frames from the animation's original model. If someone changes the face by accident, this test catches it.
struct Frame: Decodable {
    let t: Double, pose: [Double], place: [Double], eyes: [[Double]], beak: [[Double]], mask: [[Double]]
}

func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }
func same(_ points: [CGPoint], _ expected: [[Double]]) -> Bool {
    points.count == expected.count && zip(points, expected).allSatisfy { near($0.x, $1[0]) && near($0.y, $1[1]) }
}

@Suite struct BirdTests {
    @Test func matchesTheOriginalFrames() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/frames", withExtension: "json"))
        let frames = try JSONDecoder().decode([Frame].self, from: Data(contentsOf: url))
        #expect(frames.count == 9)
        for frame in frames {
            let p = Performance.pose(at: frame.t)
            let s = Shapes(p)
            #expect(
                zip([p.turn, p.open, p.nod, p.crest, p.roll, p.blink], frame.pose).allSatisfy(near),
                "pose at \(frame.t)")
            #expect(
                zip([s.center.x, s.center.y, s.scale, s.roll], frame.place).allSatisfy(near), "place at \(frame.t)")
            #expect(same(s.eyes.map { CGPoint(x: $0.x, y: $0.y) }, frame.eyes), "eyes at \(frame.t)")
            #expect(same(s.upperBeak, frame.beak), "beak at \(frame.t)")
            #expect(same(Array(s.mask.prefix(37)), frame.mask), "mask at \(frame.t)")
        }
    }

    @Test func startsAndEndsLookingAtYou() {
        #expect(Performance.pose(at: 0) == .rest)
        #expect(Performance.pose(at: Performance.length) == .rest)
        // No jolt: near the end it is already practically still.
        let last = Performance.pose(at: Performance.length - 0.01)
        #expect(abs(last.turn) < 0.01 && abs(last.roll) < 0.2 && last.blink == 0 && last.crest < 0.01)
    }

    @Test func neverJumpsBetweenFrames() {
        var before = Performance.pose(at: 0)
        for i in 1...162 {
            let now = Performance.pose(at: Double(i) / 60)
            #expect(abs(now.turn - before.turn) < 0.2 && abs(now.roll - before.roll) < 4, "frame \(i)")
            before = now
        }
    }

    @Test func beakOpensOnEveryNoteAndClosesAfter() {
        for note in Performance.notes {
            #expect(Performance.pose(at: Performance.sing + note.start + note.length / 2).open > 0.6)
        }
        #expect(Performance.pose(at: Performance.sing - 0.05).open == 0)
        #expect(Performance.pose(at: Performance.sing + 1).open == 0)
    }

    @Test func staysInsideTheIcon() {
        for i in 0...162 {
            let s = Shapes(Performance.pose(at: Double(i) / 60))
            let a = radians(s.roll)
            for p in s.upperBeak + s.lowerBeak + s.crown + s.feathers.flatMap({ $0 }) {
                let x = s.center.x + s.scale * (p.x * cos(a) - p.y * sin(a))
                let y = s.center.y + s.scale * (p.x * sin(a) + p.y * cos(a))
                #expect((2...98).contains(x) && (2...98).contains(y), "frame \(i): \(x), \(y)")
            }
        }
    }

    @Test func survivesExtremePoses() {
        for turn in stride(from: -0.3, through: 1.3, by: 0.1) {
            for crest in [0, 0.05, 1.25] {
                let s = Shapes(Pose(turn: turn, open: 1, nod: 1, crest: crest, roll: 20, blink: 1))
                let all =
                    s.crown + s.mask + s.upperBeak + s.lowerBeak + s.mouth + s.chin
                    + (s.feathers + s.flash).flatMap { $0 }
                #expect(all.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            }
        }
    }

    /// The sound file and the beak must keep the same time: sound on each note, silence before the bird turns.
    @Test func soundAndBeakKeepTheSameTime() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let file = try AVAudioFile(forReading: root.appending(path: "Resources/bem-te-vi.caf"))
        let rate = file.processingFormat.sampleRate
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(
            start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength))
        func loudness(_ from: Double, _ to: Double) -> Float {
            let part = samples[Int(from * rate)..<min(samples.count, Int(to * rate))]
            return (part.reduce(0) { $0 + $1 * $1 } / Float(part.count)).squareRoot()
        }
        #expect(loudness(0, Performance.sing) < 0.001)
        for note in Performance.notes {
            let start = Performance.sing + note.start
            #expect(loudness(start, start + note.length) > 0.03, "note at \(note.start)")
        }
        #expect(Double(samples.count) / rate < Performance.length)
        #expect(samples.allSatisfy { abs($0) < 0.5 }, "as loud as a notification, not a siren")
        #expect(abs(samples.last ?? 1) < 0.001, "ends without a click")
    }
}
