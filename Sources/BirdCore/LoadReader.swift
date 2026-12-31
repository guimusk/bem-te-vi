import Darwin
import Foundation

/// Asks macOS about the processes. Nothing is opened and no other program is called.
actor LoadReader {
    struct Look {
        var processes: [MacProcess] = []
        var ticks: UInt64 = 0
        /// Ticks of all the cores since the Mac started: at work, and in total.
        var busy: UInt64 = 0, total: UInt64 = 0
    }
    /// What doesn't change while a process lives.
    private struct Known {
        var path: String, work: Work? = nil, tries = 0
    }
    private var known: [MacProcess.ID: Known] = [:]
    private var names = PlaceNames()
    private var last: Look?
    private let cores = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))

    func forget() { (known, last) = ([:], nil) }
    /// The next look only starts the clock. After a long time, the average says nothing about now.
    func restart() { last = nil }

    /// Who used what since the look before this one. Nil on the first.
    func board(hands: Hands, slowed: Set<MacProcess.ID>) -> (board: MacBoard?, processes: [MacProcess]) {
        let look = look()
        defer { last = look }
        guard let before = last, look.ticks > before.ticks else { return (nil, look.processes) }
        // These counters are short and start over every few weeks. Then the sum of the processes will do.
        let isWhole = look.total > before.total && look.busy >= before.busy
        let load = isWhole ? 100 * Double(look.busy - before.busy) / Double(look.total - before.total) : 0
        let board = MacBoard(
            before: before.processes, after: look.processes, elapsed: Double(look.ticks - before.ticks) * cores,
            load: load, hands: hands, slowed: slowed)
        return (board, look.processes)
    }

    private func look() -> Look {
        var look = Look(ticks: mach_absolute_time())
        (look.busy, look.total) = Self.cores()
        let me = getuid()
        var alive: [MacProcess.ID: Known] = [:]
        for pid in Self.pids() {
            guard let info = Self.info(pid) else { continue }
            let isMine = info.pbsi_uid == me
            guard isMine, let usage = Self.usage(pid) else {
                // Only there to tell who started whom.
                let id = MacProcess.ID(pid: pid, start: 0)
                look.processes.append(
                    MacProcess(id: id, parent: Int32(info.pbsi_ppid), isMine: false, path: Self.name(info)))
                continue
            }
            let id = MacProcess.ID(pid: pid, start: usage.ri_proc_start_abstime)
            var it = known[id] ?? Known(path: Self.path(pid) ?? Self.name(info))
            // It may turn into another program, or give itself another name, right after it starts.
            if it.work == nil, it.tries < 3 {
                if it.tries > 0 { it.path = Self.path(pid) ?? it.path }
                it.tries += 1
                it.work = work(pid, it.path)
            }
            alive[id] = it
            look.processes.append(
                MacProcess(
                    id: id, parent: Int32(info.pbsi_ppid), path: it.path,
                    spent: usage.ri_user_time + usage.ri_system_time,
                    children: usage.ri_child_user_time + usage.ri_child_system_time, memory: usage.ri_phys_footprint,
                    isSlowed: info.pbsi_flags & Self.slowed != 0, work: it.work))
        }
        known = alive
        return look
    }

    /// Who started whom, and who is in the background. Quick enough to be done while the app says goodbye.
    static func family() -> [MacProcess] {
        let me = getuid()
        return pids().compactMap { pid in
            guard let info = info(pid) else { return nil }
            let isMine = info.pbsi_uid == me
            let start = isMine ? usage(pid)?.ri_proc_start_abstime ?? 0 : 0
            return MacProcess(
                id: .init(pid: pid, start: start), parent: Int32(info.pbsi_ppid), isMine: isMine, path: "",
                isSlowed: isMine && info.pbsi_flags & slowed != 0)
        }
    }

    private func work(_ pid: Int32, _ path: String) -> Work? {
        let name = (path as NSString).lastPathComponent
        guard var work = Work.named(name) ?? (Work.isRunner(name) ? Work.called(Self.arguments(pid)) : nil) else {
            return nil
        }
        if let folder = Self.folder(pid), folder != "/", folder != NSHomeDirectory() {
            work.project = names.name(of: folder)
        }
        return work
    }

    // MARK: - macOS

    /// Of the kernel, but in no public header: put in the background by another process.
    private static let slowed: UInt32 = 0x10000

    private static func pids() -> [Int32] {
        // Room for the ones that start between the two calls.
        var pids = [Int32](repeating: 0, count: Int(max(0, proc_listallpids(nil, 0))) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size))
        return pids.prefix(Int(max(0, count))).filter { $0 > 0 }
    }

    private static func info(_ pid: Int32) -> proc_bsdshortinfo? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func name(_ info: proc_bsdshortinfo) -> String {
        withUnsafeBytes(of: info.pbsi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func usage(_ pid: Int32) -> rusage_info_v4? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? usage : nil
    }

    private static func path(_ pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let count = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return count > 0 ? String(decoding: buffer.prefix(Int(count)), as: UTF8.self) : nil
    }

    private static func folder(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// The first words it was called with. macOS hands over the environment right after them, where passwords live: it
    /// is never looked at.
    private static func arguments(_ pid: Int32) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return [] }
        return arguments(in: buffer.prefix(size))
    }

    static func arguments(in buffer: ArraySlice<UInt8>) -> [String] {
        guard buffer.count > 4 else { return [] }
        let count = buffer.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        // The path of the program, then zeros until the first word.
        var rest = buffer.dropFirst(4).drop { $0 != 0 }.drop { $0 == 0 }
        var words: [String] = []
        while words.count < min(count, 4), !rest.isEmpty {
            words.append(String(decoding: rest.prefix { $0 != 0 }, as: UTF8.self))
            rest = rest.drop { $0 != 0 }.dropFirst()
        }
        return words
    }

    private static func cores() -> (busy: UInt64, total: UInt64) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return (busy, busy + UInt64(idle))
    }

    static var memory: MemoryRoom {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return MemoryRoom(rawValue: Int(level)) ?? .plenty
    }
}

