import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
@testable import DancePet

final class MusicDirectorTests: XCTestCase {
    func testLoudLegatoThenBusyHatsAndSparseSnare() {
        var director = MusicDirector()
        var a = DanceAudio()
        a.level = 0.8; a.vocal = 0.85; a.bass = 0.52
        for _ in 0..<480 { director.listen(a, seconds: 1/60, interval: 0.5) }
        XCTAssertEqual(director.mood, .chill)
        for frame in 0..<600 {
            a.hiHat = exp(-Double(frame % 7)/3)
            a.kick = exp(-Double(frame % 30)/5)
            a.snare = exp(-Double(frame % 60)/6)
            a.onset = max(a.hiHat, a.kick, a.snare)
            director.listen(a, seconds: 1/60, interval: 0.5)
        }
        XCTAssertEqual(director.mood, .bass)
        var bridge = director
        XCTAssertEqual(bridge.next(after: .stepTouch, audio: a), .dougie)
        var accent = a
        accent.bass = 1; accent.hiHat = 1
        XCTAssertEqual(bridge.next(after: .grapevine, audio: accent), .stepTouch)
        XCTAssertEqual(bridge.phraseBeats, 2)
        XCTAssertEqual(bridge.next(after: .stepTouch, audio: a), .twerk)
        var current = DanceMove.stepTouch
        var sequence: [DanceMove] = []
        for _ in 0..<8 {
            current = director.next(after: current, audio: a)
            sequence.append(current)
        }
        XCTAssertTrue(sequence.contains(.dougie))
        XCTAssertTrue(sequence.contains(.twerk))
        for _ in 0..<600 { director.listen(DanceAudio(), seconds: 1/60, interval: 0.5) }
        XCTAssertEqual(director.mood, .chill)
    }

    func testDrivingSectionUsesTravelAndShortSpikeDoesNotSwitchMood() {
        var director = MusicDirector()
        let pulse = DanceAudio(level: 0.65, kick: 0.65, snare: 0.5, hiHat: 0.48,
                               bass: 0.25, vocal: 0.2, treble: 0.65, onset: 0.7, brightness: 0.7)
        for _ in 0..<30 { director.listen(pulse, seconds: 1/60, interval: 0.4) }
        XCTAssertEqual(director.mood, .chill)
        for _ in 0..<420 { director.listen(pulse, seconds: 1/60, interval: 0.4) }
        XCTAssertEqual(director.mood, .driving)
        let upper = director.next(after: .twerk, audio: pulse)
        XCTAssertTrue(upper == .houseJack || upper == .stepTouch)
    }

    func testAutomaticGrooveSelectsBothWeightShiftsAndIsolations() {
        var director = MusicDirector()
        let audio = DanceAudio(level: 0.55, kick: 0.22, snare: 0.20, bass: 0.46, vocal: 0.24, onset: 0.20)
        for _ in 0..<420 { director.listen(audio, seconds: 1/60, interval: 0.56) }
        XCTAssertEqual(director.mood, .groove)
        var move = DanceMove.stepTouch
        var moves = [DanceMove]()
        for _ in 0..<16 {
            move = director.next(after: move, audio: audio)
            moves.append(move)
        }
        XCTAssertTrue(moves.contains(.fresno))
        XCTAssertTrue(moves.contains(.boogalooRoll))
        XCTAssertGreaterThanOrEqual(moves.filter { [.fresno, .ribSlide, .boogalooRoll].contains($0) }.count, 6)
    }

    func testRelaxedHandsStayBelowChestAndSquatKeepsFeetDown() {
        var d = Snapshots.poses[1].dance
        for move in [DanceMove.chillSway, .twerk] {
            var score = DanceScore()
            d.move = move
            for i in 0..<240 {
                d.motion = score.advance(seconds: 1/60, beat: i.isMultiple(of: 30), interval: 0.5, state: d)
                guard i > 100 else { continue }
                let pose = CharacterRig.biped.pose(for: d)
                for arm in pose.limbs where arm.limb.role == .hand {
                    XCTAssertLessThan(arm.tip.y, arm.start.y-25)
                    XCTAssertGreaterThan(arm.depth, 0)
                }
                if move == .twerk {
                    XCTAssertLessThan(d.motion!.leftFoot.y + d.motion!.rightFoot.y, 0.001)
                    XCTAssertGreaterThan(d.motion!.dip, 1)
                }
            }
        }
    }

