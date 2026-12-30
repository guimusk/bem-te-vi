import AppKit
import SwiftUI

/// The analytics have a window of their own. What they read stops with it.
@MainActor
final class AnalyticsWindow: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    func show() {
        let window = window ?? make()
        self.window = window
        applyLook()
        // Opened from the menu bar, the window would come up behind the other apps.
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func applyLook() { window?.appearance = model.look.appearance }

    /// Without its view, nothing else is asked of GitHub.
    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
        model.watchesToday = false
    }

    private func make() -> NSWindow {
        // The app may have been open for days.
        model.analytics.day = Calendar.current.startOfDay(for: .now)
        let host = NSHostingController(rootView: AnalyticsView().environment(model))
        // The content goes under the title bar: SwiftUI would leave room for it.
        host.safeAreaRegions = []
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Análises do Bem-te-vi"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(AnalyticsView.size)
        window.contentMinSize = AnalyticsView.smallest
        if !window.setFrameUsingName("analytics", force: true) { window.center() }
        window.setFrameAutosaveName("analytics")
        return window
    }
}
