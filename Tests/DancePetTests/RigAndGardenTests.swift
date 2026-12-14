import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
@testable import DancePet

final class RigAndGardenTests: XCTestCase {
    func testBoneLengthsAtReachLimits() {
        let limb = RigLimb(.hand, 0, 0, 0, 0, 40, 25, bend: -1, side: 1)
        for target in [CGPoint.zero, CGPoint(x: 8, y: 4), CGPoint(x: 20, y: 28), CGPoint(x: 900, y: -500)] {
            let pose = limb.solve(socket: .zero, target: target)
            XCTAssertEqual(hypot(pose.joint.x, pose.joint.y), 40, accuracy: 0.00001)
            XCTAssertEqual(hypot(pose.tip.x-pose.joint.x, pose.tip.y-pose.joint.y), 25, accuracy: 0.00001)
        }
    }

    func testStageContactsAndBoneLengthsAcrossMovesAndTempoChanges() {
        var score = DanceScore()
        var d = Snapshots.poses[1].dance
        var previous: DanceMotion?
        var peakLift = 0.0
        for i in 0..<(DanceMove.allCases.count * 90) {
            d.move = DanceMove.allCases[i / 90]
            d.level = 0.85
            d.audio.snare = Double(i % 13) / 12
            let interval = [0.33, 0.51, 0.85][(i / 120) % 3]
            let m = score.advance(seconds: 1.0/60, beat: i.isMultiple(of: Int(interval*60)), interval: interval, state: d)
            d.motion = m
            peakLift = max(peakLift, m.leftFoot.y, m.rightFoot.y)
            if let previous {
                let leftPinned = m.leftFoot == previous.leftFoot && m.leftFoot.y < 1e-8
                let rightPinned = m.rightFoot == previous.rightFoot && m.rightFoot.y < 1e-8
                if m.slidingSupport {
                    XCTAssertEqual(min(m.leftFoot.y, m.rightFoot.y), 0, accuracy: 1e-8)
                } else {
                    XCTAssertTrue(leftPinned || rightPinned, "Both feet moved on frame \(i)")
                }
            }
            previous = m
            for rig in [CharacterRig.biped, Astronaut.rig, .compact, .quadruped, .winged] {
                for limb in rig.pose(for: d).limbs {
                    let upper = hypot(hypot(limb.joint.x-limb.start.x, limb.joint.y-limb.start.y), limb.depth)
                    let lower = hypot(hypot(limb.tip.x-limb.joint.x, limb.tip.y-limb.joint.y), limb.depth)
                    XCTAssertEqual(upper, limb.limb.upper, accuracy: 1e-6)
                    XCTAssertEqual(lower, limb.limb.lower, accuracy: 1e-6)
                    if limb.limb.role == .foot && m.floorwork.weight == 0 {
                        let foot = limb.limb.side < 0 ? m.leftFoot : m.rightFoot
                        let reach = limb.limb.upper + limb.limb.lower
                        XCTAssertEqual(limb.tip.x, limb.limb.restFootX(in: m) + foot.x*reach*rig.strideScale, accuracy: 1e-6, "\(d.move) frame \(i) side \(limb.limb.side) hip \(limb.limb.socket) foot \(foot)")
                        XCTAssertEqual(limb.tip.y, limb.limb.restTip.y + foot.y*reach, accuracy: 1e-6)
                    }
                }
            }
        }
        XCTAssertGreaterThan(peakLift, 0.35)
    }

    func testRunningManAlternatesGatherAndSplitWithAGroundedBackslide() {
        var d = Snapshots.poses[1].dance
        d.move = .runningMan
        var score = DanceScore()
        var frames: [DanceMotion] = []
        for _ in 0..<240 {
            frames.append(score.advance(seconds: 1/60, beat: false, interval: 1, state: d))
        }
        for step in 2...3 {
            let first = frames[step*60], gather = frames[step*60+28], split = frames[step*60+56]
            let swing: KeyPath<DanceMotion, CGPoint> = step.isMultiple(of: 2) ? \.leftFoot : \.rightFoot
            let support: KeyPath<DanceMotion, CGPoint> = step.isMultiple(of: 2) ? \.rightFoot : \.leftFoot
            XCTAssertGreaterThan(gather[keyPath: swing].y, 0.35)
            XCTAssertEqual(split[keyPath: swing].y, 0, accuracy: 0.001)
            XCTAssertGreaterThan(split[keyPath: swing].x-gather[keyPath: swing].x, 0.35)
            XCTAssertGreaterThan(first[keyPath: support].x-gather[keyPath: support].x, 0.25)
            XCTAssertGreaterThan(gather[keyPath: support].x-split[keyPath: support].x, 0.25)
            for frame in frames[(step*60)..<(step*60+60)] {
                XCTAssertEqual(frame[keyPath: support].y, 0, accuracy: 1e-8)
            }
        }
    }

    func testSnareChangesTheGestureAtIdenticalTempo() {
        func wrist(snare: Double) -> CGPoint {
            var d = Snapshots.poses[1].dance
            d.audio.snare = snare
            d.move = .snareSnap
            var score = DanceScore()
            for i in 0..<15 {
                d.motion = score.advance(seconds: 1.0/60, beat: i == 0, interval: 0.5, state: d)
            }
            return CharacterRig.biped.pose(for: d).limbs.last!.tip
        }
        let soft = wrist(snare: 0), hard = wrist(snare: 1)
        XCTAssertGreaterThan(hypot(soft.x-hard.x, soft.y-hard.y), 5)
    }

    func testGardenPersistsAcrossVisitsAndMovement() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let garden = PlantGarden(defaults: defaults)
        garden.advance(by: 184)
        garden.save()
        let resumed = PlantGarden(defaults: defaults)
        XCTAssertEqual(resumed.progress.plantingTime, 4)
        resumed.advance(by: 15)
        XCTAssertEqual(resumed.progress.companions, 1)
        XCTAssertEqual(resumed.progress.elapsed, 3)
        resumed.relocated()
        XCTAssertEqual(resumed.progress.elapsed, 0)
        resumed.preview()
        resumed.advance(by: 19)
        XCTAssertEqual(resumed.progress.companions, 1)
        resumed.advance(by: 1000)
        XCTAssertEqual(PlantGarden(defaults: defaults).progress.companions, 4)
    }
}
