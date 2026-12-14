import SwiftUI
import TangoDisplayCore
import TangoDisplayObjC

/// Controls for the ShellacFilters declick and dehum filters.
///
/// Help text is condensed from the measured rationale in
/// `Sources/TangoDisplayObjC/shellac/declick_core.h` and `dehum_core.h` — the defaults
/// were calibrated against 78 rpm tango transfers with real clicks injected into a
/// clean master at known positions, so the numbers in the tooltips are measurements,
/// not guidance.
///
/// Deliberately plain containers throughout: LabeledContent outside a Form gives the
/// label layout priority and squeezes the slider to near-zero width, which leaves the
/// knob off the visible track until a click forces a relayout, and DisclosureGroup
/// draws its own separators. Both showed up as rendering artefacts in the popover.
struct RestorationPopoverView: View {
    @EnvironmentObject private var settings: AppSettings

    @State private var showDehumAdvanced = false

    private var r: Binding<RestorationSettings> { $settings.restoration }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shellac restoration")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Enabled", isOn: r.enabled)
                .help("Repairs shellac transfers before the equaliser. Individual tracks can "
                    + "opt in or out from the setlist context menu.")

            // An override outranks this switch, so a track can be restored while it reads
            // off. Said out loud, because otherwise the sparkles badge looks like a lie.
            Text("Tracks marked **Restore this Track** are repaired whether this is on or not.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Skip on cortinas", isOn: r.skipOnCortinas)
                .disabled(!settings.restoration.enabled)
                .help("Cortinas are usually modern digital files, where a declicker only "
                    + "substitutes guesswork and the rumble filter costs real bass.")

            Divider()

            declickSection
            Divider()
            dehumSection
            Divider()
            retuneSection
            Divider()

            Text("Declick, Dehum and Retune by Nick Shaforostov — MIT\nShellacFilters v\(TDShellacFiltersVersion)")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .help("The upstream release these filters were built from. They ship compiled "
                    + "into TangoDisplay, so they update with the app.")
        }
        .padding(12)
        .frame(width: 340)
    }

    // MARK: - Declick

    private var declickSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: r.declickEnabled) {
                Text("Declick").font(.headline)
            }
            .help("Detects clicks as spikes in an autoregressive model's prediction residual "
                + "and reconstructs what the waveform should have been. Adds about 48 ms of "
                + "latency, about 256 ms with Decrackle on.")

            VStack(alignment: .leading, spacing: 8) {
                row("Sensitivity", r.declickSensitivity, 0...1, "%.2f",
                    help: "How readily a sample is called a click. The default, 0.9, puts the "
                        + "trigger at 2.85 sigma; weak detections get only a partial repair, "
                        + "so it reaches the small clicks while taking little from clean "
                        + "records.")

                HStack(spacing: 8) {
                    Text("Model order")
                        .font(.system(size: 11))
                        .frame(width: 78, alignment: .leading)
                    Picker("Model order", selection: r.declickOrder) {
                        Text("64").tag(Float(64))
                        Text("128").tag(Float(128))
                        Text("256").tag(Float(256))
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .help("Taps in the model that predicts what the waveform should have been. "
                    + "128 is the balance: about 1 dB more removal than 64 and less harm, at "
                    + "about twice the CPU. 256 changes clean records least but misses some "
                    + "short clicks.")

                Toggle("Decrackle", isOn: r.declickDecrackle)
                    .font(.system(size: 11))
                    .help("Runs every stage after the click repair: the shape fit, the body, "
                        + "fine, micro and mid stages, the flank repair and the crackle floor. "
                        + "Off leaves only detect-and-interpolate, so the music is left as it "
                        + "is and more crackle stays. Raises declick's latency from about 48 ms "
                        + "to about 256 ms, which also trims that much from the end of each track.")

                Toggle("Deep top-band cleaning", isOn: r.declickDeepTopBand)
                    .font(.system(size: 11))
                    .disabled(!settings.restoration.declickDecrackle)
                    .help("Clips crackle above 4.5 kHz to twice its background instead of four "
                        + "times: more of the top-band crackle goes, and more of the air with it. "
                        + "Needs Decrackle.")
            }
            .disabled(!settings.restoration.declickEnabled)
        }
    }

    // MARK: - Dehum

    private var dehumSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: r.dehumEnabled) {
                Text("Dehum").font(.headline)
            }
            .help("Finds continuous narrowband lines — mains hum, and the off-frequency "
                + "drones on speed-corrected disc transfers — and cancels them. Zero latency.")

            VStack(alignment: .leading, spacing: 8) {
                row("Sensitivity", r.dehumSensitivity, 0...1, "%.2f",
                    help: "How far a spectral peak must stand above its surroundings before "
                        + "it counts as a tone. The default maps to a 16 dB prominence "
                        + "threshold, which the reference hum clears on 87% of analysis "
                        + "hops while hum-free material manages at most 10%. Past about "
                        + "0.7, clean material starts qualifying.")

                row("Rumble", r.dehumRumbleHz, 0...200, "%.0f Hz", step: 1,
                    help: "High-pass corner for broadband turntable rumble — a separate "
                        + "defect that happens to share the band with hum. 0 turns it off. "
                        + "The 67 Hz default goes after rumble properly and takes the "
                        + "bottom octave of a double bass with it; wind it back towards 40 "
                        + "where the low end is worth keeping.")

                advancedToggle("Advanced", isOpen: $showDehumAdvanced)

                if showDehumAdvanced {
                    VStack(alignment: .leading, spacing: 8) {
                        row("Bandwidth", r.dehumBandwidth, 0.1...5, "%.2f Hz",
                            help: "Half width of each notch. 1 Hz costs nothing musically — "
                                + "a partial 5 Hz away loses 0.15 dB — and is wide enough "
                                + "to absorb the detector's own error before the frequency "
                                + "tracker converges on the line.")

                        row("Search to", r.dehumSearchTo, 40...500, "%.0f Hz", step: 5,
                            help: "Top of the range searched for hum automatically. Hum "
                                + "lives low; searching higher finds sustained musical "
                                + "notes instead — during calibration a bandoneón E4 at "
                                + "329 Hz was detected as hum and duly cancelled.")

                        row("Harmonics", r.dehumHarmonics, 1...8, "%.0f", step: 1,
                            help: "Multiples of each detected line to cancel as well. Mains "
                                + "buzz has them; the drones on speed-corrected disc "
                                + "transfers usually do not, and the extra notches land "
                                + "squarely in the musical register.")

                        row("Frequency", r.dehumFrequency, 0...500, "%.0f Hz", step: 1,
                            help: "0 detects the line automatically, which needs a few "
                                + "seconds of steady evidence before it engages — "
                                + "TangoDisplay shortens that by scanning the opening of "
                                + "the file before it plays. Set a frequency to pin the "
                                + "notch there instead, when you already know what you are "
                                + "removing.")
                    }
                    .padding(.leading, 10)
                }
            }
            .disabled(!settings.restoration.dehumEnabled)
        }
    }

    // MARK: - Retune

    private var retuneSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Retune").font(.headline)
                .help("Varispeed: speed and pitch move together, like a record turning faster "
                    + "or slower. Corrects transfers cut or digitised at the wrong speed. "
                    + "Independent of the Enabled switch above.")

            HStack(spacing: 8) {
                Text("Speed")
                    .font(.system(size: 11))
                    .frame(width: 78, alignment: .leading)

                AppSlider(value: r.retunePercent, range: -20...20, step: 0.05)
                    .frame(maxWidth: .infinity)

                RetuneSpeedField(percent: r.retunePercent)
                    .frame(width: 62)
            }
            .help("+1 % plays one per cent faster and about 17 cents sharper. Moves glide, "
                + "with no click or jump in pitch. Applies to every track until changed. "
                + "Type a value such as +1.5, -2 or -30c (cents) and press Return.")

            HStack {
                Text(String(format: "%+.0f cents", TDRetuneCents(Double(settings.restoration.retunePercent))))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { settings.restoration.retunePercent = 0 }
                    .controlSize(.small)
                    .disabled(settings.restoration.retunePercent == 0)
            }

            Toggle("Speed from RETUNE tags", isOn: r.retuneFromTags)
                .font(.system(size: 11))
                .help("Each new track starts at the speed in its RETUNE tag, as written by "
                    + "foo_rubato (\"-1.72% to A=440\"). Tracks without one, or with a "
                    + "correction under 1 %, play at their own speed.")
        }
    }

    // MARK: - Shared controls

    /// Fixed-width label and readout with the slider taking the slack, so the track can
    /// never collapse and hide its knob.
    private func row(
        _ label: String,
        _ value: Binding<Float>,
        _ range: ClosedRange<Float>,
        _ format: String,
        step: Float? = nil,
        help: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .frame(width: 78, alignment: .leading)

            AppSlider(value: value, range: range, step: step)
                .frame(maxWidth: .infinity)

            Text(String(format: format, value.wrappedValue))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 54, alignment: .trailing)
        }
        .help(help)
    }

    private func advancedToggle(_ title: String, isOpen: Binding<Bool>) -> some View {
        Button {
            isOpen.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOpen.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                Text(title)
                    .font(.system(size: 11))
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
}


/// The Speed readout, editable. Return, leaving the field, or Esc (the app-wide Esc
/// handler drops focus) applies what was typed; anything that does not parse puts the
/// current value back.
private struct RetuneSpeedField: View {
    @Binding var percent: Float
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Speed", text: $text)
            .font(.system(size: 11, design: .monospaced))
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { isFocused in
                if !isFocused { commit() }
            }
            .onChange(of: percent) { _ in
                if !focused { text = Self.format(percent) }
            }
            .onAppear { text = Self.format(percent) }
    }

    private func commit() {
        var parsed = 0.0
        if TDRetuneParse(text, &parsed) {
            // Round to the slider's 0.05 % step so the two always agree.
            percent = Float((parsed * 20).rounded() / 20)
        }
        text = Self.format(percent)
    }

    private static func format(_ value: Float) -> String {
        String(format: "%+.2f%%", value)
    }
}
