import Foundation

/// Where each agent keeps its sessions.
public struct UsageFolders: Sendable {
    public let roots: [AITool: [String]]
    public init(_ roots: [AITool: [String]]) { self.roots = roots }

    public static var standard: UsageFolders {
        let home = NSHomeDirectory()
        return UsageFolders([
            .claude: ["\(home)/.claude/projects", "\(home)/.config/claude/projects"],
            .codex: ["\(home)/.codex/sessions", "\(home)/.codex/archived_sessions"],
        ])
    }

    /// By their real paths, which is how macOS names what changes in them.
    public func existing(_ tool: AITool) -> [String] {
        (roots[tool] ?? []).compactMap { root in
            guard let real = realpath(root, nil) else { return nil }
            defer { free(real) }
            return String(cString: real)
        }
    }
}

/// Counts the tokens of a day from the agents' own files. These can add up to dozens of gigabytes, so it opens only
/// the ones written today, starts where today starts and, from then on, reads only what was added.
/// Nothing is written anywhere: closing the app forgets it all.
public actor UsageReader {
    private struct Place {
        let tool: AITool
        /// Tells a file from another put in its place.
        var inode: UInt64 = 0
        var offset = 0
        // For Codex, which says the folder and the running total in lines apart.
        var folder = ""
        var total: UsageLine.Codex.Usage?
        var forkedAt: Date?
    }

    private let folders: UsageFolders
    private var names: PlaceNames
    private var places: [String: Place] = [:]
    /// By answer: the same one is found in several lines.
    private var entries: [String: UsageEntry] = [:]
    private var day: DateInterval?
    private var tools: Set<AITool> = []
    /// The last one Codex wrote down, from any day.
    public private(set) var codexLimit: PlanLimit?
    private var lookedBack = false
    private let decoder = JSONDecoder()
    /// How much was read since the app opened, to keep an eye on it.
    private(set) var bytes = 0

    public init(folders: UsageFolders = .standard) { self.init(folders: folders, names: PlaceNames()) }
    init(folders: UsageFolders, names: PlaceNames) {
        self.folders = folders
        self.names = names
    }

    /// Reads what is new. With `changed`, looks only at those files.
    public func read(
        _ tools: Set<AITool>, changed: [String]? = nil, now: Date = .now, calendar: Calendar = .current
    ) -> [UsageEntry] {
        let today = calendar.dateInterval(of: .day, for: now)
        var changed = changed
        if today != day {
            // Midnight or another time zone: yesterday's files start over, if they are written again.
            (places, entries, day) = ([:], [:], today)
            changed = nil
        }
        guard let today else { return [] }
        if tools != self.tools {
            entries = entries.filter { tools.contains($0.value.tool) }
            places = places.filter { tools.contains($0.value.tool) }
            self.tools = tools
            if !tools.contains(.codex) { (codexLimit, lookedBack) = (nil, false) }
        }
        for tool in tools {
            let roots = folders.existing(tool)
            let paths =
                changed?.filter { path in path.hasSuffix(".jsonl") && roots.contains { path.hasPrefix($0 + "/") } }
                ?? files(in: roots, since: today.start)
            for path in paths where !Task.isCancelled {
                // Each file leaves its own garbage behind, and there may be hundreds.
                autoreleasepool { read(path, tool, today) }
            }
            if tool == .codex, codexLimit == nil, !lookedBack, !Task.isCancelled { lookBack(roots, today) }
        }
        return Array(entries.values)
    }

    /// With nothing from today, the limit is at the end of the last session there was.
    private func lookBack(_ roots: [String], _ today: DateInterval) {
        lookedBack = true
        let last = files(in: roots, since: today.start.addingTimeInterval(-31 * 86400)).map { path in
            var info = stat()
            return (path: path, time: lstat(path, &info) == 0 ? info.st_mtimespec.tv_sec : 0)
        }.max { $0.time < $1.time }
        guard let last else { return }
        let file = open(last.path, O_RDONLY | O_NOFOLLOW)
        guard file >= 0 else { return }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return }
        var offset = max(0, Int(info.st_size) - Self.piece)
        lines(of: file, from: &offset, to: Int(info.st_size), with: Self.limitsMark) { line in
            guard let read = try? self.decoder.decode(UsageLine.Codex.self, from: line), read.type == "event_msg",
                read.payload?.type == "token_count"
            else { return }
            self.take(read.payload?.limits, UsageLine.date(read.timestamp))
        }
    }

    private func take(_ limits: UsageLine.Codex.Limits?, _ date: Date?) {
        guard let date, let limit = limits?.limit(readAt: date), date >= codexLimit?.readAt ?? .distantPast else {
            return
        }
        codexLimit = limit
    }

    private func files(in roots: [String], since start: Date) -> [String] {
        roots.flatMap { root -> [String] in
            let keys: Set<URLResourceKey> = [.contentModificationDateKey]
            let all = FileManager.default.enumerator(
                at: URL(filePath: root, directoryHint: .isDirectory), includingPropertiesForKeys: Array(keys))
            var found: [String] = []
            while let url = all?.nextObject() as? URL {
                guard url.pathExtension == "jsonl",
                    let date = try? url.resourceValues(forKeys: keys).contentModificationDate, date >= start
                else { continue }
                found.append(url.path(percentEncoded: false))
            }
            return found
        }
    }

    private func read(_ path: String, _ tool: AITool, _ today: DateInterval) {
        let file = open(path, O_RDONLY | O_NOFOLLOW)
        guard file >= 0 else { return }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return }
        let size = Int(info.st_size)
        var place = places[path] ?? Place(tool: tool)
        if places[path] == nil || place.inode != info.st_ino || size < place.offset {
            place = Place(tool: tool, inode: info.st_ino)
            // Codex tells the folder at the top, and its files are small.
            if tool == .claude, Double(info.st_birthtimespec.tv_sec) < today.start.timeIntervalSince1970 {
                place.offset = Self.start(of: today.start, in: file, size: size)
            }
        }
        var offset = place.offset
        lines(of: file, from: &offset, to: size, with: tool == .claude ? Self.usageMark : nil) { line in
            switch tool {
            case .claude: self.takeClaude(line, today)
            case .codex: self.takeCodex(line, &place, path, today)
            }
        }
        place.offset = offset
        places[path] = place
    }

    // MARK: - Lines

    private static let usageMark = Data(#""usage":{"#.utf8)
    private static let limitsMark = Data(#""rate_limits":{"#.utf8)
    private static let answerMark = Data(#""type":"assistant""#.utf8)
    private static let codexMarks = ["token_count", "session_meta", "turn_context"].map { Data("\"\($0)\"".utf8) }
    private static let piece = 1 << 20
    /// No line is this long. If one is, it is skipped instead of filling the memory.
    private static let longest = 1 << 26

    /// Gives each whole line, or only the ones with a mark in them. The last one may still be being written: it waits.
    private func lines(
        of file: Int32, from offset: inout Int, to end: Int, with mark: Data?, _ take: (Data) -> Void
    ) {
        var room = Self.piece
        var buffer = UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 1)
        defer { buffer.deallocate() }
        while offset < end, !Task.isCancelled {
            let count = pread(file, buffer, min(room, end - offset), off_t(offset))
            guard count > 0 else { return }
            bytes += count
            var whole = count
            while whole > 0, buffer.load(fromByteOffset: whole - 1, as: UInt8.self) != 10 { whole -= 1 }
            guard whole > 0 else {
                if offset + count >= end { return }
                if room >= Self.longest {
                    offset += count
                } else {
                    room *= 2
                    buffer.deallocate()
                    buffer = .allocate(byteCount: room, alignment: 1)
                }
                continue
            }
            autoreleasepool {
                var at = 0
                while at < whole {
                    var start = at
                    if let mark {
                        guard let hit = Self.find(mark, in: buffer + at, count: whole - at) else { break }
                        start = at + hit
                        while start > at, buffer.load(fromByteOffset: start - 1, as: UInt8.self) != 10 { start -= 1 }
                    }
                    let next =
                        memchr(buffer + start, 10, whole - start).map {
                            UnsafeRawPointer($0) - UnsafeRawPointer(buffer)
                        } ?? whole
                    take(Data(bytesNoCopy: buffer + start, count: next - start, deallocator: .none))
                    at = next + 1
                }
            }
            offset += whole
        }
    }

    private static func find(_ mark: Data, in bytes: UnsafeRawPointer, count: Int) -> Int? {
        mark.withUnsafeBytes { memmem(bytes, count, $0.baseAddress!, $0.count).map { UnsafeRawPointer($0) - bytes } }
    }
    private static func has(_ mark: Data, _ line: Data) -> Bool {
        line.withUnsafeBytes { find(mark, in: $0.baseAddress!, count: $0.count) != nil }
    }

    private func takeClaude(_ line: Data, _ today: DateInterval) {
        // What a tool answered may have a usage of its own, already counted in another file.
        guard Self.has(Self.answerMark, line), let read = try? decoder.decode(UsageLine.Claude.self, from: line),
            let answer = read.answer, let date = UsageLine.date(read.timestamp), date >= today.start, date < today.end
        else { return }
        // The first line has the time it was asked; the last one, the final count.
        if let known = entries[answer.id] {
            if answer.tokens.output > known.tokens.output { entries[answer.id]?.tokens = answer.tokens }
        } else {
            entries[answer.id] = UsageEntry(
                tool: .claude, date: date, place: names.name(of: read.cwd ?? ""), tokens: answer.tokens)
        }
    }

    private func takeCodex(_ line: Data, _ place: inout Place, _ path: String, _ today: DateInterval) {
        guard Self.codexMarks.contains(where: { Self.has($0, line) }),
            let read = try? decoder.decode(UsageLine.Codex.self, from: line), let payload = read.payload
        else { return }
        let date = UsageLine.date(read.timestamp)
        switch read.type {
        case "session_meta":
            if let folder = payload.cwd { place.folder = folder }
            if payload.parent != nil, place.forkedAt == nil { place.forkedAt = date }
        case "turn_context": if let folder = payload.cwd { place.folder = folder }
        case "event_msg" where payload.type == "token_count":
            // A session that starts from another copies its past at once. That was already counted there.
            let isCopy = place.forkedAt.map { forked in date.map { $0.timeIntervalSince(forked) < 1 } ?? true } ?? false
            if !isCopy { take(payload.limits, date) }
            // It repeats the count when only the limits change.
            guard let total = payload.info?.total, total != place.total else { return }
            place.total = total
            guard let date, date >= today.start, date < today.end, let last = payload.info?.last else {
                return
            }
            if isCopy { return }
            entries["\((path as NSString).lastPathComponent)#\(total.input)#\(total.output)"] = UsageEntry(
                tool: .codex, date: date, place: names.name(of: place.folder), tokens: last.tokens)
        default: break
        }
    }

    // MARK: - Where today starts

    private static let dateMark = Data(#""timestamp":"20"#.utf8)

    /// Halves the file until a piece is left, looking at the times on the way. The lines are in order, give or take.
    private static func start(of date: Date, in file: Int32, size: Int) -> Int {
        // Times are written in UTC and in order from the year down, so they compare as text.
        let limit = Data(date.formatted(Date.ISO8601FormatStyle()).utf8.prefix(19))
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: piece, alignment: 1)
        defer { buffer.deallocate() }
        var (low, high) = (0, size)
        while high - low > piece {
            let middle = low + (high - low) / 2
            var (at, time) = (middle, Data?.none)
            while at < high, time == nil {
                let count = pread(file, buffer, min(piece, high - at), off_t(at))
                guard count > 0 else { break }
                if let hit = find(dateMark, in: buffer, count: count), hit + dateMark.count + 17 <= count {
                    time = Data(bytes: buffer + hit + dateMark.count - 2, count: 19)
                    at += hit
                } else {
                    // The mark may be cut in half by the end of the piece.
                    at += max(1, count - 64)
                    if count <= 64 { break }
                }
            }
            if let time, time.lexicographicallyPrecedes(limit) { low = at } else { high = middle }
        }
        // In the middle of a line. What is read from here on starts at the next one.
        guard low > 0 else { return 0 }
        while low < size {
            let count = pread(file, buffer, min(piece, size - low), off_t(low))
            guard count > 0 else { return size }
            if let end = memchr(buffer, 10, count) {
                return low + (UnsafeRawPointer(end) - UnsafeRawPointer(buffer)) + 1
            }
            low += count
        }
        return size
    }
}
