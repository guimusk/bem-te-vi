import BirdCore
import BirdKit
import Network
import OSLog
import SwiftUI

@main
struct BemTeViApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The app lives in its menu bar icon and in the Dock.
    // This empty scene is here so macOS creates the Edit menu, for pasting in text fields.
    var body: some Scene {
        // Command+comma opens our own window instead of the empty one.
        Settings { EmptyView() }.commands {
            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") { delegate.openSettings() }.keyboardShortcut(",")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItem?
    private var settings: SettingsWindow?
    private var panel: PanelWindow?
    private var analytics: AnalyticsWindow?
    private var model: AppModel?

    func openSettings() { settings?.show() }

    /// Nothing stays slow or paused without someone to put it back.
    func applicationWillTerminate(_ notification: Notification) { model?.load.restoreAll() }

    private var goodbye: DispatchSourceSignal?
    /// Closed by a command, macOS wouldn't call the one above.
    private func listenForGoodbye() {
        // Not ignored, which the programs this one starts would inherit.
        signal(SIGTERM) { _ in }
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        source.activate()
        goodbye = source
    }

    /// A click on the Dock icon, or opening the app again from the Finder or Spotlight: with the menu bar icon
    /// hidden behind the notch, there would be no other way in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel?.show()
        return false
    }

    /// What the Dock icon's menu has besides what macOS puts there.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Abrir o painel", action: #selector(openPanel), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Análises", action: #selector(openAnalytics), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Ajustes…", action: #selector(openSettingsFromDock), keyEquivalent: "").target = self
        return menu
    }

    @objc private func openPanel() { panel?.show() }
    @objc private func openAnalytics() { analytics?.show() }
    @objc private func openSettingsFromDock() { openSettings() }

    /// The icon in the Dock and, on it, how many runs are going or waiting.
    private func watchDock() {
        guard let model else { return }
        withObservationTracking {
            let policy: NSApplication.ActivationPolicy = model.inDock ? .regular : .accessory
            if NSApp.activationPolicy() != policy {
                NSApp.setActivationPolicy(policy)
                // Leaving the Dock sends every window of the app to the back.
                if policy == .accessory, NSApp.isActive { settings?.raise() }
            }
            let count = model.monitor.active.count
            NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchDock() }
        }
    }

    /// macOS says so in the event that opened the app.
    private var openedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        listenForGoodbye()
        let model = AppModel()
        self.model = model
        let item = StatusItem(model: model)
        statusItem = item
        let settings = SettingsWindow(model: model)
        self.settings = settings
        model.openSettings = { [weak settings] in settings?.show() }
        let panel = PanelWindow(model: model)
        self.panel = panel
        let analytics = AnalyticsWindow(model: model)
        self.analytics = analytics
        model.openAnalytics = { [weak analytics] in analytics?.show() }
        model.onLook = { [weak settings, weak panel, weak analytics] in
            settings?.applyLook()
            analytics?.applyLook()
            panel?.applyLook()
        }
        watchDock()
        // An app in the Dock opens with a window, except when it is the Mac opening it.
        var opens = model.inDock && !openedAtLogin
        #if DEBUG
        // The demo's own panel takes its place.
        if UserDefaults.standard.string(forKey: "panel") != nil { opens = false }
        #endif
        if opens { panel.show() }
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
    let commitsMonitor: CommitsMonitor
    let reader: AnalyticsReader
    let usage: UsageMonitor
    let load: LoadMonitor
    let singer = Singer()
    let translator = Translator()

    /// The projects on the list, and what to show and announce about each.
    private(set) var follows: [Follow]
    /// The choices of a project taken off the list, in case it comes back before the app quits.
    @ObservationIgnored private var setAside: [String: Follow] = [:]

    /// Notify when a teammate pushes something.
    var notifyTeam: Bool { didSet { store.set(notifyTeam, forKey: "notifyTeam") } }
    /// The sounds that were turned off. Their notifications still come, quietly.
    var muted: Set<Cue> { didSet { store.set(MutedCues.names(muted), forKey: "mutedSounds") } }
    var includeMine: Bool {
        didSet {
            store.set(includeMine, forKey: "includeMine")
            team.setIncludeMine(includeMine)
        }
    }
    var notifyStart: Bool { didSet { store.set(notifyStart, forKey: "notifyStart") } }
    var finishAlert: FinishAlert { didSet { store.set(finishAlert.rawValue, forKey: "finishAlert") } }
    var quiet: QuietHours {
        didSet {
            store.set(quiet.isOn, forKey: "quiet")
            store.set(quiet.from, forKey: "quietFrom")
            store.set(quiet.to, forKey: "quietTo")
        }
    }
    /// Translates what is in English when an item is opened.
    var translates: Bool { didSet { store.set(translates, forKey: "translates") } }
    /// Shows the app in the Dock too. The menu bar icon is always there.
    var inDock: Bool { didSet { store.set(inDock, forKey: "inDock") } }
    var look: Look {
        didSet {
            store.set(look.rawValue, forKey: "look")
            onLook()
        }
    }
    /// The tab on screen, kept while the app is open.
    var settingsTab = SettingsTab.general
    private(set) var account = Account.checking
    /// What the analytics are showing.
    var analytics = AnalyticsChoice()
    /// The analytics are on today's chart, which needs the count even when the panel doesn't show it.
    @ObservationIgnored var watchesToday = false {
        didSet { if watchesToday != oldValue { followCommits() } }
    }
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var openAnalytics: () -> Void = {}
    @ObservationIgnored var onLook: () -> Void = {}
    @ObservationIgnored private let me: @Sendable () async throws -> String

    /// The coding agents whose tokens are counted. None at first: it reads files the person never pointed the app to.
    var aiTools: Set<AITool> {
        didSet {
            guard aiTools != oldValue else { return }
            if store.string(forKey: "demo") == nil { store.set(aiTools.map(\.rawValue).sorted(), forKey: "aiTools") }
            usage.set(aiTools)
        }
    }
    /// Shows who weighs on the Mac. Off at first: it looks at every program that is open.
    var readsLoad: Bool {
        didSet {
            keep(readsLoad, "readsLoad")
            load.set(readsLoad)
        }
    }
    /// Says so in the menu bar and in the panel.
    var warnsHeat: Bool { didSet { keep(warnsHeat, "warnsHeat") } }
    /// Offers to slow a task down. Without it, the app only shows them.
    var slowsTasks: Bool {
        didSet {
            keep(slowsTasks, "slowsTasks")
            if !slowsTasks { load.restoreAll() }
        }
    }
    /// Offers to pause one too. Off at first: what is paused doesn't answer until it goes on.
    var pausesTasks: Bool {
        didSet {
            keep(pausesTasks, "pausesTasks")
            if !pausesTasks { load.restoreAll() }
        }
    }
    enum TaskPower: CaseIterable { case show, slow, pause }
    var taskPower: TaskPower {
        get { !slowsTasks ? .show : pausesTasks ? .pause : .slow }
        set { (slowsTasks, pausesTasks) = (newValue != .show, newValue == .pause) }
    }
    var isHot: Bool { load.isOn && warnsHeat && load.heat.matters }
    /// The demo's choices can't stay for the next time.
    private func keep(_ value: Bool, _ key: String) {
        if store.string(forKey: "demo") == nil { store.set(value, forKey: key) }
    }
    /// The app the person was in before opening the panel, which puts this one in front.
    @ObservationIgnored private var front: Int32?

    /// Shows the step's name beside the icon. Off at first: when it doesn't fit, macOS hides the whole icon.
    var stepInBar: Bool { didSet { store.set(stepInBar, forKey: "stepInBar") } }
    /// How the CI appears together with the bird.
    var barStyle: BarStyle { didSet { store.set(barStyle.rawValue, forKey: "barStyle") } }
    /// What to show about the commits, in the panel and in the menu bar.
    var commits: CommitsChoice {
        didSet {
            guard commits != oldValue else { return }
            // The demo's people are made up: they can't stay for the next time.
            if store.string(forKey: "demo") == nil { store.set(try? JSONEncoder().encode(commits), forKey: "commits") }
            followCommits()
        }
    }
    private func followCommits() {
        commitsMonitor.set(
            isOn: commits.isShown || commits.inBar || watchesToday, outside: commits.readsOutside,
            opened: commits.likeGitHub)
    }
    /// Runs that ended a few seconds ago: the icon still shows their result.
    private(set) var ended: [Run] = []

    init() {
        store.register(defaults: ["notifyStart": true, "notifyTeam": true, "inDock": true, "translates": true])
        store.register(defaults: ["warnsHeat": true, "slowsTasks": true])
        warnsHeat = store.bool(forKey: "warnsHeat")
        slowsTasks = store.bool(forKey: "slowsTasks")
        pausesTasks = store.bool(forKey: "pausesTasks")
        notifyTeam = store.bool(forKey: "notifyTeam")
        muted = MutedCues.read(
            saved: store.stringArray(forKey: "mutedSounds"), teamSound: store.object(forKey: "teamSound") as? Bool)
        let mine = store.bool(forKey: "includeMine")
        includeMine = mine
        stepInBar = store.bool(forKey: "stepInBar")
        barStyle = BarStyle(saved: store.string(forKey: "barStyle"))
        notifyStart = store.bool(forKey: "notifyStart")
        finishAlert = FinishAlert(
            saved: store.string(forKey: "finishAlert"), before: store.object(forKey: "notifyFinish") as? Bool)
        let standard = QuietHours()
        quiet = QuietHours(
            isOn: store.bool(forKey: "quiet"), from: store.object(forKey: "quietFrom") as? Int ?? standard.from,
            to: store.object(forKey: "quietTo") as? Int ?? standard.to)
        inDock = store.bool(forKey: "inDock")
        translates = store.bool(forKey: "translates")
        look = store.string(forKey: "look").flatMap(Look.init) ?? .system
        let commits =
            store.data(forKey: "commits").flatMap { try? JSONDecoder().decode(CommitsChoice.self, from: $0) }
            ?? CommitsChoice()
        #if DEBUG
        if let scene = store.string(forKey: "demo") {
            let choice = DemoSource.commits(store)
            self.commits = choice
            let demo = DemoSource(scene: scene)
            usage = DemoSource.usage(store)
            aiTools = usage.tools
            load = DemoSource.load(store)
            readsLoad = load.isOn
            me = { try await demo.me() }
            let follows = scene == "empty" ? [] : DemoSource.follows
            self.follows = follows
            monitor = Monitor(repos: Self.withRuns(follows), source: demo)
            team = TeamMonitor(follows: follows, source: demo)
            catalog = Catalog(source: demo)
            details = DetailsReader(source: demo)
            reader = AnalyticsReader(repos: follows.map(\.repo), source: demo)
            commitsMonitor = CommitsMonitor(
                follows: follows, source: demo, outside: choice.readsOutside, opened: choice.likeGitHub)
            commitsMonitor.start()
            team.onNews = { [weak self] in self?.announce($0) }
            team.start()
            monitor.onChange = { [weak self] change in self?.announce(change) }
            monitor.start()
            return
        }
        #endif
        let follows = FollowList.read(
            saved: store.data(forKey: "follows"), names: store.stringArray(forKey: "repos"))
        self.follows = follows
        let tools = Set((store.stringArray(forKey: "aiTools") ?? []).compactMap(AITool.init))
        aiTools = tools
        usage = UsageMonitor(
            tools: tools,
            claude: Bundle.main.resourceURL.map {
                ClaudeLink(source: $0.appending(path: "claude-extension").path(percentEncoded: false))
            })
        let readsLoad = store.bool(forKey: "readsLoad")
        self.readsLoad = readsLoad
        load = LoadMonitor(
            isOn: readsLoad, slowed: store.stringArray(forKey: "slowed") ?? [],
            paused: store.stringArray(forKey: "paused") ?? [],
            save: { UserDefaults.standard.set($0, forKey: "slowed") },
            savePaused: { UserDefaults.standard.set($0, forKey: "paused") })
        let source = GitHubClient()
        me = { try await source.me() }
        monitor = Monitor(repos: Self.withRuns(follows), source: source)
        team = TeamMonitor(follows: follows, source: source, includeMine: mine)
        catalog = Catalog(source: source)
        details = DetailsReader(source: source)
        reader = AnalyticsReader(repos: follows.map(\.repo), source: source)
        self.commits = commits
        commitsMonitor = CommitsMonitor(
            follows: follows, source: source, isOn: commits.isShown || commits.inBar, outside: commits.readsOutside,
            opened: commits.likeGitHub)
        team.onNews = { [weak self] in self?.announce($0) }
        monitor.onChange = { [weak self] change in self?.announce(change) }
        // Without this, macOS delays the requests of a windowless app by several minutes. The Mac can still sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Following the CI")
        network.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.monitor.setOnline(online)
                self?.team.setOnline(online)
                self?.commitsMonitor.setOnline(online)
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
        commitsMonitor.start()
        usage.start()
        followFront()
        load.start()
    }

    private func followFront() {
        let workspace = NSWorkspace.shared
        front = workspace.frontmostApplication?.processIdentifier
        workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            MainActor.assumeIsolated { if pid != getpid() { self?.front = pid } }
        }
        load.hands = { [weak self] in Hands(front: self?.front, listening: Singer.listening) }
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
        commitsMonitor.setFollows(new)
        reader.setRepos(new.map(\.repo))
        if let repo = analytics.scope.repo, follow(repo) == nil { analytics.scope.repo = nil }
    }

    private static func withRuns(_ follows: [Follow]) -> [String] { follows.filter { $0.sees(.runs) }.map(\.repo) }

    // MARK: - Settings

    func checkAccount() async {
        account = .checking
        // A task of its own: changing tabs halfway would show an error nobody caused.
        let request = Task { [me] in try await me() }
        do { account = .ready(try await request.value) } catch {
            account = .failed(error as? FetchError ?? .unreachable)
        }
    }

    /// The same way a real one goes, so what the person sees and hears is what they will get.
    func testAlert() {
        Task {
            await notifier.sendTest()
            singer.perform(.commit, withSound: isHeard(.commit) && (notifier.blocked || notifier.allowsSound))
        }
    }

    private func isHeard(_ cue: Cue) -> Bool { !muted.contains(cue) && !quiet.covers(.now) }

    /// The projects stay, and so does opening with the Mac, which macOS keeps.
    func resetSettings() {
        notifyTeam = true
        muted = []
        includeMine = false
        notifyStart = true
        finishAlert = .always
        quiet = QuietHours()
        look = .system
        inDock = true
        translates = true
        stepInBar = false
        barStyle = BarStyle(saved: nil)
        commits.reset()
        aiTools = []
        if usage.isLinked { usage.link(false) }
        readsLoad = false
        warnsHeat = true
        taskPower = .slow
    }

    // MARK: - News

    /// Counts and run ids only: repository names stay out of the system log. To look at it later:
    /// log show --predicate 'subsystem == "io.github.guimusk.bem-te-vi"' --info
    @ObservationIgnored private let log = Logger(subsystem: "io.github.guimusk.bem-te-vi", category: "ci")

    private func announce(_ news: [TeamEvent]) {
        log.notice("team news: \(news.count)")
        guard notifyTeam, let cue = news.map(\.cue).max() else { return }
        tell(cue, works: Set(news.map(\.work))) { [notifier] in await notifier.send(news) }
    }

    private func announce(_ change: Change) {
        func notifies(_ run: Run) -> Bool { follow(run.repo)?.notifies(.runs) == true }
        switch change {
        case .started(let run):
            log.notice("started \(run.id, privacy: .public)")
            if notifyStart, notifies(run) { tell(run) }
        case .finished(let run):
            log.notice("finished \(run.id, privacy: .public) \(run.conclusion ?? "", privacy: .public)")
            if finishAlert.wants(run.outcome), notifies(run) { tell(run) }
            showResult(run)
        }
    }

    private func tell(_ run: Run) {
        guard let cue = run.cue else {
            // Neither good nor bad news: only the words.
            Task { [notifier] in await notifier.send(run) }
            return
        }
        tell(cue) { [notifier] in await notifier.send(run) }
    }

    /// Notifies and moves the bird, with or without the sound. `send` answers whether macOS took the notification.
    private func tell(_ cue: Cue, works: Set<String> = [], send: @escaping () async -> Bool) {
        Task {
            // Notifications may have been allowed or blocked in System Settings since last time.
            await notifier.check()
            var sound = false
            if case .sound(let wait) = singer.ask(cue, works: works, soundOn: isHeard(cue)) {
                sound = true
                // The one before it, less important, gets to finish.
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            }
            // Without the notification, the bird is all there is to see and hear.
            if notifier.ready, await send() { sound = sound && notifier.allowsSound }
            singer.perform(cue, withSound: sound)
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
    guard Links.opens(url) else { return }
    NSWorkspace.shared.open(url)
}
