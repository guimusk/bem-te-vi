import AppKit
import SwiftUI

/// The panel in a window of its own, opened from the Dock: it stays in sight, on another display for example.
@MainActor
final class PanelWindow {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    func show() {
        let window = window ?? make()
        self.window = window
        applyLook()
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func applyLook() { window?.appearance = model.look.appearance }

    /// As tall as what it shows, like the panel under the menu bar icon. The top stays where it is.
    private func fit(_ height: Double) {
        guard let window else { return }
        let content = NSRect(x: 0, y: 0, width: PanelView.width, height: height)
        var frame = window.frameRect(forContentRect: content)
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        // Near the bottom of the screen, it grows upwards.
        if let screen = window.screen?.visibleFrame, frame.minY < screen.minY {
            frame.origin.y = min(screen.minY, screen.maxY - frame.height)
        }
        guard frame != window.frame else { return }
        let still = !window.isVisible || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if still { return window.setFrame(frame, display: true) }
        NSAnimationContext.runAnimationGroup {
            $0.duration = Motion.seconds
            // The closest to `Motion.change`: window animations have no springs.
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.8, 0.3, 1)
            window.animator().setFrame(frame, display: true)
        }
    }

    private func make() -> NSWindow {
        let panel = PanelView().fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: Double.self) {
                $0.size.height
            } action: { [weak self] in
                self?.fit($0)
            }
            // While the window is still growing, what doesn't fit yet is cut at the bottom, never at the top.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        let host = NSHostingController(rootView: panel.environment(model))
        // The window follows the content itself, in `fit`: macOS would jump to the new height.
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Bem-te-vi"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        // Opens where the person left it. By itself, macOS only does it for windows that can be resized.
        if !window.setFrameUsingName("panel", force: true) { window.center() }
        window.setFrameAutosaveName("panel")
        return window
    }
}
