import Foundation
#if canImport(QuartzCore)
import QuartzCore
#endif
#if os(Windows)
import ucrt
#endif

/// Turns audio measurements into a smooth dance state every frame.
final class DanceEngine {
    private let t0: Double
    private var lastBeats = 0
    private var beatCount = 0
    private var lastBeatTime = -10.0
    private var lastDetectedBeatTime = -10.0
    private let previewInterval = 0.55
    private var interval = 0.5
    private var beatIntervals: [Double] = []
    private var strength = 0.0
    private var side = 1.0
    private var awake = 0.0
    private var boopTime = -10.0
    private var audio = DanceAudio()
    private var score = DanceScore()

    /// nil follows the music. A fixed choice has a built-in beat when audio is silent.
    var manualMove: DanceMove? { didSet { director.cancelTransition(); moodSwitchPending = false } }
    private(set) var director = MusicDirector()
    private var move: DanceMove = .chillSway
    private var moveStartedAt = -1.0
    private var moveStartedOnBeat = 0
    private var moodSwitchPending = false

    private(set) var current = DanceState(time: 0, level: 0, awake: 0, beatCount: 0, sinceBeat: 10,
                                          beatInterval: 0.5, beatStrength: 0, side: 1, sinceBoop: 10)

    init(startTime: Double = CACurrentMediaTime()) {
        self.t0 = startTime
    }

    /// Advances one frame. Returns true if a beat landed on this frame.
    func update(_ s: AudioState.Snapshot, allowDance: Bool = true, at clock: Double = CACurrentMediaTime()) -> Bool {
        let now = clock - t0
        let hearing = allowDance && clock - s.lastAudio < 1.5
        let previewing = allowDance && !hearing && manualMove != nil
        let incoming = hearing ? DanceAudio(level: Double(s.level), kick: Double(s.kick),
                                            snare: Double(s.snare), hiHat: Double(s.hiHat),
                                            bass: Double(s.bass), vocal: Double(s.vocal),
                                            treble: Double(s.treble), onset: Double(s.onset),
                                            brightness: Double(s.brightness),
                                            subBass: Double(s.subBass),
                                            midDensity: Double(s.midDensity),
                                            roughness: Double(s.roughness),
                                            pulseClarity: Double(s.pulseClarity)) : DanceAudio()
        var beat = false

        if s.beats != lastBeats {
            lastBeats = s.beats
            if hearing {
                learnTempo(at: now)
                register(now, amp: 0.55 + 0.45 * Double(s.strength))
                beat = true
            }
        } else if previewing && now - lastBeatTime >= previewInterval {
            register(now, amp: 0.75)
            beat = true
        } else if hearing && s.level > 0.12 && now - lastDetectedBeatTime >= interval * 1.6
                    && now - lastBeatTime >= interval {
            // Free-run at the last estimated tempo when the detector goes quiet.
            register(now, amp: 0.35)
            beat = true
        }

        if hearing && s.tempoInterval >= 0.32 && s.tempoInterval <= 0.85 {
            // Blend toward AudioAnalyzer's comb-filter tempo estimate for rapid lock-on.
            let blend = beatIntervals.count < 3 ? 0.25 : 0.04
            interval += (s.tempoInterval - interval) * blend
        }

        let active = hearing || previewing
        let pulse = exp(-(now - lastBeatTime) * 5)
        let demo = DanceAudio(level: 0.48, kick: 0.55 + 0.45 * pulse, snare: 0.55 + 0.45 * pulse,
                              hiHat: 0.72, bass: 0.84, vocal: 0.76, treble: 0.80,
                              onset: 0.55 + 0.45 * pulse, brightness: 0.89)
        audio.approach(previewing ? demo : incoming)
        awake += ((active ? 1 : 0) - awake) * (active ? 0.08 : 0.01)

        if !allowDance { awake = 0 }

        let previousMood = director.mood
        let previousGenre = director.genre
        director.listen(incoming, seconds: now - current.time, interval: interval)
        let repertoire = director.activeRepertoire
        if director.mood != previousMood {
            moodSwitchPending = !repertoire.contains(move)
        } else if director.genre != previousGenre && director.genre != .auto && !repertoire.contains(move) {
            moodSwitchPending = true
        }
        if let manualMove {
            moodSwitchPending = false
            select(manualMove, at: now)
        } else if hearing && director.mood == .chill && now - lastBeatTime > 2*interval
                    && !repertoire.contains(move) {
            select(.chillSway, at: now)
        } else if hearing && beat && (beatCount - moveStartedOnBeat >= director.phraseBeats || moodSwitchPending) {
            select(director.next(after: move, audio: audio), at: now)
        }

        let elapsed = now - current.time
        current = DanceState(time: now, level: audio.level, awake: awake, beatCount: beatCount,
                             sinceBeat: now - lastBeatTime, beatInterval: previewing ? previewInterval : interval, beatStrength: strength,
                             side: side, sinceBoop: now - boopTime, move: move, audio: audio,
                             moveBlend: min(1, (now - moveStartedAt) / 0.2))
        current.motion = score.advance(seconds: elapsed, beat: beat, interval: current.beatInterval, state: current)
        return beat
    }

    func boop() {
        boopTime = CACurrentMediaTime() - t0
        current.sinceBoop = 0
    }

    private func select(_ next: DanceMove, at time: Double) {
        moodSwitchPending = false
        guard next != move else { return }
        move = next
        moveStartedAt = time
        moveStartedOnBeat = beatCount
    }

    private func learnTempo(at time: Double) {
        let elapsed = time - lastDetectedBeatTime
        lastDetectedBeatTime = time
        if elapsed >= 4.0 {
            beatIntervals.removeAll(keepingCapacity: true)
            return
        }
        guard elapsed >= 0.20 && elapsed < 2.4 else { return }
        var folded = elapsed
        while folded > 0.85 { folded *= 0.5 }
        while folded < 0.32 { folded *= 2.0 }
        if folded * 0.5 >= 0.32 && abs(folded * 0.5 - interval) <= interval * 0.18 {
            folded *= 0.5
        } else if folded * 2.0 <= 0.85 && abs(folded * 2.0 - interval) <= interval * 0.18 {
            folded *= 2.0
        }
        beatIntervals.append(folded)
        if beatIntervals.count > 8 { beatIntervals.removeFirst() }
        let sorted = beatIntervals.sorted()
        let mid = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) * 0.5 : sorted[mid]
        interval = interval * 0.75 + median * 0.25
    }

    private func register(_ now: Double, amp: Double) {
        lastBeatTime = now
        side = -side
        strength = amp
        beatCount += 1
    }
}
