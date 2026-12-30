import CoreServices
import Foundation

/// Keeps today's count while the person wants it. macOS tells which files changed, so with the agents quiet it
/// does nothing.
@MainActor @Observable
public final class UsageMonitor {
    /// macOS gathers the changes of this long before telling. An agent at work writes several times a second.
    static let gather = 10.0
    /// A new look at everything, in case a notice got lost or a folder has just appeared.
    static let interval: TimeInterval = 900

    public private(set) var tools: Set<AITool>
    /// Nil until the first count is done: zero would be a claim the app can't make yet.
    public private(set) var board: UsageBoard?
    private var counted: Date?
    /// The ones that never ran on this Mac.
    public private(set) var absent: Set<AITool> = []

    @ObservationIgnored private let folders: UsageFolders
    @ObservationIgnored private let reader: UsageReader
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// What changed while a read was going on. Nil inside means everything.
    @ObservationIgnored private var waiting: Set<String>? = []
    @ObservationIgnored private var hasWaiting = false

    public init(tools: Set<AITool>, folders: UsageFolders = .standard) {
        self.tools = tools
        self.folders = folders
        reader = UsageReader(folders: folders)
        lookForFolders()
    }

    /// For the demo and the pictures.
    public init(showing board: UsageBoard?, tools: Set<AITool>, absent: Set<AITool> = []) {
        self.tools = tools
        self.board = board
        counted = .now
        self.absent = absent
        folders = UsageFolders([:])
        reader = UsageReader(folders: folders)
    }

    public func set(_ new: Set<AITool>) {
        guard new != tools else { return }
        tools = new
        if folders.roots.isEmpty { return }
        start()
    }

    /// Nothing is opened, not even the folders, while everything is off.
    public func start() {
        stop()
        lookForFolders()
        guard !tools.isEmpty else {
            board = nil
            // Forgets what was read.
            Task { [reader] in _ = await reader.read([]) }
            return
        }
        let roots = tools.flatMap(folders.existing)
        if !roots.isEmpty {
            watcher = FolderWatcher(roots, gather: Self.gather) { [weak self] paths in
                Task { @MainActor in self?.read(paths) }
            }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.read(nil)
                let now = Date.now
                let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now
                let wait = min(Self.interval, max(1, midnight.timeIntervalSince(now) + 1))
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(5))
                self?.watchNewFolders(roots)
            }
        }
    }

    public func refresh() { if loop != nil { read(nil) } }

    public func stop() {
        loop?.cancel()
        work?.cancel()
        (loop, work, watcher) = (nil, nil, nil)
        (waiting, hasWaiting) = ([], false)
    }

    /// The count of the day it is now. Right after midnight, or when the Mac wakes up, there may be only yesterday's.
    public func today(at now: Date) -> UsageBoard? {
        guard let counted, Calendar.current.isDate(counted, inSameDayAs: now) else { return nil }
        return board
    }

    private func lookForFolders() {
        absent = Set(AITool.allCases.filter { folders.existing($0).isEmpty })
    }

    /// The agent may have been installed after the app was opened.
    private func watchNewFolders(_ known: [String]) {
        guard Set(tools.flatMap(folders.existing)) != Set(known) else { return }
        start()
    }

    /// One read at a time. What changes meanwhile is read next, all together.
    private func read(_ paths: [String]?) {
        guard work == nil else {
            hasWaiting = true
            if let paths { waiting?.formUnion(paths) } else { waiting = nil }
            return
        }
        let tools = tools
        work = Task { [weak self, reader] in
            let now = Date.now
            let board = await Self.count(reader, tools, paths, now)
            guard !Task.isCancelled, let self else { return }
            if board != self.board { self.board = board }
            if today(at: now) == nil { counted = now }
            work = nil
            if hasWaiting {
                let next = waiting.map(Array.init)
                (waiting, hasWaiting) = ([], false)
                read(next)
            }
        }
    }

    /// Away from the interface and behind whatever the person is doing.
    private nonisolated static func count(
        _ reader: UsageReader, _ tools: Set<AITool>, _ paths: [String]?, _ now: Date
    ) async -> UsageBoard {
        let task = Task.detached(priority: .utility) {
            UsageBoard(entries: await reader.read(tools, changed: paths, now: now), tools: tools)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
}

/// macOS's own notices of what changed inside some folders. The files aren't opened.
final class FolderWatcher {
    private final class Box: Sendable {
        let act: @Sendable ([String]?) -> Void
        init(_ act: @escaping @Sendable ([String]?) -> Void) { self.act = act }
    }
    private var stream: FSEventStreamRef?

    /// Calls with the files that changed, or with nil when macOS lost track and everything has to be looked at.
    init(_ folders: [String], gather: Double, _ act: @escaping @Sendable ([String]?) -> Void) {
        let box = Unmanaged.passRetained(Box(act))
        var context = FSEventStreamContext(
            version: 0, info: box.toOpaque(), retain: nil,
            release: { info in if let info { Unmanaged<Box>.fromOpaque(info).release() } }, copyDescription: nil)
        let told: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info, count > 0 else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            let lost = (0..<count).contains {
                flags[$0] & UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged) != 0
            }
            let names = unsafeBitCast(paths, to: NSArray.self) as? [String]
            box.act(lost ? nil : names.map { Array(Set($0)) })
        }
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
        stream = FSEventStreamCreate(
            nil, told, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), gather,
            FSEventStreamCreateFlags(flags))
        guard let stream else {
            box.release()
            return
        }
        FSEventStreamSetDispatchQueue(stream, .global(qos: .utility))
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
