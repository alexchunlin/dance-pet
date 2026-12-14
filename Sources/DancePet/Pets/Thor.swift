#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#if os(Windows)
import CWinPlatform
import ucrt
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
    #elseif os(Windows)
    private let atlas = Thor.resource("thor-dance", "png").flatMap { CGImage.fromPNG(url: $0) }
    private let thunderURL = Thor.resource("thunder", "wav")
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
        #endif
    }

    func animatesBody(for move: DanceMove) -> Bool { true }

    private var phraseBeat = 0.0
    private var lastDanceTime: Double?

    func draw(in g: CGContext, dance: DanceState) {
        #if canImport(Cocoa) || os(Windows)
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
        #elseif os(Windows)
        // GDI+ source coordinates are top-down: row 0 is at sy = 0, lightning overlay is in the lower half.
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
