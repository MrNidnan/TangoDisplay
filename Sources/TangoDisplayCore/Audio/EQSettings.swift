import Foundation

/// The setlist equaliser: seven fully parametric bands and a bypass switch.
///
/// Persisted as one JSON blob, like `RestorationSettings`. The default layout follows
/// the El Espejero "EQ 4 TJ" regions for shellac transfers — sub-bass, bass, the 250 Hz
/// mud band, the 1 kHz reverb band, 4 kHz brilliance, a 7.5 kHz hiss shelf — plus a
/// 10 kHz low-pass for MP3 artefacts and extreme groove noise, off by default.
public struct EQSettings: Codable, Equatable {

    /// Mirrors the AVAudioUnitEQFilterType cases the editor offers.
    public enum FilterKind: String, Codable, CaseIterable {
        case parametric, lowShelf, highShelf, lowPass, highPass

        public var displayName: String {
            switch self {
            case .parametric: return "Bell"
            case .lowShelf:   return "Low shelf"
            case .highShelf:  return "High shelf"
            case .lowPass:    return "Low-pass"
            case .highPass:   return "High-pass"
            }
        }

        /// Pass filters have no gain: they only cut beyond their frequency.
        public var hasGain: Bool { self != .lowPass && self != .highPass }
        /// Only the bell's width is honoured by AVAudioUnitEQ.
        public var hasWidth: Bool { self == .parametric }
    }

    public struct Band: Codable, Equatable {
        public var kind: FilterKind
        public var frequency: Float
        /// Width in octaves, as AVAudioUnitEQ takes it. See `q(octaves:)` for the Q shown.
        public var bandwidth: Float
        public var gain: Float
        public var enabled: Bool

        public init(_ kind: FilterKind, _ frequency: Float, bandwidth: Float = 1,
                    gain: Float = 0, enabled: Bool = true) {
            self.kind = kind
            self.frequency = frequency
            self.bandwidth = bandwidth
            self.gain = gain
            self.enabled = enabled
        }
    }

    public static let bandCount = 7
    public static let gainRange: ClosedRange<Float> = -12...12
    public static let frequencyRange: ClosedRange<Float> = 20...20000
    public static let qRange: ClosedRange<Float> = 0.3...10

    public var bands: [Band]
    /// IN/OUT: the whole EQ is skipped, so a setting can be compared against flat.
    public var bypassed: Bool

    public init(bands: [Band] = EQSettings.defaultBands, bypassed: Bool = false) {
        self.bands = bands
        self.bypassed = bypassed
    }

    public static let defaultBands: [Band] = [
        Band(.lowShelf, 50),
        Band(.parametric, 100),
        Band(.parametric, 250),
        Band(.parametric, 1000),
        Band(.parametric, 4000),
        Band(.highShelf, 7500),
        Band(.lowPass, 10000, enabled: false),
    ]

    public static let defaults = EQSettings()

    /// Every gain to 0 dB and every pass filter off; frequencies, widths and types stay.
    public func flattened() -> EQSettings {
        var copy = self
        for i in copy.bands.indices {
            copy.bands[i].gain = 0
            if !copy.bands[i].kind.hasGain { copy.bands[i].enabled = false }
        }
        return copy
    }

    public var isFlat: Bool { self == flattened() }

    /// The five-band gains saved before the EQ became parametric (60 Hz low shelf, 250,
    /// 1k, 4k bells an octave wide, 12 kHz high shelf). A user who never moved them gets
    /// the new layout; anyone who did keeps exactly the curve they had, on the same
    /// frequencies and types, with the new 100 Hz band at 0 and the low-pass off.
    public static func migrated(fromLegacyGains gains: [Float]) -> EQSettings {
        let g = (gains + Array(repeating: 0, count: 5)).prefix(5).map { $0.isFinite ? $0 : 0 }
        guard g.contains(where: { $0 != 0 }) else { return .defaults }
        return EQSettings(bands: [
            Band(.lowShelf, 60, gain: g[0]),
            Band(.parametric, 100),
            Band(.parametric, 250, gain: g[1]),
            Band(.parametric, 1000, gain: g[2]),
            Band(.parametric, 4000, gain: g[3]),
            Band(.highShelf, 12000, gain: g[4]),
            Band(.lowPass, 10000, enabled: false),
        ])
    }

    /// Clamps everything into range, and pads or trims to seven bands from the defaults.
    public func sanitized() -> EQSettings {
        var copy = self
        copy.bands = (0..<Self.bandCount).map { i in
            guard i < bands.count else { return Self.defaultBands[i] }
            var b = bands[i]
            b.frequency = b.frequency.isFinite ? min(max(b.frequency, Self.frequencyRange.lowerBound),
                                                     Self.frequencyRange.upperBound) : Self.defaultBands[i].frequency
            b.gain = b.gain.isFinite ? min(max(b.gain, Self.gainRange.lowerBound), Self.gainRange.upperBound) : 0
            let q = Self.q(octaves: b.bandwidth.isFinite && b.bandwidth > 0 ? b.bandwidth : 1)
            b.bandwidth = Self.octaves(q: min(max(q, Self.qRange.lowerBound), Self.qRange.upperBound))
            return b
        }
        return copy
    }

    // MARK: - Q ↔ octaves

    /// Q of a bell `octaves` wide: √(2^N) / (2^N − 1). One octave is Q 1.41.
    public static func q(octaves: Float) -> Float {
        let p = pow(2, Double(octaves))
        return Float(p.squareRoot() / (p - 1))
    }

    /// Inverse of `q(octaves:)`.
    public static func octaves(q: Float) -> Float {
        let q = Double(q)
        return Float(2 / log(2) * asinh(1 / (2 * q)))
    }
}
