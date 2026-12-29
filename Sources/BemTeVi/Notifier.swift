import AppKit
import BirdCore
import OSLog
@preconcurrency import UserNotifications

@MainActor @Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private(set) var blocked = false
    /// macOS has said that notifications can be shown.
    private(set) var ready = false
    /// Called when a notification the bird moves along with appears on screen.
    @ObservationIgnored var onShow: (Cue) -> Void = { _ in }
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

    /// False if macOS refused the notification. Without `sound` it comes up quietly.
    func send(_ run: Run, sound: Bool) async -> Bool {
        let content = UNMutableNotificationContent()
        let repo = run.repo.split(separator: "/").last.map(String.init) ?? run.repo
        if run.isFinished {
            content.title = "\(repo): \(run.statusText.lowercased()) em \(Words.duration(run.duration))"
        } else {
            content.title = "\(repo): \(run.isRunning ? "começou a rodar" : "entrou na fila")"
        }
        content.body = "\(run.workflow) · \(run.branch)"
        content.userInfo = ["url": run.url.absoluteString]
        // Same identifier: the end's notification replaces the start's, without piling up.
        return await add(content, id: run.id, cue: run.cue, sound: sound)
    }

    func send(_ news: [TeamEvent], cue: Cue, sound: Bool) async -> Bool {
        guard let text = Team.headline(news), let last = news.last else { return false }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.threadIdentifier = "team"
        content.userInfo = ["url": last.url.absoluteString]
        return await add(content, id: "team-\(last.id)", cue: cue, sound: sound)
    }

    func sendTest(sound: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = "Os avisos estão funcionando"
        content.body = "É assim que o bem-te-vi conta o que a equipe sobe."
        _ = await add(content, id: "test", cue: .commit, sound: sound)
        await check()
    }

    private func add(_ content: UNMutableNotificationContent, id: String, cue: Cue?, sound: Bool) async -> Bool {
        if let cue {
            content.userInfo["cue"] = cue.rawValue
            if sound { content.sound = UNNotificationSound(named: UNNotificationSoundName(cue.file)) }
        }
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            return true
        } catch {
            log.error("notification: \(error.localizedDescription, privacy: .public)")
            return false
        }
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
        let name = notification.request.content.userInfo["cue"] as? String
        if let cue = name.flatMap(Cue.init) { await MainActor.run { onShow(cue) } }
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
