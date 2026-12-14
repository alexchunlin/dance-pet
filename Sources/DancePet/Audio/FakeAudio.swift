import Dispatch
import Foundation
#if canImport(QuartzCore)
import QuartzCore
#endif
#if os(Windows)
import ucrt
#endif

/// A metronome that pretends to be music, for working on pets without permissions or a song playing.
/// Plays 12 beats, then 4 beats of silence. Silence long enough to fall asleep needs real audio.
final class FakeAudio: AudioSource {
    let state = AudioState()
    private(set) var status: CaptureStatus = .starting
    private let period: Double
    private let queue = DispatchQueue(label: "dancepet.fakeaudio", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var next = CACurrentMediaTime()
    private var count = 0
    private var lastBeat = 0.0

    init(bpm: Double) { period = 60 / max(bpm, 30) }

    deinit {
        timer?.cancel()
        timer = nil
    }

    func start() {
        status = .listening
        queue.sync {
            timer?.cancel()
            next = CACurrentMediaTime()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
            t.setEventHandler { [weak self] in self?.step() }
            t.resume()
            timer = t
        }
    }

    func restart() {
        start()
    }

    private func step() {
        let now = CACurrentMediaTime()
        var beat = false
        if now >= next {
            next += period
            if next < now - period { next = now + period }
            count += 1
            if count % 16 < 12 { beat = true; lastBeat = now }
        }
        let playing = count % 16 < 12
        let age = max(0, now - lastBeat)
        let level = playing ? Float(0.35 + 0.45 * exp(-age * 6)) : 0
        var features = AudioFeatures()
        if playing {
            let backbeat = count.isMultiple(of: 2)
            let halfPeriod = period / 2
            let hatAge = age.truncatingRemainder(dividingBy: halfPeriod)
            features.kick = backbeat ? 0.15 * exp(-age * 12) : exp(-age * 10)
            features.snare = backbeat ? 0.9 * exp(-age * 13) : 0
            features.hiHat = 0.8 * exp(-hatAge * 20)
            features.bass = 0.35 + features.kick * 0.55
            features.vocal = 0.4 + 0.38 * sin(2 * .pi * now / (period * 3))
            features.treble = 0.2 + features.hiHat * 0.7
            features.onset = max(features.kick, features.snare, features.hiHat)
            features.brightness = 0.25 + features.hiHat * 0.55
        }
        state.push(level: level, beat: beat, strength: count % 4 == 1 ? 1 : 0.6, audible: playing, features: features)
    }
}
