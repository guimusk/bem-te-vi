import Foundation

/// Everything the drawing needs for one frame.
public struct BarFrame: Sendable, Equatable {
    struct Run: Sendable, Equatable {
        /// The room it takes: 0 while entering or leaving, 1 when fully in.
        var presence: Double
        var done: Double, step: Double, running: Bool, mark: BarMark?
        /// The egg's wobble, in degrees.
        var tilt = 0.0
        /// How many steps are known, to split the rail.
        var steps = 0
    }
    var style: BarStyle
    var pose = Pose.rest
    var runs: [Run] = []
    /// 0 with nothing to say, 1 with the ring, the number or the eggs in sight.
    var shown = 0.0
    var mark: BarMark?
    /// How the mark springs in.
    var pop = 1.0
    /// Opacity of the current step, which breathes.
    var pulse = 0.45
    /// How far the light that crosses the rail is, from 0 to 1. At both ends it is out of sight.
    var light = 0.0
    /// How many are running, and how many did not fit in the drawing.
    var count = 0, extra = 0
    var title = ""
    var alpha = 1.0
    /// Strength of the number in "glance": dimmed while everything waits in the queue.
    var lit = 1.0
    /// True for a few seconds after an end, while the result is shown in color. The rail has color from the start.
    public internal(set) var colored = false
}

/// Takes the icon from one situation to the next without jumps, and says when the next frame is needed.
/// It has no clock of its own: it is told the time, so the menu bar, the settings samples and the tests share this code.
public struct BarAnimator: Sendable {
    /// A value that glides to another and can change its mind on the way.
    struct Glide: Sendable {
        var from: Double, to: Double, start = -Double.infinity, length: Double

        init(_ value: Double, length: Double = 0.35) {
            from = value
            to = value
            self.length = length
        }
        func value(_ now: Double) -> Double {
            guard now < start + length else { return to }
            let k = clamp((now - start) / length)
            return mix(from, to, k * k * (3 - 2 * k))
        }
        func moving(_ now: Double) -> Bool { from != to && now < start + length }
        mutating func go(to target: Double, _ now: Double) {
            guard target != to else { return }
            from = value(now)
            to = target
            start = now
        }
    }

    struct Track: Sendable {
        var item: BarItem
        var presence = Glide(0), done: Glide
        /// The last time the progress moved or the result arrived.
        var bumped: Double
        init(_ item: BarItem, _ now: Double) {
            self.item = item
            done = Glide(item.fraction)
            bumped = now
            presence.go(to: 1, now)
        }
    }

    public private(set) var style: BarStyle
    /// No movement: for Reduce Motion, Low Power Mode and a sleeping display.
    public var calm = false
    private var scene = BarScene()
    private var tracks: [Track] = []
    private var shown = Glide(0), roll = Glide(0), alpha = Glide(1)
    private var mark: BarMark?, markSince = -Double.infinity, markShown = Glide(0, length: 0.2)
    /// Start of the cycle of glances and wobbles.
    private var busySince = 0.0
    private var extra = 0, count = 0
    private var lit = Glide(1)
    /// Takes the face back to the front when the last run ends in the middle of a glance.
    private var turnBack = Glide(0)

    public init(style: BarStyle = .standard) { self.style = style }

    // MARK: - What changed

