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
        case .groove: [.boogalooRoll, .fresno, .dougie, .ribSlide, .grapevine, .toeHeel, .sprinkler, .overheadClap, .cabbagePatch, .twist, .moonwalk, .disco, .shimmy]
        case .bass: [.dougie, .twerk, .chestHit, .downLock, .boogalooRoll, .fresno, .kickout, .stomp, .robot, .moonwalk]
        case .driving: [.houseJack, .runningMan, .downLock, .brightSpin, .fresno, .chestHit, .toprock, .daBlocBoy, .worm, .hatShuffle, .doubleHop, .disco, .finale]
        }
    }
}

enum MusicGenre: String, CaseIterable, Equatable {
    case auto = "Auto"
    case country = "Country"
    case hipHop = "Hip-Hop / Rap"
    case rock = "Rock & Roll"
    case electronic = "Electronic"
    case popFunk = "Pop / Funk"
    case acoustic = "Acoustic / Ballad"

    func repertoire(for mood: MusicMood) -> [DanceMove] {
        switch self {
        case .auto:
            return mood.repertoire
        case .country:
            switch mood {
            case .chill:
                return [.lighterSway, .chillSway, .vocalSway, .stepTouch, .slide]
            case .groove, .bass, .driving:
                return [.grapevine, .toeHeel, .stepTouch, .overheadClap, .sprinkler, .twist, .lighterSway, .slide, .vocalSway]
            }
        case .hipHop:
            switch mood {
            case .chill:
                return [.ribSlide, .chillSway, .bodyWave, .stepTouch]
            case .groove:
                return [.dougie, .boogalooRoll, .fresno, .chestHit, .ribSlide, .cabbagePatch, .toprock]
            case .bass, .driving:
                return [.dougie, .daBlocBoy, .twerk, .chestHit, .downLock, .fresno, .boogalooRoll, .toprock, .kickout]
            }
        case .rock:
            switch mood {
            case .chill:
                return [.lighterSway, .bodyWave, .chillSway, .vocalSway]
            case .groove:
                return [.stomp, .overheadClap, .twist, .houseJack, .brightSpin, .snareSnap, .lighterSway]
            case .bass, .driving:
                return [.stomp, .doubleHop, .houseJack, .brightSpin, .overheadClap, .finale, .twist, .snareSnap]
            }
        case .electronic:
            switch mood {
            case .chill:
                return [.float, .bodyWave, .ribSlide, .slide, .chillSway]
            case .groove:
                return [.robot, .moonwalk, .houseJack, .runningMan, .hatShuffle, .disco]
            case .bass, .driving:
                return [.runningMan, .houseJack, .robot, .hatShuffle, .brightSpin, .disco, .finale, .doubleHop, .moonwalk]
            }
        case .popFunk:
            switch mood {
            case .chill:
                return [.vocalSway, .bodyWave, .slide, .ribSlide, .lighterSway, .chillSway]
            case .groove, .bass, .driving:
                return [.disco, .moonwalk, .boogalooRoll, .fresno, .shimmy, .cabbagePatch, .toeHeel, .grapevine, .sprinkler, .overheadClap, .twist, .brightSpin]
            }
        case .acoustic:
            return [.chillSway, .vocalSway, .lighterSway, .bodyWave, .slide, .float, .ribSlide, .stepTouch]
        }
    }
}

/// Section-scale evidence, separate from the fast envelopes that articulate individual joints.
struct MusicDirector {
    private(set) var mood = MusicMood.chill
    private(set) var genre = MusicGenre.auto
    private var candidate = MusicMood.chill
    private var candidateAge = 0.0
    private var genreCandidate = MusicGenre.auto
    private var genreCandidateAge = 0.0
    private var hasTimbralSignal = false
    private var timbralAbsenceAge = 0.0
    private var silenceAge = 0.0
    private var bass = 0.0, kick = 0.0, attacks = 0.0, hats = 0.0, energy = 0.0
    private var snare = 0.0, vocal = 0.0, brightness = 0.0, energyBaseline = 0.0
    private var subBass = 0.0, midDensity = 0.0, roughness = 0.0, pulseClarity = 0.0
    private var clock = 0.0
    private var previousHat = 0.0, previousSnare = 0.0
    private var lastHat = -2.0, lastSnare = -2.0
    private var hatRate = 0.0, snareRate = 0.0
    private var history: [DanceMove] = []
    private var selections = 0
    private var lastSelection: [DanceMove: Int] = [:]
    private var pending: DanceMove?

