import AppKit
import SwiftUI

/// The settings have a window of their own: the panel closes at any click outside it.
@MainActor
final class SettingsWindow {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    func show(_ tab: SettingsTab? = nil) {
        if let tab { model.settingsTab = tab }
        let window = window ?? make()
        self.window = window
        if !window.isVisible { window.center() }
        applyLook()
        // Opened from the menu bar, the window would come up behind the other apps.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Brings it back to the front, if it is open.
    func raise() {
        guard let window, window.isVisible else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func applyLook() { window?.appearance = model.look.appearance }

    private func make() -> NSWindow {
        let host = NSHostingController(rootView: SettingsView().environment(model))
        // The content goes under the title bar and the window has one size: SwiftUI would add the bar's height to it.
        host.safeAreaRegions = []
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.title = "Ajustes do Bem-te-vi"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.setContentSize(SettingsView.size)
        return window
    }
}
