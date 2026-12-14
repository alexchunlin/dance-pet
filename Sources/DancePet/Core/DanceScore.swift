import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if os(Windows)
import ucrt
#endif

/// A footprint is relative to a limb's rest endpoint, in fractions of its length.
/// Hands use socket-relative coordinates, so a skin can supply different proportions.
struct DanceMotion {
    var leftFoot = CGPoint.zero, rightFoot = CGPoint.zero
    var leftHand = CGPoint(x: -0.30, y: -0.82), rightHand = CGPoint(x: 0.48, y: -0.55)
    // A paw keeps its direction on the floor. During a step we interpolate its
    // projected width and length axes with the same contact timing as its footprint.
    var leftPawAxes = CGPoint(x: 0, y: 1), rightPawAxes = CGPoint(x: 0, y: 1)
    var leftStanceWidth = 1.0, rightStanceWidth = 1.0
    var phraseBeat = 0.0
    var clapReach = 0.0, clapContact = 0.0
    var pointing = 0.0
    var shoeSwivel = 0.0
    var lighter = LighterGesture()
    var floorwork = Floorwork()
    var reference: TrackedPose?
    var flight = 0.0
    var pivotSide = 0.0, pivotWeight = 0.0
    var body = BodyMovement()
    var slidingSupport = false
    var leftHeel = 0.0, rightHeel = 0.0
    var hinge = 0.0
    var weight = 0.0, dip = 0.0, lean = 0.0, facing = 0.0, sweep = 0.0
}

private func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
    CGPoint(x: a.x + (b.x-a.x)*t, y: a.y + (b.y-a.y)*t)
}

func smoothstep(_ t: Double) -> Double {
    let u = min(1, max(0, t))
    return u*u*(3-2*u)
}

private enum StepStyle {
    case cross, travel, stomp, pivot, glide, shuffle

    init(_ move: DanceMove) {
        switch move {
        case .daBlocBoy, .kickout, .worm, .twerk, .houseJack, .runningMan, .stomp, .kickBounce, .doubleHop, .finale: self = .stomp
        case .sprinkler, .toeHeel, .overheadClap, .brightSpin, .twist, .disco, .chestHit, .ribSlide, .downLock: self = .pivot
        case .lighterSway, .chillSway, .slide, .moonwalk, .float: self = .glide
        case .hatShuffle, .shimmy, .robot: self = .shuffle
        case .toprock, .grapevine, .snareSnap, .onsetPop, .freeze: self = .cross
        case .stepTouch, .dougie, .cabbagePatch, .bodyWave, .vocalSway, .bassRoll, .trebleTwinkle, .fresno, .boogalooRoll: self = .travel
        }
    }
}

/// Plans one landing at a time. Changing the music cannot move an already planted foot.
/// A continuous beat clock gently phase-locks to onsets without rewinding a swinging leg.
struct DanceScore {
    private var phase = 0.0
    private var step = 0
    private var correction = 0.0
    private var start = DanceMotion(), goal = DanceMotion()
    private var move = DanceMove.kickBounce
    private var body = BodyMovement()
    private var floorwork = Floorwork()
    private var height = 0.0
    private var measuredSwingLeft: Bool?
    private var initialized = false
    private var firstStep = 0
    private var blendFrom: TrackedPose?
    private var lastReference: TrackedPose?
    private var previousOutput: DanceMotion?
    private var transitionBlendFrom: DanceMotion?

