import CoreGraphics
import Foundation
import Testing

@testable import BirdKit

private func run(_ id: String, _ done: Int = 0, of total: Int = 10, running: Bool = true, _ outcome: BarMark? = nil)
    -> BarItem
{
    BarItem(id: id, done: done, total: total, running: running, outcome: outcome)
}

/// Draws at 4x and returns the opacity of every pixel.
private func ink(_ frame: BarFrame) -> [UInt8] {
    let size = BarDrawing.size(frame, height: 88)
    let width = Int(size.width)
    var pixels = [UInt8](repeating: 0, count: width * 88 * 4)
    pixels.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: width, height: 88, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: 88)
        context.scaleBy(x: 1, y: -1)
        BarDrawing.draw(frame, in: context, height: 88, palette: .template)
    }
    return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
}

private func settled(_ scene: BarScene, _ style: BarStyle) -> BarFrame {
    var bar = BarAnimator(style: style)
    bar.show(scene, style: style, now: 0)
    bar.calm = true
    return bar.frame(at: 0)
}

private func isAtRest(_ frame: BarFrame) -> Bool {
    let turned = min(abs(frame.pose.turn), abs(frame.pose.turn - 0.28))
    return turned < 0.006 && frame.pose.blink < 0.02 && frame.pulse < 0.47
        && frame.runs.allSatisfy { abs($0.tilt) < 0.2 }
}

