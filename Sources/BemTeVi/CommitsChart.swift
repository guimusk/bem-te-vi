import BirdCore
import SwiftUI

/// The colors of the chart. The amber is the bird's yellow, dark enough to be read on each background.
private enum Ink {
    static let day = Theme.adaptive(dark: 0xC9920E, light: 0xB06F00)
    static let past = Theme.adaptive(dark: 0x7E848C, light: 0x8B9097)
    static let now = Theme.adaptive(dark: 0xF7C325, light: 0xF7C325)
    static let rim = Theme.adaptive(dark: 0x242629, light: 0x0C0D0E)
    static let grid = Theme.paper.opacity(0.12)
}

/// The number of commits and its chart. Under the pointer, the words beside the number tell that moment, so nothing
/// covers the lines.
struct CommitsChart: View {
    let board: CommitsBoard
    /// Where the pointer is: a quarter of an hour in one style, an hour in the other.
    @State private var spot: Int?
    /// The teammate under the pointer.
    @State private var lit: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if board.total == 0 { empty } else { filled }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: board.choice) { (spot, lit) = (nil, nil) }
    }

    private var mine: Bool { board.choice.who == .me }
    private var nothing: String {
        board.choice.isLikeGitHub ? "Nenhuma contribuição sua ainda" : "Nenhum commit\(mine ? " seu" : "") ainda"
    }
    /// "commits", "commits seus" or "contribuições suas".
    private var noun: String {
        let noun = board.noun(board.total)
        guard mine else { return noun }
        return "\(noun) \(board.choice.isLikeGitHub ? "sua" : "seu")\(board.total == 1 ? "" : "s")"
    }
    private var isTeam: Bool { board.choice.who == .team }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(nothing).font(.title3.weight(.semibold))
            if let past = board.past {
                Text(
                    "\(board.pastName.prefix(1).uppercased() + board.pastName.dropFirst()): \(board.words(past.count)) no dia todo."
                )
                .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var filled: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(board.total)").font(.system(size: 38, weight: .semibold)).monospacedDigit()
                .contentTransition(.numericText(value: Double(board.total)))
            Text(noun)
        }
        .animation(reduceMotion ? nil : Motion.change, value: board.total)
        .accessibilityHidden(true)
        Text(spot.map(words) ?? AttributedString(board.phrase))
            .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            .padding(.bottom, 8)
            .accessibilityHidden(true)
        GeometryReader { room in
            Canvas { context, size in plot(size.width).draw(in: context) }
                .contentShape(.rect)
                .onContinuousHover { phase in
                    guard case .active(let point) = phase else {
                        (spot, lit) = (nil, nil)
                        return
                    }
                    let plot = plot(room.size.width)
                    (spot, lit) = (plot.spot(at: point), plot.person(at: point))
                }
        }
        .frame(height: Plot.height(board))
        .accessibilityElement()
        .accessibilityLabel("\(board.noun(2).capitalized) de hoje, \(board.choice.style.title)")
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction(move)
        if let past = board.past { legend(past) }
    }

    private func plot(_ width: Double) -> Plot { Plot(board: board, width: width, spot: spot, lit: lit) }

    private func legend(_ past: [Int]) -> some View {
        let name = board.pastName.prefix(1).uppercased() + board.pastName.dropFirst()
        return HStack(spacing: 14) {
            key("Hoje", Ink.day)
            key(
                board.choice.style == .climb ? "\(name), \(past.count) no dia todo" : "\(name), na mesma hora", Ink.past
            )
        }
        .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        .accessibilityHidden(true)
    }

    private func key(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 14, height: 2.5)
            Text(text).monospacedDigit()
        }
    }

    /// What happened until that moment, or in that hour. Ahead of the clock there is nothing to tell about today.
    private func words(_ spot: Int) -> AttributedString {
        let climbs = board.choice.style == .climb
        let minute = spot * 15
        let time = climbs ? CommitsBoard.clock(minute) : "\(spot)h"
        let ahead = climbs ? minute > board.now + 14 : spot > board.now / 60
        if isTeam { return AttributedString(ahead ? "Às \(time), ainda não chegou" : "Às \(time)") }
        let row = board.rows[0]
        var text = AttributedString(ahead ? "—" : "\(climbs ? row.count(until: minute) : row.hours[spot])")
        text.font = .caption.weight(.semibold)
        text.foregroundColor = Theme.paper
        text += AttributedString(" às \(time)")
        if let past = board.past {
            let count = climbs ? CommitsBoard.count(past, until: minute) : CommitsBoard.hours(past)[spot]
            text += AttributedString(", \(board.pastName) \(count)")
        }
        return text
    }

    // MARK: - VoiceOver

    /// The arrows go from hour to hour, and the value tells each one.
    private var spoken: String {
        guard let spot else {
            let people =
                isTeam ? ". " + board.rows.map { "\($0.name) \($0.minutes.count)" }.joined(separator: ", ") : ""
            return "\(board.words(board.total)). \(board.phrase)\(people)"
        }
        guard isTeam else { return String(words(spot).characters) }
        let people = board.rows.map {
            "\($0.name) \(board.choice.style == .climb ? $0.count(until: spot * 15) : $0.hours[spot])"
        }
        return "\(String(words(spot).characters)): \(people.joined(separator: ", "))"
    }

    private func move(_ direction: AccessibilityAdjustmentDirection) {
        let climbs = board.choice.style == .climb
        let step = climbs ? 4 : 1
        let current = spot ?? (climbs ? board.now / 60 * 4 : board.now / 60)
        spot = min(climbs ? 96 : 23, max(0, current + (direction == .increment ? step : -step)))
    }
}

