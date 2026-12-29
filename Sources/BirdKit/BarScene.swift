/// How something ended, or why nobody knows. Each has its own drawing, so as not to depend on color alone.
public enum BarMark: Sendable, Equatable { case passed, failed, cancelled, ended, unknown }

/// A run, the way the menu bar needs it.
public struct BarItem: Sendable, Equatable {
    public var id: String, done: Int, total: Int
    /// The furthest it has been, from 0 to 1. New steps found along the way don't take it back.
    public var reached: Double
    /// False while it waits in the queue.
    public var running: Bool
    /// Filled in for a few seconds after it ends.
    public var outcome: BarMark?

    public init(
        id: String, done: Int = 0, total: Int = 0, reached: Double = 0, running: Bool = true, outcome: BarMark? = nil
    ) {
        self.id = id
        self.done = done
        self.total = total
        self.reached = reached
        self.running = running
        self.outcome = outcome
    }

    /// Always below 1 while it runs: a full ring means it is over.
    var fraction: Double {
        if outcome != nil { return 1 }
        return clamp(max(reached, total > 0 ? Double(done) / Double(total) : 0), 0, 0.88)
    }
    /// Size of the current step. Zero while none is known.
    var step: Double { running && done < total && outcome == nil ? clamp(1 / Double(total), 0.06, 0.34) : 0 }
}

/// The situation the menu bar should show. How to get there is up to `BarAnimator`.
public struct BarScene: Sendable, Equatable {
    public var items: [BarItem]
    /// What stays when nothing is running: the last one failed, or nobody knows.
    public var mark: BarMark?
    /// Text beside the icon, such as the step's name.
    public var title: String
    /// Still reading for the first time.
    public var waking: Bool

    public init(items: [BarItem] = [], mark: BarMark? = nil, title: String = "", waking: Bool = false) {
        self.items = items
        self.mark = mark
        self.title = title
        self.waking = waking
    }
}
