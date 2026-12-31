import Foundation

/// A process of this Mac, as macOS tells about it.
public struct MacProcess: Equatable, Sendable {
    /// The number alone is given to another process later: with the start it is only this one.
    public struct ID: Hashable, Sendable {
        public let pid: Int32, start: UInt64
        public init(pid: Int32, start: UInt64) {
            self.pid = pid
            self.start = start
        }
    }
    public var id: ID, parent: Int32
    /// False for the ones of macOS and of other people, which don't tell what they use.
    public var isMine: Bool
    public var path: String
    /// Processor time so far, its own and of the children that ended, both in the clock's ticks.
    public var spent: UInt64, children: UInt64
    public var memory: UInt64
    /// Running in the background, by order of someone outside it.
    public var isSlowed: Bool
    /// Stopped where it was, until someone lets it go on.
    public var isPaused: Bool
    /// What it does and where, for the tools of a developer.
    public var work: Work?

    public init(
        id: ID, parent: Int32, isMine: Bool = true, path: String, spent: UInt64 = 0, children: UInt64 = 0,
        memory: UInt64 = 0, isSlowed: Bool = false, isPaused: Bool = false, work: Work? = nil
    ) {
        (self.id, self.parent, self.isMine, self.path) = (id, parent, isMine, path)
        (self.spent, self.children, self.memory) = (spent, children, memory)
        (self.isSlowed, self.isPaused, self.work) = (isSlowed, isPaused, work)
    }
}

/// What a tool is doing, found by its name or by a few words it was called with.
public struct Work: Equatable, Sendable {
    public enum Kind: String, Sendable { case tests, server, build }
    public var kind: Kind, tool: String, project: String?
    public init(kind: Kind, tool: String, project: String? = nil) {
        self.kind = kind
        self.tool = tool
        self.project = project
    }

    private static let words: [String: Kind] = [
        "vitest": .tests, "jest": .tests, "playwright": .tests, "mocha": .tests, "cypress": .tests, "ava": .tests,
        "pytest": .tests, "py.test": .tests, "rspec": .tests, "phpunit": .tests, "xctest": .tests,
        "swiftpm-testing-helper": .tests,
        "vite": .server, "next": .server, "next-server": .server, "nuxt": .server, "astro": .server,
        "remix": .server, "nodemon": .server, "nest": .server, "wrangler": .server, "workerd": .server,
        "expo": .server, "metro": .server, "http-server": .server, "uvicorn": .server, "gunicorn": .server,
        "flask": .server, "rails": .server, "puma": .server, "storybook": .server,
        "tsc": .build, "tsserver": .build, "webpack": .build, "rollup": .build, "turbo": .build, "esbuild": .build,
        "swift-build": .build, "swift-frontend": .build, "swiftc": .build, "swift-driver": .build, "clang": .build,
        "ld": .build, "xcodebuild": .build, "SWBBuildService": .build, "XCBBuildService": .build, "cargo": .build,
        "rustc": .build, "gradle": .build, "GradleDaemon": .build, "make": .build, "ninja": .build, "cmake": .build,
        "gcc": .build, "cc1": .build, "javac": .build, "eslint": .build, "biome": .build,
    ]
    /// The ones that only run what they are told: the name says nothing, and the words they were called with do.
    static let runners: Set = [
        "node", "bun", "deno", "python", "python3", "ruby", "java", "php", "swift-test", "swift-package", "go",
    ]

    static func isRunner(_ name: String) -> Bool {
        runners.contains(name) || name.lowercased().hasPrefix("python") || name.hasPrefix("node (")
    }

    /// By the name of the program alone.
    static func named(_ name: String) -> Work? {
        if name == "swift-test" { return Work(kind: .tests, tool: "swift test") }
        return words[name].map { Work(kind: $0, tool: name) }
    }

