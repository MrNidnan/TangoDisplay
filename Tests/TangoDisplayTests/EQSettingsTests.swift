import Foundation
import TangoDisplayCore

func runEQSettingsTests() {
    suite("EQSettings") {
        test("default layout: 50, 100, 250, 1k, 4k, 7.5k, and a 10 kHz low-pass that starts off") {
            let d = EQSettings.defaults
            try expectEqual(d.bands.map(\.frequency), [50, 100, 250, 1000, 4000, 7500, 10000])
            try expectEqual(d.bands.map(\.kind),
                            [.lowShelf, .parametric, .parametric, .parametric, .parametric, .highShelf, .lowPass])
            try expect(!d.bands[6].enabled, "the low-pass must start disabled")
            try expect(d.bands.allSatisfy { $0.gain == 0 })
            try expect(!d.bypassed)
            try expect(d.isFlat)
        }

        test("a user who never moved the old sliders gets the new layout") {
            try expectEqual(EQSettings.migrated(fromLegacyGains: [0, 0, 0, 0, 0]), .defaults)
            try expectEqual(EQSettings.migrated(fromLegacyGains: []), .defaults)
        }

        test("old five-band gains keep exactly the curve they made") {
            let m = EQSettings.migrated(fromLegacyGains: [6, -2, -3, 4, -9])
            try expectEqual(m.bands.map(\.frequency), [60, 100, 250, 1000, 4000, 12000, 10000])
            try expectEqual(m.bands.map(\.gain), [6, 0, -2, -3, 4, -9, 0])
            try expectEqual(m.bands.map(\.kind),
                            [.lowShelf, .parametric, .parametric, .parametric, .parametric, .highShelf, .lowPass])
            try expect(m.bands.allSatisfy { $0.bandwidth == 1 }, "old bells were one octave wide")
            try expect(m.bands[0...5].allSatisfy(\.enabled))
            try expect(!m.bands[6].enabled, "migration must not add a low-pass that was never there")
        }

        test("non-finite legacy gains read as 0") {
            let m = EQSettings.migrated(fromLegacyGains: [.nan, 3, .infinity, 0, 0])
            try expectEqual(m.bands.map(\.gain), [0, 0, 3, 0, 0, 0, 0])
        }

        test("Flat zeroes gains and switches pass filters off, keeping frequency, Q and type") {
            var eq = EQSettings.defaults
            eq.bands[3] = .init(.parametric, 900, bandwidth: 0.5, gain: -3)
            eq.bands[6].enabled = true
            let flat = eq.flattened()
            try expect(flat.bands.allSatisfy { $0.gain == 0 })
            try expect(!flat.bands[6].enabled)
            try expectEqual(flat.bands[3].frequency, 900)
            try expectEqual(flat.bands[3].bandwidth, 0.5)
            try expect(flat.isFlat)
            try expect(!eq.isFlat)
        }

        test("sanitised: clamped into range and padded to seven bands") {
            let s = EQSettings(bands: [.init(.parametric, 5, bandwidth: 40, gain: 30),
                                       .init(.highShelf, .nan, gain: .nan)]).sanitized()
            try expectEqual(s.bands.count, 7)
            try expectEqual(s.bands[0].frequency, 20)
            try expectEqual(s.bands[0].gain, 12)
            try expect(abs(EQSettings.q(octaves: s.bands[0].bandwidth) - EQSettings.qRange.lowerBound) < 0.01)
            try expectEqual(s.bands[1].frequency, EQSettings.defaultBands[1].frequency)
            try expectEqual(s.bands[1].gain, 0)
            try expectEqual(Array(s.bands[2...]), Array(EQSettings.defaultBands[2...]))
        }

        test("Q and octaves convert both ways; one octave is Q 1.41") {
            try expect(abs(EQSettings.q(octaves: 1) - 1.4142) < 0.001)
            for q: Float in [0.5, 1, 1.41, 2, 4.3, 8] {
                try expect(abs(EQSettings.q(octaves: EQSettings.octaves(q: q)) - q) < 0.001, "Q \(q)")
            }
        }

        test("round-trips through JSON") {
            var eq = EQSettings.defaults
            eq.bypassed = true
            eq.bands[5].gain = -6
            eq.bands[6].enabled = true
            let back = try JSONDecoder().decode(EQSettings.self, from: JSONEncoder().encode(eq))
            try expectEqual(back, eq)
        }
    }
}
