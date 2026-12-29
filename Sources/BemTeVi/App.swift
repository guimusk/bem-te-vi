import BirdCore
import BirdKit
import Network
import OSLog
import SwiftUI

@main
struct BemTeViApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The app lives in its menu bar icon.
    // This empty scene is here so macOS creates the Edit menu, for pasting in text fields.
    var body: some Scene {
        // Without the Command+comma shortcut, which would open the empty window: the settings are in the panel.
        Settings { EmptyView() }.commands { CommandGroup(replacing: .appSettings) {} }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel()
        let item = StatusItem(model: model)
        statusItem = item
        #if DEBUG
        DemoPanel.open(model: model, item: item)
        #endif
    }
}

@MainActor @Observable
final class AppModel {
    let monitor: Monitor
    let notifier = Notifier()
    @ObservationIgnored private let network = NWPathMonitor()
    @ObservationIgnored private let store = UserDefaults.standard
    @ObservationIgnored private var activity: NSObjectProtocol?

    let team: TeamMonitor
    let catalog: Catalog
    let details: DetailsReader
    let singer = Singer()

    /// The projects on the list, and what to show and announce about each.
    private(set) var follows: [Follow]
    /// The choices of a project taken off the list, in case it comes back before the app quits.
    @ObservationIgnored private var setAside: [String: Follow] = [:]

    /// Sing and notify when a teammate pushes something.
    var notifyTeam: Bool { didSet { store.set(notifyTeam, forKey: "notifyTeam") } }
    var teamSound: Bool { didSet { store.set(teamSound, forKey: "teamSound") } }
    var includeMine: Bool {
        didSet {
            store.set(includeMine, forKey: "includeMine")
            team.setIncludeMine(includeMine)
        }
    }
    var notifyStart: Bool { didSet { store.set(notifyStart, forKey: "notifyStart") } }
    var notifyFinish: Bool { didSet { store.set(notifyFinish, forKey: "notifyFinish") } }

    /// Shows the step's name beside the icon. Off at first: when it doesn't fit, macOS hides the whole icon.
    var stepInBar: Bool { didSet { store.set(stepInBar, forKey: "stepInBar") } }
    /// How the CI appears together with the bird.
    var barStyle: BarStyle { didSet { store.set(barStyle.rawValue, forKey: "barStyle") } }
    /// Runs that ended a few seconds ago: the icon still shows their result.
    private(set) var ended: [Run] = []