    /// The words may hold a password or a path of the person: only the ones on the list are looked for, and only which
    /// one it was is kept.
    static func called(_ arguments: [String]) -> Work? {
        // What comes after the first few is for the program itself: a file called "jest" isn't a test.
        for (i, argument) in arguments.prefix(4).enumerated() {
            // Some rewrite the first one while they run: "next-server (v16)", "node (vitest 1)".
            for word in i == 0 ? argument.split(whereSeparator: { " ()".contains($0) }) : [argument[...]] {
                var name = (String(word) as NSString).lastPathComponent
                for end in [".js", ".mjs", ".cjs"] where name.hasSuffix(end) { name.removeLast(end.count) }
                if let kind = words[name] {
                    // "next build" doesn't serve anything.
                    let builds = kind == .server && arguments.dropFirst(i + 1).first == "build"
                    return Work(kind: builds ? .build : kind, tool: name)
                }
            }
            // node_modules/vite/bin/start.js
            if let inside = argument.range(of: "/node_modules/", options: .backwards) {
                let package = argument[inside.upperBound...].split(separator: "/").first { !$0.hasPrefix("@") }
                if let name = package.map(String.init), let kind = words[name] { return Work(kind: kind, tool: name) }
            }
        }
        if arguments.prefix(3).dropFirst().first == "test", arguments.first?.hasSuffix("go") == true {
            return Work(kind: .tests, tool: "go test")
        }
        return nil
    }
}

/// Several processes that are one thing to the person.
public struct MacTask: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case work(Work.Kind)
        /// The app's folder, for its icon.
        case app(String)
        case agent(AITool)
        case simulator, database, web, program
    }
    public let id: String, kind: Kind, name: String
    /// What it is made of: "vitest, 6 processos"
    public let detail: String
    /// Hundredths of the whole Mac.
    public let load: Double
    public let memory: UInt64
    public let processes: [MacProcess.ID]
    /// What the person asked the app to do with it.
    public let hold: Hold?
    /// Nil when it can be slowed down.
    public let kept: Kept?
    /// Only what a developer runs: an app that stops answering may hold the others that talk to it.
    public let canPause: Bool

    public init(
        id: String, kind: Kind, name: String, detail: String, load: Double, memory: UInt64,
        processes: [MacProcess.ID], hold: Hold? = nil, kept: Kept? = nil, canPause: Bool = false
    ) {
        (self.id, self.kind, self.name, self.detail) = (id, kind, name, detail)
        (self.load, self.memory, self.processes) = (load, memory, processes)
        (self.hold, self.kept, self.canPause) = (hold, kept, canPause && kept == nil)
    }

    public enum Hold: Equatable, Sendable { case slowed, paused }
    public var isSlowed: Bool { hold == .slowed }
    public var isPaused: Bool { hold == .paused }

    /// Why the app leaves it alone.
    public enum Kept: Equatable, Sendable { case front, listening, agent, tool, database, copies, itself }
}

/// How the Mac is, in words anyone knows.
public enum Heat: Int, Comparable, Sendable {
    case normal, warm, hot, veryHot
    public static func < (a: Heat, b: Heat) -> Bool { a.rawValue < b.rawValue }

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .normal
        case .fair: self = .warm
        case .serious: self = .hot
        case .critical: self = .veryHot
        @unknown default: self = .normal
        }
    }
    /// macOS is already holding the processor back.
    public var matters: Bool { self >= .hot }
}

public enum MemoryRoom: Int, Comparable, Sendable {
    case plenty = 1
    case tight = 2
    case over = 4
    public static func < (a: MemoryRoom, b: MemoryRoom) -> Bool { a.rawValue < b.rawValue }
}

/// Two looks at the Mac a moment apart, turned into who uses what.
public struct MacBoard: Equatable, Sendable {
    /// Hundredths of the whole Mac.
    public let load: Double
    /// Only what weighs, the heaviest first.
    public let tasks: [MacTask]
    /// The many small ones, together.
    public let others: Double, othersCount: Int
    /// macOS, other people, and what came and went between the two looks.
    public let system: Double

    /// Under both, a task isn't worth a line.
    static let least = 1.0, leastMemory: UInt64 = 400 << 20
    static let limit = 7

    public init(load: Double, tasks: [MacTask], others: Double = 0, othersCount: Int = 0, system: Double) {
        (self.load, self.tasks, self.others, self.othersCount) = (load, tasks, others, othersCount)
        self.system = system
    }

