import Foundation
#if os(Windows)
import ucrt
#endif

/// Radians around the vertical axis. Positive angles turn the nose toward screen right.
struct BodyBearing {
    var yaw: Double = 0

    var lateral: Double { sin(yaw) }
    var frontal: Double { cos(yaw) }
    var octant: Int { (Int((yaw / (.pi/4)).rounded()) % 8 + 8) % 8 }
    /// Front, front quarter, profile, back quarter, back. Left views mirror the right art.
    var aspect: Int { min(octant, 8-octant) }
    var mirrored: Bool { octant > 4 }
    var nearSide: Double { lateral > 0.001 ? -1 : 1 }

    mutating func approach(_ target: Double, by amount: Double) {
        let delta = target - yaw
        yaw += atan2(sin(delta), cos(delta)) * amount
    }
}

/// Independent hip and rib-cage rotations. Depth is posterior displacement in leg lengths.
struct BodyMovement {
    var hips = BodyBearing()
    var ribs = BodyBearing()
    var seatDepth = 0.0
    var hipLift = 0.0
    var hipRoll = 0.0
    var pitch = 0.0
    var ribSlide = 0.0  // horizontal displacement as a fraction of the waist-to-collar distance
    var ribLift = 0.0
    var shoulderBank = 0.0
    var kneeSwivel = 0.0
    private var spotOffset = 0.0
    var head: BodyBearing { BodyBearing(yaw: ribs.yaw + spotOffset) }

    static func spinYaw(at beat: Double) -> Double {
        let cycle = floor(beat/4)
        let t = beat-4*cycle
        let wind = smoothstep(t/0.68) - smoothstep((t-0.68)/0.52)
        return 2 * .pi * (cycle + smoothstep((t-0.72)/2.24)) - 0.65*wind
    }

    static func lockAmount(at beat: Double) -> Double {
        let t = beat.truncatingRemainder(dividingBy: 2)
        return smoothstep(t/0.19)*(1-smoothstep((t-0.74)/0.43))
    }

