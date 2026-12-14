#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

struct LighterGesture {
    var visible = false
    var lit = false

    func draw(in g: CGContext, at grip: CGPoint, time: Double) {
        guard visible else { return }
        g.saveGState()
        g.translateBy(x: grip.x, y: grip.y)
        func pixel(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ rgb: UInt32) {
            g.setFillColor(NSColor(hex: rgb).cgColor)
            g.fill(CGRect(x: x, y: y, width: w, height: h))
        }
        pixel(-6, 1, 12, 17, 0x282334)
        pixel(-4, 3, 8, 10, 0xee584b)
        pixel(-4, 13, 8, 4, 0xb8ced0)
        if lit {
            let flicker = Int(time*12).isMultiple(of: 2) ? 2.0 : 0
            pixel(-3, 18, 7, 7, 0xff922f)
            pixel(-1, 24, 4, 5+flicker, 0xffbb42)
            pixel(flicker-1, 29, 2, 3+flicker, 0xffdb79)
            pixel(-1, 18, 3, 6, 0xfff2b2)
        }
        g.restoreGState()
    }
}

extension DanceMotion {
    mutating func applyPartyGesture(_ move: DanceMove) {
        let beat = phraseBeat
        let phase = beat-floor(beat)
        switch move {
        case .daBlocBoy:
            // Hop/cock at the end of the beat (phase 0.55..0.92), then LAND + SHOOT
            // arm and low bent-knee heel kick forward-down right on the downbeat (0.0..0.40).
            let shoot: Double
            if phase < 0.55 {
                shoot = 1 - smoothstep((phase - 0.34) / 0.20)
            } else {
                shoot = smoothstep((phase - 0.86) / 0.14)
            }
            let hopPhase = min(1, max(0, (phase - 0.55) / 0.37))
            let hop = sin(.pi * hopPhase)
            let entry = smoothstep(beat / 0.35)
            let ankle = CGPoint(x: rightFoot.x + 0.20 + 0.64 * shoot, y: 0.26 - 0.24 * shoot)
            leftFoot.x += (ankle.x - leftFoot.x) * entry
            leftFoot.y += (ankle.y - leftFoot.y) * entry
            flight = 0.20 * hop * hop * entry
            pivotSide = 1
            pivotWeight = 0.75 * entry
            leftHand = CGPoint(x: -0.08 + 0.60 * shoot, y: -0.05 - 0.35 * shoot)
            rightHand = CGPoint(x: -0.34 - 0.08 * shoot, y: -0.36 - 0.08 * shoot)
            lean = 0.06 + 0.14 * shoot
            dip = 0.16 + 0.38 * shoot
        case .sprinkler:
            let count = beat.truncatingRemainder(dividingBy: 4)
            let tick = smoothstep(phase/0.25)
            let sweep = count < 3 ? (floor(count)+tick)/3 : 1-smoothstep(phase/0.76)
            let bearing = 0.15+2.50*sweep
            pointing = smoothstep(beat/0.40)
            leftHand = CGPoint(x: -0.14, y: 0.57)
            rightHand = CGPoint(x: 1.13*cos(bearing), y: 0.19+0.20*sin(bearing))
            facing = 0.84-1.75*sweep
            weight = 0.48*cos(bearing)
            lean = 0.18*cos(bearing)
            dip = 0.58+0.29*(1-tick)
        case .toprock:
            let crossed = (1-cos(beat * .pi))*0.5
            let crossingSide = Int(beat/2).isMultiple(of: 2) ? -1.0 : 1.0
            // One arm opens behind the cross while the other cuts past the ribs.
            let trailing = CGPoint(x: crossingSide*(0.28+0.66*crossed), y: -0.68+0.64*crossed)
            let cutting = CGPoint(x: crossingSide*(0.08+0.21*crossed), y: -0.65+0.66*crossed)
            leftHand = crossingSide < 0 ? trailing : cutting
            rightHand = crossingSide < 0 ? cutting : trailing
            facing = -crossingSide*crossed
            weight = -crossingSide*0.80*crossed
            dip = 0.25+0.64*crossed
            flight = 0.10*max(0,cos(beat * .pi))*sin(.pi*phase)
        case .overheadClap:
            let count = beat.truncatingRemainder(dividingBy: 2)
            // Wind up below shoulder level and snap shut on the backbeat.
            let windup = smoothstep((count-0.12)/0.65)
            let release = smoothstep((count-1.10)/0.76)
            clapReach = windup*(1-release)
            clapContact = smoothstep((count-0.77)/0.18)*(1-smoothstep((count-1.07)/0.32))
            leftHand = CGPoint(x: -0.61, y: -0.69)
            rightHand = CGPoint(x: 0.61, y: -0.69)
            weight = 0.45*sin(beat * .pi/2)
            dip = 0.27+0.88*(1-clapReach)
        case .lighterSway:
            let lift = smoothstep((beat-0.52)/1.18)
            let strike = smoothstep((beat-0.34)/0.12)*(1-smoothstep((beat-0.48)/0.24))
            let sway = sin((beat-1.35) * .pi/2)
            let wrist = sin((beat-1.63) * .pi/2)
            lighter = LighterGesture(visible: beat >= 0.24, lit: beat >= 0.48)
            rightHand = CGPoint(x: 0.16+0.16*strike+lift*(0.17+0.62*wrist),
                                y: -0.82+0.27*strike+lift*(1.65+0.20*cos(wrist)))
            leftHand = CGPoint(x: -0.18+0.15*sway, y: -0.89+0.09*wrist)
            weight = 0.94*sway*lift
            lean = 0.82*sin((beat-1.47) * .pi/2)*lift
            dip = 0.18+0.30*sway*sway
        case .toeHeel:
            let count = beat.truncatingRemainder(dividingBy: 4)
            let swivel = sin(beat * .pi)
            let travel = 0.31*sin(count * .pi/2)
            let hook = 0.21*pow(sin(.pi*phase), 2)
            shoeSwivel = swivel
            leftHeel = swivel
            rightHeel = -swivel
            leftFoot.x += travel + (count < 2 ? hook : 0)
            rightFoot.x += travel - (count >= 2 ? hook : 0)
            leftFoot.y += max(0, swivel)*0.19
            rightFoot.y += max(0, -swivel)*0.19
            slidingSupport = true
            weight = 0.73*swivel
            dip = 0.53+0.67*abs(swivel)
        default: break
        }
    }
}

