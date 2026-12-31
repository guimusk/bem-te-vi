import AppKit
import BirdCore
import BirdKit
import SwiftUI

/// The menu bar icon: the bird and, together with it, the CI status in the style the person picked.
/// Made in AppKit because `MenuBarExtra` freezes animations, and swapping frames inside it takes about 11% of the CPU.
/// On every frame macOS takes a new picture of the button for each display. So the button is a single image, its width
/// rarely changes, and `BarAnimator` says when the next frame is due: when nothing moves, nothing is drawn.
@MainActor
final class StatusItem: NSObject {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var animator = BarAnimator()
    private var clock: Timer?
    /// What is on screen now, so the same picture is never sent twice.
    private var painted: BarFrame?
    private var paintedSign: BarSign?
    private var displayAsleep = false

    private static let height = 22.0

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
        listen()
        watch()
    }

    #if DEBUG
    func click() { item.button?.performClick(nil) }
    #endif

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        NSApp.activate()
        popover.appearance = model.look.appearance
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: - What to show

    /// Redraws when something the icon uses changes.
    private func watch() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.watch() }
        }
    }

    /// Changes that don't come from the model: motion preferences, energy and a sleeping display.
    private func listen() {
        let workspace = NSWorkspace.shared.notificationCenter
        func on(
            _ name: Notification.Name, from center: NotificationCenter, _ act: @escaping @MainActor (StatusItem) -> Void
        ) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    act(self)
                    self.update()
                }
            }
        }
        on(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, from: workspace) { _ in }
        on(NSWorkspace.screensDidSleepNotification, from: workspace) { $0.displayAsleep = true }
        on(NSWorkspace.screensDidWakeNotification, from: workspace) { $0.displayAsleep = false }
        on(.NSProcessInfoPowerStateDidChange, from: .default) { _ in }
    }

    private func update() {
        var (scene, label) = situation()
        let sign = sign
        switch sign {
        case .hot: label += ". O Mac está quente"
        case .low(let low):
            label += ". \(low.tool.name): resta \(low.left)% \(Words.ofWindow(low.window.minutes))"
            // One number at a time.
            if scene.items.isEmpty, model.commits.inBar { scene.title = "" }
        case .paused(let name): label += ". \(name): pausado"
        case nil: break
        }
        animator.calm = displayAsleep || Self.reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
        animator.show(scene, style: model.barStyle, now: Self.now)
        item.button?.toolTip = "Bem-te-vi. \(label)"
        item.button?.setAccessibilityLabel("Bem-te-vi. \(label)")
        paint()
    }

    /// One at a time: a hot Mac comes before a limit, and a limit before what is paused.
    private var sign: BarSign? {
        model.isHot ? .hot : model.usage.low.map(BarSign.low) ?? model.load.pausedTask.map { .paused($0.name) }
    }

    private func situation() -> (BarScene, String) {
        let monitor = model.monitor
        let icon = monitor.icon
        guard !model.follows.isEmpty else { return (BarScene(), "Nenhum projeto na lista") }
        guard !monitor.repos.isEmpty else {
            if model.notice?.blind == true { return (BarScene(mark: .unknown), "Situação desconhecida") }
            return (BarScene(), "De olho na equipe")
        }
        let ended = model.ended
        // A result that has just arrived is shown even if another repository can't be read.
        if ended.isEmpty || monitor.notice?.blind == true {
            if icon == .loading { return (BarScene(waking: true), "CI: lendo o GitHub") }
            if icon == .unknown { return (BarScene(mark: .unknown), "CI: situação desconhecida") }
        }
        let runs = Rules.lineup(active: monitor.active, ended: ended)
        var scene = BarScene(
            items: runs.map { run in
                let progress = monitor.progress[run.id]
                return BarItem(
                    id: run.id, done: progress?.done ?? 0, total: progress?.total ?? 0,
                    reached: progress?.fraction ?? 0, running: run.isRunning,
                    outcome: run.isFinished ? run.outcome.mark : nil)
            })
        var label = "CI: nada rodando"
        switch icon {
        case .busy(let count):
            let running = monitor.active.count(where: \.isRunning)
            label = "CI: \(Words.load(running: running, queued: count - running))"
            if count == 1, model.stepInBar, let step = monitor.currentStep {
                scene.title = Words.short(step, 14)
                label += ", \(step)"
            }
        case .failed:
            scene.mark = .failed
            label += ", a última falhou"
        case .unknown:
            scene.mark = .unknown
            label = "CI: situação desconhecida"
        case .loading: label = "CI: lendo o GitHub"
        case .idle: break
        }
        // Only the commits, and only while there is nothing about the CI to show.
        if model.commits.inBar, model.commitsMonitor.isReady(at: .now, for: model.commits), scene.items.isEmpty,
            scene.mark == nil
        {
            let board = model.board(now: .now)
            scene.title = "\(board.total)"
            label += ". \(board.words(board.total)) hoje"
        }
        // Same priority as the drawing: a failure is not hidden behind a success.
        if icon != .failed, let last = ended.last {
            let failed = ended.contains { $0.outcome == .failure } && last.outcome != .failure
            label += failed ? ". Uma falhou" : ". A última \(last.outcome.words)"
        }
        return (scene, label)
    }

    // MARK: - Frames

    private static var now: Double { ProcessInfo.processInfo.systemUptime }
    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func paint() {
        let now = Self.now
        let frame = animator.frame(at: now)
        let singing = model.singer.current != nil
        let still = Self.reduceMotion
        let sign = sign
        if singing || frame != painted || sign != paintedSign {
            let image = Self.image(
                frame, pose: singing ? model.singer.pose(at: .now, reduceMotion: still) : nil, sign: sign)
            // Changing the width lays out the whole menu bar again: only when needed.
            if item.length != image.size.width + 8 { item.length = image.size.width + 8 }
            item.button?.image = image
            painted = singing ? nil : frame
            paintedSign = sign
        }
        clock?.invalidate()
        clock = nil
        let next = singing && !still && !displayAsleep ? 1.0 / 30 : animator.nextFrame(after: now)
        guard let next else { return }
        let timer = Timer(timeInterval: next, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.paint() }
        }
        // Any later and it would wake up with the gesture already halfway through.
        timer.tolerance = min(next * 0.1, 0.05)
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// The sign goes after the bird, whatever the CI is doing.
    static func image(_ frame: BarFrame, pose: Pose? = nil, sign: BarSign? = nil) -> NSImage {
        var size = BarDrawing.size(frame, height: height)
        let bird = size.width
        let sign = sign.map { SignDrawing($0) }
        if let sign { size.width += SignDrawing.gap + sign.width }
        if frame.colored || sign != nil {
            // In color macOS doesn't paint it for us: each menu bar asks for the drawing in its own tone.
            let image = NSImage(size: size, flipped: true) { _ in
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                let dark = isDark(.currentDrawing())
                BarDrawing.draw(frame, in: context, height: height, palette: .colors(dark: dark), pose: pose)
                sign?.draw(at: bird + SignDrawing.gap, height: height, dark: dark, in: context)
                return true
            }
            image.cacheMode = .never
            return image
        }
        // In a single color it is drawn once, for common and Retina displays.
        let image = NSImage(size: size)
        for scale in [1.0, 2.0] {
            guard
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                    bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
            else { continue }
            context.translateBy(x: 0, y: size.height * scale)
            context.scaleBy(x: scale, y: -scale)
            BarDrawing.draw(frame, in: context, height: height, palette: .template, pose: pose)
            bitmap.size = size
            image.addRepresentation(bitmap)
        }
        image.isTemplate = true
        return image
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return match == .darkAqua || match == .vibrantDark
    }
}