    public mutating func show(_ next: BarScene, style wanted: BarStyle, now: Double) {
        if wanted != style {
            let calm = calm
            self = BarAnimator(style: wanted)
            self.calm = calm
        }
        let wasBusy = scene.items.contains { $0.outcome == nil }
        let turned = wasBusy && !calm ? glance(beat(now)) : 0
        scene = next
        if wasBusy, !busy {
            turnBack = Glide(turned)
            turnBack.go(to: 0, now)
        }
        if !wasBusy, next.items.contains(where: { $0.outcome == nil }) { busySince = now }

        let visible = fit(next.items)
        tracks.removeAll { $0.presence.to == 0 && !$0.presence.moving(now) }
        // With no runs left, the lasting mark takes their place at once: same drawing, just without the color.
        if visible.isEmpty, next.mark != nil { tracks = [] }
        for item in visible {
            guard let i = tracks.firstIndex(where: { $0.item.id == item.id }) else {
                tracks.append(Track(item, now))
                continue
            }
            // GitHub finds new steps along the way. The ring waits for them, but never goes back.
            let target = max(tracks[i].done.to, item.fraction)
            if target > tracks[i].done.to || item.outcome != tracks[i].item.outcome { tracks[i].bumped = now }
            tracks[i].done.go(to: target, now)
            tracks[i].presence.go(to: 1, now)
            tracks[i].item = item
        }
        let ids = visible.map(\.id)
        for i in tracks.indices where !ids.contains(tracks[i].item.id) { tracks[i].presence.go(to: 0, now) }
        // Keeps the order of the list; whoever is leaving stays where it was.
        let order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let live = tracks.filter { order[$0.item.id] != nil }.sorted { order[$0.item.id]! < order[$1.item.id]! }
        var queue = live[...]
        tracks = tracks.map { order[$0.item.id] == nil ? $0 : queue.removeFirst() }

        // Coming back from rest: whatever it showed before is long gone.
        if shown.to == 0, !shown.moving(now) {
            mark = nil
            markShown = Glide(0, length: 0.2)
        }
        let ended = next.items.filter { $0.outcome != nil }
        // Among several that ended, a failure must not hide behind a success.
        let latest = ended.contains { $0.outcome == .failed } ? .failed : ended.last?.outcome
        let nextMark = latest ?? (next.items.isEmpty ? next.mark : nil)
        if let nextMark, nextMark != mark || shown.to == 0 || markShown.to == 0 { markSince = now }
        let visibleNow = !next.items.isEmpty || nextMark != nil
        // On the way out, the mark and the number stay in the drawing until they are completely gone.
        if visibleNow {
            mark = nextMark ?? mark
            markShown.go(to: nextMark == nil ? 0 : 1, now)
            count = next.items.count { $0.outcome == nil }
        }
        shown.go(to: visibleNow ? 1 : 0, now)
        roll.go(to: nextMark == .failed ? -11 : 0, now)
        lit.go(to: busy && !next.items.contains { $0.outcome == nil && $0.running } ? 0.5 : 1, now)
        alpha.go(to: next.waking ? 0.45 : 1, now)
    }

    private mutating func fit(_ items: [BarItem]) -> [BarItem] {
        extra = max(0, items.count - style.limit)
        guard extra > 0 else { return items }
        if style == .eggs {
            // Whoever failed gets an egg first, then whoever ended. What stays out is only a number.
            func rank(_ item: BarItem) -> Int { item.outcome == .failed ? 0 : item.outcome != nil ? 1 : 2 }
            let chosen = Set(items.sorted { rank($0) < rank($1) }.prefix(style.limit).map(\.id))
            return items.filter { chosen.contains($0.id) }
        }
        // Many at once: a single ring with the average, and the number says how many.
        let live = items.filter { $0.outcome == nil }
        guard !live.isEmpty else { return Array(items.suffix(style.limit)) }
        let mean = live.reduce(0) { $0 + $1.fraction } / Double(live.count)
        return [BarItem(id: "all", done: Int(mean * 100), total: 100, running: live.contains(where: \.running))]
    }

    // MARK: - The current frame

    /// While something runs, each style makes a short gesture from time to time and rests in between. A frame costs
    /// little to draw but a lot to show: macOS takes a new picture of the button for every display.
    private struct Rhythm {
        /// Length of the cycle, and the stretches of it with movement.
        var every: Double, moves: [ClosedRange<Double>]
    }

    private var rhythm: Rhythm {
        switch style {
        // The current step breathes, and the bird blinks right after.
        case .ring: Rhythm(every: 8, moves: [1.5...3])
        case .side: Rhythm(every: 8, moves: [1.5...2.7])
        // A light crosses the bar, and the bird blinks when it is over.
        case .rail: Rhythm(every: 8, moves: [1.5...3.1])
        // Turns to the number, blinks, and turns back to you.
        case .glance: Rhythm(every: 10, moves: [1.5...2.2, 2.4...2.65, 3.4...4.1])
        // One egg after the other.
        case .eggs: Rhythm(every: 9, moves: [1.5...(2.25 + 0.35 * Double(max(0, tracks.count - 1)))])
        }
    }

