import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
@testable import DancePet

final class PartyChoreographyTests: XCTestCase {
    func testAutomaticSectionsCanReachEveryPartyMove() {
        let sections: [(MusicMood, DanceAudio, Double, [DanceMove])] = [
            (.chill, DanceAudio(level: 0.35, vocal: 0.8), 0.7, [.lighterSway]),
            (.groove, DanceAudio(level: 0.55, kick: 0.22, snare: 0.20, bass: 0.46), 0.56,
             [.sprinkler, .toeHeel, .overheadClap]),
            (.driving, DanceAudio(level: 0.7, kick: 0.7, snare: 0.5, hiHat: 0.5), 0.40,
             [.toprock, .daBlocBoy, .worm]),
            (.bass, DanceAudio(level: 0.75, bass: 0.85), 0.50, [.kickout])
        ]
        for (mood, audio, interval, expected) in sections {
            var director = MusicDirector()
            for frame in 0..<600 {
                var a = audio
                if mood == .bass {
                    a.hiHat = exp(-Double(frame%7)/3)
                    a.snare = exp(-Double(frame%60)/6)
                    a.kick = exp(-Double(frame%30)/5)
                    a.onset = max(a.kick, a.hiHat, a.snare)
                }
                director.listen(a, seconds: 1/60, interval: interval)
            }
            XCTAssertEqual(director.mood, mood)
            var current = DanceMove.stepTouch
            var played = Set<DanceMove>()
            for _ in 0..<64 {
                current = director.next(after: current, audio: audio)
                played.insert(current)
            }
            XCTAssertTrue(Set(expected).isSubset(of: played))
        }
    }

    func testShootReloadsTheSameHeelAndFistBeforeLanding() {
        for interval in [0.35, 0.68] {
            var score = DanceScore()
            var d = Snapshots.poses[1].dance
            d.move = .daBlocBoy
            var anchor: CGPoint?
            var tucks = [CGPoint](), shots = [CGPoint]()
            var bent = [Double](), extended = [Double]()
            for _ in 0..<Int(8*interval*120) {
                let m = score.advance(seconds: 1/120, beat: false, interval: interval, state: d)
                guard m.phraseBeat > 1 else { continue }
                d.motion = m
                let pose = CharacterRig.biped.pose(for: d)
                let free = pose.limbs[0], support = pose.limbs[1], fist = pose.limbs[2]
                if anchor == nil { anchor = support.tip }
                XCTAssertEqual(support.tip.x, anchor!.x, accuracy: 0.01)
                XCTAssertEqual(support.tip.y, anchor!.y, accuracy: 0.01)
                let phase = m.phraseBeat-floor(m.phraseBeat)
                let reach = hypot(free.tip.x-free.start.x, free.tip.y-free.start.y)
                if (0.68...0.78).contains(phase) {
                    XCTAssertGreaterThan(m.flight, 0.06)
                    tucks.append(CGPoint(x: free.tip.x, y: fist.tip.x-fist.start.x))
                    bent.append(reach)
                } else if (0.05...0.22).contains(phase) {
                    XCTAssertLessThan(m.flight, 0.001)
                    shots.append(CGPoint(x: free.tip.x, y: fist.tip.x-fist.start.x))
                    extended.append(reach)
                }
            }
            XCTAssertGreaterThan(shots.map(\.x).min()!-tucks.map(\.x).max()!, 45)
            XCTAssertGreaterThan(shots.map(\.y).min()!-tucks.map(\.y).max()!, 24)
            XCTAssertGreaterThan(extended.min()!, bent.max()! + 8)
        }
    }

