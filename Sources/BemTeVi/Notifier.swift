import AppKit
import BirdCore
import OSLog
@preconcurrency import UserNotifications

@MainActor @Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private(set) var blocked = false
    /// macOS has said that notifications can be shown.
    private(set) var ready = false
    /// Called when a team notification appears on screen.
    @ObservationIgnored var onTeam: () -> Void = {}
    private nonisolated static let team = "team"
    @ObservationIgnored private let log = Logger(subsystem: "io.github.guimusk.bem-te-vi", category: "notifications")
    @ObservationIgnored private lazy var center = UNUserNotificationCenter.current()

    func askPermission() {
        center.delegate = self
        Task {
            do { _ = try await center.requestAuthorization(options: [.alert, .sound]) } catch {
                log.error("notification permission: \(error.localizedDescription, privacy: .public)")
            }
            await check()
        }
    }

    func check() async {
        let status = await center.notificationSettings().authorizationStatus
        log.notice("notifications: status \(status.rawValue)")
        ready = status == .authorized || status == .provisional
        blocked = !ready
    }

    /// macOS only asks once. After a "no", the way is System Settings.
    func unblock() {
        Task {
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                askPermission()
            } else {
                openSystemSettings()
            }
        }
    }

    func send(_ run: Run, silent: Bool) {
        let content = UNMutableNotificationContent()
        let repo = run.repo.split(separator: "/").last.map(String.init) ?? run.repo
        if run.isFinished {
            content.title = "\(repo): \(run.statusText.lowercased()) em \(Words.duration(run.duration))"
            if run.outcome == .failure, !silent { content.sound = .default }
        } else {
            content.title = "\(repo): \(run.isRunning ? "começou a rodar" : "entrou na fila")"
        }
        content.body = "\(run.workflow) · \(run.branch)"
        content.userInfo = ["url": run.url.absoluteString]
        // Same identifier: the end's notification replaces the start's, without piling up.
        center.add(UNNotificationRequest(identifier: run.id, content: content, trigger: nil))
    }

    /// False if macOS refused the notification.
    func send(_ news: [TeamEvent], sings: Bool) async -> Bool {
        guard let text = Team.headline(news), let last = news.last else { return false }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.threadIdentifier = Self.team
        content.userInfo = ["url": last.url.absoluteString]
        if sings { content.sound = UNNotificationSound(named: UNNotificationSoundName(Singer.sound)) }
        let request = UNNotificationRequest(identifier: "\(Self.team)-\(last.id)", content: content, trigger: nil)
        do {
            try await center.add(request)
            return true
        } catch {
            log.error("team notification: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Goes as a team notification, so the bird moves along with it.
    func sendTest(sings: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = "Os avisos estão funcionando"
        content.body = "É assim que o bem-te-vi conta o que a equipe sobe."
        content.threadIdentifier = Self.team
        if sings { content.sound = UNNotificationSound(named: UNNotificationSoundName(Singer.sound)) }
        do {
            try await center.add(UNNotificationRequest(identifier: "test", content: content, trigger: nil))
        } catch { log.error("test notification: \(error.localizedDescription, privacy: .public)") }
        await check()
    }

    private func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if notification.request.content.threadIdentifier == Self.team { await MainActor.run { onTeam() } }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let text = response.notification.request.content.userInfo["url"] as? String,
            let url = URL(string: text)
        else { return }
        await MainActor.run { openRun(url) }
    }
}
