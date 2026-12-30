/// The ways to show the CI together with the bird. Each person picks one in the settings.
public enum BarStyle: String, CaseIterable, Identifiable, Sendable {
    case rail, ring, glance, side, eggs

    public static let standard = rail

    /// Reads the saved choice. A value this version doesn't know becomes the default, instead of an empty menu bar.
    public init(saved: String?) { self = saved.flatMap(Self.init) ?? .standard }

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .rail: "Trilho"
        case .ring: "Anel no rosto"
        case .glance: "De olho"
        case .side: "Anel ao lado"
        case .eggs: "Ovinhos"
        }
    }

    public var summary: String {
        switch self {
        case .rail: "Uma barra colorida que avança a cada etapa. É o mais fácil de ver de longe."
        case .ring: "Um arco para cada execução, em volta do pássaro. É o que menos ocupa a barra."
        case .glance: "O pássaro olha de tempos em tempos para o número de execuções."
        case .side: "O pássaro fica quieto e um anel fecha ao lado, com o número dentro."
        case .eggs: "Um ovo para cada execução, que enche conforme as etapas passam."
        }
    }

    /// How many runs can be drawn one by one. Above this the icon sums up and shows the number.
    var limit: Int { self == .eggs || self == .rail ? 3 : 4 }
}
