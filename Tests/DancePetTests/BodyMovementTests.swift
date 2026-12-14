import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
@testable import DancePet

final class BodyMovementTests: XCTestCase {
    func testSpinVisitsEveryViewAndTurnsSmoothlyIntoProfile() {
        for interval in [0.32, 0.77] {
            var score = DanceScore()
            var dance = Snapshots.poses[1].dance
            dance.move = .brightSpin
            var views = Set<Int>()
            var last = 0.0
            for i in 0..<Int(12*interval*60) {
                if i > Int(8*interval*60) { dance.move = .runningMan }
                let m = score.advance(seconds: 1/60, beat: false, interval: interval, state: dance)
                XCTAssertLessThan(abs(m.body.ribs.yaw-last), .pi/2)
                last = m.body.ribs.yaw
                if dance.move == .brightSpin { views.insert(m.body.ribs.octant) }
            }
            XCTAssertEqual(views, Set(0..<8))
            XCTAssertEqual(BodyBearing(yaw: last).octant, 2)
        }
    }

    func testPivotFootStaysOnItsMarkWhileTheKneeGathersAndHeadSpots() {
        var dance = Snapshots.poses[1].dance
        dance.move = .brightSpin
        var score = DanceScore()
        var mark: Double?
        var peakKnee = 0.0
        var headOffsets = [Double]()
        for i in 0..<120 {
            let m = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: dance)
            dance.motion = m
            if (34...72).contains(i) {
                let support = Astronaut.rig.pose(for: dance).limbs.first { $0.limb.role == .foot && $0.limb.side == 1 }!
                if let mark { XCTAssertEqual(support.tip.x, mark, accuracy: 1e-6) }
                mark = support.tip.x
                peakKnee = max(peakKnee, m.leftFoot.y)
                headOffsets.append(m.body.head.yaw-m.body.ribs.yaw)
            }
            if i > 96 {
                XCTAssertEqual(m.leftFoot.y + m.rightFoot.y, 0, accuracy: 1e-6)
                XCTAssertEqual(m.flight, 0)
            }
        }
        XCTAssertGreaterThan(peakKnee, 0.42)
        XCTAssertLessThan(headOffsets.min()!, -0.5)
        XCTAssertGreaterThan(headOffsets.max()!, 0.5)
        // Spotting stays natural (~31 deg) without neck-breaking overshoot.
        XCTAssertGreaterThan(headOffsets.min()!, -0.62)
        XCTAssertLessThan(headOffsets.max()!, 0.62)
    }

    func testSpinKeepsHipsAndRibsSynchronizedWithoutHeadOvershoot() {
        var dance = Snapshots.poses[1].dance
        dance.move = .brightSpin
        var score = DanceScore()
        var maxTorsoLag = 0.0
        for _ in 0..<120 {
            let m = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: dance)
            let lag = abs(atan2(sin(m.body.ribs.yaw - m.body.hips.yaw), cos(m.body.ribs.yaw - m.body.hips.yaw)))
            maxTorsoLag = max(maxTorsoLag, lag)
            if m.phraseBeat >= 2.65 && m.phraseBeat <= 3.90 {
                // Gather has ramped down before spin finishes; head must not overshoot past 360 deg.
                XCTAssertLessThan(abs(m.body.head.yaw - m.body.ribs.yaw), 0.08)
            }
        }
        XCTAssertLessThan(maxTorsoLag, 0.25)
    }

    func testChestHitAndRibSlideIsolateDifferentAxesOverPlantedFeet() {
        for move in [DanceMove.ribSlide, .chestHit] {
            var score = DanceScore()
            var dance = Snapshots.poses[1].dance
            dance.move = move
            var maxSlide = 0.0, maxLift = 0.0
            for _ in 0..<180 {
                let m = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: dance)
                XCTAssertEqual(m.leftFoot, .zero)
                XCTAssertEqual(m.rightFoot, .zero)
                maxSlide = max(maxSlide, abs(m.body.ribSlide))
                maxLift = max(maxLift, m.body.ribLift)
            }
            if move == .ribSlide {
                XCTAssertGreaterThan(maxSlide, 0.25)
                XCTAssertEqual(maxLift, 0)
            } else {
                XCTAssertGreaterThan(maxLift, 0.12)
            }
        }
    }

    func testHipAccentsMoveTheSeatIndependentlyOverPlantedFeet() {
        var score = DanceScore()
        var dance = Snapshots.poses[1].dance
        dance.move = .twerk
        dance.audio.bass = 0.9
        var lifts = [Double](), depths = [Double]()
        let rigs = [CharacterRig.biped, Astronaut.rig, .compact, .quadruped, .winged]
        var contacts: [[CGPoint]]?
        for i in 0..<240 {
            let m = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: dance)
            guard i >= 90 else { continue }
            dance.motion = m
            let tips = rigs.map { rig in rig.pose(for: dance).limbs.filter { $0.limb.role == .foot }.map(\.tip) }
            if let contacts {
                for (a,b) in zip(tips.joined(),contacts.joined()) {
                    XCTAssertEqual(a.x, b.x, accuracy: 1e-6)
                    XCTAssertEqual(a.y, b.y, accuracy: 1e-6)
                }
            }
            contacts = tips
            XCTAssertGreaterThan(m.body.hips.aspect, 2)
            XCTAssertGreaterThan(abs(m.body.hips.lateral), 0.65)
            XCTAssertGreaterThan(abs(m.body.hips.yaw-m.body.ribs.yaw), 0.08)
            lifts.append(m.body.hipLift)
            depths.append(m.body.seatDepth)
        }
        XCTAssertGreaterThan(lifts.max()! - lifts.min()!, 0.08)
        XCTAssertGreaterThan(depths.max()! - depths.min()!, 0.1)
    }
}
