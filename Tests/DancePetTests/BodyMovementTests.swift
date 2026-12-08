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
            XCTAssertGreaterThan(abs(m.body.hips.yaw-m.body.ribs.yaw), 0.08)
            lifts.append(m.body.hipLift)
            depths.append(m.body.seatDepth)
        }
        XCTAssertGreaterThan(lifts.max()! - lifts.min()!, 0.08)
        XCTAssertGreaterThan(depths.max()! - depths.min()!, 0.1)
    }
}