/// What the menu bar says besides the CI, only while it matters.
enum BarSign: Equatable {
    case hot
    /// A limit near its end: the agent's mark, and what is left of it.
    case low(LowLimit)
    /// Something the person paused, so nobody forgets it.
    case paused(String)
}

/// The mark in the ink of the menu bar and the number in color. A thermometer and a pause need no number.
private struct SignDrawing {
    static let gap = 5.0
    private static let side = 13.0
    let sign: BarSign, mark: NSImage?
    @MainActor init(_ sign: BarSign) {
        self.sign = sign
        switch sign {
        case .hot: mark = Self.symbol("thermometer.high", 13)
        case .paused: mark = Self.symbol("pause.fill", 11)
        case .low(let low): mark = ToolMark.images[low.tool] ?? nil
        }
    }

    private static func symbol(_ name: String, _ size: Double) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
    }
    private var hasNumber: Bool { if case .low = sign { true } else { false } }

    private func words(_ color: NSColor) -> NSAttributedString {
        guard case .low(let low) = sign else { return NSAttributedString() }
        return NSAttributedString(
            string: "\(low.left)%",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: color,
            ])
    }
    private var markSize: CGSize { hasNumber ? CGSize(width: Self.side, height: Self.side) : mark?.size ?? .zero }
    var width: Double {
        hasNumber ? markSize.width + 3 + ceil(words(.black).size().width) : ceil(markSize.width)
    }

    func draw(at x: Double, height: Double, dark: Bool, in context: CGContext) {
        let box = CGRect(origin: CGPoint(x: x, y: (height - markSize.height) / 2), size: markSize)
        let palette = BarDrawing.Palette.colors(dark: dark)
        if let mark {
            // Only its shape: painted over in one color.
            context.saveGState()
            context.beginTransparencyLayer(in: box, auxiliaryInfo: nil)
            mark.draw(
                in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            context.setBlendMode(.sourceIn)
            context.setFillColor(sign == .hot ? palette.bad : dark ? .white : .black)
            context.fill(box)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        guard case .low(let low) = sign else { return }
        let color = low.left <= PlanLimit.spent ? palette.bad : palette.wait
        let text = words(NSColor(cgColor: color) ?? .labelColor)
        text.draw(at: CGPoint(x: box.maxX + 3, y: (height - text.size().height) / 2))
    }
}

extension Run.Outcome {
    fileprivate var mark: BarMark {
        switch self {
        case .success: .passed
        case .failure: .failed
        case .cancelled: .cancelled
        case .other: .ended
        }
    }
    fileprivate var words: String {
        switch self {
        case .success: "passou"
        case .failure: "falhou"
        case .cancelled: "foi cancelada"
        case .other: "terminou"
        }
    }
}
