import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
@testable import DancePet

final class TrackedMotionTests: XCTestCase {
    func testEveryMoveHasItsOwnActiveLoopAndWrapsAtBothEnds() {
        var distinct = Set<[[Int]]>()
        for move in DanceMove.allCases {
            let phrase = MotionLibrary.phrases[move]!
            XCTAssertTrue(distinct.insert(phrase.samples).inserted, move.rawValue)
            let n = phrase.samples.count
            let ranges = phrase.samples[0].indices.map { channel in
                let values = phrase.samples.map { $0[channel] }
                return values.max()! - values.min()!
            }
            XCTAssertGreaterThan(ranges.max()!, 250, move.rawValue)
            let halfSample = Double(phrase.beats) / Double(n) / 2
            let wrist = phrase.pose(at: -halfSample).rightHand
            XCTAssertEqual(wrist, phrase.pose(at: Double(phrase.beats)-halfSample).rightHand)
            XCTAssertEqual(wrist.x, Double(phrase.samples[n-1][3]+phrase.samples[0][3])/2000, accuracy: 1e-9)
        }
    }

    func testJumpAndPivotKeepDistinctSupportPatternsAtDifferentTempos() {
        for interval in [0.32, 0.77] {
            for move in [DanceMove.doubleHop, .brightSpin, .twist, .shimmy] {
                var score = DanceScore()
                var d = Snapshots.poses[1].dance
                d.move = move
                var peakFlight = 0.0
                var turnedAway = false
                for _ in 0..<Int(8*interval*60) {
                    let frame = score.advance(seconds: 1/60, beat: false, interval: interval, state: d)
                    if move == .twist || move == .shimmy {
                        XCTAssertEqual(frame.leftFoot, .zero)
                        XCTAssertEqual(frame.rightFoot, .zero)
                    }
                    d.motion = frame
                    let pose = CharacterRig.biped.pose(for: d)
                    if pose.turnProjection < 0 { turnedAway = true }
                    XCTAssertGreaterThan(hypot(pose.torso.a, pose.torso.b), 0.45)
                    peakFlight = max(peakFlight, frame.flight)
                }
                if move == .doubleHop || move == .brightSpin {
                    XCTAssertGreaterThan(peakFlight, 0.1)
                } else {
                    XCTAssertEqual(peakFlight, 0)
                }
                XCTAssertEqual(turnedAway, move == .brightSpin)
            }
        }
    }
}