extension CommitsChoice.Style {
    var title: String { self == .climb ? "Subida" : "Hora a hora" }
}

/// Where everything goes in the chart, for the drawing and for the pointer to agree.
private struct Plot {
    let board: CommitsBoard, width: Double, spot: Int?, lit: String?

    private static let axis = 18.0, climb = 104.0, hours = 92.0, line = 27.0
    /// Room for the names: after the lines in one style, before the columns in the other.
    private static let names = 104.0, before = 84.0, after = 30.0

    private var isTeam: Bool { board.choice.who == .team }

    static func height(_ board: CommitsBoard) -> Double {
        if board.choice.style == .climb { return climb + axis }
        return (board.choice.who == .team ? Double(board.rows.count) * line : hours) + axis
    }

    private var bottom: Double { Self.height(board) - Self.axis }
    private var left: Double { isTeam && board.choice.style == .hours ? Self.before : 0 }
    private var right: Double {
        guard isTeam else { return width }
        return board.choice.style == .climb ? width - Self.names : width - Self.after
    }

    // MARK: - Under the pointer

    func spot(at point: CGPoint) -> Int? {
        guard left <= point.x, point.x <= right else { return nil }
        let part = (point.x - left) / (right - left)
        return board.choice.style == .climb ? Int((part * 96).rounded()) : min(23, Int(part * 24))
    }

    func person(at point: CGPoint) -> String? {
        guard isTeam else { return nil }
        if board.choice.style == .hours {
            let i = Int(point.y / Self.line)
            return board.rows.indices.contains(i) ? board.rows[i].id : nil
        }
        guard point.x > right else { return nil }
        return labels().min { abs($0.y - point.y) < abs($1.y - point.y) }.flatMap {
            abs($0.y - point.y) < 9 ? $0.row.id : nil
        }
    }

    // MARK: - Drawing

    func draw(in context: GraphicsContext) {
        switch (board.choice.style, isTeam) {
        case (.climb, _): drawClimb(context)
        case (.hours, false): drawHours(context)
        case (.hours, true): drawPeople(context)
        }
    }

    private func text(
        _ context: GraphicsContext, _ words: String, _ x: Double, _ y: Double, _ anchor: UnitPoint, strong: Bool = false
    ) {
        let text = Text(words).font(.system(size: 11, weight: strong ? .semibold : .regular)).monospacedDigit()
        context.draw(
            text.foregroundStyle(Theme.paper.opacity(strong ? 1 : 0.65)), at: CGPoint(x: x, y: y), anchor: anchor)
    }

    private func rule(_ context: GraphicsContext, _ y: Double, _ from: Double, _ to: Double) {
        context.fill(Path(CGRect(x: from, y: y - 0.5, width: to - from, height: 1)), with: .color(Ink.grid))
    }

    private func clock(_ context: GraphicsContext) {
        for hour in [0, 6, 12, 18, 24] {
            let anchor: UnitPoint = hour == 0 ? .topLeading : hour == 24 ? .topTrailing : .top
            text(context, "\(hour)h", left + (right - left) * Double(hour) / 24, bottom + 4, anchor)
        }
    }

    private func x(_ minute: Int) -> Double { left + (right - left) * Double(minute) / 1440 }

    private var tallest: Double {
        Double(max(5, board.rows.map(\.minutes.count).max() ?? 0, board.past?.count ?? 0)) * 1.08
    }
    private func y(_ count: Int) -> Double { bottom - Double(count) / tallest * (bottom - 8) }

