import AVFoundation
import CoreGraphics
import Foundation
import Testing

@testable import BirdKit

@Suite struct ActTests {
    @Test(arguments: Act.allCases) func startsAndEndsLookingAtYou(_ act: Act) {
        #expect(act.pose(at: 0) == .rest && act.pose(at: act.length) == .rest)
        for t in [0.005, act.length - 0.01] {
            let p = act.pose(at: t)
            #expect(abs(p.turn) < 0.02 && abs(p.roll) < 0.4 && p.open < 0.05 && p.crest < 0.02, "\(p) at \(t)")
        }
        #expect(act.still != .rest)
    }

    @Test(arguments: Act.allCases) func neverJumpsBetweenFrames(_ act: Act) {
        var before = Pose.rest
        for i in 1...Int(act.length * 60) {
            let now = act.pose(at: Double(i) / 60)
            // A knock is the fastest thing it does.
            #expect(abs(now.turn - before.turn) < 0.2 && abs(now.roll - before.roll) < 10, "frame \(i)")
            before = now
        }
    }

    @Test(arguments: Act.allCases) func staysInsideTheIcon(_ act: Act) {
        for i in 0...Int(act.length * 60) {
            let s = Shapes(act.pose(at: Double(i) / 60))
            let a = radians(s.roll)
            for p in s.upperBeak + s.lowerBeak + s.crown + s.feathers.flatMap({ $0 }) {
                let x = s.center.x + s.scale * (p.x * cos(a) - p.y * sin(a))
                let y = s.center.y + s.scale * (p.x * sin(a) + p.y * cos(a))
                #expect((2...98).contains(x) && (2...98).contains(y), "frame \(i): \(x), \(y)")
            }
        }
    }

    /// Each file is there, starts when the bird does, is over before the bird rests and is no louder than allowed.
    @Test(arguments: [
        ("started", Act.started), ("passed", .passed), ("failed", .failed), ("pull", .pull), ("merge", .merge),
    ]) func soundAndGestureKeepTheSameTime(_ name: String, _ act: Act) throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let file = try AVAudioFile(forReading: root.appending(path: "Resources/\(name).caf"))
        let rate = file.processingFormat.sampleRate
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(
            start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength))
        let first = Double(try #require(samples.firstIndex { abs($0) > 0.01 })) / rate
        #expect(first >= act.lead && first < act.lead + 0.05, "starts at \(first)")
        #expect(Double(samples.count) / rate < act.length)
        #expect(samples.allSatisfy { abs($0) <= 0.6 })
        #expect(abs(samples.last ?? 1) < 0.001, "ends without a click")
    }
}
