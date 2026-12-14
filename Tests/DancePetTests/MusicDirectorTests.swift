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
}
