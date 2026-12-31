import Foundation

/// Follows who weighs on the Mac, while someone is looking. With the panel closed only macOS's own notices of heat and
/// memory are heard.
@MainActor @Observable
public final class LoadMonitor {
    /// With the panel open.
    static let interval = 3.0
    /// While there is something to put back, with nobody looking.
    static let quietInterval = 30.0

    public private(set) var isOn: Bool
    /// Nil until two looks are done.
    public private(set) var board: MacBoard?
    public private(set) var heat = Heat.normal
    public private(set) var memory = MemoryRoom.plenty
    /// macOS didn't let this one be slowed down.
    public private(set) var refused: String?

    /// What the person has in hands. The app knows, macOS's process list doesn't.
    @ObservationIgnored public var hands: @MainActor () -> Hands = { Hands() }
    @ObservationIgnored private let reader = LoadReader()
    @ObservationIgnored private let slower: Slower?
    @ObservationIgnored private let save: ([String]) -> Void
    @ObservationIgnored private var list: SlowList {
        didSet { if list != oldValue { save(list.saved) } }
    }
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isQuick = false
    @ObservationIgnored private var viewers = 0
    /// Grows with each click: a look that started before it doesn't know about it.
    @ObservationIgnored private var clicks = 0
    @ObservationIgnored private var pressure: DispatchSourceMemoryPressure?
    @ObservationIgnored private var heatWatch: NSObjectProtocol?

    /// `slowed` is what was saved the last time.
    public convenience init(isOn: Bool, slowed: [String], save: @escaping ([String]) -> Void) {
        self.init(isOn: isOn, slowed: slowed, slower: .mac, save: save)
    }

    init(isOn: Bool, slowed: [String], slower: Slower, save: @escaping ([String]) -> Void) {
        self.isOn = isOn
        self.slower = slower
        self.save = save
        list = SlowList(saved: slowed)
    }

    /// For the demo and the pictures.
    public init(showing board: MacBoard?, isOn: Bool, heat: Heat = .normal, memory: MemoryRoom = .plenty) {
        (self.isOn, self.board, self.heat, self.memory) = (isOn, board, heat, memory)
        slower = nil
        save = { _ in }
        list = SlowList()
    }

    // MARK: - When to look

    public func start() {
        // The app closed without putting these back.
        restoreAll()
        listen()
        follow()
    }

    public func set(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        if slower == nil { return }
        if !on {
            restoreAll()
            board = nil
            Task { [reader] in await reader.forget() }
        }
        listen()
        follow()
    }

    /// Something that shows the board came to the screen, or left it.
    public func look(_ isLooking: Bool) {
        viewers = max(0, viewers + (isLooking ? 1 : -1))
        follow()
    }

    public func refresh() {
        guard loop != nil else { return }
        loop?.cancel()
        loop = nil
        follow()
    }

    private var hasSlowed: Bool { !list.ids.isEmpty }

    private func follow() {
        guard slower != nil else { return }
        let isQuick = viewers > 0
        guard isOn, isQuick || hasSlowed else {
            loop?.cancel()
            loop = nil
            return
        }
        if loop != nil, isQuick == self.isQuick { return }
        self.isQuick = isQuick
        loop?.cancel()
        loop = Task { [weak self, reader] in
            await reader.restart()
            var wait = 0.8
            while !Task.isCancelled {
                guard let self else { return }
                await self.read()
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait / 10))
                wait = isQuick ? Self.interval : Self.quietInterval
                // The last thing to follow may have just ended.
                if !isQuick, !self.hasSlowed {
                    self.loop = nil
                    return
                }
            }
        }
    }

    private func read() async {
        let clicks = clicks
        let (board, processes) = await reader.board(hands: hands(), slowed: list.ids)
        guard !Task.isCancelled, isOn, clicks == self.clicks else { return }
        if let board, board != self.board { self.board = board }
        if !list.ids.isEmpty { keepSlow(processes, board) }
    }

    /// What a slowed task started since the last look is part of it. What ended leaves the list.
    private func keepSlow(_ processes: [MacProcess], _ board: MacBoard?) {
        var ids = list.family(in: processes)
        let slow = Set(processes.filter(\.isSlowed).map(\.id))
        for task in board?.tasks ?? [] where task.processes.contains(where: ids.contains) {
            for id in task.processes where !slow.contains(id) && slower?.set(id, true) == true { ids.insert(id) }
        }
        list = SlowList(ids)
    }

    private func listen() {
        guard isOn else {
            pressure?.cancel()
            pressure = nil
            heatWatch.map(NotificationCenter.default.removeObserver)
            heatWatch = nil
            (heat, memory) = (.normal, .plenty)
            return
        }
        guard pressure == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.feel() } }
        source.activate()
        pressure = source
        heatWatch = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.feel() } }
        feel()
    }

    private func feel() {
        let (heat, memory) = (Heat(ProcessInfo.processInfo.thermalState), LoadReader.memory)
        if heat != self.heat { self.heat = heat }
        if memory != self.memory { self.memory = memory }
    }

    // MARK: - What the person asks

    public func slow(_ task: MacTask) {
        guard task.kept == nil, !task.isSlowed else { return }
        clicks += 1
        refused = nil
        guard let slower else { return change(task, isSlowed: true) }
        let done = task.processes.filter { slower.set($0, true) }
        // They may all have ended a moment ago, too.
        guard !done.isEmpty else {
            refused = task.id
            return refresh()
        }
        list.ids.formUnion(done)
        change(task, isSlowed: true)
        refresh()
    }

    public func restore(_ task: MacTask) {
        clicks += 1
        if let slower {
            let mine = SlowList(list.ids.intersection(task.processes))
            slower.restore(mine)
            list.ids.subtract(mine.ids)
        }
        change(task, isSlowed: false)
        refresh()
    }

    /// Before the app closes, or stops looking. Nothing stays slow without someone to put it back.
    public func restoreAll() {
        guard let slower, !list.ids.isEmpty else { return }
        clicks += 1
        slower.restore(list)
        list = SlowList()
    }

    /// Shows at once what the next look will find.
    private func change(_ task: MacTask, isSlowed: Bool) {
        guard let board else { return }
        self.board = MacBoard(
            load: board.load, tasks: board.tasks.map { $0.id == task.id ? $0.with(isSlowed: isSlowed) : $0 },
            others: board.others, othersCount: board.othersCount, system: board.system)
    }
}

extension MacTask {
    func with(isSlowed: Bool) -> MacTask {
        MacTask(
            id: id, kind: kind, name: name, detail: detail, load: load, memory: memory, processes: processes,
            isSlowed: isSlowed, kept: kept)
    }
}