    /// A step up for each commit.
    private func steps(_ minutes: [Int], until end: Int) -> Path {
        Path { path in
            path.move(to: CGPoint(x: x(0), y: bottom))
            for (i, minute) in minutes.enumerated() {
                path.addLine(to: CGPoint(x: x(minute), y: y(i)))
                path.addLine(to: CGPoint(x: x(minute), y: y(i + 1)))
            }
            path.addLine(to: CGPoint(x: x(end), y: y(minutes.count)))
        }
    }

    private struct Label { let row: CommitsBoard.Row, end: Double, y: Double }

    /// The names at the end of each line, pushed apart when they would be on top of each other.
    private func labels() -> [Label] {
        let rows = board.rows.map { ($0, y($0.minutes.count)) }.sorted { $0.1 < $1.1 }
        var places: [Double] = []
        for (_, end) in rows { places.append(max(end, (places.last ?? -8) + 15)) }
        var next = bottom + 14
        for i in places.indices.reversed() {
            places[i] = min(places[i], next - 15)
            next = places[i]
        }
        return zip(rows, places).map { Label(row: $0.0, end: $0.1, y: $1) }
    }

    private func drawClimb(_ context: GraphicsContext) {
        let marks = [2, 5, 10, 20, 30, 40, 50, 75, 100, 150, 200, 300, 500, 750, 1000]
        let mark = marks.last { Double($0) <= tallest * 0.6 } ?? 2
        rule(context, y(mark), left, right)
        rule(context, bottom, left, right)
        text(context, "\(mark)", left, y(mark) - 2, .bottomLeading)

        let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        if !isTeam {
            // Under both lines, so it doesn't tint the other day's.
            var area = steps(board.rows[0].minutes, until: board.now)
            area.addLine(to: CGPoint(x: x(board.now), y: bottom))
            area.closeSubpath()
            context.fill(area, with: .color(Ink.day.opacity(0.15)))
        }
        if let past = board.past { context.stroke(steps(past, until: 1440), with: .color(Ink.past), style: line) }
        for row in board.rows.reversed() {
            let path = steps(row.minutes, until: board.now)
            let first = row.id == board.rows[0].id
            let strong = first || row.id == lit
            context.stroke(
                path, with: .color(first ? Ink.day : strong ? Theme.paper : Ink.past),
                style: StrokeStyle(lineWidth: strong ? 2.5 : 1.5, lineCap: .round, lineJoin: .round))
        }
        clock(context)
        if let spot {
            context.fill(
                Path(CGRect(x: x(spot * 15) - 0.5, y: 0, width: 1, height: bottom)),
                with: .color(Theme.paper.opacity(0.5)))
        }
        let end = CGPoint(x: x(board.now), y: y(board.rows[0].minutes.count))
        if isTeam {
            for label in labels() {
                var lead = Path()
                lead.move(to: CGPoint(x: end.x + 5, y: label.end))
                lead.addLine(to: CGPoint(x: max(end.x + 5, right), y: label.y))
                context.stroke(lead, with: .color(Ink.past.opacity(0.5)), lineWidth: 1)
                let count = spot.map { label.row.count(until: $0 * 15) } ?? label.row.minutes.count
                text(
                    context, "\(Words.short(label.row.name, 11)) \(count)", right + 5, label.y, .leading,
                    strong: label.row.id == (lit ?? board.rows[0].id))
            }
        }
        let dot = Path(ellipseIn: CGRect(x: end.x - 4.5, y: end.y - 4.5, width: 9, height: 9))
        context.fill(dot, with: .color(Ink.now))
        context.stroke(dot, with: .color(Ink.rim), lineWidth: 1.5)
    }

    private func band(_ context: GraphicsContext, _ column: Double) {
        guard let spot else { return }
        context.fill(
            Path(CGRect(x: left + Double(spot) * column, y: 0, width: column, height: bottom)),
            with: .color(Theme.paper.opacity(0.12)))
    }