    /// `elapsed` is the ticks between the two looks, times the number of cores. `load` comes from the Mac itself.
    init(
        before: [MacProcess], after: [MacProcess], elapsed: Double, load: Double, hands: Hands = Hands(),
        slowed: Set<MacProcess.ID> = [], paused: Set<MacProcess.ID> = [], me: Int32 = getpid()
    ) {
        let spent = Self.spent(before, after)
        var hands = hands
        let groups = Grouping(after, me: me).groups.flatMap { $0.parted(by: paused, among: after) }
        // Its pages are in processes that aren't its children.
        let front = groups.first { $0.processes.contains { $0.id.pid == hands.front } }
        if front?.name == "Safari", let page = groups.first(where: { $0.kind == .web })?.processes.first {
            hands.frontPages = page.id.pid
        }
        let tasks = groups.map { group in
            let ticks = group.processes.reduce(0.0) { $0 + (spent[$1.id] ?? 0) }
            return group.task(
                load: elapsed > 0 ? 100 * ticks / elapsed : 0, hands: hands, slowed: slowed, paused: paused)
        }
        let known = tasks.reduce(0) { $0 + $1.load }
        // The two clocks aren't read at the same instant.
        let load = min(100, max(load, known))
        let worth = tasks.filter { $0.load >= Self.least || $0.memory >= Self.leastMemory || $0.hold != nil }
        // The ones that use memory and no processor would push out the ones that use it.
        let byLoad = worth.sorted { ($1.load, $0.id) < ($0.load, $1.id) }.prefix(Self.limit)
        let byMemory = worth.sorted { ($1.memory, $0.id) < ($0.memory, $1.id) }.prefix(Self.limit)
        let picked = Set((byLoad + byMemory).map(\.id)).union(worth.filter { $0.hold != nil }.map(\.id))
        let rest = tasks.filter { !picked.contains($0.id) }
        self.init(
            load: load, tasks: worth.filter { picked.contains($0.id) }.sorted { ($1.load, $0.id) < ($0.load, $1.id) },
            others: rest.reduce(0) { $0 + $1.load }, othersCount: rest.count, system: max(0, load - known))
    }

    /// The ticks each one used between the two looks. A compiler starts hundreds of processes that live less than
    /// that: they are found in the time macOS adds to their parent when they end.
    private static func spent(_ before: [MacProcess], _ after: [MacProcess]) -> [MacProcess.ID: Double] {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let alive = Set(after.map(\.id))
        // What the ones that ended had used until the first look is in that time too.
        // It goes up to the closest one still here.
        let byPid = Dictionary(before.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var counted: [Int32: Double] = [:]
        for process in before where process.isMine && !alive.contains(process.id) {
            var parent = process.parent
            for _ in 0..<40 {
                guard let above = byPid[parent], !alive.contains(above.id) else { break }
                parent = above.parent
            }
            counted[parent, default: 0] += Double(process.spent) + Double(process.children)
        }
        var spent: [MacProcess.ID: Double] = [:]
        for process in after where process.isMine {
            let was = old[process.id]
            let own = max(0, Double(process.spent) - Double(was?.spent ?? 0))
            let ended = Double(process.children) - Double(was?.children ?? 0) - (counted[process.id.pid] ?? 0)
            spent[process.id] = own + max(0, ended)
        }
        return spent
    }

    public enum Order: String, CaseIterable, Sendable { case load, memory }

    /// The lines to show, and what the ones left out use together.
    public func lines(by order: Order) -> (tasks: [MacTask], count: Int, load: Double) {
        // What was paused or slowed down stays at the top, so nobody forgets it.
        let held = tasks.filter(\.isPaused) + tasks.filter(\.isSlowed)
        var rest = tasks.filter { $0.hold == nil }
        if order == .memory { rest.sort { ($1.memory, $0.id) < ($0.memory, $1.id) } }
        let room = max(0, Self.limit - held.count)
        let out = rest.dropFirst(room)
        return (held + rest.prefix(room), othersCount + out.count, out.reduce(others) { $0 + $1.load })
    }

    public var heaviest: MacTask? { tasks.first { $0.hold == nil && $0.load >= Self.least } }
}

/// What the person has in hands now.
public struct Hands: Equatable, Sendable {
    /// The app in front, by its process.
    public var front: Int32?
    /// The ones using the microphone.
    public var listening: Set<Int32>
    var frontPages: Int32?
    public init(front: Int32? = nil, listening: Set<Int32> = []) {
        self.front = front
        self.listening = listening
    }
}

// MARK: - From processes to tasks

/// Puts together what is one thing to the person: an app with its helpers, the tests with their workers.
struct Grouping {
    struct Group {
        let key: String, kind: MacTask.Kind, name: String
        var tools: [String] = [], processes: [MacProcess] = []