    func testBothPalmsMeetAboveTheHeadAndSeparate() {
        for rig in [CharacterRig.biped, Astronaut.rig, .winged] {
            var score = DanceScore()
            var d = Snapshots.poses[1].dance
            d.move = .overheadClap
            var narrowest = Double.infinity, widest = 0.0
            for frame in 0..<120 {
                d.motion = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: d)
                guard frame >= 30 else { continue }
                let pose = rig.pose(for: d)
                let arms = pose.limbs.filter { $0.limb.role == .hand || $0.limb.role == .wing }
                for arm in arms {
                    let span = hypot(arm.tip.x - arm.start.x, arm.tip.y - arm.start.y)
                    XCTAssertLessThanOrEqual(span, arm.limb.restReach + 1e-6)
                }
                let dx = arms[0].tip.x-arms[1].tip.x, dy = arms[0].tip.y-arms[1].tip.y
                let gap = hypot(dx, dy)
                narrowest = min(narrowest, gap)
                widest = max(widest, gap)
                if gap < 2 {
                    let shoulder = arms[0].limb.socket.applying(pose.chest)
                    XCTAssertGreaterThan(arms[0].tip.y - shoulder.y, 24)
                }
            }
            XCTAssertLessThan(narrowest, 0.5)
            XCTAssertGreaterThan(widest, 45)
        }
    }

    func testAstronautClapKeepsShouldersOnSuitWhileHandsClearHelmet() {
        var score = DanceScore()
        var d = Snapshots.poses[1].dance
        d.move = .overheadClap
        var contacts = 0
        for _ in 0..<180 {
            let motion = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: d)
            d.motion = motion
            let pose = Astronaut.rig.pose(for: d)
            var resting = motion
            resting.clapReach = 0
            resting.clapContact = 0
            var reference = d
            reference.motion = resting
            let arms = pose.limbs.filter { $0.limb.role == .hand }
            let restingArms = Astronaut.rig.pose(for: reference).limbs.filter { $0.limb.role == .hand }
            for (arm, rest) in zip(arms, restingArms) {
                XCTAssertEqual(arm.start, rest.start)
                // Arms must never telescope beyond their natural rest reach.
                XCTAssertLessThanOrEqual(arm.limb.upper + arm.limb.lower, arm.limb.restReach + 1e-6)
                let span = hypot(arm.tip.x - arm.start.x, arm.tip.y - arm.start.y)
                XCTAssertLessThanOrEqual(span, arm.limb.restReach + 1e-6)
            }
            if motion.clapContact > 0.999 && motion.clapReach > 0.999 {
                let avgShoulderY = 0.5 * (arms[0].start.y + arms[1].start.y)
                XCTAssertGreaterThan(arms[0].tip.y, avgShoulderY + 20)
                XCTAssertLessThan(hypot(arms[0].tip.x - arms[1].tip.x, arms[0].tip.y - arms[1].tip.y), 0.5)
                // Keep elbows visibly bent instead of hyperextending straight.
                for arm in arms {
                    let span = hypot(arm.tip.x - arm.start.x, arm.tip.y - arm.start.y)
                    XCTAssertLessThan(span, arm.limb.restReach * 0.95)
                }
                contacts += 1
            }
        }
        XCTAssertGreaterThan(contacts, 0)
    }

    func testAlternatingHandSupportAndWormWaveSurviveRetargeting() {
        for rig in [CharacterRig.biped, Astronaut.rig] {
            for move in [DanceMove.kickout,.worm] {
                var score = DanceScore()
                var d = Snapshots.poses[1].dance
                d.move = move
                var supportingSides = Set<Double>()
                var toePeak = 0.0, toeTrough = Double.infinity
                for frame in 0..<240 {
                    let motion = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: d)
                    d.motion = motion
                    guard frame >= 90 else { continue }
                    let pose = rig.pose(for: d)
                    let hands = pose.limbs.filter { $0.limb.role == .hand }
                    let toes = pose.limbs.filter { $0.limb.role == .foot }.map { $0.tip.applying(pose.stage).y }
                    toePeak = max(toePeak,toes.max()!)
                    toeTrough = min(toeTrough,toes.min()!)
                    if move == .kickout && abs(sin(motion.phraseBeat * .pi)) > 0.9 {
                        let low = hands.min { $0.tip.applying(pose.stage).y < $1.tip.applying(pose.stage).y }!
                        XCTAssertLessThan(low.tip.applying(pose.stage).y, 14)
                        supportingSides.insert(low.limb.side)
                    }
                    if move == .worm {
                        XCTAssertLessThan(hands.map { $0.tip.applying(pose.stage).y }.min()!, 20)
                    }
                }
                if move == .kickout { XCTAssertEqual(supportingSides, Set([-1.0,1.0])) }
                else { XCTAssertGreaterThan(toePeak-toeTrough, 28) }
                d.move = .stepTouch
                for _ in 0..<130 {
                    d.motion = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: d)
                }
                XCTAssertTrue(rig.pose(for: d).stage.isIdentity)
            }
        }
    }

    func testLighterIgnitesOnceAndToeHeelExchangesTheLoadedShoe() {
        var score = DanceScore()
        var d = Snapshots.poses[1].dance
        d.move = .lighterSway
        var lights = 0, visibleBeforeIgnition = false, wasLit = false
        var low = Double.infinity, high = -Double.infinity
        for _ in 0..<240 {
            let m = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: d)
            d.motion = m
            if m.lighter.visible && !m.lighter.lit { visibleBeforeIgnition = true }
            if m.lighter.lit {
                if !wasLit { lights += 1 }
                let hand = Astronaut.rig.pose(for: d).limbs.last!
                low = min(low, hand.tip.x)
                high = max(high, hand.tip.x)
            }
            wasLit = m.lighter.lit
        }
        XCTAssertTrue(visibleBeforeIgnition)
        XCTAssertEqual(lights, 1)
        XCTAssertGreaterThan(high-low, 28)
        d.move = .toeHeel
        var heels = Set<Int>()
        for _ in 0..<150 {
            let m = score.advance(seconds: 1/60, beat: false, interval: 0.5, state: d)
            guard abs(m.shoeSwivel) > 0.85 else { continue }
            XCTAssertLessThan(m.leftHeel*m.rightHeel, 0)
            XCTAssertGreaterThan(abs(m.leftFoot.y-m.rightFoot.y), 0.1)
            heels.insert(m.leftHeel > 0 ? -1 : 1)
        }
        XCTAssertEqual(heels, Set([-1,1]))
    }
}