/// Sends a process to the background, where macOS gives it only what the others don't want, and brings it back.
/// It goes on working, nothing is lost, and only the person's own processes can be touched.
struct Slower: Sendable {
    /// Answers whether macOS did it.
    var set: @Sendable (_ id: MacProcess.ID, _ slow: Bool) -> Bool
    var family: @Sendable () -> [MacProcess] = { LoadReader.family() }

    static let mac = Slower { id, slow in
        // The number may have been given to another process since the last look.
        var usage = rusage_info_v4()
        let found = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(id.pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard found == 0, usage.ri_proc_start_abstime == id.start, id.pid != getpid() else { return false }
        return setpriority(PRIO_DARWIN_PROCESS, id_t(id.pid), slow ? PRIO_DARWIN_BG : 0) == 0
    }

    /// Brings back these and everything they started.
    func restore(_ list: SlowList) {
        // Something may start while the others are being put back.
        for _ in 0..<4 {
            let slow = list.family(in: family())
            if slow.isEmpty { return }
            for id in slow { _ = set(id, false) }
        }
    }
}

/// What the app slowed down, written on the Mac: if the app closes without a goodbye, the next time it opens it still
/// knows what to put back.
struct SlowList: Equatable, Sendable {
    var ids: Set<MacProcess.ID> = []

    init(_ ids: Set<MacProcess.ID> = []) { self.ids = ids }
    init(saved: [String]) {
        ids = Set(
            saved.compactMap { text in
                let parts = text.split(separator: ":")
                guard parts.count == 2, let pid = Int32(parts[0]), let start = UInt64(parts[1]) else { return nil }
                return MacProcess.ID(pid: pid, start: start)
            })
    }
    var saved: [String] { ids.map { "\($0.pid):\($0.start)" }.sorted() }

    /// What a slowed process starts is born slow too. Only the ones in the background now, on the list or started by one
    /// that is, are this app's doing.
    func family(in processes: [MacProcess]) -> Set<MacProcess.ID> {
        let byPid = Dictionary(processes.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(
            processes.filter(\.isSlowed).map(\.id).filter { id in
                var at = byPid[id.pid]
                for _ in 0..<40 {
                    guard let it = at else { return false }
                    if ids.contains(it.id) { return true }
                    at = byPid[it.parent]
                }
                return false
            })
    }
}