        /// What is paused apart from the same thing started again since then, which nobody asked to pause. What a paused
        /// one had just started goes with it.
        func parted(by paused: Set<MacProcess.ID>, among all: [MacProcess]) -> [Group] {
            guard processes.contains(where: { paused.contains($0.id) }) else { return [self] }
            let byPid = Dictionary(all.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
            func isHeld(_ process: MacProcess) -> Bool {
                var at: MacProcess? = process
                for _ in 0..<40 {
                    guard let it = at else { return false }
                    if paused.contains(it.id) { return true }
                    at = byPid[it.parent]
                }
                return false
            }
            let rest = processes.filter { !isHeld($0) }
            if rest.isEmpty { return [self] }
            let held = Group(
                key: key + ":paused", kind: kind, name: name, tools: tools, processes: processes.filter(isHeld))
            return [held, Group(key: key, kind: kind, name: name, tools: tools, processes: rest)]
        }

        func task(
            load: Double, hands: Hands, slowed: Set<MacProcess.ID>, paused: Set<MacProcess.ID>
        ) -> MacTask {
            let ids = processes.map(\.id)
            return MacTask(
                id: key, kind: kind, name: name, detail: detail, load: load,
                memory: processes.reduce(0) { $0 + $1.memory }, processes: ids,
                hold: ids.contains(where: paused.contains)
                    ? .paused : ids.contains(where: slowed.contains) ? .slowed : nil,
                kept: kept(hands), canPause: canPause)
        }

        private var canPause: Bool {
            switch kind {
            case .work: true
            // What macOS starts by itself may be holding the keyboard, or the network.
            case .program: !processes.contains { $0.parent <= 1 }
            default: false
            }
        }

        private var detail: String {
            let count = processes.count == 1 ? "1 processo" : "\(processes.count) processos"
            return tools.isEmpty ? count : "\(tools.prefix(2).joined(separator: " e ")), \(count)"
        }

        private func kept(_ hands: Hands) -> MacTask.Kept? {
            let pids = Set(processes.map(\.id.pid))
            if !pids.isDisjoint(with: hands.listening) { return .listening }
            switch kind {
            case .agent: return .agent
            case .web: return hands.frontPages.map(pids.contains) == true ? .front : nil
            case .database: return .database
            case .program where Grouping.copies.contains(name): return .copies
            case .app:
                if key == Grouping.itself { return .itself }
                if let front = hands.front, pids.contains(front) { return .front }
                if Grouping.machines.contains(name) { return .database }
                return Grouping.tools.contains(name) || Grouping.agents.contains(name) ? .tool : nil
            default: return nil
            }
        }
    }

    private(set) var groups: [Group] = []
    static let itself = "itself"

    /// Slowed down, they would hold back everything the person does with them.
    static let terminals: Set = [
        "Terminal", "iTerm", "iTerm2", "Warp", "Ghostty", "kitty", "Alacritty", "WezTerm", "Hyper", "Tabby", "Rio",
    ]
    static let tools: Set = terminals.union([
        "Xcode", "Visual Studio Code", "Visual Studio Code - Insiders", "VSCodium", "Cursor", "Windsurf", "Zed", "Nova",
        "Sublime Text", "IntelliJ IDEA", "IntelliJ IDEA CE", "WebStorm", "PyCharm", "PyCharm CE", "GoLand", "PhpStorm",
        "RubyMine", "RustRover", "CLion", "Rider", "Android Studio", "MacVim", "Emacs",
    ])
    static let agents: Set = ["Claude", "ChatGPT", "Codex"]
    static let databases: Set = [
        "postgres", "mysqld", "mariadbd", "redis-server", "valkey-server", "mongod", "sqlservr", "clickhouse",
    ]
    /// They keep the databases of a project inside.
    static let machines: Set = ["Docker", "Docker Desktop", "OrbStack", "Postgres", "DBngin", "Podman Desktop"]
    static let copies: Set = ["rsync", "restic", "borg", "rclone", "dd", "hdiutil", "diskutil", "tmutil", "kopia"]
    private static let shells: Set = [
        "zsh", "bash", "sh", "fish", "dash", "tcsh", "login", "tmux", "screen", "sudo", "env", "npm", "npx", "pnpm",
        "yarn", "xargs", "time", "timeout", "caffeinate", "script",
    ]