    func testTempoTrackingResistsMissedBeatsAndSyncopatedDoubleHits() {
        let engine = DanceEngine(startTime: 0)
        var beats = 0
        func step(at t: Double, beat: Bool) {
            if beat { beats += 1 }
            let features = AudioFeatures(kick: beat ? 0.8 : 0.1, snare: 0.2, hiHat: 0.3,
                                         bass: 0.5, vocal: 0.2, treble: 0.3, onset: beat ? 0.8 : 0.1, brightness: 0.4)
            let snap = AudioState.Snapshot(level: 0.6, beats: beats, strength: 0.8, lastAudio: t, features: features)
            _ = engine.update(snap, allowDance: true, at: t)
        }

        // Lock onto steady 120 BPM (0.50s interval).
        var t = 0.5
        for _ in 0..<10 {
            step(at: t, beat: true)
            t += 0.5
        }
        XCTAssertEqual(engine.current.beatInterval, 0.50, accuracy: 0.01)

        // Single missed kick (2x gap = 1.00s) should fold cleanly without dragging BPM down.
        t += 0.5
        step(at: t, beat: true)
        XCTAssertEqual(engine.current.beatInterval, 0.50, accuracy: 0.015)

        // Normal beat, then syncopated double-hit (0.5x gap = 0.26s) should not jerk BPM up.
        t += 0.5
        step(at: t, beat: true)
        t += 0.26
        step(at: t, beat: true)
        XCTAssertEqual(engine.current.beatInterval, 0.50, accuracy: 0.015)

        // Fast tempo (160 BPM = 0.375s): a missed kick (0.75s) lies inside [0.33, 0.75] and folds toward 0.375s.
        let fastEngine = DanceEngine(startTime: 0)
        var fastBeats = 0
        func fastStep(at time: Double) {
            fastBeats += 1
            let snap = AudioState.Snapshot(level: 0.65, beats: fastBeats, strength: 0.8, lastAudio: time,
                                           features: AudioFeatures(kick: 0.8, onset: 0.8))
            _ = fastEngine.update(snap, allowDance: true, at: time)
        }
        var ft = 0.375
        for _ in 0..<16 {
            fastStep(at: ft)
            ft += 0.375
        }
        XCTAssertEqual(fastEngine.current.beatInterval, 0.375, accuracy: 0.015)
        ft += 0.375 // 2x gap = 0.75s
        fastStep(at: ft)
        XCTAssertEqual(fastEngine.current.beatInterval, 0.375, accuracy: 0.02)
    }

    func testMoveCrossfadeKeepsWristDeltaBoundedAcrossMoveSwitch() {
        var score = DanceScore()
        var d = Snapshots.poses[1].dance
        d.move = .chillSway
        var previous: DanceMotion?
        for i in 0..<60 {
            previous = score.advance(seconds: 1.0 / 60, beat: i.isMultiple(of: 30), interval: 0.5, state: d)
        }

        // Switch from low relaxed hands (.chillSway) to high extended gesture (.sprinkler).
        d.move = .sprinkler
        var maxWristJump = 0.0
        var lastMotion = previous!
        for i in 0..<30 {
            let m = score.advance(seconds: 1.0 / 60, beat: i.isMultiple(of: 30), interval: 0.5, state: d)
            let leftDelta = hypot(m.leftHand.x - lastMotion.leftHand.x, m.leftHand.y - lastMotion.leftHand.y)
            let rightDelta = hypot(m.rightHand.x - lastMotion.rightHand.x, m.rightHand.y - lastMotion.rightHand.y)
            maxWristJump = max(maxWristJump, leftDelta, rightDelta)
            lastMotion = m
        }
        XCTAssertLessThan(maxWristJump, 0.35)
        XCTAssertGreaterThan(lastMotion.leftHand.y, 0.3)

        // Switch again from .sprinkler to deep squat (.twerk) and check continuity + arrival.
        d.move = .twerk
        maxWristJump = 0
        for i in 0..<45 {
            let m = score.advance(seconds: 1.0 / 60, beat: i.isMultiple(of: 30), interval: 0.5, state: d)
            let leftDelta = hypot(m.leftHand.x - lastMotion.leftHand.x, m.leftHand.y - lastMotion.leftHand.y)
            let rightDelta = hypot(m.rightHand.x - lastMotion.rightHand.x, m.rightHand.y - lastMotion.rightHand.y)
            maxWristJump = max(maxWristJump, leftDelta, rightDelta)
            lastMotion = m
        }
        XCTAssertLessThan(maxWristJump, 0.35)
        XCTAssertGreaterThan(lastMotion.dip, 1.0)
    }