    private var busy: Bool { scene.items.contains { $0.outcome == nil } }
    private func beat(_ now: Double) -> Double {
        max(0, now - busySince).truncatingRemainder(dividingBy: rhythm.every)
    }

    public func frame(at now: Double) -> BarFrame {
        // At rest it shows the end of every movement, without the way there.
        let t = calm ? now + 60 : now
        let alive = busy && !calm
        let beat = beat(now)
        var frame = BarFrame(style: style)
        frame.shown = shown.value(t)
        frame.alpha = alpha.value(t)
        frame.count = count
        frame.extra = extra
        frame.title = scene.title
        frame.lit = lit.value(t)
        frame.mark = markShown.to > 0 || markShown.value(t) > 0 ? mark : nil
        frame.pop = max(0, Performance.spring(t - markSince, 2.6, 0.6)) * markShown.value(t)
        frame.colored = scene.items.contains { $0.outcome == .passed || $0.outcome == .failed }
        if style == .rail, !scene.items.isEmpty { frame.colored = true }
        if alive, style == .rail, beat > 1.5, beat < 2.8 { frame.light = (beat - 1.5) / 1.3 }
        if alive, style != .glance, style != .eggs { frame.pulse += 0.4 * Performance.bell(beat, 1.5, 2.7) }
        frame.runs = tracks.enumerated().compactMap { i, track in
            let presence = track.presence.value(t)
            guard presence > 0 || track.presence.to > 0 else { return nil }
            var tilt = 0.0
            if style == .eggs, track.item.outcome == nil, !calm {
                let bump = now - track.bumped
                let turn = beat - 1.5 - 0.35 * Double(i)
                tilt = Self.wobble(bump, 10) + (alive ? Self.wobble(turn, 6) : 0)
            }
            return .init(
                presence: presence, done: track.done.value(t), step: track.item.step, running: track.item.running,
                mark: track.item.outcome, tilt: tilt, steps: track.item.total)
        }
        frame.pose.roll = roll.value(t)
        if frame.shown == 0 {
            frame.mark = nil
            frame.pop = 1
            frame.count = 0
            frame.extra = 0
            frame.lit = 1
        }
        if frame.mark == .passed {
            frame.pose.nod =
                Performance.bell(t - markSince, 0.1, 0.5) + 0.7 * Performance.bell(t - markSince, 0.5, 0.85)
        }
        if style == .glance {
            frame.pose.turn = alive ? glance(beat) : turnBack.value(t)
            if alive { frame.pose.blink = Performance.bell(beat, 2.4, 2.65) }
        }
        if alive, style == .rail { frame.pose.blink = Performance.bell(beat, 2.8, 3.05) }
        if alive, style == .ring { frame.pose.blink = Performance.bell(beat, 2.75, 3) }
        return frame
    }

    /// Turns to the number and back. Any more than this and, at menu bar size, the beak gets lost in the light stripe.
    private func glance(_ beat: Double) -> Double {
        guard style == .glance else { return 0 }
        return 0.28 * (Performance.spring(beat - 1.5, 1.8, 0.75) - Performance.spring(beat - 3.4, 1.7, 0.75))
    }

    private static func wobble(_ t: Double, _ degrees: Double) -> Double {
        t > 0 && t < 0.75 ? degrees * sin(t / 0.75 * 4 * .pi) * (1 - t / 0.75) : 0
    }

    /// Seconds to wait until the next frame, or nil if nothing is going to move.
    public func nextFrame(after now: Double) -> Double? {
        guard !calm else { return nil }
        let smooth = 1.0 / 24
        let settling =
            shown.moving(now) || markShown.moving(now) || roll.moving(now) || turnBack.moving(now) || lit.moving(now)
            || alpha.moving(now) || now - markSince < 0.9
            || tracks.contains {
                $0.presence.moving(now) || $0.done.moving(now) || (style == .eggs && now - $0.bumped < 0.75)
            }
        if settling { return smooth }
        guard busy else { return nil }
        let beat = beat(now)
        let rhythm = rhythm
        guard let next = rhythm.moves.first(where: { beat <= $0.upperBound }) else {
            return max(smooth, rhythm.every - beat + rhythm.moves[0].lowerBound)
        }
        // The last frame of a gesture falls just after its end, already at rest.
        return next.contains(beat) ? smooth : max(smooth, next.lowerBound - beat)
    }
}
