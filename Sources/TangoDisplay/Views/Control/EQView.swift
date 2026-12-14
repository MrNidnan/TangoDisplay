import AppKit
import SwiftUI
import TangoDisplayCore

/// Seven-band parametric equaliser for the built-in player.
///
/// Each column is one band: drag for gain, double-click to set its type, frequency and
/// Q. Pass filters (the 10 kHz low-pass by default) have no gain, so their column is an
/// on/off switch instead. IN/OUT bypasses the whole EQ for A/B against flat.
struct EQView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var editing: Int?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Equaliser")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(settings.eq.bypassed ? "OUT" : "IN") {
                    settings.eq.bypassed.toggle()
                }
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(settings.eq.bypassed ? Color.secondary : ControlTheme.accent)
                .buttonStyle(.borderless)
                .help(settings.eq.bypassed
                      ? "Bypassed — playing flat. Click to switch the EQ back in."
                      : "Click to bypass the EQ and compare against flat.")
            }

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<EQSettings.bandCount, id: \.self) { i in
                    BandColumn(band: band(i))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { editing = i }
                        .popover(isPresented: Binding(
                            get: { editing == i },
                            set: { if !$0 { editing = nil } }
                        )) {
                            BandEditor(band: band(i), defaultBand: EQSettings.defaultBands[i])
                        }
                }
            }
            .opacity(settings.eq.bypassed ? 0.45 : 1)

            HStack {
                Text("Double-click a band to edit")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Flat") { settings.eq = settings.eq.flattened() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .disabled(settings.eq.isFlat)
                    .help("Every gain to 0 dB and the pass filters off. Frequencies, Q and types stay.")
            }
        }
        .padding(12)
        .frame(width: 300)
    }

    /// One write per edit, sanitised, so the player applies a single consistent change.
    private func band(_ i: Int) -> Binding<EQSettings.Band> {
        Binding(
            get: { settings.eq.bands[i] },
            set: { newValue in
                var eq = settings.eq
                eq.bands[i] = newValue
                settings.eq = eq.sanitized()
            }
        )
    }
}

private func frequencyLabel(_ hz: Float) -> String {
    guard hz >= 1000 else { return "\(Int(hz.rounded()))" }
    let k = hz / 1000
    return k == k.rounded() ? "\(Int(k))k" : String(format: "%.1fk", k)
}

private struct BandColumn: View {
    @Binding var band: EQSettings.Band

    var body: some View {
        VStack(spacing: 4) {
            Text(topLabel)
                .font(.system(size: 9))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(height: 14)

            if band.kind.hasGain {
                VerticalSlider(value: $band.gain, range: EQSettings.gainRange)
                    .frame(width: 20, height: 100)
                    .disabled(!band.enabled)
                    .opacity(band.enabled ? 1 : 0.4)
            } else {
                Button { band.enabled.toggle() } label: {
                    Image(systemName: "power")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(band.enabled ? ControlTheme.accent : Color.secondary)
                        .frame(width: 20, height: 100)
                }
                .buttonStyle(.plain)
                .help("\(band.kind.displayName) at \(frequencyLabel(band.frequency)) Hz: "
                      + (band.enabled ? "on. Click to switch off." : "off. Click to cut above it."))
            }

            Text(frequencyLabel(band.frequency))
                .font(.system(size: 10))
                .foregroundStyle(band.enabled ? .secondary : .tertiary)
        }
        .frame(width: 38)
    }

    private var topLabel: String {
        switch band.kind {
        case .lowPass:  return "LP"
        case .highPass: return "HP"
        default:
            guard band.enabled else { return "off" }
            let v = band.gain
            if v == 0 { return "0" }
            return v > 0 ? "+\(Int(v.rounded()))" : "\(Int(v.rounded()))"
        }
    }
}

/// Type, frequency, Q, gain and on/off for one band. Fields apply on Return.
private struct BandEditor: View {
    @Binding var band: EQSettings.Band
    let defaultBand: EQSettings.Band

    private var q: Binding<Float> {
        Binding(get: { (EQSettings.q(octaves: band.bandwidth) * 100).rounded() / 100 },
                set: { band.bandwidth = EQSettings.octaves(q: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("On", isOn: $band.enabled)

            Picker("Type", selection: $band.kind) {
                ForEach(EQSettings.FilterKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }

            field("Frequency", value: $band.frequency, unit: "Hz")

            if band.kind.hasWidth {
                field("Q", value: q, unit: "")
                    .help("Higher is narrower. 1.41 is one octave wide.")
            }
            if band.kind.hasGain {
                field("Gain", value: $band.gain, unit: "dB")
            }

            HStack {
                Spacer()
                Button("Reset band") { band = defaultBand }
                    .controlSize(.small)
                    .disabled(band == defaultBand)
            }
        }
        .padding(12)
        .frame(width: 220)
    }

    private func field(_ label: String, value: Binding<Float>, unit: String) -> some View {
        HStack {
            Text(label).frame(width: 70, alignment: .leading)
            TextField(label, value: value, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .labelsHidden()
            Text(unit).frame(width: 22, alignment: .leading).foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
    }
}

private struct VerticalSlider: NSViewRepresentable {
    @Binding var value: Float
    let range: ClosedRange<Float>

    // KnobDrawingSlider for the macOS 26 unpainted-knob defect — see AppSlider.swift. It
    // bites hardest here: these default to 0 dB, which is also NSSlider's own default, so
    // the value never changes and a flat EQ shows five knobless tracks.
    func makeNSView(context: Context) -> KnobDrawingSlider {
        let slider = KnobDrawingSlider()
        slider.isVertical = true
        slider.minValue = Double(range.lowerBound)
        slider.maxValue = Double(range.upperBound)
        slider.numberOfTickMarks = 5
        slider.allowsTickMarkValuesOnly = false
        slider.doubleValue = Double(value)
        slider.pendingValue = Double(value)
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.valueChanged(_:))
        return slider
    }

    func updateNSView(_ nsView: KnobDrawingSlider, context: Context) {
        nsView.pendingValue = Double(value)
        if Float(nsView.doubleValue) != value {
            nsView.doubleValue = Double(value)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value: $value) }

    class Coordinator: NSObject {
        var value: Binding<Float>
        init(value: Binding<Float>) { self.value = value }
        @objc func valueChanged(_ sender: NSSlider) {
            value.wrappedValue = Float(sender.doubleValue)
        }
    }
}
