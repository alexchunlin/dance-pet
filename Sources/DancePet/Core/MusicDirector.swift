import Foundation
#if os(Windows)
import ucrt
#endif

enum MusicMood: String {
    case chill = "Chill"
    case groove = "Groove"
    case bass = "Bass & hats"
    case driving = "Driving"

    var repertoire: [DanceMove] {
        switch self {
        case .chill: [.chillSway, .ribSlide, .bodyWave, .lighterSway, .stepTouch, .vocalSway, .slide, .float]
        case .groove: [.boogalooRoll, .fresno, .dougie, .ribSlide, .grapevine, .toeHeel, .sprinkler, .overheadClap, .cabbagePatch, .twist, .moonwalk, .disco, .shimmy, .bassRoll]
        case .bass: [.dougie, .twerk, .chestHit, .downLock, .boogalooRoll, .fresno, .kickout, .stomp, .robot, .moonwalk]
        case .driving: [.houseJack, .runningMan, .downLock, .brightSpin, .fresno, .chestHit, .toprock, .daBlocBoy, .worm, .hatShuffle, .doubleHop, .disco, .finale, .freeze]
        }
    }
}

/// Section-scale evidence, separate from the fast envelopes that articulate individual joints.
struct MusicDirector {
    private(set) var mood = MusicMood.chill
    private var candidate = MusicMood.chill
    private var candidateAge = 0.0
    private var bass = 0.0, attacks = 0.0, hats = 0.0, energy = 0.0
    private var snare = 0.0, vocal = 0.0, brightness = 0.0, energyBaseline = 0.0
    private var clock = 0.0
    private var previousHat = 0.0, previousSnare = 0.0
    private var lastHat = -2.0, lastSnare = -2.0
    private var hatRate = 0.0, snareRate = 0.0
    private var history: [DanceMove] = []
    private var selections = 0
    private var lastSelection: [DanceMove: Int] = [:]
    private var pending: DanceMove?

    mutating func listen(_ a: DanceAudio, seconds: Double, interval: Double) {
        let dt = min(0.2, max(0, seconds))
        clock += dt
        // Leaky event counts estimate subdivisions and backbeat spacing in hits/second.
        let decay = exp(-dt/1.5)
        hatRate *= decay
        snareRate *= decay
        if a.hiHat > 0.20 && a.hiHat-previousHat > 0.055 && clock-lastHat > 0.065 {
            hatRate += 1/1.5
            lastHat = clock
        }
        if a.snare > 0.23 && a.snare-previousSnare > 0.06 && clock-lastSnare > 0.18 {
            snareRate += 1/1.5
            lastSnare = clock
        }
        previousHat = a.hiHat
        previousSnare = a.snare
        let k = 1 - exp(-dt/1.2)
        bass += (a.bass-bass)*k
        snare += (a.snare-snare)*k
        hats += (a.hiHat-hats)*k
        energy += (a.level-energy)*k
        attacks += (max(a.onset, a.snare, a.kick)-attacks)*k
        vocal += (a.vocal-vocal)*k
        brightness += (a.brightness-brightness)*k
        let baselineK = 1 - exp(-dt/8.0)
        energyBaseline += (a.level-energyBaseline)*baselineK

        let proposed: MusicMood
        let busyHats = hatRate*interval > 1.45
        let spacedSnare = snareRate*interval < 0.85
        if bass > 0.40 && hats > 0.11 && attacks > 0.18 && busyHats && spacedSnare {
            proposed = .bass
        } else if attacks > 0.26 && energy > 0.28 && (interval < 0.53 || hats > 0.35) {
            proposed = .driving
        } else if attacks < 0.13 || (energy < 0.22 && hats < 0.12) {
            proposed = .chill
        } else {
            proposed = .groove
        }
        if proposed != candidate { candidate = proposed; candidateAge = 0 }
        candidateAge += dt
        if candidateAge >= 1.6 && mood != candidate {
            mood = candidate
            pending = nil
        }
    }

    var phraseBeats: Int { pending != nil ? 2 : (mood == .chill ? 12 : 8) }

    private var dropBoost: Double { max(0, energy - energyBaseline) }

    private func contextBoost(for move: DanceMove, audio: DanceAudio) -> Double {
        let bright = min(1, max(0, (brightness - 0.55) / 0.35))
        let vocalFocus = min(1, max(0, (vocal - 0.55) / 0.40))
        let drop = min(1, max(0, (dropBoost - 0.12) / 0.20))
        let crisp = min(1, max(0, (min(max(hats, audio.hiHat), max(snare, audio.snare)) - 0.30) / 0.40))
        let smoothBass = min(1, max(0, (bass - 0.55) / 0.30)) * min(1, max(0, (0.26 - attacks) / 0.10))
        let quiet = min(1, max(0, (0.30 - energy) / 0.20))
        switch move {
        case .disco, .shimmy: return 0.55 * bright
        case .brightSpin: return 0.18 * bright
        case .finale, .stomp, .doubleHop: return 0.55 * drop
        case .vocalSway, .slide, .lighterSway: return 0.35 * vocalFocus
        case .robot, .freeze: return 0.55 * crisp
        case .moonwalk, .bassRoll: return 0.55 * smoothBass
        case .float: return 0.35 * quiet
        default: return 0
        }
    }

    mutating func next(after current: DanceMove, audio: DanceAudio) -> DanceMove {
        if let pending {
            self.pending = nil
            remember(pending)
            return pending
        }
        let pool = mood.repertoire
        func score(_ move: DanceMove) -> Double {
            let recency = history.lastIndex(of: move).map { history.count - 1 - $0 }
            let repeatCost = recency.map { 0.85 / Double($0 + 1) } ?? 0
            let priority = Double(pool.count - (pool.firstIndex(of: move) ?? pool.count)) * 0.085
            let waiting = selections - (lastSelection[move] ?? 0)
            return Double(waiting)*0.055 + priority + move.affinity(audio)*0.35 + contextBoost(for: move, audio: audio) - repeatCost
        }
        let next = pool.filter { $0 != current }.max { score($0) < score($1) } ?? .stepTouch
        // Collect the feet before entering or leaving a low, wide stance from traveling footwork.
        if (current == .twerk && next.travels) || (next == .twerk && current.travels) {
            pending = next
            remember(.stepTouch)
            return .stepTouch
        }
        remember(next)
        return next
    }

    mutating func cancelTransition() { pending = nil }

    private mutating func remember(_ move: DanceMove) {
        selections += 1
        lastSelection[move] = selections
        history.append(move)
        if history.count > 5 { history.removeFirst() }
    }
}

extension DanceMove {
    var travels: Bool {
        switch self {
        case .grapevine, .runningMan, .slide, .moonwalk, .hatShuffle, .boogalooRoll: true
        default: false
        }
    }
}
