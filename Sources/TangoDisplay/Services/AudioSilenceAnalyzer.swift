import AVFoundation
import Foundation

actor AudioSilenceAnalyzer {

    struct Result {
        let silenceAtStart: Double  // seconds
        let silenceAtEnd: Double    // seconds
    }

    static let shared = AudioSilenceAnalyzer()

    private var cache: [URL: Result] = [:]

    func analyze(url: URL) async -> Result {
        let key = url.standardizedFileURL
        if let cached = cache[key] { return cached }
        let result = Self.analyzeFile(url: key)
        cache[key] = result
        return result
    }

    func invalidate(url: URL) {
        cache.removeValue(forKey: url.standardizedFileURL)
    }

    func clearCache() {
        cache.removeAll()
    }

    enum Edge: Sendable { case leading, trailing }

    /// A measured run of quiet frames ending at a window that contains sound.
    /// A decode failure, cancellation, or an entirely quiet range cannot justify a cut.
    func quietEdge(of url: URL, from start: Double?, to end: Double?, edge: Edge) -> Double? {
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        else { return nil }
        let rate = file.processingFormat.sampleRate
        let total = file.length
        guard rate.isFinite, rate > 0, total > 0,
              let window = AVAudioFrameCount(exactly: max(1, (rate / 100).rounded(.down))),
              window <= AVAudioFrameCount.max / 32,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: window * 32)
        else { return nil }
        let duration = Double(total) / rate
        let firstSecond = max(0, start ?? 0)
        let lastSecond = min(duration, end ?? duration)
        guard firstSecond.isFinite, lastSecond.isFinite, firstSecond < lastSecond,
              let first = AVAudioFramePosition(exactly: (firstSecond * rate).rounded(.down)),
              let last = lastSecond == duration
                ? total : AVAudioFramePosition(exactly: (lastSecond * rate).rounded(.down)),
              last > first else { return nil }

        var scanned: AVAudioFramePosition = 0
        while scanned < last - first {
            guard !Task.isCancelled else { return nil }
            let count = AVAudioFrameCount(min(AVAudioFramePosition(buffer.frameCapacity), last - first - scanned))
            file.framePosition = edge == .leading ? first + scanned : last - scanned - AVAudioFramePosition(count)
            buffer.frameLength = 0
            guard (try? file.read(into: buffer, frameCount: count)) != nil,
                  buffer.frameLength == count, let channels = buffer.floatChannelData else { return nil }

            var examined = 0
            while examined < Int(count) {
                let width = min(Int(window), Int(count) - examined)
                let index = edge == .leading ? examined : Int(count) - examined - width
                if Self.containsSound(channels, channelCount: Int(buffer.format.channelCount),
                                      frames: index..<(index + width)) {
                    // Keep the entire first window that contains sound, including the attack.
                    return Double(scanned + AVAudioFramePosition(examined)) / rate
                }
                examined += width
            }
            scanned += AVAudioFramePosition(count)
        }
        return nil
    }

    // MARK: - Private

    private static let overviewRate: Double = 100.0   // samples per second
    // The existing 8-bit overview truncates peak * 255 and treats values up to 4 as quiet.
    private static let firstAudibleOverviewValue: Float = 5
    private static let scanWindow: Double = 10.0       // seconds to scan at each end

    private static func analyzeFile(url: URL) -> Result {
        guard let file = try? AVAudioFile(forReading: url) else {
            return Result(silenceAtStart: 0, silenceAtEnd: 0)
        }

        let nativeSampleRate = file.fileFormat.sampleRate
        let totalFrames = file.length
        guard nativeSampleRate > 0, totalFrames > 0 else {
            return Result(silenceAtStart: 0, silenceAtEnd: 0)
        }

        // Use mono float32 client format — AVAudioFile handles any channel/format conversion.
        guard let monoFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: nativeSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            return Result(silenceAtStart: 0, silenceAtEnd: 0)
        }

        guard let monoFile = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32,
                                              interleaved: false) else {
            return Result(silenceAtStart: 0, silenceAtEnd: 0)
        }
        _ = monoFormat  // used implicitly via forReading with commonFormat

        // Frames per overview sample (e.g. 441 frames at 44100 Hz → 100 samples/sec)
        let framesPerSample = AVAudioFrameCount(max(1, nativeSampleRate / overviewRate))
        let scanFrames = AVAudioFramePosition(scanWindow * nativeSampleRate)
        let startScanEnd = min(scanFrames, totalFrames)
        let endScanStart = max(0, totalFrames - scanFrames)

        guard let buffer = AVAudioPCMBuffer(pcmFormat: monoFile.processingFormat,
                                            frameCapacity: framesPerSample) else {
            return Result(silenceAtStart: 0, silenceAtEnd: 0)
        }

        // --- Scan start ---
        monoFile.framePosition = 0
        var startOverview: [Bool] = []
        var framesLeft = startScanEnd
        while framesLeft > 0 {
            let toRead = AVAudioFrameCount(min(Int64(framesPerSample), framesLeft))
            buffer.frameLength = 0
            guard (try? monoFile.read(into: buffer, frameCount: toRead)) != nil,
                  buffer.frameLength > 0 else { break }
            startOverview.append(isQuiet(buffer))
            framesLeft -= Int64(buffer.frameLength)
        }

        // --- Scan end (seek to last scanWindow seconds) ---
        monoFile.framePosition = endScanStart
        var endOverview: [Bool] = []
        while monoFile.framePosition < totalFrames {
            buffer.frameLength = 0
            guard (try? monoFile.read(into: buffer, frameCount: framesPerSample)) != nil,
                  buffer.frameLength > 0 else { break }
            endOverview.append(isQuiet(buffer))
        }

        let chunkDuration = Double(framesPerSample) / nativeSampleRate

        // Count consecutive silent samples from the very start
        var silenceAtStart: Double = 0
        for quiet in startOverview {
            guard quiet else { break }
            silenceAtStart += chunkDuration
        }

        // Count consecutive silent samples from the very end
        var silenceAtEnd: Double = 0
        for quiet in endOverview.reversed() {
            guard quiet else { break }
            silenceAtEnd += chunkDuration
        }

        return Result(silenceAtStart: silenceAtStart, silenceAtEnd: silenceAtEnd)
    }

    private static func isQuiet(_ buffer: AVAudioPCMBuffer) -> Bool {
        guard let channels = buffer.floatChannelData else { return false }
        return !containsSound(channels, channelCount: Int(buffer.format.channelCount),
                              frames: 0..<Int(buffer.frameLength))
    }

    private static func containsSound(_ channels: UnsafePointer<UnsafeMutablePointer<Float>>,
                                      channelCount: Int, frames: Range<Int>) -> Bool {
        for channel in 0..<channelCount {
            let samples = channels[channel]
            if frames.contains(where: {
                let sample = samples[$0]
                return !sample.isFinite || abs(sample) * 255 >= firstAudibleOverviewValue
            }) { return true }
        }
        return false
    }
}