    mutating func advance(move: DanceMove, beat: Double, elapsedBeats: Double, motion: DanceMotion, dance: DanceState) {
        let quarter = sin(beat * .pi/2)
        let alternating = sin(beat * .pi)
        let pulse = sin(beat * 2 * .pi)
        let bass = 0.52 + 0.48*dance.audio.bass
        var heading = motion.facing * 0.55
        var twist = motion.sweep * 0.12
        var depth = 0.025 * motion.dip
        var rise = 0.0
        var roll = motion.weight * 0.055
        var tilt = 0.0
        var slide = 0.0, lift = 0.0, bank = 0.0, spot = 0.0, swivel = 0.0
        let count = beat-floor(beat)
        let hit = smoothstep(count/0.09)*(1-smoothstep((count-0.17)/0.36))
        let snare = 0.65 + 0.35*dance.audio.snare
        switch move {
        case .daBlocBoy:
            heading = 0.85
            twist = -0.10 + 0.24 * motion.leftHand.x
            tilt = 0.08 + 0.06 * motion.dip
            swivel = 0.22
        case .overheadClap:
            heading = 0.18*quarter
            lift = 0.13*motion.clapContact
        case .worm:
            heading = 1.25
            tilt = 0.21*sin(beat * .pi+0.70)
            lift = 0.13*cos(beat * .pi)
        case .kickout:
            heading = 1.15*alternating
            twist = -0.65*alternating
            depth = 0.18
        case .toeHeel:
            heading = 0.13*alternating
            swivel = -0.69*alternating
            roll = 0.09*alternating
        case .sprinkler:
            heading = motion.facing*0.68
            twist = motion.facing*0.27
            bank = -0.11
        case .lighterSway:
            heading = 0.26
            bank = -motion.lean*0.21
            slide = 0.11*motion.weight
        case .toprock:
            heading = motion.facing*1.02
            twist = -heading*0.72
            roll = 0.13*motion.weight
            bank = -0.09*motion.weight
        case .brightSpin:
            // One complete revolution in four beats, accelerating out of the preparation.
            heading = Self.spinYaw(at: beat)
            if let width = motion.reference?.shoulderWidth {
                heading += 0.23*(cos(heading)-width)*sin(heading)
            }
            let t = beat.truncatingRemainder(dividingBy: 4)
            // Ramp gather down cleanly before t = 2.60 so the head never overshoots past 360 deg.
            let gather = smoothstep((t - 0.55) / 0.45) * (1 - smoothstep((t - 2.30) / 0.30))
            twist = -0.12 * sin(.pi * min(1, t / 0.76)) + 0.08 * gather
            // Natural dancer spotting (~31 deg) without neck-breaking whip or overshoot.
            spot = gather * (1.10 * smoothstep((t - 1.62) / 0.30) - 0.55)
            tilt = 0.10 * (1 - gather)
        case .chestHit:
            heading = 0.85
            slide = 0.20*hit*snare
            lift = (0.30*hit - 0.055)*snare
            tilt = -0.32*hit*snare
            depth = 0.04*hit
        case .ribSlide:
            heading = 0.12
            slide = 0.33*alternating + 0.20*(motion.reference?.lean ?? 0)
            bank = -0.10*alternating
            roll = 0
        case .fresno:
            let sign = Int(floor(beat/2)).isMultiple(of: 2) ? -1.0 : 1.0
            let transfer = sign*(2*smoothstep(beat.truncatingRemainder(dividingBy: 2)/0.48)-1)
            heading = transfer*0.54
            twist = -0.28*transfer
            slide = 0.18*transfer
            bank = transfer*(0.12 + 0.17*hit*snare)
            lift = 0.10*hit
        case .boogalooRoll:
            let circle = beat * .pi
            heading = 0.52 + 0.58*sin(circle)
            depth = 0.18*bass*cos(circle)
            roll = 0.22*sin(circle)
            slide = 0.25*sin(circle-0.95)
            lift = 0.14*cos(circle-0.95)
            tilt = 0.27*cos(circle-0.95)
            swivel = 0.56*sin(circle+0.52)
        case .downLock:
            let lock = Self.lockAmount(at: beat)
            let cycle = beat.truncatingRemainder(dividingBy: 2)
            let pointSide = Int(floor(beat / 2)).isMultiple(of: 2) ? 1.0 : -1.0
            let rebound = smoothstep((cycle - 0.92) / 0.28) * (1 - smoothstep((cycle - 1.72) / 0.26))
            heading = 0.42 * (1 - rebound) - 0.24 * pointSide * rebound
            twist = 0.22 * pointSide * rebound
            tilt = 0.49 * lock - 0.10 * rebound
            lift = -0.23 * lock + 0.10 * rebound
            bank = 0.12 * lock + 0.14 * pointSide * rebound
            rise = -0.18 * lock
            depth = 0.16 * lock
        case .disco:
            let pointingSide = Int(floor(beat / 4)).isMultiple(of: 2) ? 1.0 : -1.0
            let high = Int(floor(beat)).isMultiple(of: 2)
            let snap = smoothstep(count / 0.28)
            let level = high ? (2 * snap - 1) : (1 - 2 * snap)
            heading = -0.32 * pointingSide + 0.12 * level * pointingSide
            twist = 0.20 * level * pointingSide
            roll = -0.15 * pointingSide * (0.4 + 0.6 * level)
            slide = -0.14 * pointingSide * level
            bank = 0.16 * pointingSide * (0.35 + 0.65 * level)
            lift = 0.08 * max(0, level)
            tilt = -0.10 * level
        case .shimmy:
            let rapid = sin(4 * .pi * beat)
            heading = 0.08 * alternating
            twist = 0.14 * rapid
            slide = 0.16 * rapid
            bank = 0.24 * rapid
            roll = -0.06 * rapid
        case .robot:
            let stepIdx = ((Int(floor(beat * 2)) % 4) + 4) % 4
            let headings = [-0.46, 0.0, 0.46, 0.18]
            let twists = [0.34, -0.28, -0.34, 0.26]
            let banks = [-0.22, 0.18, 0.22, -0.14]
            let tilts = [0.12, -0.08, 0.10, -0.14]
            heading = headings[stepIdx]
            twist = twists[stepIdx]
            bank = banks[stepIdx]
            tilt = tilts[stepIdx]
        case .doubleHop:
            let bounce = abs(sin(2 * .pi * beat))
            heading = 0.24 * alternating
            twist = -0.18 * alternating
            lift = 0.10 * bounce
            bank = 0.10 * alternating
            tilt = -0.08 * bounce
        case .chillSway:
            heading = 0.16 * quarter
            twist = -0.08 * quarter
            roll = 0.09 * motion.weight
            slide = 0.10 * motion.weight
            bank = -0.08 * motion.weight
        case .runningMan:
            heading = .pi/2
            twist = -0.20 + 0.14*alternating
            tilt = 0.09
        case .moonwalk:
            heading = motion.facing * 1.73
            twist = -0.12 * motion.facing
        case .twerk:
            let snap = pow(0.5 + 0.5 * sin(4 * .pi * beat), 1.8) * 2 - 1
            heading = 2.18 + 0.14 * quarter
            twist = -0.36 - 0.12 * quarter
            depth = (0.24 + 0.14 * snap) * bass
            rise = (0.04 + 0.115 * snap) * bass
            roll = 0.14 * alternating
            tilt = 0.44 - 0.15 * snap
        case .bodyWave, .houseJack:
            heading = (move == .houseJack ? 0.78 : 1.12) + 0.16*quarter
            depth = 0.11*bass*pulse
            rise = 0.055*pulse
            tilt = 0.30*sin(beat*2 * .pi - 1.15)
            twist = -0.18*alternating
        case .bassRoll, .cabbagePatch, .dougie:
            heading = 0.30 + 0.64*alternating
            depth = 0.09*bass*pulse
            roll = 0.13*alternating
            twist = -0.54*alternating
        case .twist:
            heading = 0.94*alternating + 0.22*motion.facing
            twist = -1.12*alternating
            roll = 0.11*pulse
        case .grapevine, .slide, .stepTouch:
            heading = 0.89 * sin(beat * .pi / (move == .grapevine ? 4 : 2))
            twist = -0.25 * alternating
        default: break
        }
        // Use the shortest arc when entering a new phrase. Filter in beat time so
        // a slow track gives the hips and shoulders the same fraction of a beat to settle.
        let awake = dance.awake
        let follow = 1 - exp(-8 * elapsedBeats)
        let attack = 1 - exp(-24 * elapsedBeats)
        let spinFollow = 1 - exp(-18 * elapsedBeats)
        let hipsRate = move == .brightSpin ? spinFollow : (move == .robot ? attack : follow)
        let ribsRate = move == .brightSpin ? spinFollow : (move == .robot ? attack : (1 - exp(-11 * elapsedBeats)))
        let popRate = (move == .twerk || move == .robot) ? attack : follow
        hips.approach(awake > 0.06 ? heading : 0, by: hipsRate)
        ribs.approach(awake > 0.06 ? heading + twist : 0, by: ribsRate)
        seatDepth += (depth * awake - seatDepth) * popRate
        hipLift += (rise * awake - hipLift) * popRate
        hipRoll += (roll * awake - hipRoll) * follow
        pitch += (tilt * awake - pitch) * popRate
        ribSlide += (slide * awake - ribSlide) * (move == .shimmy ? attack : follow)
        ribLift += (lift * awake - ribLift) * attack
        shoulderBank += (bank * awake - shoulderBank) * attack
        kneeSwivel += (swivel * awake - kneeSwivel) * follow
        spotOffset += (spot * awake - spotOffset) * attack
    }
}