/// Each weight ramps independently so a direct transition between floor figures
/// passes through an intermediate pose, including when a Studio tour is interrupted.
struct Floorwork {
    var worm = 0.0, kickout = 0.0
    private var chestLift = 0.0, hipLift = 0.0, toeLift = 0.0
    private var kickBeat = 0.0
    var weight: Double { worm+kickout }

    mutating func advance(move: DanceMove, beat: Double, reference: TrackedPose, delta: Double, awake: Double) {
        let follow = 1-exp(-3.7*delta)
        worm += ((move == .worm ? awake : 0)-worm)*follow
        kickout += ((move == .kickout ? awake : 0)-kickout)*follow
        if worm < 0.001 { worm = 0 }
        if kickout < 0.001 { kickout = 0 }
        if move == .worm, let levels = reference.wormLevels {
            (chestLift, hipLift, toeLift) = levels
        }
        if move == .kickout { kickBeat = beat }
    }

    func perform(_ pose: RigPose) -> RigPose {
        guard weight > 0 else { return pose }
        let feet = pose.limbs.filter { $0.limb.role == .foot }
        guard let leg = feet.first else { return pose }
        let hipY = feet.map(\.limb.socket.y).reduce(0,+)/Double(feet.count)
        let waist = CGPoint(x: 100, y: hipY).applying(pose.torso)
        let legLength = leg.limb.upper+leg.limb.lower
        let arm = pose.limbs.first { $0.limb.role == .hand || $0.limb.role == .wing }
        let shoulder = arm.map { CGPoint(x: 100, y: $0.limb.socket.y).applying(pose.chest) }
            ?? CGPoint(x: waist.x, y: waist.y+36)
        let trunk: Double = max(16, hypot(shoulder.x-waist.x, shoulder.y-waist.y))
        let uprightAngle = atan2(waist.x-shoulder.x, shoulder.y-waist.y)
        let armLength = arm?.limb.restReach ?? 50
        let kick = sin(kickBeat * .pi)
        let kickHit = kick*smoothstep(abs(kick)/0.72)
        let scale = 1 - 0.08 * worm - 0.08 * kickout
        let wormHip = 21+legLength*0.43*hipLift
        let wormChest = 21+armLength*0.51*chestLift
        // Aim the waist-to-collar segment at the captured chest level. Limit
        // downward pitch to leave room for the hood or helmet above the floor.
        let rise = min(0.83, max(-0.24, (wormChest-wormHip)/(trunk*scale)))
        let wormAngle = acos(rise)
        let angle = worm*(-wormAngle-uprightAngle) + kickout*(-0.61*kickHit-uprightAngle)
        let wormX = 68+5*(hipLift-chestLift)
        let x = waist.x + worm*(wormX-waist.x) + kickout*(100-waist.x+13*kickHit)
        let y = waist.y + worm*(wormHip-waist.y) + kickout*(16+10*abs(kickHit)-waist.y)
        let stage = CGAffineTransform(translationX: x, y: y).rotated(by: angle)
            .scaledBy(x: scale, y: scale).translatedBy(x: -waist.x, y: -waist.y)
        let inverse = stage.inverted()
        func solve(_ old: LimbPose) -> LimbPose {
            let limb = old.limb
            let isLeg = limb.role == .foot
            let wormTarget: CGPoint = isLeg
                ? CGPoint(x: wormX-legLength*(0.67-0.39*toeLift)+limb.side*3,
                          y: 8+legLength*0.79*toeLift)
                : CGPoint(x: 68+trunk*0.69+13+limb.side*4, y: 8)
            // From the squat, thread the free leg under the raised arm.
            // The palm on the kicking side and the opposite shoe carry the body.
            let extend = max(0, limb.side*kickHit)
            let freeArm = max(0, -limb.side*kickHit)
            let kickTarget: CGPoint = isLeg
                ? CGPoint(x: 100+limb.side*legLength*(0.26-1.01*extend),
                          y: 10+legLength*0.16*extend)
                : CGPoint(x: 100+limb.side*(36+freeArm*9),
                          y: 8+freeArm*armLength*1.08)
            let current = old.tip.applying(stage)
            let target = CGPoint(x: current.x*(1-weight)+wormTarget.x*worm+kickTarget.x*kickout,
                                 y: current.y*(1-weight)+wormTarget.y*worm+kickTarget.y*kickout)
            let pole = old.poleProjection*(1-weight) + worm*(isLeg ? 0.90 : -0.77) + kickout*limb.side*(isLeg ? 0.84 : -0.72)
            return limb.solve(socket: old.start, target: target.applying(inverse), poleProjection: pole)
        }
        let limbs = pose.limbs.map(solve)
        return RigPose(torso: pose.torso, chest: pose.chest, facing: pose.facing,
                       body: pose.body, limbs: limbs, stage: stage)
    }
}
