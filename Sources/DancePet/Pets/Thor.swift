#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#if os(Windows)
import CWinPlatform
import ucrt
#elseif os(Linux)
import CPulse
import Dispatch
import Glibc
#endif
#endif

final class Thor: Pet {
    static let id = "thor"
    static let displayName = "Thor"
    static let author = "prajapatisarvesh"

    private static func resource(_ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext)
            ?? Bundle.module.url(forResource: name, withExtension: ext)
    }

    #if canImport(Cocoa)
    private let atlas = Thor.resource("thor-dance", "png").flatMap { NSImage(contentsOf: $0) }
    private let thunder = Thor.resource("thunder", "wav").flatMap { NSSound(contentsOf: $0, byReference: false) }
    #elseif os(Windows) || os(Linux)
    private let atlas = Thor.resource("thor-dance", "png").flatMap { CGImage.fromPNG(url: $0) }
    private let thunderURL = Thor.resource("thunder", "wav")
    #endif
    #if os(Linux)
    private static let thunderQueue = DispatchQueue(label: "dancepet.thor.thunder", qos: .userInitiated)
    private struct PulseWAV {
        let format: pa_sample_format_t
        let rate: UInt32
        let channels: UInt8
        let pcm: Data
    }
    private lazy var thunderWAV: PulseWAV? = thunderURL.flatMap { Self.loadPulseWAV(from: $0) }
    #endif
    private let marker: URL
    private var previous: Date?
    private var nextCheck = 0.0
    private var strike = -10.0

    required init() {
        let config: URL
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            config = URL(fileURLWithPath: dir, isDirectory: true)
        } else {
            config = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        }
        marker = config.appendingPathComponent("dance-pet-thunder")
        previous = modificationDate()
    }

    private func modificationDate() -> Date? {
        try? marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func checkPrompt(at now: Double) {
        guard now >= nextCheck else { return }
        nextCheck = now + 0.05
        let date = modificationDate()
        defer { previous = date }
        guard date != nil, date != previous else { return }
        playThunder(at: now)
    }

    private func playThunder(at now: Double) {
        strike = now
        #if canImport(Cocoa)
        thunder?.stop()
        thunder?.play()
        #elseif os(Windows)
        thunderURL?.withUnsafeFileSystemRepresentation { ptr in
            if let ptr { dpw_play_wav_async(ptr) }
        }
        #elseif os(Linux)
        if let wav = thunderWAV {
            Self.thunderQueue.async {
                Self.playPulseWAV(wav)
            }
        }
        #endif
    }

    #if os(Linux)
    private static func readLE16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readLE32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func loadPulseWAV(from url: URL) -> PulseWAV? {
        guard let data = try? Data(contentsOf: url), data.count >= 44 else { return nil }
        let bytes = [UInt8](data)
        // Verify RIFF....WAVE header
        guard bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
              bytes[8] == 0x57, bytes[9] == 0x41, bytes[10] == 0x56, bytes[11] == 0x45 else { return nil }

        var audioFormat: UInt16 = 0
        var channels: UInt16 = 0
        var sampleRate: UInt32 = 0
        var bitsPerSample: UInt16 = 0
        var pcmRange: Range<Int>?

        let totalBytes = UInt64(bytes.count)
        var offset: UInt64 = 12
        while offset + 8 <= totalBytes {
            let off = Int(offset)
            let chunkSize = UInt64(readLE32(bytes, off + 4))
            let bodyStart = offset + 8
            guard bodyStart <= totalBytes else { break }
            let bodyEnd = min(totalBytes, bodyStart + chunkSize)
            let startIdx = Int(bodyStart)
            let endIdx = Int(bodyEnd)
            if bytes[off] == 0x66, bytes[off + 1] == 0x6D, bytes[off + 2] == 0x74, bytes[off + 3] == 0x20,
               endIdx - startIdx >= 16 {
                audioFormat = readLE16(bytes, startIdx)
                channels = readLE16(bytes, startIdx + 2)
                sampleRate = readLE32(bytes, startIdx + 4)
                bitsPerSample = readLE16(bytes, startIdx + 14)
            } else if bytes[off] == 0x64, bytes[off + 1] == 0x61, bytes[off + 2] == 0x74, bytes[off + 3] == 0x61 {
                pcmRange = startIdx..<endIdx
            }
            let padded = chunkSize + (chunkSize & 1)
            let next = bodyStart + padded
            guard next > offset, next <= totalBytes else { break }
            offset = next
        }

        guard let pcmRange, !pcmRange.isEmpty, channels >= 1, channels <= 8, sampleRate > 0 else { return nil }
        let paFormat: pa_sample_format_t
        switch (audioFormat, bitsPerSample) {
        case (1, 8): paFormat = PA_SAMPLE_U8
        case (1, 16): paFormat = PA_SAMPLE_S16LE
        case (1, 24): paFormat = PA_SAMPLE_S24LE
        case (1, 32): paFormat = PA_SAMPLE_S32LE
        case (3, 32): paFormat = PA_SAMPLE_FLOAT32LE
        default: return nil
        }
        let frameBytes = Int(channels) * Int(bitsPerSample / 8)
        guard frameBytes > 0, pcmRange.count >= frameBytes else { return nil }
        let alignedCount = (pcmRange.count / frameBytes) * frameBytes
        let alignedRange = pcmRange.lowerBound..<(pcmRange.lowerBound + alignedCount)
        return PulseWAV(format: paFormat, rate: sampleRate, channels: UInt8(channels), pcm: data.subdata(in: alignedRange))
    }

    private static func playPulseWAV(_ wav: PulseWAV) {
        var spec = pa_sample_spec(format: wav.format, rate: wav.rate, channels: wav.channels)
        var error: Int32 = 0
        guard let stream = pa_simple_new(nil, "Dance Pet", PA_STREAM_PLAYBACK, nil, "Thunder",
                                         &spec, nil, nil, &error) else { return }
        defer { pa_simple_free(stream) }
        _ = wav.pcm.withUnsafeBytes { raw in
            guard let base = raw.baseAddress, raw.count > 0 else { return Int32(0) }
            return pa_simple_write(stream, base, raw.count, &error)
        }
        _ = pa_simple_drain(stream, &error)
    }
    #endif

    func animatesBody(for move: DanceMove) -> Bool { true }

    private var phraseBeat = 0.0
    private var lastDanceTime: Double?

    func draw(in g: CGContext, dance: DanceState) {
        #if canImport(Cocoa) || os(Windows) || os(Linux)
        guard let atlas else { return }
        if dance.awake > 0.01 {
            if let lastDanceTime {
                let elapsed = max(0, dance.time - lastDanceTime)
                let next = phraseBeat + elapsed / max(0.1, dance.beatInterval)
                // Catch crossings even if a display refresh skips the exact pose.
                if [1.0, 3.0].contains(where: { cue in
                    floor((next - cue) / 16) > floor((phraseBeat - cue) / 16)
                }) {
                    playThunder(at: ProcessInfo.processInfo.systemUptime)
                }
                phraseBeat = next.truncatingRemainder(dividingBy: 16)
            }
            lastDanceTime = dance.time
        } else {
            phraseBeat = 0
            lastDanceTime = nil
        }
        let index = lastDanceTime == nil ? 0 : 1 + Int(phraseBeat * 12)
        let cell = 88
        let stage = CGRect(x: 12, y: 0, width: 176, height: 176)
        #if canImport(Cocoa)
        let source = CGRect(x: (index % 16) * cell,
                            y: Int(atlas.size.height) - (1 + index / 16) * cell,
                            width: cell, height: cell)
        NSGraphicsContext.current?.imageInterpolation = .none
        atlas.draw(in: stage, from: source, operation: .sourceOver, fraction: 1)
        let age = ProcessInfo.processInfo.systemUptime - strike
        if age < 0.55 {
            let bolt = source.offsetBy(dx: 0, dy: -atlas.size.height / 2)
            atlas.draw(in: stage, from: bolt, operation: .sourceOver, fraction: 1 - age / 0.55)
        }
        #elseif os(Windows) || os(Linux)
        // GDI+ and Cairo source coordinates are top-down: row 0 is at sy = 0, lightning overlay is in the lower half.
        let source = CGRect(x: (index % 16) * cell,
                            y: (index / 16) * cell,
                            width: cell, height: cell)
        g.saveGState()
        g.interpolationQuality = .none
        g.drawSprite(atlas, in: stage, from: source, alpha: 1)
        let age = ProcessInfo.processInfo.systemUptime - strike
        if age < 0.55 {
            let bolt = CGRect(x: source.minX,
                              y: source.minY + CGFloat(atlas.height / 2),
                              width: source.width, height: source.height)
            g.drawSprite(atlas, in: stage, from: bolt, alpha: CGFloat(1 - age / 0.55))
        }
        g.restoreGState()
        #endif
        #endif
    }
}
