import BirdCore
import SwiftUI

/// The colors of the analytics: one amber, from pale to strong, and green and red only for what passed and failed.
enum Tone {
    static let steps = [
        Theme.adaptive(dark: 0x26282C, light: 0xE9EAED), Theme.adaptive(dark: 0x55400F, light: 0xF9DD84),
        Theme.adaptive(dark: 0x92690C, light: 0xECB21C), Theme.adaptive(dark: 0xCF9713, light: 0xB97A00),
        Theme.adaptive(dark: 0xFFD75A, light: 0x6D4300),
    ]
    static let gold = Theme.adaptive(dark: 0xD79F1C, light: 0xBF7C00)
    /// What sits beside the gold without competing with it.
    static let slate = Theme.adaptive(dark: 0x7E848C, light: 0x8B9097)
    static let good = Theme.adaptive(dark: 0x3ED46B, light: 0x1B7F3C)
    static let bad = Theme.adaptive(dark: 0xFF6259, light: 0xC4231C)
}

/// Numbers and dates as they are written in Brazil, whatever the Mac's language is.
enum Say {
    private static let brazil = Locale(identifier: "pt_BR")
    static func number(_ n: Int) -> String { n.formatted(.number.locale(brazil)) }
    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(number(n)) \(n == 1 ? one : many)" }
    /// "30 de dez"
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(brazil)).replacing(".", with: "")
    }
    static func month(_ date: Date, short: Bool = false) -> String {
        date.formatted(.dateTime.month(short ? .abbreviated : .wide).locale(brazil)).replacing(".", with: "")
    }
    /// "quarta-feira, 30 de dezembro"
    static func fullDay(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(brazil))
    }
    /// "2 de dez a 8 de dez", or only the day.
    static func span(_ days: DateInterval) -> String {
        let last = days.end.addingTimeInterval(-1)
        return Calendar.current.isDate(days.start, inSameDayAs: last)
            ? day(days.start) : "\(day(days.start)) a \(day(last))"
    }
    static let weekdays = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"]
}

// MARK: - The words under the pointer

/// What is under the pointer, told beside it. Kept apart so that moving the mouse only redraws the words.
@MainActor @Observable
final class Whisper {
    static let space = "analytics"
    private(set) var text: String?
    private(set) var point = CGPoint.zero

    func tell(_ words: String?, at place: CGPoint = .zero) {
        if text != words { text = words }
        if words != nil { point = place }
    }
}

struct WhisperView: View {
    @Environment(Whisper.self) private var whisper
    @State private var size = CGSize.zero

    var body: some View {
        GeometryReader { room in
            if let text = whisper.text {
                let half = size.width / 2 + 8
                Text(text).font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.paper, in: .rect(cornerRadius: 8, style: .continuous))
                    .onGeometryChange(for: CGSize.self) {
                        $0.size
                    } action: {
                        size = $0
                    }
                    .position(
                        x: max(half, min(room.size.width - half, whisper.point.x)),
                        // Above the pointer, or below it when there is no room.
                        y: whisper.point.y > 48 ? whisper.point.y - 26 : whisper.point.y + 32)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Pieces

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: .rect(cornerRadius: 12, style: .continuous))
    }
}

/// Two cards side by side, as tall as the tallest.
struct Pair<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(alignment: .top, spacing: 12) { content }.fixedSize(horizontal: false, vertical: true)
    }
}

/// The number the view is about.
struct BigNumber: View {
    let count: Int, words: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(Say.number(count)).font(.system(size: 46, weight: .semibold)).kerning(-1.4).monospacedDigit()
            Text(words).font(.system(size: 15)).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Stats: View {
    let items: [(value: String, name: String)]
    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            ForEach(items, id: \.name) { item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.value).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                    Text(item.name).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .lineLimit(1)
    }
}

/// Columns side by side, each one in one or more parts from the bottom up.
struct Columns: View {
    struct Column {
        let label: String, tell: String, parts: [(color: Color, value: Double)]
        var height: Double { parts.reduce(0) { $0 + $1.value } }
    }
    let title: String, columns: [Column]
    var height = 112.0, labels = true
    @Environment(Whisper.self) private var whisper
    @State private var over: Int?