    func testMusicDirectorReachesNewlyUnlockedMovesUnderMatchingProfiles() {
        // 1. Bright driving/disco track -> reaches .disco
        var bright = MusicDirector()
        let discoAudio = DanceAudio(level: 0.72, kick: 0.55, snare: 0.45, hiHat: 0.65,
                                    bass: 0.35, vocal: 0.3, treble: 0.75, onset: 0.55, brightness: 0.92)
        for _ in 0..<360 { bright.listen(discoAudio, seconds: 1.0 / 60, interval: 0.46) }
        XCTAssertEqual(bright.mood, .driving)
        XCTAssertEqual(bright.phraseBeats, 8)
        var move = DanceMove.stepTouch
        var picks = Set<DanceMove>()
        for _ in 0..<20 {
            move = bright.next(after: move, audio: discoAudio)
            picks.insert(move)
        }
        XCTAssertTrue(picks.contains(.disco), "Expected .disco in bright driving picks: \(picks)")

        // 2. Smooth bassy groove -> reaches .moonwalk
        var smooth = MusicDirector()
        let smoothAudio = DanceAudio(level: 0.55, kick: 0.18, snare: 0.16, hiHat: 0.18,
                                     bass: 0.88, vocal: 0.2, treble: 0.25, onset: 0.16, brightness: 0.3)
        for _ in 0..<360 { smooth.listen(smoothAudio, seconds: 1.0 / 60, interval: 0.56) }
        XCTAssertEqual(smooth.mood, .groove)
        XCTAssertEqual(smooth.phraseBeats, 8)
        move = .stepTouch
        picks.removeAll()
        for _ in 0..<20 {
            move = smooth.next(after: move, audio: smoothAudio)
            picks.insert(move)
        }
        XCTAssertTrue(picks.contains(.moonwalk), "Expected .moonwalk in smooth bassy groove picks: \(picks)")

        // 3. Electronic busy-hat bass beat with crisp snare accents -> reaches .robot
        var electronic = MusicDirector()
        var elecAudio = DanceAudio(level: 0.72, bass: 0.80, treble: 0.55, brightness: 0.45)
        for frame in 0..<480 {
            elecAudio.hiHat = exp(-Double(frame % 7) / 3)
            elecAudio.kick = exp(-Double(frame % 30) / 5)
            elecAudio.snare = exp(-Double(frame % 60) / 6)
            elecAudio.onset = max(elecAudio.hiHat, elecAudio.kick, elecAudio.snare)
            electronic.listen(elecAudio, seconds: 1.0 / 60, interval: 0.50)
        }
        XCTAssertEqual(electronic.mood, .bass)
        XCTAssertEqual(electronic.phraseBeats, 8)
        var crispAccent = elecAudio
        crispAccent.snare = 0.78
        crispAccent.hiHat = 0.78
        move = .stepTouch
        picks.removeAll()
        for _ in 0..<16 {
            move = electronic.next(after: move, audio: crispAccent)
            picks.insert(move)
        }
        XCTAssertTrue(picks.contains(.robot), "Expected .robot in crisp electronic bass picks: \(picks)")

        // 4. Quiet verse followed by sudden chorus drop -> reaches .finale
        var dropper = MusicDirector()
        let verse = DanceAudio(level: 0.22, kick: 0.08, snare: 0.05, hiHat: 0.05, bass: 0.25, vocal: 0.6, onset: 0.06)
        for _ in 0..<600 { dropper.listen(verse, seconds: 1.0 / 60, interval: 0.55) }
        XCTAssertEqual(dropper.mood, .chill)
        XCTAssertEqual(dropper.phraseBeats, 12)
        let chorus = DanceAudio(level: 0.92, kick: 0.85, snare: 0.70, hiHat: 0.65,
                                bass: 0.40, vocal: 0.35, treble: 0.70, onset: 0.88, brightness: 0.60)
        for _ in 0..<180 { dropper.listen(chorus, seconds: 1.0 / 60, interval: 0.42) }
        XCTAssertEqual(dropper.mood, .driving)
        move = .stepTouch
        picks.removeAll()
        for _ in 0..<18 {
            move = dropper.next(after: move, audio: chorus)
            picks.insert(move)
        }
        XCTAssertTrue(picks.contains(.finale), "Expected .finale during chorus energy drop: \(picks)")

        // 5. Vocal chill ballad -> reaches .slide
        var ballad = MusicDirector()
        let vocalAudio = DanceAudio(level: 0.35, kick: 0.06, snare: 0.05, hiHat: 0.05,
                                    bass: 0.30, vocal: 0.90, treble: 0.45, onset: 0.05, brightness: 0.65)
        for _ in 0..<360 { ballad.listen(vocalAudio, seconds: 1.0 / 60, interval: 0.65) }
        XCTAssertEqual(ballad.mood, .chill)
        move = .chillSway
        picks.removeAll()
        for _ in 0..<12 {
            move = ballad.next(after: move, audio: vocalAudio)
            picks.insert(move)
        }
        XCTAssertTrue(picks.contains(.slide), "Expected .slide in vocal chill picks: \(picks)")
    }