    /// `me` is this app: nobody slows down the one who would put things back.
    init(_ all: [MacProcess], me: Int32) {
        let byPid = Dictionary(all.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var known: [Int32: Group?] = [:]

        func own(_ process: MacProcess) -> Group? {
            let path = process.path
            let name = (path as NSString).lastPathComponent
            if process.id.pid == me {
                return Group(key: Self.itself, kind: .app(Self.app(path) ?? path), name: "Bem-te-vi")
            }
            if let agent = Self.agent(path, name) {
                return Group(key: "agent:\(agent.rawValue)", kind: .agent(agent), name: agent.name)
            }
            if path.contains("/CoreSimulator/") || name == "Simulator" {
                return Group(key: "simulator", kind: .simulator, name: "Simulador")
            }
            if Self.databases.contains(name) {
                return Group(key: "database", kind: .database, name: "Banco de dados")
            }
            if let work = process.work {
                let title =
                    switch work.kind {
                    case .tests: "Testes"
                    case .server: "Servidor"
                    case .build: "Compilação"
                    }
                return Group(
                    key: "\(work.kind.rawValue):\(work.project ?? "")", kind: .work(work.kind),
                    name: work.project.map { "\(title) do \($0)" } ?? title)
            }
            // Of Safari and of every app that shows a page. macOS doesn't tell whose each one is.
            if path.contains("/WebKit.framework/") {
                return Group(key: "web", kind: .web, name: "Páginas da web", tools: ["Safari e outros apps"])
            }

            return nil
        }

        /// In a terminal, or by an agent in a shell. What an agent starts without one is its own helper.
        func isTyped(under parent: MacProcess?, of above: Group) -> Bool {
            if Self.terminals.contains(above.name) { return true }
            guard case .agent = above.kind, let parent else { return false }
            return ["zsh", "bash", "sh", "fish", "dash"].contains((parent.path as NSString).lastPathComponent)
        }

        /// Nil for macOS.
        func find(_ process: MacProcess, _ depth: Int) -> Group? {
            let pid = process.id.pid
            if let group = known[pid] { return group }
            var group = process.isMine ? own(process) : nil
            let parent = depth < 40 && process.parent > 1 ? byPid[process.parent] : nil
            let above = parent.flatMap { find($0, depth + 1) }
            if case .work? = group?.kind, let above, case .work = above.kind {
                // The compiler a test calls is part of the test.
                group = above
            } else if group == nil, process.isMine {
                let name = (process.path as NSString).lastPathComponent
                if let app = Self.app(process.path), !Self.isSystem(process.path) {
                    group = Group(
                        key: "app:\(app)", kind: .app(app),
                        name: ((app as NSString).lastPathComponent as NSString).deletingPathExtension)
                } else if !Self.isSystem(process.path) || (above != nil && !process.path.hasSuffix(".xpc")) {
                    let isShell = Self.shells.contains(name)
                    // Something typed in a terminal is a thing of its own. What an app starts is part of it.
                    if let above, isShell || !isTyped(under: parent, of: above) {
                        group = above
                    } else if !isShell, !name.isEmpty {
                        group = Group(key: "program:\(name)", kind: .program, name: name)
                    }
                }
            } else if !process.isMine {
                // Between a terminal and what was typed in it there is a process of macOS.
                group = (process.path as NSString).lastPathComponent == "login" ? above : nil
            }
            known[pid] = group
            return group
        }

        var found: [String: Group] = [:]
        for process in all {
            guard let group = find(process, 0), process.isMine else { continue }
            var it = found[group.key] ?? group
            it.processes.append(process)
            if let tool = process.work?.tool, !it.tools.contains(tool), case .work = group.kind {
                it.tools.append(tool)
            }
            found[group.key] = it
        }
        groups = found.values.sorted { $0.key < $1.key }
    }

    private static func agent(_ path: String, _ name: String) -> AITool? {
        // The app for conversations is "Claude", with a capital letter.
        if name == "claude" || path.contains("/claude/versions/") { return .claude }
        return name == "codex" ? .codex : nil
    }

    /// The outermost one: a browser keeps its helpers in apps inside its own.
    static func app(_ path: String) -> String? {
        path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }

    static func isSystem(_ path: String) -> Bool {
        // The apps that come with the Mac are apps like the others.
        if path.hasPrefix("/System/Applications/") || path.contains("/Cryptexes/App/System/Applications/") {
            return false
        }
        return ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/", "/Library/Developer/PrivateFrameworks/"]
            .contains { path.hasPrefix($0) } && !path.hasPrefix("/usr/local/") || path.isEmpty
    }
}

extension Words {
    /// "34%", or "menos de 1%" for what barely shows.
    public static func load(_ load: Double) -> String {
        load > 0 && load < 0.5 ? "menos de 1%" : "\(Int(load.rounded()))%"
    }
    /// "2,1 GB" or "640 MB"
    public static func memory(_ bytes: UInt64) -> String {
        let mega = Double(bytes) / 1_048_576
        if mega < 1000 { return "\(Int(mega.rounded())) MB" }
        return String(format: "%.1f", mega / 1024).replacingOccurrences(of: ".", with: ",") + " GB"
    }
}