    var activeRepertoire: [DanceMove] {
        genre == .auto ? mood.repertoire : genre.repertoire(for: mood)
    }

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
        kick += (a.kick-kick)*k
        snare += (a.snare-snare)*k
        hats += (a.hiHat-hats)*k
        energy += (a.level-energy)*k
        attacks += (max(a.onset, a.snare, a.kick)-attacks)*k
        vocal += (a.vocal-vocal)*k
        brightness += (a.brightness-brightness)*k
        let baselineK = 1 - exp(-dt/8.0)
        energyBaseline += (a.level-energyBaseline)*baselineK

        let gk = 1 - exp(-dt/2.5)
        let timbralSum = a.subBass + a.midDensity + a.roughness + a.pulseClarity
        let timbralPresent = timbralSum > 0.08
        if timbralPresent {
            timbralAbsenceAge = 0
        } else if hasTimbralSignal && energy >= 0.05 {
            timbralAbsenceAge += dt
            if timbralAbsenceAge > 3.0 {
                hasTimbralSignal = false
                genre = .auto
                genreCandidate = .auto
                genreCandidateAge = 0
                pending = nil
            }
        }
        if timbralPresent && (!hasTimbralSignal || silenceAge > 3.0) {
            subBass = a.subBass
            midDensity = a.midDensity
            roughness = a.roughness
            pulseClarity = a.pulseClarity
            hasTimbralSignal = true
        } else {
            subBass += (a.subBass - subBass) * gk
            midDensity += (a.midDensity - midDensity) * gk
            roughness += (a.roughness - roughness) * gk
            pulseClarity += (a.pulseClarity - pulseClarity) * gk
            if timbralPresent { hasTimbralSignal = true }
        }

        let proposed: MusicMood
        let busyHats = hatRate*interval > 1.45
        let spacedSnare = snareRate*interval < 0.85
        let lockedSubGroove = hasTimbralSignal && subBass > 0.55 && pulseClarity > 0.55
            && energy > 0.35 && attacks > 0.07 && interval > 0.52
        let lockedPulse = hasTimbralSignal && pulseClarity > 0.45 && energy > 0.30 && attacks > 0.06
        if (bass > 0.40 && hats > 0.11 && attacks > 0.18 && busyHats && spacedSnare) || lockedSubGroove {
            proposed = .bass
        } else if attacks > 0.26 && energy > 0.28 && (interval < 0.53 || hats > 0.35) {
            proposed = .driving
        } else if (!lockedPulse && attacks < 0.13) || (energy < 0.22 && hats < 0.12) {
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

        if hasTimbralSignal {
            updateGenre(dt: dt, interval: interval, busyHats: busyHats, spacedSnare: spacedSnare)
        }
    }