@Suite struct BarTests {
    @Test func savedChoiceSurvivesAndUnknownOnesFallBack() {
        for style in BarStyle.allCases { #expect(BarStyle(saved: style.rawValue) == style) }
        #expect(BarStyle(saved: nil) == .standard)
        #expect(BarStyle(saved: "orbit") == .standard)
        #expect(Set(BarStyle.allCases.map(\.name)).count == 5)
    }

    /// Without any color, every situation must have a drawing of its own.
    @Test(arguments: BarStyle.allCases) func everySituationLooksDifferentWithoutColor(style: BarStyle) {
        let scenes: [(String, BarScene)] = [
            ("idle", .init()), ("queued", .init(items: [run("a", running: false)])),
            ("early", .init(items: [run("a", 1)])),
            ("late", .init(items: [run("a", 10)])), ("two", .init(items: [run("a", 5), run("b", 5)])),
            ("passed", .init(items: [run("a", 10, .passed)])), ("failed", .init(mark: .failed)),
            ("cancelled", .init(items: [run("a", 3, .cancelled)])), ("ended", .init(items: [run("a", 3, .ended)])),
            ("unknown", .init(mark: .unknown)), ("waking", .init(waking: true)),
        ]
        let drawings = scenes.map { ink(settled($0.1, style)) }
        for i in scenes.indices {
            #expect(drawings[i].contains { $0 > 100 }, "\(scenes[i].0) is empty")
            for j in scenes.indices.dropFirst(i + 1) {
                // For "glance" the number is enough: it doesn't show progress, on purpose.
                if style == .glance, scenes[i].0 == "early", scenes[j].0 == "late" {
                    continue
                }
                let different =
                    drawings[i].count != drawings[j].count
                    || zip(drawings[i], drawings[j]).count { abs(Int($0) - Int($1)) > 60 } > 40
                #expect(different, "\(scenes[i].0) and \(scenes[j].0)")
            }
        }
    }

    @Test(arguments: BarStyle.allCases) func nothingIsCutAtTheEdges(style: BarStyle) {
        for scene in [
            BarScene(items: [run("a", 5), run("b", 5)]), .init(mark: .failed),
            .init(items: (0..<9).map { run("\($0)", 5) }),
            .init(items: [run("a", 5)], title: "Checagem de t…"),
        ] {
            let frame = settled(scene, style)
            let pixels = ink(frame)
            let width = pixels.count / 88
            #expect((0..<width).allSatisfy { pixels[$0] < 40 && pixels[87 * width + $0] < 40 }, "top or bottom")
            #expect((0..<88).allSatisfy { pixels[$0 * width] < 40 && pixels[$0 * width + width - 1] < 40 }, "sides")
        }
    }

    @Test func progressNeverGoesBackAndIsNeverFullWhileRunning() {
        var bar = BarAnimator(style: .ring)
        var before = 0.0
        for (i, step) in [(1, 4), (3, 4), (3, 12), (4, 12), (12, 12)].enumerated() {
            bar.show(.init(items: [run("a", step.0, of: step.1)]), style: .ring, now: Double(i))
            for k in 0..<30 {
                let done = bar.frame(at: Double(i) + Double(k) / 30).runs[0].done
                #expect(done >= before && done < 0.9)
                before = done
            }
        }
        bar.show(.init(items: [run("a", 12, of: 12, .passed)]), style: .ring, now: 9)
        #expect(bar.frame(at: 10).runs[0].done == 1)
    }

    /// Nothing may jump from one frame to the next: not on the way in, not on a change, not on the way out.
    @Test(arguments: BarStyle.allCases) func neverJumpsBetweenFrames(style: BarStyle) {
        let story: [(Double, BarScene)] = [
            (0, .init()), (1, .init(items: [run("a", 2)])), (2, .init(items: [run("a", 2), run("b", 1)])),
            (2.1, .init(items: [run("a", 5), run("b", 1)])), (4, .init(items: [run("a", 5, .failed), run("b", 1)])),
            (5, .init(items: [run("b", 7)])), (6, .init(items: [run("b", 7, .failed)])), (8, .init(mark: .failed)),
            (9, .init()), (12, .init()),
        ]
        var bar = BarAnimator(style: style)
        var next = 0
        var before: BarFrame?
        for i in 0...(12 * 60) {
            let now = Double(i) / 60
            while next < story.count, story[next].0 <= now {
                bar.show(story[next].1, style: style, now: now)
                next += 1
            }
            let frame = bar.frame(at: now)
            if let before {
                #expect(
                    abs(frame.shown - before.shown) < 0.1 && abs(frame.pose.roll - before.pose.roll) < 1.2, "\(now)")
                #expect(
                    abs(frame.pose.turn - before.pose.turn) < 0.08 && abs(frame.pose.nod - before.pose.nod) < 0.2,
                    "\(now)")
                for (a, b) in zip(before.runs, frame.runs) where before.runs.count == frame.runs.count {
                    #expect(
                        abs(a.presence - b.presence) < 0.1 && abs(a.done - b.done) < 0.1 && abs(a.tilt - b.tilt) < 4,
                        "\(now)")
                }
            }
            before = frame
        }
        #expect(before == BarFrame(style: style), "ends at rest")
    }

    @Test(arguments: BarStyle.allCases) func sleepsWhenThereIsNothingToMove(style: BarStyle) {
        var bar = BarAnimator(style: style)
        #expect(bar.nextFrame(after: 0) == nil)
        bar.show(.init(items: [run("a", 2)]), style: style, now: 0)
        #expect(bar.nextFrame(after: 0) == 1.0 / 24)
        // While running, the average cost stays well below a film's: few frames per second.
        var now = 2.0
        var frames = 0
        while now < 62, let wait = bar.nextFrame(after: now) {
            now += wait
            frames += 1
        }
        #expect(now >= 62 && frames < 60 * 6, "\(frames) frames in a minute")
        // Whenever it goes to sleep, the picture left on screen is the one at rest.
        now = 2
        while now < 62, let wait = bar.nextFrame(after: now) {
            if wait > 0.15 { #expect(isAtRest(bar.frame(at: now)), "asleep in the middle of a gesture at \(now)") }
            now += wait
        }
        bar.calm = true
        #expect(bar.nextFrame(after: 3) == nil)
        bar.calm = false
        bar.show(.init(mark: .failed), style: style, now: 70)
        #expect(bar.nextFrame(after: 72) == nil)
    }

    @Test func calmShowsTheEndOfEveryMovement() {
        for style in BarStyle.allCases {
            let frame = settled(.init(items: [run("a", 5), run("b", 2, .failed)]), style)
            #expect(
                frame.shown == 1 && abs(frame.pop - 1) < 0.001
                    && frame.runs.allSatisfy { $0.presence == 1 && $0.tilt == 0 })
        }
    }

    @Test func manyAtOnceAreSummedUpWithANumber() {
        let many = BarScene(items: (0..<7).map { run("\($0)", $0) })
        #expect(settled(many, .ring).runs.count == 1 && settled(many, .ring).count == 7)
        #expect(settled(many, .eggs).runs.count == 3 && settled(many, .eggs).extra == 4)
        // One run needs no number beside it.
        #expect(BarDrawing.width(settled(.init(items: [run("a")]), .ring)) == BarDrawing.grid)
        #expect(BarDrawing.width(settled(many, .rail)) > BarDrawing.width(settled(.init(items: [run("a")]), .rail)))
        #expect(BarDrawing.width(settled(many, .ring)) > BarDrawing.width(settled(.init(items: [run("a")]), .ring)))
    }

    @Test func theRailHasColorFromTheStartAndOnlyWhileThereIsARun() {
        #expect(settled(.init(items: [run("a", 3)]), .rail).colored)
        #expect(settled(.init(items: [run("a", running: false)]), .rail).colored)
        #expect(!settled(.init(items: [run("a", 3)]), .ring).colored)
        // The mark that stays is a single color, for macOS to paint.
        #expect(!settled(.init(mark: .failed), .rail).colored)
        #expect(settled(.init(items: (0..<7).map { run("\($0)", $0) }), .rail).runs.count == 1)
    }

    @Test func aFailureIsNotHiddenByASuccess() {
        let scene = BarScene(items: [run("a", 10, .failed), run("b", 10, .passed), run("c", 3)])
        #expect(settled(scene, .side).mark == .failed)
        #expect(settled(scene, .side).colored)
        #expect(!settled(.init(mark: .failed), .side).colored)
    }

    /// The newest run is the last in line, and it is the one most likely to fail within seconds.
    @Test func aFailureAlwaysGetsAnEgg() {
        for outcome in [BarMark.passed, nil] {
            let others = ["a", "b", "c"].map { run($0, 5, outcome) }
            let frame = settled(.init(items: others + [run("d", 1, .failed)]), .eggs)
            #expect(frame.runs.count == 3 && frame.runs.last?.mark == .failed && frame.extra == 1)
        }
    }

    @Test(arguments: BarStyle.allCases) func anOldResultDoesNotFlashWhenANewRunStarts(style: BarStyle) {
        var bar = BarAnimator(style: style)
        bar.show(.init(items: [run("a", 10, .failed)]), style: style, now: 0)
        bar.show(.init(), style: style, now: 6)
        bar.show(.init(items: [run("b", 1)]), style: style, now: 300)
        for t in stride(from: 300.0, to: 301, by: 0.02) { #expect(bar.frame(at: t).mark == nil) }
    }

    @Test func progressSurvivesAChangeOfStyleAndALostConnection() {
        var bar = BarAnimator(style: .ring)
        // 3 of 4 steps, then a new job takes it to 3 of 12: the monitor remembers it had reached 0.75.
        let scene = BarScene(items: [BarItem(id: "a", done: 3, total: 12, reached: 0.75)])
        bar.show(scene, style: .ring, now: 0)
        bar.show(scene, style: .side, now: 1)
        #expect(bar.frame(at: 2).runs[0].done == 0.75)
        bar.show(.init(mark: .unknown), style: .side, now: 3)
        bar.show(scene, style: .side, now: 4)
        #expect(bar.frame(at: 5).runs[0].done == 0.75)
    }

    /// Between two jobs every known step is done, but the run isn't over.
    @Test func theCurrentStepNeverClosesTheRing() {
        #expect(run("a", 5, of: 5).step == 0)
        #expect(run("a", 4, of: 5).step > 0)
    }

    @Test func theFaceTurnsBackSmoothlyWhenARunEndsMidGlance() {
        var bar = BarAnimator(style: .glance)
        bar.show(.init(items: [run("a", 2)]), style: .glance, now: 0)
        var before = bar.frame(at: 3).pose.turn
        #expect(before > 0.2)
        bar.show(.init(items: [run("a", 10, .passed)]), style: .glance, now: 3)
        for i in 1...60 {
            let turn = bar.frame(at: 3 + Double(i) / 60).pose.turn
            #expect(abs(turn - before) < 0.08)
            before = turn
        }
        #expect(before == 0)
    }

    @Test func changingStyleKeepsTheSituation() {
        var bar = BarAnimator(style: .ring)
        let scene = BarScene(items: [run("a", 5), run("b", 2)])
        for (i, style) in (BarStyle.allCases + BarStyle.allCases.reversed()).enumerated() {
            bar.show(scene, style: style, now: Double(i) * 0.05)
            let frame = bar.frame(at: Double(i) * 0.05 + 1)
            #expect(frame.style == style && frame.runs.count == 2 && frame.shown == 1)
        }
    }

    @Test(arguments: BarStyle.allCases) func theSampleIsAlwaysReady(style: BarStyle) {
        for t in stride(from: -1.0, to: 25, by: 0.37) {
            #expect(ink(BarDemo.frame(style, at: t)).contains { $0 > 100 })
        }
        #expect(BarDemo.widest(style, height: 26) >= 26)
        #expect(BarDemo.frame(style, at: 3, calm: true) == BarDemo.frame(style, at: 9, calm: true))
    }
}
