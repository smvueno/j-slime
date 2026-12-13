import Foundation

/// One slider in the Settings window. Every slider stays inside a range that
/// was tested at both ends, so none of them can break him.
public struct TuningSlider: Sendable {
    public enum Group: String, Sendable, CaseIterable {
        case feel

        public var heading: String { "Feel" }

        public var warning: String {
            "All safe to play with. Reset brings back his built-in feel."
        }
    }

    public enum Scale: Sendable {
        case linear
    }

    public let id: String
    public let title: String
    public let detail: String
    public let group: Group
    public let lower: Double
    public let upper: Double
    public let scale: Scale
    public let read: @Sendable (SoftBodyParams) -> Double
    public let write: @Sendable (inout SoftBodyParams, Double) -> Void

    public func fraction(for value: Double) -> Double {
        guard upper > lower else { return 0 }
        let clamped = Swift.min(Swift.max(value, lower), upper)
        return (clamped - lower) / (upper - lower)
    }

    public func value(forFraction fraction: Double) -> Double {
        let t = Swift.min(Swift.max(fraction, 0), 1)
        return lower + (upper - lower) * t
    }

    public func label(for value: Double) -> String {
        if abs(value) >= 100 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.2f", value)
    }

    public static let all: [TuningSlider] = [
        slider("softness", "Softness",
               "How much he spreads out and squishes. Higher is softer and flatter.",
               SoftBodyParams.softnessRange, { $0.softness }, { $0.softness = $1 }),
        slider("wobble", "Wobble",
               "How long he jiggles after a bump. Higher is more like jelly.",
               SoftBodyParams.wobbleRange, { $0.wobble }, { $0.wobble = $1 }),
        slider("grip", "Grip",
               "How much he holds onto the floor, walls, ceiling and Dock.",
               SoftBodyParams.gripRange, { $0.grip }, { $0.grip = $1 }),
        slider("weight", "Weight",
               "How hard gravity pulls him down.",
               SoftBodyParams.weightRange, { $0.weight }, { $0.weight = $1 }),
        slider("flightStretch", "Flight stretch",
               "How much he stretches toward where he is flying. 0 is real physics.",
               SoftBodyParams.flightStretchRange, { $0.flightStretch }, { $0.flightStretch = $1 }),
        slider("heldStretch", "Stretch when held",
               "How much his body trails and stretches when you drag or shake him.",
               SoftBodyParams.heldStretchRange, { $0.heldStretch }, { $0.heldStretch = $1 }),
    ]

    private static func slider(
        _ id: String,
        _ title: String,
        _ detail: String,
        _ range: ClosedRange<Double>,
        _ read: @escaping @Sendable (SoftBodyParams) -> Double,
        _ write: @escaping @Sendable (inout SoftBodyParams, Double) -> Void
    ) -> TuningSlider {
        TuningSlider(
            id: id,
            title: title,
            detail: detail,
            group: .feel,
            lower: range.lowerBound,
            upper: range.upperBound,
            scale: .linear,
            read: read,
            write: { params, value in
                write(&params, Swift.min(Swift.max(value, range.lowerBound), range.upperBound))
            }
        )
    }
}

private struct TuningFile: Codable {
    var version: Int
    var params: SoftBodyParams
}

extension SoftBodyParams: Codable {
    /// Version 2 is the soft-body physics. Older files hold numbers for the old
    /// physics; none of them carry over, so those fall back to the built-in feel.
    public static let tuningVersion = 2

    private enum CodingKeys: String, CodingKey {
        case softness
        case wobble
        case grip
        case weight
        case flightStretch
        case heldStretch
    }

    public func tuningJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(TuningFile(version: Self.tuningVersion, params: clamped()))
    }

    /// A missing, broken or old file falls back to the built-in feel. A bad
    /// field falls back on its own without throwing away the rest.
    public static func tuning(fromJSON data: Data) -> SoftBodyParams {
        let decoder = JSONDecoder()
        guard let file = try? decoder.decode(TuningFile.self, from: data),
              file.version == tuningVersion
        else {
            return SoftBodyParams()
        }
        return file.params.clamped()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(softness, forKey: .softness)
        try c.encode(wobble, forKey: .wobble)
        try c.encode(grip, forKey: .grip)
        try c.encode(weight, forKey: .weight)
        try c.encode(flightStretch, forKey: .flightStretch)
        try c.encode(heldStretch, forKey: .heldStretch)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SoftBodyParams()
        self.init(
            softness: Self.number(c, .softness, d.softness),
            wobble: Self.number(c, .wobble, d.wobble),
            grip: Self.number(c, .grip, d.grip),
            weight: Self.number(c, .weight, d.weight),
            flightStretch: Self.number(c, .flightStretch, d.flightStretch),
            heldStretch: Self.number(c, .heldStretch, d.heldStretch)
        )
    }

    private static func number(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys,
        _ fallback: Double
    ) -> Double {
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.isFinite {
            return value
        }
        return fallback
    }
}