    func testMoodShiftTriggersImmediateSwitchOnNextBeat() {
        let engine = DanceEngine(startTime: 0)
        let dt = 1.0 / 60.0
        var clock = 0.0
        var beats = 0
        var nextBeatAt = 0.5

        // Start in chill mood so the pet is dancing a chill move (.chillSway).
        let chillFeatures = AudioFeatures(kick: 0.08, snare: 0.04, hiHat: 0.04, bass: 0.25,
                                          vocal: 0.75, treble: 0.2, onset: 0.05, brightness: 0.3)
        for _ in 0..<120 {
            clock += dt
            if clock >= nextBeatAt {
                beats += 1
                nextBeatAt += 0.60
            }
            let snap = AudioState.Snapshot(level: 0.25, beats: beats, strength: 0.5, lastAudio: clock, features: chillFeatures)
            _ = engine.update(snap, allowDance: true, at: clock)
        }
        XCTAssertEqual(engine.director.mood, .chill)
        XCTAssertFalse(MusicMood.driving.repertoire.contains(engine.current.move))

        // Drop suddenly into a driving chorus. Once mood flips to .driving, the pet must switch
        // on the very next beat without waiting for a full 8- or 12-beat phrase.
        let dropFeatures = AudioFeatures(kick: 0.85, snare: 0.65, hiHat: 0.65, bass: 0.35,
                                         vocal: 0.25, treble: 0.70, onset: 0.85, brightness: 0.70)
        var beatsSinceMoodFlip = 0
        var flipped = false
        var switchedIntoDriving = false
        for _ in 0..<300 {
            clock += dt
            var beatLanded = false
            if clock >= nextBeatAt {
                beats += 1
                nextBeatAt += 0.42
                beatLanded = true
            }
            let snap = AudioState.Snapshot(level: 0.88, beats: beats, strength: 0.9, lastAudio: clock, features: dropFeatures)
            _ = engine.update(snap, allowDance: true, at: clock)
            if engine.director.mood == .driving {
                if !flipped {
                    flipped = true
                    if beatLanded { beatsSinceMoodFlip += 1 }
                } else if beatLanded {
                    beatsSinceMoodFlip += 1
                }
                if MusicMood.driving.repertoire.contains(engine.current.move) {
                    switchedIntoDriving = true
                    break
                }
            }
        }
        XCTAssertTrue(flipped, "Director should transition to .driving during the chorus drop")
        XCTAssertTrue(switchedIntoDriving, "Engine should switch into driving repertoire immediately on the next beat")
        XCTAssertLessThanOrEqual(beatsSinceMoodFlip, 1)
    }

    // MARK: - Real-Time Genre Classification & End-to-End AudioAnalyzer -> DanceEngine -> MusicDirector Tests

    private struct DeterministicRNG {
        private var state: UInt64 = 0xD1B5_4A32_D192_ED03

        mutating func nextSigned() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let top = Double((state >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
            return top * 2.0 - 1.0
        }
    }

    private static let sampleRate = 44_100.0

