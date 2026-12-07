import QuartzCore

/// Turns raw beat events from an audio source into a smooth `DanceState` every frame.
final class DanceEngine {
    private let t0 = CACurrentMediaTime()
    private var lastBeats = 0
    private var beatCount = 0
    private var lastBeatTime = -10.0
    private var interval = 0.5
    private var strength = 0.0
    private var side = 1.0
    private var energy = 0.0
    private var awake = 0.0
    private var boopTime = -10.0

    private(set) var current = DanceState(time: 0, level: 0, awake: 0, beatCount: 0, sinceBeat: 10,
                                          beatInterval: 0.5, beatStrength: 0, side: 1, sinceBoop: 10)

    /// Advances one frame. Returns true if a beat landed on this frame.
    func update(_ s: AudioState.Snapshot) -> Bool {
        let now = CACurrentMediaTime() - t0
        let hearing = CACurrentMediaTime() - s.lastAudio < 1.5
        var beat = false

        if s.beats != lastBeats {
            lastBeats = s.beats
            if hearing { register(now, amp: 0.55 + 0.45 * Double(s.strength)); beat = true }
        } else if hearing && s.level > 0.12 && now - lastBeatTime > interval * 1.6 {
            register(now, amp: 0.35)   // keep grooving through songs with little bass
            beat = true
        }

        energy += ((hearing ? Double(s.level) : 0) - energy) * 0.12
        awake += ((hearing ? 1 : 0) - awake) * (hearing ? 0.08 : 0.01)
        current = DanceState(time: now, level: energy, awake: awake, beatCount: beatCount,
                             sinceBeat: now - lastBeatTime, beatInterval: interval, beatStrength: strength,
                             side: side, sinceBoop: now - boopTime)
        return beat
    }

    func boop() {
        boopTime = CACurrentMediaTime() - t0
        current.sinceBoop = 0
    }

    private func register(_ now: Double, amp: Double) {
        let iv = now - lastBeatTime
        if iv > 0.25 && iv < 1.5 { interval = interval * 0.7 + iv * 0.3 }
        lastBeatTime = now
        side = -side
        strength = amp
        beatCount += 1
    }
}
