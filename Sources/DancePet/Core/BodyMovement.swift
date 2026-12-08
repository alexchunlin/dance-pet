import Foundation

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

    static func spinYaw(at beat: Double) -> Double {
        beat * .pi/2 - 0.48*sin(beat * .pi/2)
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
        switch move {
        case .brightSpin:
            // One complete revolution in four beats, accelerating out of the preparation.
            heading = Self.spinYaw(at: beat)
            if let width = motion.reference?.shoulderWidth {
                heading += 0.23*(cos(heading)-width)*sin(heading)
            }
            twist = 0.32 + 0.17*pulse
        case .runningMan:
            heading = .pi/2
            twist = -0.20 + 0.14*alternating
            tilt = 0.09
        case .moonwalk:
            heading = motion.facing * 1.73
            twist = -0.12 * motion.facing
        case .twerk:
            let pop = sin(4 * .pi * beat)
            heading = 2.54 + 0.48*quarter + 0.11*alternating
            twist = -0.36 - 0.18*quarter
            depth = (0.23 + 0.13*pop)*bass
            rise = (0.04 + 0.105*pop)*bass
            roll = 0.16*alternating
            tilt = 0.46 - 0.12*pop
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
        let follow = 1-exp(-8*elapsedBeats)
        hips.approach(awake > 0.06 ? heading : 0, by: follow)
        ribs.approach(awake > 0.06 ? heading+twist : 0, by: 1-exp(-11*elapsedBeats))
        seatDepth += (depth*awake-seatDepth)*follow
        hipLift += (rise*awake-hipLift)*follow
        hipRoll += (roll*awake-hipRoll)*follow
        pitch += (tilt*awake-pitch)*follow
    }
}
