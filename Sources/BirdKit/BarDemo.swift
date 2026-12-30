import Foundation

/// A made-up lap that shows each style in the settings: one starts, moves on, a second one joins and both pass.
public enum BarDemo {
    public static let length = 11.0

    static func scene(at t: Double) -> BarScene {
        let steps = 6
        func item(_ id: String, start: Double, pace: Double) -> BarItem? {
            let done = Int((t - start) / pace)
            guard t >= start, t < start + pace * Double(steps) + 2.2 else { return nil }
            return BarItem(id: id, done: min(done, steps), total: steps, outcome: done >= steps ? .passed : nil)
        }
        return BarScene(items: [item("a", start: 0.8, pace: 1.05), item("b", start: 3, pace: 0.8)].compactMap { $0 })
    }

    /// The moments when the lap changes. Found once: the samples ask for thirty frames a second each.
    static let changes: [(time: Double, scene: BarScene)] = {
        var found = [(time: 0.0, scene: scene(at: 0))]
        for i in 1...Int(length / 0.05) {
            let now = Double(i) * 0.05
            let next = scene(at: now)
            if next != found.last?.scene { found.append((now, next)) }
        }
        return found
    }()

    /// Replays the lap from the start, so any instant can be asked for, in any order.
    public static func frame(_ style: BarStyle, at time: Double, calm: Bool = false) -> BarFrame {
        // Standing still, the picture that best explains the style is the one from halfway through.
        let t = calm ? 5.2 : max(0, time).truncatingRemainder(dividingBy: length)
        var animator = BarAnimator(style: style)
        for change in changes.prefix(while: { $0.time <= t }) {
            animator.show(change.scene, style: style, now: change.time)
        }
        animator.calm = calm
        return animator.frame(at: t)
    }

    /// The room the sample takes at its widest, so nothing moves out of place.
    public static func widest(_ style: BarStyle, height: Double) -> Double {
        stride(from: 0, to: length, by: 0.5).map { time -> Double in
            BarDrawing.size(frame(style, at: time), height: height).width
        }.max()
            ?? height
    }
}
