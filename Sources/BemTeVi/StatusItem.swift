import AppKit
import BirdCore
import BirdKit
import SwiftUI

/// The menu bar icon: the bird and, when there is something to say, the CI status beside it.
/// Made in AppKit because `MenuBarExtra` freezes animations, and swapping frames inside it takes about 11% of the CPU.
/// On every frame macOS takes a new picture of the button for each display, so the button is as simple as possible:
/// a single image, with the text already drawn, and a fixed width.
@MainActor
final class StatusItem: NSObject {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var spinner: Timer?
    private var frame = 0
    private var scene = Scene(symbol: "", title: "", spins: false)
    private var acting: Timer?

    private struct Scene: Equatable { var symbol: String, title: String, spins: Bool }

    init(model: AppModel) {
        self.model = model
        super.init()
        let host = NSHostingController(rootView: PanelView().environment(model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageOnly
        watch()
    }

    #if DEBUG
    /// Draws the menu bar icon to an image, without recording the screen.
    static func photo(_ symbol: String, _ title: String, pose: Pose) -> NSImage {
        image(symbol, title, degrees: 0, pose: pose)
    }
    func click() { item.button?.performClick(nil) }
    #endif

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Redraws when something the icon uses changes.
    private func watch() {
        withObservationTracking {
            draw()
        } onChange: { [weak self] in
            Task { @MainActor in self?.watch() }
        }
    }

    private func draw() {
        let icon = model.monitor.icon
        let step = model.stepInBar ? model.monitor.currentStep : nil
        var label = ""
        var symbol = ""
        var title = ""
        switch icon {
        case .busy(let count):
            symbol = Self.spinSymbol
            title = "\(count)"
            label = "CI: \(count) rodando"
            if count == 1, let step {
                title = Words.short(step, 14)
                label += ", \(step)"
            }
        case .loading: (symbol, label) = ("ellipsis.circle", "CI: lendo o GitHub")
        case .idle: label = "CI: nada rodando"
        case .failed: (symbol, label) = ("xmark.octagon.fill", "CI: nada rodando, a última falhou")
        case .unknown where model.monitor.repos.isEmpty: label = "nenhum repositório na lista"
        case .unknown: (symbol, label) = ("questionmark.circle.dashed", "CI: situação desconhecida")
        }
        // For a few seconds after the end, the result takes the animation's place.
        if let flash = model.flash, icon != .unknown {
            switch flash {
            case .success:
                symbol = "checkmark.circle.fill"
                label += ". A última passou"
            case .failure:
                symbol = "xmark.octagon.fill"
                label += ". A última falhou"
            case .cancelled:
                symbol = "slash.circle.fill"
                label += ". A última foi cancelada"
            case .other:
                symbol = "minus.circle"
                label += ". A última terminou"
            }
        }
        let spins =
            symbol == Self.spinSymbol && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        item.button?.toolTip = "Bem-te-vi. \(label)"
        item.button?.setAccessibilityLabel("Bem-te-vi. \(label)")
        let next = Scene(symbol: symbol, title: title, spins: spins)
        let performing = model.singer.started != nil
        if performing != (acting != nil) { performing ? startActing() : stopActing() }
        guard next != scene || item.button?.image == nil else { return }
        scene = next
        paint()
        spins ? startSpinning() : stopSpinning()
    }

    private func paint() {
        let pose = model.singer.pose(at: .now, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let image = Self.image(
            scene.symbol, scene.title, degrees: Double(frame) * 180 / Double(Self.frameCount), pose: pose)
        // Changing the width lays out the whole menu bar again: only when needed.
        if item.length != image.size.width + 12 { item.length = image.size.width + 12 }
        item.button?.image = image
    }

    // MARK: - Song

    private func startActing() {
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.paint() }
        }
        RunLoop.main.add(timer, forMode: .common)
        acting = timer
        paint()
    }

    private func stopActing() {
        acting?.invalidate()
        acting = nil
        paint()
    }

    // MARK: - Spin

    private static let spinSymbol = "arrow.triangle.2.circlepath"
    /// The symbol repeats every half turn: these frames are enough for the full spin.
    private static let frameCount = 12

    private func startSpinning() {
        guard spinner == nil else { return }
        let timer = Timer(timeInterval: 0.16, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.frame = (self.frame + 1) % Self.frameCount
                // During the song, the other timer does the drawing.
                if self.acting == nil { self.paint() }
            }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        spinner = timer
    }

    private func stopSpinning() {
        spinner?.invalidate()
        spinner = nil
        frame = 0
    }

    private static func image(_ name: String, _ title: String, degrees: Double, pose: Pose) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let symbol =
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) ?? NSImage()
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let text = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.black])
        let textSize = text.size()
        let bird = 19.0
        let height = 19.0
        let iconWidth = name.isEmpty ? 0 : 20.0
        let start = name.isEmpty ? bird : bird + 5
        let size = NSSize(width: start + iconWidth + (title.isEmpty ? 0 : 4 + ceil(textSize.width)), height: height)
        let paint = {
            if let context = NSGraphicsContext.current?.cgContext {
                context.saveGState()
                context.translateBy(x: 0, y: height)
                context.scaleBy(x: 1, y: -1)
                BirdDrawing.glyph(pose, in: context, side: bird, color: .black)
                context.restoreGState()
            }
            guard !name.isEmpty else { return }
            text.draw(at: NSPoint(x: start + iconWidth + 4, y: (height - textSize.height) / 2))
            let turn = NSAffineTransform()
            turn.translateX(by: start + iconWidth / 2, yBy: height / 2)
            turn.rotate(byDegrees: -degrees)
            turn.concat()
            symbol.draw(
                in: NSRect(
                    x: -symbol.size.width / 2, y: -symbol.size.height / 2,
                    width: symbol.size.width, height: symbol.size.height))
        }
        // Draws once, for standard and Retina displays, instead of on every frame.
        let image = NSImage(size: size)
        for scale in [1.0, 2.0] {
            guard
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                    bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                    bitsPerPixel: 0)
            else { continue }
            bitmap.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            paint()
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(bitmap)
        }
        image.isTemplate = true
        return image
    }
}