    init() {
        // The song is the star: CI notifications start with the end of runs only.
        store.register(defaults: ["notifyStart": false, "notifyFinish": true, "notifyTeam": true, "teamSound": true])
        notifyTeam = store.bool(forKey: "notifyTeam")
        teamSound = store.bool(forKey: "teamSound")
        let mine = store.bool(forKey: "includeMine")
        includeMine = mine
        stepInBar = store.bool(forKey: "stepInBar")
        barStyle = BarStyle(saved: store.string(forKey: "barStyle"))
        notifyStart = store.bool(forKey: "notifyStart")
        notifyFinish = store.bool(forKey: "notifyFinish")
        #if DEBUG
        if let scene = store.string(forKey: "demo") {
            let demo = DemoSource(scene: scene)
            let follows = scene == "empty" ? [] : DemoSource.follows
            self.follows = follows
            monitor = Monitor(repos: Self.withRuns(follows), source: demo)
            team = TeamMonitor(follows: follows, source: demo)
            catalog = Catalog(source: demo)
            details = DetailsReader(source: demo)
            team.onNews = { [weak self] in self?.announce($0) }
            team.start()
            monitor.onChange = { [weak self] change in if case .finished(let run) = change { self?.showResult(run) }
            }
            monitor.start()
            return
        }
        #endif
        let follows = FollowList.read(
            saved: store.data(forKey: "follows"), names: store.stringArray(forKey: "repos"))
        self.follows = follows
        let source = GitHubClient()
        monitor = Monitor(repos: Self.withRuns(follows), source: source)
        team = TeamMonitor(follows: follows, source: source, includeMine: mine)
        catalog = Catalog(source: source)
        details = DetailsReader(source: source)
        team.onNews = { [weak self] in self?.announce($0) }
        notifier.onTeam = { [weak self] in self?.singer.perform() }
        monitor.onChange = { [weak self] change in self?.announce(change) }
        // Without this, macOS delays the requests of a windowless app by several minutes. The Mac can still sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Following the CI")
        network.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.monitor.setOnline(online)
                self?.team.setOnline(online)
            }
        }
        network.start(queue: .main)
        #if DEBUG
        if store.string(forKey: "panel") == nil { notifier.askPermission() }
        #else
        notifier.askPermission()
        #endif
        monitor.start()
        team.start()
    }

    // MARK: - Projects

    /// What is wrong with the reads. A project followed without its runs is only known to `team`.
    var notice: Notice? {
        if follows.isEmpty { return nil }
        return monitor.repos.isEmpty ? team.notice : monitor.notice ?? team.notice
    }

    var lastRead: Date? { monitor.lastRead ?? team.lastRead }

    func follow(_ repo: String) -> Follow? { follows.first { $0.id == repo.lowercased() } }

    func setFollowing(_ repo: String, _ on: Bool) {
        let id = repo.lowercased()
        if !on {
            setAside[id] = follow(repo)
            setFollows(follows.filter { $0.id != id })
        } else if follow(repo) == nil, follows.count < Follow.limit {
            setFollows(follows + [setAside[id] ?? Follow(repo)])
        }
    }

    func update(_ follow: Follow) { setFollows(follows.map { $0.id == follow.id ? follow : $0 }) }

    func useEverywhere(_ follow: Follow) { setFollows(follows.map { follow.copy(to: $0.repo) }) }

    private func setFollows(_ new: [Follow]) {
        guard new != follows else { return }
        follows = new
        // The demo's projects are made up: they can't stay for the next time.
        if store.string(forKey: "demo") == nil { store.set(FollowList.data(new), forKey: "follows") }
        monitor.setRepos(Self.withRuns(new))
        team.setFollows(new)
    }

    private static func withRuns(_ follows: [Follow]) -> [String] { follows.filter { $0.sees(.runs) }.map(\.repo) }

    // MARK: - News

    /// Counts and run ids only: repository names stay out of the system log. To look at it later:
    /// log show --predicate 'subsystem == "io.github.guimusk.bem-te-vi"' --info
    @ObservationIgnored private let log = Logger(subsystem: "io.github.guimusk.bem-te-vi", category: "ci")

    private func announce(_ news: [TeamEvent]) {
        log.notice("team news: \(news.count)")
        guard notifyTeam else { return }
        Task {
            // Notifications may have been allowed or blocked in System Settings since last time.
            await notifier.check()
            let sings = singer.ask(works: Set(news.map(\.work)), soundOn: teamSound) == .sing
            guard notifier.ready, await notifier.send(news, sings: sings) else {
                return singer.perform(withSound: sings)
            }
            // The movement starts with the sound, when macOS says it showed it (`onTeam`).
            // If it doesn't, the movement starts here.
            try? await Task.sleep(for: .milliseconds(250))
            singer.perform()
        }
    }

    private func announce(_ change: Change) {
        func notifies(_ run: Run) -> Bool { follow(run.repo)?.notifies(.runs) == true }
        switch change {
        case .started(let run):
            log.notice("started \(run.id, privacy: .public)")
            if notifyStart, notifies(run) { notifier.send(run) }
        case .finished(let run):
            log.notice("finished \(run.id, privacy: .public) \(run.conclusion ?? "", privacy: .public)")
            if notifyFinish, notifies(run) { notifier.send(run) }
            showResult(run)
        }
    }

    private func showResult(_ run: Run) {
        ended.removeAll { $0.id == run.id }
        ended.append(run)
        Task {
            try? await Task.sleep(for: .seconds(6))
            ended.removeAll { $0.id == run.id }
        }
    }
}

func openRun(_ url: URL) {
    guard url.scheme == "https", url.host() == "github.com" else { return }
    NSWorkspace.shared.open(url)
}
