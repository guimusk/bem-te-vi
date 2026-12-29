import BirdKit
import SwiftUI

/// The panel's color bird. Click it and it sings.
struct BirdView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var side = 44.0

    var body: some View {
        let singer = model.singer
        Button {
            singer.perform(.commit, withSound: true)
        } label: {
            // While still, the timeline sleeps and costs nothing.
            TimelineView(.animation(minimumInterval: 1 / 60, paused: singer.current == nil || reduceMotion)) { time in
                let pose = singer.pose(at: time.date, reduceMotion: reduceMotion)
                Canvas { context, size in
                    context.withCGContext { BirdDrawing.icon(pose, in: $0, side: size.width) }
                }
            }
            .frame(width: side, height: side)
        }
        .buttonStyle(BirdPress())
        .help("Ouvir o canto")
        .accessibilityLabel("Ouvir o canto do bem-te-vi")
    }
}

private struct BirdPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
    }
}