    private func synthesizeCountry(duration: Double = 8.0) -> [Float] {
        let sr = Self.sampleRate
        let bpm = 112.0
        let beatPeriod = 60.0 / bpm
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise = 0.0

        let guitarHarmonics: [(Double, Double)] = [
            (196.0, 0.16), (246.94, 0.15), (293.66, 0.16),
            (392.0, 0.18), (493.88, 0.14), (587.33, 0.13),
            (783.99, 0.10), (1174.66, 0.06), (1567.98, 0.04)
        ]

        for i in 0..<total {
            let t = Double(i) / sr
            let beatIndex = Int(floor(t / beatPeriod))
            let beatPhase = t - Double(beatIndex) * beatPeriod

            let strumEnv = 0.35 + 0.65 * exp(-beatPhase * 5.0)
            var guitar = 0.0
            for (freq, amp) in guitarHarmonics {
                guitar += sin(2 * .pi * freq * t) * amp
            }
            guitar *= strumEnv

            let bassFreq = (beatIndex % 2 == 0) ? 146.83 : 196.0
            let walkingBass = sin(2 * .pi * bassFreq * t) * 0.14 * exp(-beatPhase * 4.5)

            let n = rng.nextSigned()
            let hp = n - 0.88 * prevNoise
            prevNoise = n
            var snare = 0.0
            if beatIndex % 2 == 1 {
                let sEnv = exp(-beatPhase * 32.0)
                snare = (sin(2 * .pi * 220.0 * beatPhase) * 0.16 + hp * 0.22) * sEnv
            }

            samples[i] = Float(max(-0.98, min(0.98, guitar + walkingBass + snare)))
        }
        return samples
    }

    private func synthesizeHipHop(duration: Double = 8.0) -> [Float] {
        let sr = Self.sampleRate
        let bpm = 92.0
        let beatPeriod = 60.0 / bpm
        let sixteenth = beatPeriod / 4.0
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise1 = 0.0
        var prevNoise2 = 0.0

        for i in 0..<total {
            let t = Double(i) / sr
            let barPeriod = beatPeriod * 4.0
            let barPos = t.truncatingRemainder(dividingBy: barPeriod)
            let beatIndex = Int(floor(barPos / beatPeriod))
            let beatPhase = barPos - Double(beatIndex) * beatPeriod
            let sixteenthPhase = t.truncatingRemainder(dividingBy: sixteenth)

            let bassHitTime = barPos < beatPeriod * 2.5 ? barPos : (barPos - beatPeriod * 2.5)
            let bassEnv = exp(-bassHitTime * 2.8)
            let sub808 = (sin(2 * .pi * 55.0 * t) * 0.62 + sin(2 * .pi * 110.0 * t) * 0.14) * bassEnv

            let n = rng.nextSigned()
            let hp1 = n - 0.94 * prevNoise1
            prevNoise1 = n
            let hp2 = hp1 - 0.90 * prevNoise2
            prevNoise2 = hp1
            let hiHat = hp2 * 0.16 * exp(-sixteenthPhase * 85.0)

            var snare = 0.0
            if beatIndex == 1 || beatIndex == 3 {
                let sEnv = exp(-beatPhase * 34.0)
                snare = (sin(2 * .pi * 190.0 * beatPhase) * 0.18 + hp1 * 0.24) * sEnv
            }

            samples[i] = Float(max(-0.98, min(0.98, sub808 + hiHat + snare)))
        }
        return samples
    }

    private func synthesizeRock(duration: Double = 8.0) -> [Float] {
        let sr = Self.sampleRate
        let bpm = 132.0
        let beatPeriod = 60.0 / bpm
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise1 = 0.0
        var prevNoise2 = 0.0
        var lpState = 0.0

        for i in 0..<total {
            let t = Double(i) / sr
            let beatIndex = Int(floor(t / beatPeriod))
            let beatPhase = t - Double(beatIndex) * beatPeriod
            let eighthPhase = t.truncatingRemainder(dividingBy: beatPeriod * 0.5)

            let rawChord = sin(2 * .pi * 164.81 * t) * 0.55
                + sin(2 * .pi * 246.94 * t) * 0.50
                + sin(2 * .pi * 329.63 * t) * 0.45
                + sin(2 * .pi * 493.88 * t) * 0.35
                + sin(2 * .pi * 659.25 * t) * 0.25
                + sin(2 * .pi * 987.77 * t) * 0.20
            let strumEnv = 0.45 + 0.55 * exp(-eighthPhase * 9.0)
            let noise = rng.nextSigned()
            let hp = noise - 0.82 * prevNoise1
            prevNoise1 = noise
            lpState += (hp - lpState) * 0.45
            let driven = tanh((rawChord * 5.2 + lpState * 0.9) * strumEnv) * 0.34

            let cymNoise = rng.nextSigned()
            let cymHp = cymNoise - 0.72 * prevNoise2
            prevNoise2 = cymNoise
            let cymEnv = 0.32 + 0.45 * exp(-beatPhase * 5.0)
            let cymbal = cymHp * 0.16 * cymEnv

            var snare = 0.0
            if beatIndex % 2 == 1 {
                let sEnv = exp(-beatPhase * 26.0)
                snare = (sin(2 * .pi * 210.0 * beatPhase) * 0.28 + cymHp * 0.36) * sEnv
            }

            var kick = 0.0
            if beatIndex % 2 == 0 {
                let kEnv = exp(-beatPhase * 20.0)
                let kFreq = 95.0 + 75.0 * exp(-beatPhase * 45.0)
                kick = sin(2 * .pi * kFreq * beatPhase) * 0.20 * kEnv
            }

            samples[i] = Float(max(-0.98, min(0.98, driven + cymbal + snare + kick)))
        }
        return samples
    }