    init(_ title: String, _ columns: [Column], height: Double = 112, labels: Bool = true) {
        self.title = title
        self.columns = columns
        self.height = height
        self.labels = labels
    }

    var body: some View {
        GeometryReader { room in
            Canvas { context, size in draw(context, size) }
                .contentShape(.rect)
                .onContinuousHover(coordinateSpace: .named(Whisper.space)) { phase in
                    guard case .active(let point) = phase, !columns.isEmpty else {
                        over = nil
                        whisper.tell(nil)
                        return
                    }
                    let left = room.frame(in: .named(Whisper.space)).minX
                    let i = Int((point.x - left) / room.size.width * Double(columns.count))
                    let column = min(columns.count - 1, max(0, i))
                    if over != column { over = column }
                    whisper.tell(columns[column].tell, at: point)
                }
        }
        .frame(height: height + (labels ? 20 : 0))
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(columns.map(\.tell).joined(separator: "; "))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        guard !columns.isEmpty else { return }
        let most = max(1, columns.map(\.height).max() ?? 0)
        let step = size.width / Double(columns.count)
        let gap = min(7, max(1, step * 0.12))
        let every = Int((Double(columns.count) / 6).rounded(.up))
        context.fill(
            Path(CGRect(x: 0, y: height, width: size.width, height: 1)), with: .color(Theme.hairline))
        for (i, column) in columns.enumerated() {
            let x = Double(i) * step + gap
            let width = step - gap * 2
            var bottom = height
            let top = column.parts.lastIndex { $0.value > 0 }
            for (p, part) in column.parts.enumerated() where part.value > 0 {
                let tall = max(1.5, part.value / most * (height - 2))
                let radius = p == top ? min(4, tall / 2, width / 2) : 0
                let bar = Path(
                    roundedRect: CGRect(x: x, y: bottom - tall, width: width, height: tall),
                    cornerRadii: .init(topLeading: radius, topTrailing: radius))
                context.fill(bar, with: .color(part.color.opacity(over == nil || over == i ? 1 : 0.55)))
                bottom -= tall + 1.5
            }
            guard labels, i % every == 0, i == 0 || i < columns.count - 1 else { continue }
            let text = Text(column.label).font(.system(size: 11)).foregroundStyle(Theme.muted)
            context.draw(text, at: CGPoint(x: x, y: height + 5), anchor: .topLeading)
        }
    }
}

/// Bars with their names, the longest one taking the whole width.
struct Bars: View {
    struct Row: Identifiable {
        let name: String, count: Int
        var share: Int?
        /// The number in other words, when the whole of it says more than anyone reads.
        var short: String?
        fileprivate var words: String { short ?? Say.number(count) }
        var id: String { name }
    }
    let rows: [Row]
    var nameWidth = 128.0

    var body: some View {
        let most = max(1, rows.map(\.count).max() ?? 0)
        VStack(spacing: 11) {
            ForEach(rows) { row in
                HStack(spacing: 10) {
                    Text(row.name).lineLimit(1).truncationMode(.middle).frame(width: nameWidth, alignment: .leading)
                        .help(row.name)
                    GeometryReader { room in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Tone.steps[0])
                            Capsule().fill(Tone.gold)
                                .frame(
                                    width: row.count == 0
                                        ? 0 : max(5, room.size.width * Double(row.count) / Double(most)))
                        }
                    }
                    .frame(height: 9)
                    Text(row.words).fontWeight(.semibold)
                        .frame(minWidth: row.short == nil ? 34 : 54, alignment: .trailing)
                    if let share = row.share {
                        Text("\(share)%").foregroundStyle(Theme.muted).frame(width: 34, alignment: .trailing)
                    }
                }
                .font(.system(size: 12.5)).monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.name)
                .accessibilityValue(row.words + (row.share.map { ", \($0)%" } ?? ""))
            }
        }
    }
}

struct Key: View {
    let name: String, color: Color
    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(name)
        }
        .font(.system(size: 12)).foregroundStyle(Theme.muted)
    }
}

// MARK: - Heat maps

