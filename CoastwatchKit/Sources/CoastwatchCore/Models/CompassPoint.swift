import Foundation

/// One of the 16 compass points, for describing where swell or wind comes from.
public enum CompassPoint: String, CaseIterable, Sendable {
    case n, nne, ne, ene, e, ese, se, sse, s, ssw, sw, wsw, w, wnw, nw, nnw

    /// The nearest point to a bearing in degrees clockwise from north. Any finite value
    /// is accepted and wrapped into 0..<360; each point covers 22.5° centred on itself.
    public init?(degrees: Double) {
        guard degrees.isFinite else { return nil }
        let normalized = degrees.truncatingRemainder(dividingBy: 360)
        let positive = normalized < 0 ? normalized + 360 : normalized
        let index = Int((positive / 22.5).rounded()) % Self.allCases.count
        self = Self.allCases[index]
    }

    /// The point's centre bearing, used to rotate a direction arrow.
    public var degrees: Double {
        Double(Self.allCases.firstIndex(of: self)!) * 22.5
    }
}