    private mutating func updateGenre(dt: Double, interval: Double, busyHats: Bool, spacedSnare: Bool) {
        if energy < 0.05 {
            silenceAge += dt
            if silenceAge > 3.0 {
                genre = .auto
                genreCandidate = .auto
                genreCandidateAge = 0
                pending = nil
            }
            return
        }
        silenceAge = 0

        func ramp(_ value: Double, from lo: Double, to hi: Double) -> Double {
            guard hi != lo else { return value >= hi ? 1 : 0 }
            return min(1, max(0, (value - lo) / (hi - lo)))
        }

        // 1. Acoustic / Ballad: quiet/gentle passages or unpulsed low-grit harmonies.
        let quietGentle = ramp(attacks, from: 0.16, to: 0.06) * ramp(energy, from: 0.28, to: 0.12)
        let unpulsed = ramp(pulseClarity, from: 0.28, to: 0.10)
            * ramp(attacks, from: 0.18, to: 0.08)
            * ramp(roughness, from: 0.24, to: 0.08)
        let acousticScore = max(quietGentle, unpulsed) * 1.15
            - ramp(roughness, from: 0.24, to: 0.40) * 0.60
            - ramp(pulseClarity, from: 0.35, to: 0.55) * 0.50

        // 2. Rock & Roll: high spectral grit + dense midrange wall (distorted guitars & cymbals).
        let rockGrit = ramp(roughness, from: 0.22, to: 0.45)
        let rockMid = ramp(midDensity, from: 0.28, to: 0.52)
        let rockDrive = 0.5 * ramp(energy, from: 0.18, to: 0.55) + 0.5 * ramp(attacks, from: 0.12, to: 0.40)
        let rockSubPenalty = ramp(subBass - roughness, from: 0.15, to: 0.35) * 0.70
        let rockScore = rockGrit * (0.65 + 0.45 * rockMid + 0.25 * rockDrive) - rockSubPenalty

        // 3. Hip-Hop / Rap: strong 808 sub-bass + slower rap pocket or trap hi-hats + sparse mids.
        let hipHopSub = ramp(subBass, from: 0.34, to: 0.55)
        let lowGrit = ramp(roughness, from: 0.34, to: 0.20)
        let sparseMid = ramp(midDensity, from: 0.48, to: 0.22)
        let slowPocket = ramp(interval, from: 0.52, to: 0.62)
        let trapHats = ramp(hatRate * interval, from: 1.20, to: 1.65)
        let spacedBackbeat = (snareRate * interval < 0.90 && (snare > 0.06 || hats > 0.06)) ? 1.0 : 0.30
        let rapPocket = max(slowPocket * 0.95, max(trapHats * 0.90, sparseMid * 0.75))
        let fourOnFloorPenalty = (interval < 0.50 && kick > 0.22 && pulseClarity > 0.55 && trapHats < 0.30) ? 0.45 : 0.0
        let hipHopScore = hipHopSub * lowGrit * (0.45 + 0.75 * rapPocket + 0.15 * spacedBackbeat) - fourOnFloorPenalty

        // 4. Electronic: sub-bass + locked high pulseClarity + fast club tempo (>= 111 BPM) + clean grit.
        let elecSub = ramp(subBass, from: 0.30, to: 0.50)
        let elecPulse = ramp(pulseClarity, from: 0.42, to: 0.65)
        let fastTempo = ramp(interval, from: 0.56, to: 0.48)
        let elecDrive = max(ramp(kick, from: 0.12, to: 0.30), ramp(brightness, from: 0.38, to: 0.60))
        let rapPocketPenalty = (busyHats && spacedSnare && interval > 0.50) ? 0.55 : (interval > 0.55 ? 0.50 : 0.0)
        let electronicScore = elecSub * elecPulse * fastTempo * lowGrit * (0.65 + 0.55 * elecDrive) - rapPocketPenalty

        // 5. Country: warm acoustic midrange density, low sub-bass, clean grit, rhythmic strum/snare.
        let countryMid = ramp(midDensity, from: 0.32, to: 0.52)
        let lowSub = ramp(subBass, from: 0.36, to: 0.18)
        let cleanTone = ramp(roughness, from: 0.28, to: 0.16)
        let warmTone = ramp(brightness, from: 0.62, to: 0.44)
        let countryRhythm = max(ramp(attacks, from: 0.08, to: 0.22), ramp(pulseClarity, from: 0.28, to: 0.50))
        let countryScore = countryMid * lowSub * cleanTone * (0.55 + 0.45 * warmTone) * (0.30 + 0.70 * countryRhythm) * 1.20

        // 6. Pop / Funk: bright, balanced bass + mids, clean grit, clear danceable pulse.
        let brightMix = ramp(brightness, from: 0.42, to: 0.58)
        let balancedSub = min(ramp(subBass, from: 0.18, to: 0.32), ramp(subBass, from: 0.68, to: 0.52))
        let popMids = ramp(midDensity, from: 0.26, to: 0.42)
        let popPulse = ramp(pulseClarity, from: 0.35, to: 0.55)
        let popFunkScore = cleanTone * brightMix * balancedSub * popMids * (0.45 + 0.65 * popPulse) * 1.25

        let candidates: [(MusicGenre, Double)] = [
            (.acoustic, acousticScore),
            (.rock, rockScore),
            (.hipHop, hipHopScore),
            (.electronic, electronicScore),
            (.country, countryScore),
            (.popFunk, popFunkScore)
        ]

        guard let best = candidates.max(by: { $0.1 < $1.1 }), best.1 >= 0.25 else {
            genreCandidate = .auto
            genreCandidateAge = 0
            return
        }
        if best.0 != genreCandidate {
            genreCandidate = best.0
            genreCandidateAge = 0
        }
        genreCandidateAge += dt
        if genreCandidateAge >= 2.0 && genre != genreCandidate {
            genre = genreCandidate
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
        let pool = activeRepertoire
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