/// The year, a square for each day. The arrows and the click pick one.
struct YearMap: View {
    let year: YearBoard, words: (Int) -> String
    @Binding var picked: Date
    @Environment(Whisper.self) private var whisper
    @State private var over: Int?
    @FocusState private var isFocused
    private nonisolated static let left = 30.0, top = 18.0, gap = 3.0

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            GeometryReader { room in
                let place = Place(year: year, width: room.size.width)
                Canvas { context, _ in draw(context, place) }
                    .contentShape(.rect)
                    .onContinuousHover(coordinateSpace: .named(Whisper.space)) { phase in
                        let origin = room.frame(in: .named(Whisper.space)).origin
                        guard case .active(let point) = phase,
                            let i = place.day(at: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
                        else {
                            over = nil
                            whisper.tell(nil)
                            return
                        }
                        if over != i { over = i }
                        whisper.tell(tell(year.days[i]), at: point)
                    }
                    .onTapGesture { point in
                        isFocused = true
                        if let i = place.day(at: point) { picked = year.days[i].date }
                    }
            }
            .aspectRatio(Place.shape(year), contentMode: .fit)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onMoveCommand { direction in
                switch direction {
                case .left: move(-7)
                case .right: move(7)
                case .up: move(-1)
                case .down: move(1)
                @unknown default: break
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Mapa de calor do ano")
            .accessibilityValue(chosen.map { tell(year.days[$0]) } ?? "")
            .accessibilityAdjustableAction { move($0 == .increment ? 1 : -1) }
            HStack(spacing: 4) {
                Text("Menos").padding(.trailing, 2)
                ForEach(Tone.steps.indices, id: \.self) {
                    RoundedRectangle(cornerRadius: 2.5).fill(Tone.steps[$0]).frame(width: 10, height: 10)
                }
                Text("Mais").padding(.leading, 2)
            }
            .font(.system(size: 11)).foregroundStyle(Theme.muted)
            .accessibilityHidden(true)
        }
    }

    private var chosen: Int? { year.days.firstIndex { $0.date == picked } }
    private func tell(_ day: YearBoard.Day) -> String { "\(Say.fullDay(day.date)): \(words(day.count))" }
    private func move(_ days: Int) {
        guard let chosen else { return }
        picked = year.days[max(0, min(year.days.count - 1, chosen + days))].date
    }

    /// Where each day goes, for the drawing and the pointer to agree.
    private struct Place {
        let pad: Int, count: Int, step: Double
        var cell: Double { step - YearMap.gap }

        static func weeks(_ year: YearBoard) -> (pad: Int, count: Int) {
            let pad = Calendar.current.component(.weekday, from: year.days.first?.date ?? .now) - 1
            return (pad, (year.days.count + pad + 6) / 7)
        }
        /// So that the squares stay square at any width. Measured at the width of the window as it first opens.
        static func shape(_ year: YearBoard) -> Double {
            let weeks = Double(weeks(year).count)
            return (left + weeks * 13) / (top + 7 * 13)
        }
        init(year: YearBoard, width: Double) {
            let weeks = Self.weeks(year)
            pad = weeks.pad
            count = year.days.count
            step = (width - YearMap.left + YearMap.gap) / Double(weeks.count)
        }
        func frame(_ i: Int) -> CGRect {
            let spot = i + pad
            return CGRect(
                x: YearMap.left + Double(spot / 7) * step, y: YearMap.top + Double(spot % 7) * step, width: cell,
                height: cell)
        }
        func day(at point: CGPoint) -> Int? {
            guard point.x >= YearMap.left, point.y >= YearMap.top else { return nil }
            let (week, day) = (Int((point.x - YearMap.left) / step), Int((point.y - YearMap.top) / step))
            let i = week * 7 + day - pad
            return day < 7 && i >= 0 && i < count ? i : nil
        }
    }

    private func draw(_ context: GraphicsContext, _ place: Place) {
        func text(_ words: String, _ x: Double, _ y: Double, _ anchor: UnitPoint) {
            context.draw(
                Text(words).font(.system(size: 11)).foregroundStyle(Theme.muted), at: CGPoint(x: x, y: y),
                anchor: anchor)
        }
        for weekday in [1, 3, 5] {
            text(
                String(Say.weekdays[weekday].prefix(3)), 0, Self.top + Double(weekday) * place.step + place.cell / 2,
                .leading)
        }
        var lastX = -99.0
        for (i, day) in year.days.enumerated() {
            let frame = place.frame(i)
            // The first week of a month carries its name.
            if Calendar.current.component(.day, from: day.date) < 8, frame.minX - lastX > 34,
                frame.minX < place.frame(year.days.count - 1).minX - 20
            {
                text(Say.month(day.date, short: true), frame.minX, 0, .topLeading)
                lastX = frame.minX
            }
            let square = Path(roundedRect: frame, cornerRadius: 2.5)
            context.fill(square, with: .color(Tone.steps[year.level(day.count)]))
            if day.date == picked || over == i {
                context.stroke(
                    // Inside the square: the last week touches the edge.
                    Path(roundedRect: frame.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 2),
                    with: .color(Theme.paper.opacity(day.date == picked ? 1 : 0.5)), lineWidth: 1.5)
            }
        }
    }
}

/// The hours of each weekday, Monday first.
struct HoursMap: View {
    let board: RhythmBoard, words: (Int) -> String
    @Environment(Whisper.self) private var whisper
    @State private var over: Spot?
    private struct Spot: Equatable { let weekday: Int, hour: Int }
    private static let left = 34.0, row = 23.0, gap = 3.0, order = [1, 2, 3, 4, 5, 6, 0]