    private func synthesizeElectronic(duration: Double = 8.0) -> [Float] {
        let sr = Self.sampleRate
        let bpm = 128.0
        let beatPeriod = 60.0 / bpm
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise = 0.0

        for i in 0..<total {
            let t = Double(i) / sr
            let beatPhase = t.truncatingRemainder(dividingBy: beatPeriod)
            let offBeatPhase = (t + beatPeriod * 0.5).truncatingRemainder(dividingBy: beatPeriod)

            let kickEnv = exp(-beatPhase * 11.0)
            let kickPhase = 2 * .pi * (52.0 * beatPhase + 98.0 * (1.0 - exp(-beatPhase * 35.0)) / 35.0)
            let kick = sin(kickPhase) * 0.62 * kickEnv

            let synthEnv = exp(-offBeatPhase * 12.0)
            let synth = (sin(2 * .pi * 523.25 * t) * 0.14
                + sin(2 * .pi * 1046.5 * t) * 0.12
                + sin(2 * .pi * 2093.0 * t) * 0.10
                + sin(2 * .pi * 3139.5 * t) * 0.08) * synthEnv

            let n = rng.nextSigned()
            let hp = n - 0.90 * prevNoise
            prevNoise = n
            let hat = hp * 0.22 * exp(-offBeatPhase * 42.0)

            samples[i] = Float(max(-0.98, min(0.98, kick + synth + hat)))
        }
        return samples
    }

    /// Streams raw 44.1 kHz PCM through AudioAnalyzer -> DanceEngine -> MusicDirector using deterministic stream clock.
    private func streamThroughEngine(
        _ samples: [Float],
        analyzer: AudioAnalyzer = AudioAnalyzer(),
        state: AudioState = AudioState(),
        engine: DanceEngine = DanceEngine(startTime: 0),
        startClock: Double = 0.0
    ) -> (engine: DanceEngine, endClock: Double, finalAudio: DanceAudio, observedMoves: [DanceMove]) {
        let hop = 1024
        var clock = startClock
        var offset = 0
        var lastAudio = DanceAudio()
        var moves: [DanceMove] = []

        while offset < samples.count {
            let count = min(hop, samples.count - offset)
            samples.withUnsafeBufferPointer { buf in
                let ptr = buf.baseAddress!.advanced(by: offset)
                analyzer.ingest(
                    left: ptr, leftStride: 1,
                    right: ptr, rightStride: 1,
                    frames: count, sampleRate: Self.sampleRate, state: state
                )
            }
            clock += Double(count) / Self.sampleRate
            var snap = state.snapshot()
            snap.lastAudio = clock
            let beat = engine.update(snap, allowDance: true, at: clock)
            lastAudio = DanceAudio(
                level: Double(snap.level), kick: snap.kick, snare: snap.snare,
                hiHat: snap.hiHat, bass: snap.bass, vocal: snap.vocal,
                treble: snap.treble, onset: snap.onset, brightness: snap.brightness,
                subBass: snap.subBass, midDensity: snap.midDensity,
                roughness: snap.roughness, pulseClarity: snap.pulseClarity
            )
            if beat {
                moves.append(engine.current.move)
            }
            offset += count
        }
        return (engine, clock, lastAudio, moves)
    }

