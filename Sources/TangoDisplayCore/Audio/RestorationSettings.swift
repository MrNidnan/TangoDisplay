import Foundation

/// Settings for the ShellacFilters declick and dehum filters.
///
/// Persisted as a single JSON blob rather than 18 UserDefaults keys — the same shape
/// `AppSettings` already uses for the plugin chain, genre colour rules and track
/// transforms. Every field decodes with a fallback, so a blob written by an older
/// build keeps its defaults instead of failing to decode.
///
/// Numeric defaults mirror `declick::Params::defaults()` and `dehum::Params::defaults()`
/// exactly, with one deliberate exception: Decrackle is off, because TangoDisplay pays
/// declick's look-ahead as delay and Decrackle takes it from ~48 ms to ~256 ms. The
/// rationale for each is in `Sources/TangoDisplayObjC/shellac/*_core.h`, and the tooltips
/// in RestorationPopoverView condense it. If those defaults ever change upstream, change
/// them here too — the self-test does not catch a mismatch.
public struct RestorationSettings: Codable, Equatable {

    // MARK: Engagement

    /// Off for existing users: nothing about playback changes until this is switched on.
    public var enabled: Bool = false
    public var declickEnabled: Bool = true
    public var dehumEnabled: Bool = true
    /// Cortinas are almost always modern digital files, where a declicker only ever
    /// substitutes guesswork and the 67 Hz rumble filter costs real bass.
    public var skipOnCortinas: Bool = true

    // MARK: Declick — the controls upstream exposes (see TDDeclickParam)

    public var declickSensitivity: Float = 0.9
    /// 64, 128 or 256.
    public var declickOrder: Float = 128
    public var declickDecrackle: Bool = false
    public var declickDeepTopBand: Bool = false

    // MARK: Dehum — in TDDehumParam order

    public var dehumSensitivity: Float = 0.5
    public var dehumBandwidth: Float = 1.0
    public var dehumSearchTo: Float = 100.0
    public var dehumHarmonics: Float = 1
    /// 0 = detect automatically; any other value pins the notch and turns the search off.
    public var dehumFrequency: Float = 0.0
    /// 0 = off. Broadband rumble is a different defect from hum but shares the band.
    public var dehumRumbleHz: Float = 67.0

    // MARK: Retune — varispeed, speed and pitch together

    /// Speed change in per cent, -20…+20. 0 leaves the audio untouched.
    public var retunePercent: Float = 0
    /// Each new track starts at the speed in its foo_rubato RETUNE tag (0 without one).
    public var retuneFromTags: Bool = false

    public init() {}

    public static let defaults = RestorationSettings()

    /// Whether a track is restored when it carries no per-track override.
    public func appliesByDefault(isCortina: Bool) -> Bool {
        guard enabled else { return false }
        return !(skipOnCortinas && isCortina)
    }

    /// (parameter address, value) pairs; addresses are TDDeclickParam / TDDehumParam.
    public var declickValues: [(address: UInt64, value: Float)] {
        [(0, declickSensitivity), (5, declickOrder),
         (7, declickDecrackle ? 1 : 0), (8, declickDeepTopBand ? 1 : 0)]
    }

    public var dehumValues: [(address: UInt64, value: Float)] {
        [(0, dehumSensitivity), (1, dehumBandwidth), (2, dehumSearchTo),
         (3, dehumHarmonics), (4, dehumFrequency), (5, dehumRumbleHz)]
    }

    /// Model order as upstream snaps it: 64, 128 or 256, whichever is nearest, a tie going up.
    public static func snapOrder(_ order: Float) -> Float {
        guard order.isFinite else { return 128 }
        return [64, 128, 256].min { abs($0 - order) < abs($1 - order) || (abs($0 - order) == abs($1 - order) && $0 > $1) }!
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RestorationSettings.defaults

        func f(_ key: CodingKeys, _ fallback: Float) throws -> Float {
            try c.decodeIfPresent(Float.self, forKey: key) ?? fallback
        }
        func b(_ key: CodingKeys, _ fallback: Bool) throws -> Bool {
            try c.decodeIfPresent(Bool.self, forKey: key) ?? fallback
        }

        enabled        = try b(.enabled, d.enabled)
        declickEnabled = try b(.declickEnabled, d.declickEnabled)
        dehumEnabled   = try b(.dehumEnabled, d.dehumEnabled)
        skipOnCortinas = try b(.skipOnCortinas, d.skipOnCortinas)

        declickSensitivity = try f(.declickSensitivity, d.declickSensitivity)
        declickOrder       = Self.snapOrder(try f(.declickOrder, d.declickOrder))
        declickDecrackle   = try b(.declickDecrackle, d.declickDecrackle)
        declickDeepTopBand = try b(.declickDeepTopBand, d.declickDeepTopBand)
        // A blob from before ShellacFilters 1.1 still carries that release's defaults,
        // 0.6 and 64, which upstream has since replaced. Values left at the old default
        // move to the new one; anything the user chose stays.
        if !c.contains(.declickDecrackle) {
            if declickSensitivity == 0.6 { declickSensitivity = d.declickSensitivity }
            if declickOrder == 64 { declickOrder = d.declickOrder }
        }

        dehumSensitivity = try f(.dehumSensitivity, d.dehumSensitivity)
        dehumBandwidth   = try f(.dehumBandwidth, d.dehumBandwidth)
        dehumSearchTo    = try f(.dehumSearchTo, d.dehumSearchTo)
        dehumHarmonics   = try f(.dehumHarmonics, d.dehumHarmonics)
        dehumFrequency   = try f(.dehumFrequency, d.dehumFrequency)
        dehumRumbleHz    = try f(.dehumRumbleHz, d.dehumRumbleHz)

        retunePercent  = try f(.retunePercent, d.retunePercent)
        retuneFromTags = try b(.retuneFromTags, d.retuneFromTags)
    }
}
