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
}