    func testEndToEndCountryClassifiesAndChoosesCountryDances() {
        let result = streamThroughEngine(synthesizeCountry(duration: 8.0))
        var director = result.engine.director
        XCTAssertEqual(director.genre, .country, "Country track should classify as .country")

        var move = DanceMove.stepTouch
        var picks: [DanceMove] = []
        for _ in 0..<12 {
            move = director.next(after: move, audio: result.finalAudio)
            picks.append(move)
        }
        let countrySignature: Set<DanceMove> = [.grapevine, .toeHeel, .stepTouch, .overheadClap, .sprinkler, .twist]
        XCTAssertFalse(Set(picks).isDisjoint(with: countrySignature), "Expected authentic Country moves in \(picks)")
        XCTAssertFalse(picks.contains(.twerk), "Country should never pick .twerk")
        XCTAssertFalse(picks.contains(.robot), "Country should never pick .robot")
        XCTAssertFalse(picks.contains(.daBlocBoy), "Country should never pick .daBlocBoy")
    }

    func testEndToEndHipHopClassifiesAndChoosesHipHopDances() {
        let result = streamThroughEngine(synthesizeHipHop(duration: 8.0))
        var director = result.engine.director
        XCTAssertEqual(director.genre, .hipHop, "808 Hip-Hop track should classify as .hipHop")
        XCTAssertNotEqual(director.mood, .chill, "Loud 808 Hip-Hop beat should not fall into .chill mood")

        var move = DanceMove.stepTouch
        var picks: [DanceMove] = []
        for _ in 0..<12 {
            move = director.next(after: move, audio: result.finalAudio)
            picks.append(move)
        }
        let hipHopSignature: Set<DanceMove> = [.dougie, .daBlocBoy, .chestHit, .downLock, .fresno, .boogalooRoll, .toprock, .twerk]
        XCTAssertFalse(Set(picks).isDisjoint(with: hipHopSignature), "Expected Hip-Hop moves in \(picks)")
        XCTAssertFalse(picks.contains(.grapevine), "Hip-Hop should not pick Country .grapevine")
    }

    func testEndToEndRockClassifiesAndChoosesRockDances() {
        let result = streamThroughEngine(synthesizeRock(duration: 8.0))
        var director = result.engine.director
        XCTAssertEqual(director.genre, .rock, "Distorted Rock track should classify as .rock")

        var move = DanceMove.stepTouch
        var picks: [DanceMove] = []
        for _ in 0..<12 {
            move = director.next(after: move, audio: result.finalAudio)
            picks.append(move)
        }
        let rockSignature: Set<DanceMove> = [.stomp, .doubleHop, .houseJack, .brightSpin, .overheadClap]
        XCTAssertFalse(Set(picks).isDisjoint(with: rockSignature), "Expected Rock moves in \(picks)")
        XCTAssertFalse(picks.contains(.twerk), "Rock should not pick .twerk")
    }

    func testEndToEndElectronicClassifiesAndChoosesElectronicDances() {
        let result = streamThroughEngine(synthesizeElectronic(duration: 8.0))
        var director = result.engine.director
        XCTAssertEqual(director.genre, .electronic, "128 BPM EDM track should classify as .electronic")
        XCTAssertEqual(60.0 / result.engine.current.beatInterval, 128.0, accuracy: 4.0,
                       "Comb-filter tempo hint should lock DanceEngine near 128 BPM")

        var move = DanceMove.stepTouch
        var picks: [DanceMove] = []
        for _ in 0..<12 {
            move = director.next(after: move, audio: result.finalAudio)
            picks.append(move)
        }
        let electronicSignature: Set<DanceMove> = [.runningMan, .houseJack, .robot, .hatShuffle, .brightSpin]
        XCTAssertFalse(Set(picks).isDisjoint(with: electronicSignature), "Expected Electronic moves in \(picks)")
        XCTAssertFalse(picks.contains(.grapevine), "Electronic should not pick .grapevine")
    }