    mutating func advance(seconds: Double, beat: Bool, interval: Double, state d: DanceState) -> DanceMotion {
        if !initialized {
            plan(d)
            initialized = true
        }
        if beat { correction = min(0.25, max(-0.25, phase.rounded() - phase)) }
        let speed = d.awake < 0.02 ? 0 : 1 + correction
        phase += min(0.1, max(0, seconds)) * speed / max(0.20, interval)
        if phase >= 1 {
            phase -= 1
            step += 1
            start = goal
            plan(d)
        }

        let t: Double
        switch move {
        case .freeze: t = smoothstep(phase / 0.36)
        case .robot: t = (floor(phase*4) + smoothstep(min(1, (phase*4).truncatingRemainder(dividingBy: 1)*3))) / 4
        default: t = phase
        }
        let liftPhase = min(1, max(0, (t - 0.12) / 0.73))
        let footT = smoothstep(liftPhase)
        let subdivisions = move == .doubleHop ? 2.0 : 1.0
        let lift = pow(sin(subdivisions * .pi * liftPhase), 2) * height
        let swingLeft = swingsLeft
        var m = DanceMotion()
        m.leftStanceWidth = start.leftStanceWidth + (goal.leftStanceWidth-start.leftStanceWidth)*footT
        m.rightStanceWidth = start.rightStanceWidth + (goal.rightStanceWidth-start.rightStanceWidth)*footT
        m.leftPawAxes = mix(start.leftPawAxes, goal.leftPawAxes, footT)
        m.rightPawAxes = mix(start.rightPawAxes, goal.rightPawAxes, footT)
        m.leftFoot = mix(start.leftFoot, goal.leftFoot, footT)
        m.rightFoot = mix(start.rightFoot, goal.rightFoot, footT)
        if swingLeft { m.leftFoot.y += lift } else { m.rightFoot.y += lift }
        if move == .runningMan {
            // Split on the count, gather on the "&", then split with the legs exchanged.
            // The grounded shoe scoots backward twice as the free heel folds under the knee.
            let gather = smoothstep(t / 0.46)
            let split = smoothstep((t - 0.48) / 0.44)
            let oldSwing = swingLeft ? start.leftFoot : start.rightFoot
            let newSwing = swingLeft ? goal.leftFoot : goal.rightFoot
            let oldSupport = swingLeft ? start.rightFoot : start.leftFoot
            let newSupport = swingLeft ? goal.rightFoot : goal.leftFoot
            let center = CGPoint(x: newSwing.x - 0.40, y: height)
            let swing = mix(mix(oldSwing, center, gather), newSwing, split)
            let support = mix(oldSupport, newSupport, 0.50 * (gather + split))
            m.leftFoot = swingLeft ? swing : support
            m.rightFoot = swingLeft ? support : swing
            m.slidingSupport = true
        } else if move == .moonwalk {
            let heel = sin(.pi * footT)
            m.leftHeel = swingLeft ? 0 : heel
            m.rightHeel = swingLeft ? heel : 0
        }
        // Lead the torso into the transfer; hands follow, with sharper snare accents.
        let bodyT = smoothstep(t / 0.55)
        let handT = move == .disco ? smoothstep(t / 0.28) : smoothstep((t - 0.04) / (0.87 - 0.36*d.audio.snare))
        m.leftHand = mix(start.leftHand, goal.leftHand, handT)
        m.rightHand = mix(start.rightHand, goal.rightHand, handT)
        m.weight = start.weight + (goal.weight-start.weight)*bodyT
        m.lean = start.lean + (goal.lean-start.lean)*bodyT
        m.hinge = start.hinge + (goal.hinge-start.hinge)*bodyT
        m.facing = start.facing + (goal.facing-start.facing)*bodyT
        if move == .twerk {
            // Keep a steady low wide squat so hipLift + seatDepth + lumbar pitch pop cleanly in-phase.
            m.dip = start.dip + (goal.dip - start.dip) * bodyT
        } else {
            m.dip = (0.35 + 0.65*cos(t * .pi)*cos(t * .pi)) * (0.35 + 0.65*d.audio.bass)
            m.dip += 0.26 * d.audio.kick + start.dip + (goal.dip-start.dip)*bodyT
        }
        let arc = sin(.pi*t)
        let wave = sin(2 * .pi*t)
        m.sweep = arc * (swingLeft ? -1 : 1)
        switch move {
        case .chillSway: m.sweep *= 0.20
        case .twerk:
            m.sweep = -0.25 * wave
        case .dougie:
            m.lean += m.sweep*0.55
            m.dip += arc*0.26
        case .houseJack:
            m.dip += (1-cos(2 * .pi*t))*0.36
            m.lean -= wave*0.65
        case .runningMan:
            m.dip -= 0.42*arc
            let pump = sin(.pi*t) * (swingLeft ? 1 : -1)
            m.leftHand.x -= 0.43*pump
            m.rightHand.x += 0.43*pump
            m.leftHand.y -= 0.17*pump
            m.rightHand.y += 0.17*pump
        case .cabbagePatch:
            // Offset both wrists together. Return to the phrase pose at each boundary.
            let x = 0.23 * wave, y = 0.12 * (1-cos(2 * .pi*t))
            m.leftHand.x += x; m.rightHand.x += x
            m.leftHand.y += y; m.rightHand.y += y
        case .vocalSway, .slide: m.lean += m.sweep * d.audio.vocal * 0.65
        case .hatShuffle, .shimmy: m.lean += sin(4 * .pi*t) * d.audio.hiHat * 0.42
        case .bassRoll: m.weight += wave * d.audio.bass * 0.45
        case .bodyWave: m.lean += wave * 0.65; m.dip += arc * 0.26
        case .twist, .brightSpin: m.facing += (1-abs(m.facing)) * m.sweep
        case .onsetPop: m.dip -= arc * d.audio.onset * 0.55
        case .trebleTwinkle: m.leftHand.y += arc * d.audio.treble * 0.36
        case .float: m.dip -= arc * 0.42
        case .disco:
            let pointingHigh = (step - firstStep).isMultiple(of: 2)
            let liftPulse = pointingHigh ? -0.22 * arc : 0.22 * arc
            m.dip = max(0, m.dip + liftPulse)
        case .finale: m.leftHand.y += arc * 0.55; m.rightHand.y += arc * 0.55
        default: break
        }
        let beatInPhrase = Double(step-firstStep) + t
        let measured = MotionLibrary.phrases[move]!.pose(at: beatInPhrase)
        if beatInPhrase >= 0.75 { blendFrom = nil }
        let reference = blendFrom?.blended(to: measured, amount: smoothstep(beatInPhrase/0.75)) ?? measured
        lastReference = reference
        m.reference = reference
        // Keep the live accents and contact schedule. Transfer the performer's upper-body
        // phrasing continuously, including counter-motion between wrists and shoulders.
        let armMix: Double
        switch move {
        case .disco: armMix = 0.0
        case .downLock, .runningMan, .twerk: armMix = 0.15
        case .robot: armMix = 0.25
        case .grapevine: armMix = 0.30
        case .stomp: armMix = 0.35
        case .chillSway: armMix = 0.48
        case .trebleTwinkle, .dougie, .cabbagePatch, .finale: armMix = 0.94
        case .freeze: armMix = 0.72
        default: armMix = 0.82
        }
        m.leftHand = mix(m.leftHand, reference.leftHand, armMix)
        m.rightHand = mix(m.rightHand, reference.rightHand, armMix)
        if move == .ribSlide || move == .chestHit {
            // Keep the hands low enough to frame the torso on a small sprite.
            m.leftHand = mix(CGPoint(x: -0.28, y: -0.79), m.leftHand, 0.42)
            m.rightHand = mix(CGPoint(x: 0.28, y: -0.79), m.rightHand, 0.42)
        }
        if move == .downLock {
            let lock = BodyMovement.lockAmount(at: beatInPhrase)
            let cycle = beatInPhrase.truncatingRemainder(dividingBy: 2)
            let pointSide = Int(floor(beatInPhrase / 2)).isMultiple(of: 2) ? 1.0 : -1.0
            let rebound = smoothstep((cycle - 0.92) / 0.28) * (1 - smoothstep((cycle - 1.72) / 0.26))
            let reboundLeft = pointSide < 0 ? CGPoint(x: -0.58, y: 0.26) : CGPoint(x: -0.26, y: -0.46)
            let reboundRight = pointSide > 0 ? CGPoint(x: 0.58, y: 0.26) : CGPoint(x: 0.26, y: -0.46)
            m.leftHand = mix(m.leftHand, reboundLeft, rebound * 0.90)
            m.rightHand = mix(m.rightHand, reboundRight, rebound * 0.90)
            m.leftHand = mix(m.leftHand, CGPoint(x: -0.62, y: -0.28), lock * 0.92)
            m.rightHand = mix(m.rightHand, CGPoint(x: 0.62, y: -0.28), lock * 0.92)
            m.dip += 0.86 * lock
        }
        if move == .snareSnap { m.rightHand.y += arc * d.audio.snare * 0.28 }
        if move == .chillSway {
            // Keep a low hand carriage while preserving the recorded wrist inflections.
            m.leftHand.y = -0.54 + 0.42 * min(0, m.leftHand.y)
            m.rightHand.y = -0.54 + 0.42 * min(0, m.rightHand.y)
        } else if move == .twerk {
            let brace = 0.03 * sin(4 * .pi * t)
            m.leftHand = CGPoint(x: -0.24, y: -0.84 + brace)
            m.rightHand = CGPoint(x: 0.24, y: -0.84 + brace)
        }
        m.weight = 0.65*m.weight + (move == .disco ? 0.15 : 0.85)*reference.transfer
        m.lean = 0.70*m.lean + (move == .disco ? 0.20 : 1.55)*reference.lean
        if move != .twerk {
            m.dip += (move == .disco ? 0.25 : 1.15) * reference.dip
        }
        if move == .twist {
            let swivel = reference.knee(side: -1) + reference.knee(side: 1)
            m.facing = min(1, max(-1, swivel))
            m.leftHeel = max(0, m.facing)
            m.rightHeel = max(0, -m.facing)
            m.sweep -= 0.7*m.facing
        }
        if move == .runningMan {
            let side = swingLeft ? -1.0 : 1.0
            let measuredLift = max(0, reference.clearance(side: side) - reference.clearance(side: -side))
            // The floor path sets the split and backslide. The pickup follows the dancer's accent.
            let liftGain = 0.80 + 0.68*measuredLift
            if swingLeft { m.leftFoot.y *= liftGain } else { m.rightFoot.y *= liftGain }
        } else if move == .brightSpin {
            let count = (Double(step-firstStep)+phase).truncatingRemainder(dividingBy: 4)
            let tuck = smoothstep((count-0.62)/0.65)*(1-smoothstep((count-2.48)/0.45))
            m.pivotSide = swingLeft ? 1 : -1
            m.pivotWeight = tuck*0.86
            m.flight = max(0, min(reference.clearance(side: -1), reference.clearance(side: 1))) *
                smoothstep((count-0.88)/0.32)*(1-smoothstep((count-2.10)/0.45))
            let knee = tuck*(0.45 + 0.14*max(0,reference.clearance(side: -m.pivotSide)))
            let support = swingLeft ? m.rightFoot.x : m.leftFoot.x
            let folded = support + m.pivotSide*0.30*(m.leftStanceWidth+m.rightStanceWidth) - 0.16*cos(BodyMovement.spinYaw(at: count))
            if swingLeft {
                m.leftFoot.x += (folded-m.leftFoot.x)*tuck
                m.leftFoot.y = knee
            } else {
                m.rightFoot.x += (folded-m.rightFoot.x)*tuck
                m.rightFoot.y = knee
            }
            let open = 0.70*smoothstep(count/0.42)*(1-smoothstep((count-0.57)/0.55))
            m.leftHand = mix(m.leftHand, CGPoint(x: -0.76, y: -0.22), open)
            m.rightHand = mix(m.rightHand, CGPoint(x: 0.76, y: -0.22), open)
            m.leftHand = mix(m.leftHand, CGPoint(x: 0.17, y: -0.25), 0.86*tuck)
            m.rightHand = mix(m.rightHand, CGPoint(x: -0.17, y: -0.23), 0.86*tuck)
            m.dip += 0.80*smoothstep(count/0.39)*(1-smoothstep((count-0.5)/0.4))
            m.dip += 0.90*smoothstep((count-2.62)/0.28)*(1-smoothstep((count-3.12)/0.70))
        } else if move == .doubleHop {
            // Both ankles rising together is flight. The remaining difference is a knee tuck.
            let common = max(0, min(reference.clearance(side: -1), reference.clearance(side: 1)))
            m.flight = common
            let tuck = max(0, reference.clearance(side: swingLeft ? -1 : 1) - common)
            let freeHeight = sin(.pi*liftPhase) * min(0.58, 0.08 + 0.62*tuck)
            if swingLeft { m.leftFoot.y = freeHeight } else { m.rightFoot.y = freeHeight }
        } else if measuredSwingLeft != nil {
            let side = swingLeft ? -1.0 : 1.0
            let clearance = max(0, reference.clearance(side: side) - reference.clearance(side: -side))
            let freeHeight = 0.24*lift + sin(.pi*liftPhase)*min(0.58, clearance*0.71)
            if swingLeft { m.leftFoot.y = freeHeight } else { m.rightFoot.y = freeHeight }
        }
        m.phraseBeat = beatInPhrase
        m.applyPartyGesture(move)
        if let from = transitionBlendFrom {
            if beatInPhrase < 0.35 {
                let blend = smoothstep(beatInPhrase / 0.35)
                m.leftHand = mix(from.leftHand, m.leftHand, blend)
                m.rightHand = mix(from.rightHand, m.rightHand, blend)
                m.weight = from.weight + (m.weight - from.weight) * blend
                m.lean = from.lean + (m.lean - from.lean) * blend
                m.facing = from.facing + (m.facing - from.facing) * blend
                m.sweep = from.sweep + (m.sweep - from.sweep) * blend
                m.hinge = from.hinge + (m.hinge - from.hinge) * blend
                m.dip = from.dip + (m.dip - from.dip) * blend
            } else {
                transitionBlendFrom = nil
            }
        }
        floorwork.advance(move: move, beat: beatInPhrase, reference: measured, delta: min(0.1, max(0, seconds))/max(0.20, interval), awake: d.awake)
        m.floorwork = floorwork
        body.advance(move: move, beat: Double(step-firstStep) + phase,
                     elapsedBeats: min(0.1, max(0, seconds)) / max(0.20, interval),
                     motion: m, dance: d)
        m.body = body
        previousOutput = m
        return m
    }