    var body: some View {
        GeometryReader { room in
            Canvas { context, size in draw(context, size.width) }
                .contentShape(.rect)
                .onContinuousHover(coordinateSpace: .named(Whisper.space)) { phase in
                    let frame = room.frame(in: .named(Whisper.space))
                    guard case .active(let point) = phase, let spot = spot(at: point, in: frame) else {
                        over = nil
                        whisper.tell(nil)
                        return
                    }
                    if over != spot { over = spot }
                    let count = board.grid[spot.weekday][spot.hour]
                    whisper.tell("\(Say.weekdays[spot.weekday]), \(spot.hour)h: \(words(count))", at: point)
                }
        }
        .frame(height: Self.row * 7 + 16)
        .accessibilityElement()
        .accessibilityLabel("Dia e hora")
        .accessibilityValue(
            Self.order.map { "\(Say.weekdays[$0]): \(words(board.grid[$0].reduce(0, +)))" }.joined(separator: "; "))
    }

    private func spot(at point: CGPoint, in frame: CGRect) -> Spot? {
        let x = point.x - frame.minX - Self.left
        let line = Int((point.y - frame.minY) / Self.row)
        guard x >= 0, line >= 0, line < 7 else { return nil }
        return Spot(weekday: Self.order[line], hour: min(23, Int(x / ((frame.width - Self.left) / 24))))
    }

    private func draw(_ context: GraphicsContext, _ width: Double) {
        let step = (width - Self.left + Self.gap) / 24
        func text(_ words: String, _ x: Double, _ y: Double, _ anchor: UnitPoint) {
            context.draw(
                Text(words).font(.system(size: 11)).foregroundStyle(Theme.muted), at: CGPoint(x: x, y: y),
                anchor: anchor)
        }
        for (line, weekday) in Self.order.enumerated() {
            let y = Double(line) * Self.row
            text(String(Say.weekdays[weekday].prefix(3)), 0, y + (Self.row - Self.gap) / 2, .leading)
            for hour in 0..<24 {
                let frame = CGRect(
                    x: Self.left + Double(hour) * step, y: y, width: step - Self.gap, height: Self.row - Self.gap)
                let level = board.level(board.grid[weekday][hour])
                context.fill(Path(roundedRect: frame, cornerRadius: 4), with: .color(Tone.steps[level]))
                if over == Spot(weekday: weekday, hour: hour) {
                    context.stroke(
                        Path(roundedRect: frame.insetBy(dx: -1, dy: -1), cornerRadius: 5), with: .color(Theme.paper),
                        lineWidth: 1.5)
                }
            }
        }
        for hour in stride(from: 0, to: 24, by: 6) {
            text("\(hour)h", Self.left + Double(hour) * step, 7 * Self.row + 2, .topLeading)
        }
    }
}