    private func drawHours(_ context: GraphicsContext) {
        let hours = board.rows[0].hours
        let past = board.past.map(CommitsBoard.hours)
        let most = max(hours.max() ?? 0, past?.max() ?? 0)
        let top = [3, 5, 10, 15, 20, 25, 30, 40, 50, 75, 100, 150, 200].first { $0 >= most } ?? most
        func y(_ count: Int) -> Double { bottom - Double(count) / Double(top) * (bottom - 8) }
        let column = (right - left) / 24
        band(context, column)
        rule(context, y(top), left, right)
        rule(context, bottom, left, right)
        text(context, "\(top)", left, y(top) + 2, .topLeading)
        for (hour, count) in hours.enumerated() where count > 0 {
            let place = CGRect(
                x: left + Double(hour) * column + 1.5, y: y(count), width: column - 3, height: bottom - y(count))
            let bar = Path(roundedRect: place, cornerRadii: .init(topLeading: 3, topTrailing: 3))
            let current = hour == board.now / 60
            context.fill(bar, with: .color(current ? Ink.now : Ink.day))
            if current { context.stroke(bar, with: .color(Ink.day), lineWidth: 1) }
        }
        if let past {
            // Cut out of the columns, so the mark of the other day shows on any color.
            var cut = context
            cut.blendMode = .destinationOut
            for (hour, count) in past.enumerated() where count > 0 {
                let mark = CGRect(x: left + Double(hour) * column + 0.5, y: y(count) - 1, width: column - 1, height: 2)
                cut.fill(Path(mark.insetBy(dx: -0.5, dy: -1.5)), with: .color(.black))
                context.fill(Path(mark), with: .color(Ink.past))
            }
        }
        clock(context)
    }

    private func drawPeople(_ context: GraphicsContext) {
        let column = (right - left) / 24
        let hours = board.rows.map(\.hours)
        let top = Double(max(2, hours.joined().max() ?? 0))
        band(context, column)
        for (i, row) in board.rows.enumerated() {
            let base = Double(i + 1) * Self.line - 3
            rule(context, base, left, right)
            let strong = row.id == (lit ?? board.rows[0].id)
            text(context, Words.short(row.name, 12), 0, base - 7, .leading, strong: strong)
            for (hour, count) in hours[i].enumerated() where count > 0 {
                let tall = Double(count) / top * (Self.line - 6)
                let bar = CGRect(x: left + Double(hour) * column + 1, y: base - tall, width: column - 2, height: tall)
                context.fill(
                    Path(roundedRect: bar, cornerRadii: .init(topLeading: 1.5, topTrailing: 1.5)),
                    with: .color(i == 0 ? Ink.day : row.id == lit ? Theme.paper : Ink.past))
            }
            let count = spot.map { hours[i][$0] } ?? row.minutes.count
            text(context, "\(count)", width, base - 7, .trailing, strong: true)
        }
        clock(context)
    }
}

/// One line for each person or project, with what they did until this hour and the other day until the same hour.
struct CommitsParts: View {
    let parts: [CommitsBoard.Part]
    /// "ontem" or "terça". Nil when nothing is compared.
    let before: String?
    let words: (Int) -> String

    var body: some View {
        let most = max(1, parts.map(\.count).max() ?? 0)
        VStack(spacing: 7) {
            ForEach(parts) { part in
                HStack(spacing: 8) {
                    Text(part.name).lineLimit(1).truncationMode(.middle)
                        .frame(width: 112, alignment: .leading)
                    GeometryReader { room in
                        UnevenRoundedRectangle(cornerRadii: .init(bottomTrailing: 4, topTrailing: 4))
                            .fill(part.isMe ? Ink.day : Ink.past)
                            .frame(width: room.size.width * Double(part.count) / Double(most))
                    }
                    .frame(height: 8)
                    Text("\(part.count)").fontWeight(.semibold).frame(width: 34, alignment: .trailing)
                    if let before {
                        Text("\(before) \(part.before)").font(.caption).foregroundStyle(.secondary)
                            .frame(width: 78, alignment: .trailing)
                    }
                }
                .monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(part.name)
                .accessibilityValue(
                    words(part.count) + (before.map { ", \($0) \(part.before)" } ?? ""))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
    }
}

/// A small sample of each style, for the choice in Settings.
struct CommitsSample: View {
    let style: CommitsChoice.Style

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: (size.width - 132) / 2, y: 0)
            func line(_ points: [(Double, Double)], _ color: Color, _ width: Double) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                context.stroke(
                    path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            switch style {
            case .climb:
                line([(2, 38), (32, 38), (50, 33), (70, 27), (94, 21), (130, 15)], Ink.past, 1.5)
                line([(2, 37), (26, 37), (40, 31), (58, 23), (76, 21), (94, 9)], Ink.day, 2.5)
                context.fill(Path(ellipseIn: CGRect(x: 90, y: 5, width: 8, height: 8)), with: .color(Ink.now))
            case .hours:
                for (i, tall) in [7.0, 15, 23, 29, 13, 19, 33, 25, 10].enumerated() {
                    let bar = CGRect(x: 10 + Double(i) * 12.5, y: 39 - tall, width: 9, height: tall)
                    context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(i == 8 ? Ink.now : Ink.day))
                }
            }
        }
        .frame(height: 42)
        .accessibilityHidden(true)
    }
}