    private var swingsLeft: Bool {
        if let measuredSwingLeft { return measuredSwingLeft }
        switch move {
        case .brightSpin:
            let position = (step-firstStep) % 8
            return (position < 4) == (position % 4 < 3)
        case .daBlocBoy: return true
        case .toprock: return [true, true, false, false][(step-firstStep)%4]
        case .grapevine: return (step % 2 == 0) != (step % 8 >= 4)
        case .stepTouch: return step % 4 == 0 || step % 4 == 3
        default: return step.isMultiple(of: 2)
        }
    }

    private mutating func plan(_ d: DanceState) {
        if !initialized || move != d.move {
            firstStep = step
            blendFrom = lastReference
            transitionBlendFrom = initialized ? previousOutput : nil
        }
        move = d.move
        // Read the upcoming beat before committing to a support foot. Once chosen,
        // it stays on the floor through the entire transfer, including tempo changes.
        measuredSwingLeft = nil
        switch move {
        case .daBlocBoy, .toprock, .toeHeel, .runningMan, .moonwalk, .grapevine, .stepTouch, .twerk, .chillSway, .disco, .twist, .shimmy, .brightSpin, .ribSlide, .chestHit, .downLock, .fresno:
            break
        default:
            let phrase = MotionLibrary.phrases[move]!
            let clearance = [0.25, 0.50, 0.75].reduce(0.0) { sum, offset in
                let pose = phrase.pose(at: Double(step-firstStep) + offset)
                return sum + pose.clearance(side: -1) - pose.clearance(side: 1)
            }
            measuredSwingLeft = abs(clearance) > 0.07 ? clearance > 0 : step.isMultiple(of: 2)
        }
        let style = StepStyle(move)
        let side = swingsLeft ? -1.0 : 1.0
        let bar = (step / 4) % 4
        let direction = (step / 2).isMultiple(of: 2) ? 1.0 : -1.0
        let energy = 0.48 + 0.52*d.level
        var landing: Double
        var turn = 0.4
        switch style {
        case .cross:
            landing = step % 4 < 2 ? -side * 0.46 : side * 0.11
            height = 0.28
        case .travel:
            landing = direction * 0.29
            height = 0.23
        case .stomp:
            landing = side * (bar.isMultiple(of: 2) ? 0.12 : -0.15)
            height = 0.53
        case .pivot:
            turn = 1
            landing = -side * (step % 4 < 2 ? 0.34 : 0.03)
            height = 0.34
        case .glide:
            landing = direction * 0.39
            height = 0.09
        case .shuffle:
            landing = side * (direction * 0.27)
            height = 0.21
        }
        if move == .vocalSway { turn += 0.27*d.audio.vocal }
        if move == .doubleHop { height *= 1.2 }
        switch move {
        case .daBlocBoy: landing = 0; height = 0
        case .disco: landing = side * 0.14; height = 0.05
        case .toprock: height = 0.19
        case .chillSway: landing = side*0.025; height = 0.015
        case .twerk: landing = -side*0.14; height = 0.0
        case .houseJack: landing = side*0.09; height = 0.06
        case .dougie:
            landing = step % 2 == 0 ? direction*0.18 : direction*0.34
            height = 0.12
        case .stepTouch: height = 0.075
        case .grapevine:
            height = 0.16
        case .fresno: landing = side*0.07; height = 0.035
        case .runningMan: height = 0.60
        case .cabbagePatch: landing = side*0.04; height = 0.055
        default: break
        }
        height *= energy + 0.22*d.audio.kick
        goal = start
        var foot = CGPoint(x: landing*energy, y: 0)
        // Convert from a shared stage lane to offsets from the two natural foot positions.
        let lane = side * 0.31
        if move == .runningMan {
            let stride = 0.38 + 0.12*energy
            foot.x = stride - lane
            let back = CGPoint(x: -stride + lane, y: 0)
            if swingsLeft { goal.rightFoot = back } else { goal.leftFoot = back }
        } else if move == .moonwalk {
            let travel = step % 8 < 4 ? -1.0 : 1.0
            let anchor = swingsLeft ? start.rightFoot.x : start.leftFoot.x
            foot.x = min(0.65, max(-0.65, anchor - 2*lane + travel*0.22))
            height = 0
        } else if move == .grapevine {
            let laneX = [0.14, 0.32, 0.49, 0.29][step % 4]
            foot.x = (step % 8 < 4 ? -laneX : laneX) - lane
        } else if move == .toprock {
            foot.x = (step-firstStep).isMultiple(of: 2) ? -side*0.99 : side*0.08
        } else if move == .stepTouch {
            foot.x = [-0.42, -0.23, 0.42, 0.23][step % 4] - lane
        }
        if move == .twerk {
            let previous = side < 0 ? start.leftFoot : start.rightFoot
            height = min(0.08, abs(previous.x-foot.x))
        }
        switch move {
        case .daBlocBoy, .disco, .toprock, .toeHeel, .runningMan, .moonwalk, .grapevine, .twerk, .stepTouch, .chillSway:
            break  // These phrases have specific contacts or sliding paths.
        default:
            let touchdown = MotionLibrary.phrases[move]!.pose(at: Double(step-firstStep+1))
            foot.x = 0.65*foot.x + 0.35*(touchdown.stride(side: side) - side*0.15)
        }
        if move.holdsStance {
            // Pivot in place. Return each shoe to its lane when entering from a traveling move.
            foot.x = 0
            height = 0
        }
        let touchdownYaw: Double
        switch move {
        case .toprock: touchdownYaw = 0.65
        case .daBlocBoy: touchdownYaw = 0.85
        case .brightSpin: touchdownYaw = BodyMovement.spinYaw(at: Double(step-firstStep+1))
        case .twerk: touchdownYaw = 2.18   // Open a wide 3/4 rear stance and keep it through the pulses.
        default: touchdownYaw = 0
        }
        let pawYaw: Double
        switch move {
        case .brightSpin, .twerk, .twist, .shimmy, .ribSlide, .chestHit, .downLock: pawYaw = touchdownYaw
        default: pawYaw = body.hips.yaw
        }
        let pawAxes = CGPoint(x: sin(pawYaw), y: cos(pawYaw))
        if side < 0 {
            goal.leftFoot = foot
            goal.leftStanceWidth = cos(touchdownYaw)
            goal.leftPawAxes = pawAxes
        } else {
            goal.rightFoot = foot
            goal.rightStanceWidth = cos(touchdownYaw)
            goal.rightPawAxes = pawAxes
        }
        goal.weight = -side * (0.53 + 0.25*d.audio.bass)
        goal.facing = direction * turn
        goal.lean = direction * (0.38 + 0.52*d.audio.vocal)

        goal.hinge = move == .twerk ? 1 : 0
        goal.dip = move == .twerk ? 1.45 : 0
        if move == .ribSlide || move == .chestHit || move == .downLock {
            goal.weight = 0
            goal.lean = 0
        } else if move == .fresno {
            goal.weight = ((step-firstStep)/2).isMultiple(of: 2) ? -0.82 : 0.82
        } else if move == .disco {
            let discoCount = step - firstStep
            let pointingArm = (discoCount / 4).isMultiple(of: 2) ? 1.0 : -1.0
            let high = discoCount.isMultiple(of: 2)
            goal.facing = -pointingArm * 0.55
            goal.weight = high ? -pointingArm * 0.55 : pointingArm * 0.45
            goal.lean = high ? -pointingArm * 0.36 : pointingArm * 0.30
            goal.dip = high ? 0.0 : 0.65
        }
        if move == .runningMan {
            goal.facing = 1
            goal.weight = 0
            goal.lean = 0.65
        } else if move == .moonwalk {
            goal.facing = step % 8 < 4 ? 0.92 : -0.92
            goal.weight = 0
            goal.lean = -goal.facing*0.35
        } else if move == .twerk {
            goal.lean = 0.26
            goal.facing = 0.78
            goal.weight = side*0.10
        } else if move == .chillSway {
            goal.facing = 0.12*direction
            goal.lean = -side*0.22
            goal.weight = side*0.35
        }

        // Set wrists relative to their own shoulders. Most steps keep both hands below
        // the ribs, leaving the feet and torso to carry the phrase.
        for arm in [-1.0, 1.0] {
            let leading = arm == side
            var hand = CGPoint(x: arm*(leading ? 0.22 : 0.12), y: leading ? -0.71 : -0.84)
            switch move {
            case .chillSway, .float, .vocalSway:
                hand = CGPoint(x: arm*0.12 + side*0.07, y: -0.91)
            case .dougie:
                if leading && step % 4 == 2 { hand = CGPoint(x: -arm*0.16, y: 0.38) }
                else { hand = CGPoint(x: arm*0.18-side*0.18, y: leading ? -0.45 : -0.78) }
            case .twerk: hand = CGPoint(x: arm*0.24, y: -0.84)
            case .cabbagePatch: hand = CGPoint(x: -arm*0.17, y: -0.52)
            case .runningMan: hand = CGPoint(x: leading ? -0.42 : 0.46, y: leading ? -0.68 : -0.29)
            case .grapevine: hand = CGPoint(x: arm*(leading ? 0.36 : 0.20) + side*0.12, y: leading ? -0.58 : -0.74)
            case .stomp: hand = CGPoint(x: arm*(leading ? 0.56 : 0.44), y: leading ? -0.34 : -0.52)
            case .downLock:
                let pointSide = ((step - firstStep) / 2).isMultiple(of: 2) ? 1.0 : -1.0
                hand = arm == pointSide ? CGPoint(x: arm * 0.58, y: 0.26) : CGPoint(x: arm * 0.26, y: -0.46)
            case .doubleHop: hand = CGPoint(x: arm*0.23, y: leading ? -0.32 : -0.79)
            case .robot:
                let poseIdx = (step - firstStep) % 4
                let rx = [0.62, 0.34, 0.68, 0.42][poseIdx]
                let ry = [0.18, -0.56, -0.14, 0.32][poseIdx]
                hand = CGPoint(x: arm * (leading ? rx : 0.48), y: leading ? ry : -0.42)
            case .freeze: hand = CGPoint(x: arm*0.50, y: leading ? -0.18 : -0.62)
            case .disco:
                let discoCount = step - firstStep
                let pointingArm = (discoCount / 4).isMultiple(of: 2) ? 1.0 : -1.0
                let high = discoCount.isMultiple(of: 2)
                if arm == pointingArm {
                    hand = high ? CGPoint(x: arm * 0.66, y: 0.86) : CGPoint(x: -arm * 0.48, y: -0.66)
                } else {
                    hand = CGPoint(x: arm * 0.24, y: -0.74)
                }
            case .finale: hand = CGPoint(x: arm*(leading ? 0.62 : 0.25), y: leading ? 0.52 : -0.72)
            case .snareSnap: hand = CGPoint(x: arm*(leading ? 0.62 : 0.16), y: leading ? -0.22 : -0.70)
            default: break
            }
            if arm < 0 { goal.leftHand = hand } else { goal.rightHand = hand }
        }
    }
}