    func testGenreSwitchFromCountryToHipHopTriggersCleanStyleShift() {
        let analyzer = AudioAnalyzer()
        let state = AudioState()
        let engine = DanceEngine(startTime: 0)

        let phase1 = streamThroughEngine(
            synthesizeCountry(duration: 8.0),
            analyzer: analyzer, state: state, engine: engine, startClock: 0.0
        )
        XCTAssertEqual(engine.director.genre, .country)
        let countryMoves = Set(MusicGenre.country.repertoire(for: engine.director.mood))
        XCTAssertTrue(countryMoves.contains(engine.current.move),
                      "During Country track, engine move \(engine.current.move) should be in Country repertoire")

        let phase2 = streamThroughEngine(
            synthesizeHipHop(duration: 10.0),
            analyzer: analyzer, state: state, engine: engine, startClock: phase1.endClock
        )
        XCTAssertEqual(engine.director.genre, .hipHop, "Switching from Country to Hip-Hop audio should shift genre to .hipHop")

        let hipHopRepertoire = Set(MusicGenre.hipHop.repertoire(for: engine.director.mood))
        var director = engine.director
        var picks: [DanceMove] = []
        var move = engine.current.move
        for _ in 0..<8 {
            move = director.next(after: move, audio: phase2.finalAudio)
            picks.append(move)
        }
        XCTAssertTrue(picks.allSatisfy { hipHopRepertoire.contains($0) || $0 == .stepTouch },
                      "After shifting to Hip-Hop, selected moves \(picks) should belong to Hip-Hop repertoire")
        XCTAssertTrue(hipHopRepertoire.contains(engine.current.move) || engine.current.move == .stepTouch,
                      "Engine's live move \(engine.current.move) should have transitioned into Hip-Hop repertoire")
    }

    func testPopFunkAndAcousticGenresAndHysteresis() {
        // Pop / Funk profile
        var popDirector = MusicDirector()
        let popAudio = DanceAudio(
            level: 0.62, kick: 0.35, snare: 0.32, hiHat: 0.42, bass: 0.48, vocal: 0.45,
            treble: 0.58, onset: 0.36, brightness: 0.62,
            subBass: 0.38, midDensity: 0.46, roughness: 0.14, pulseClarity: 0.62
        )
        // Brief 1s spike must NOT lock genre yet (2.0s hysteresis).
        for _ in 0..<60 { popDirector.listen(popAudio, seconds: 1.0 / 60.0, interval: 0.51) }
        XCTAssertEqual(popDirector.genre, .auto)
        for _ in 0..<240 { popDirector.listen(popAudio, seconds: 1.0 / 60.0, interval: 0.51) }
        XCTAssertEqual(popDirector.genre, .popFunk)

        // Brief 1.5s silence holds genre; >3s after energy drops below 0.05 relaxes cleanly back to .auto.
        for _ in 0..<90 { popDirector.listen(DanceAudio(), seconds: 1.0 / 60.0, interval: 0.51) }
        XCTAssertEqual(popDirector.genre, .popFunk)
        for _ in 0..<360 { popDirector.listen(DanceAudio(), seconds: 1.0 / 60.0, interval: 0.51) }
        XCTAssertEqual(popDirector.genre, .auto)

        // Comb-filter tempo hint converges rapidly even before 3 beats elapse.
        let combEngine = DanceEngine(startTime: 0)
        let targetInterval = 60.0 / 138.0
        for frame in 1...15 {
            let t = Double(frame) / 60.0
            let snap = AudioState.Snapshot(
                level: 0.6, beats: 1, strength: 0.8, lastAudio: t,
                features: AudioFeatures(kick: 0.5, onset: 0.5, pulseClarity: 0.8),
                tempoInterval: targetInterval
            )
            _ = combEngine.update(snap, allowDance: true, at: t)
        }
        XCTAssertEqual(combEngine.current.beatInterval, targetInterval, accuracy: 0.01)

        // Acoustic / Ballad profile
        var acousticDirector = MusicDirector()
        let balladAudio = DanceAudio(
            level: 0.20, kick: 0.04, snare: 0.03, hiHat: 0.03, bass: 0.18, vocal: 0.72,
            treble: 0.22, onset: 0.05, brightness: 0.32,
            subBass: 0.10, midDensity: 0.48, roughness: 0.08, pulseClarity: 0.14
        )
        for _ in 0..<240 { acousticDirector.listen(balladAudio, seconds: 1.0 / 60.0, interval: 0.68) }
        XCTAssertEqual(acousticDirector.genre, .acoustic)
        let acousticPool = Set(MusicGenre.acoustic.repertoire(for: .chill))
        XCTAssertTrue(acousticPool.contains(acousticDirector.next(after: .chillSway, audio: balladAudio)))
    }
}
