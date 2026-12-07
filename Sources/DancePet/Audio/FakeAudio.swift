import Foundation
import QuartzCore

/// A metronome that pretends to be music, for working on pets without permissions or a song playing.
/// Plays 12 beats, then 4 beats of silence. Silence long enough to fall asleep needs real audio.
final class FakeAudio: AudioSource {
    let state = AudioState()
    private(set) var status: CaptureStatus = .starting
    private let period: Double
    private var timer: Timer?
    private var next = CACurrentMediaTime()
    private var count = 0
    private var lastBeat = 0.0

    init(bpm: Double) { period = 60 / max(bpm, 30) }

    func start() {
        status = .listening
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func restart() {}

    private func step() {
        let now = CACurrentMediaTime()
        var beat = false
        if now >= next {
            next += period
            count += 1
            if count % 16 < 12 { beat = true; lastBeat = now }
        }
        let playing = count % 16 < 12
        let level = playing ? Float(0.35 + 0.45 * exp(-(now - lastBeat) * 6)) : 0
        state.push(level: level, beat: beat, strength: count % 4 == 1 ? 1 : 0.6, audible: playing)
    }
}
