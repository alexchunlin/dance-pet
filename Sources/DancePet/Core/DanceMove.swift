#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

enum DanceMove: String, CaseIterable {
    case kickBounce, snareSnap, hatShuffle, bassRoll, vocalSway, trebleTwinkle, onsetPop, brightSpin
    case doubleHop, moonwalk, bodyWave, robot, twist, stomp, float, shimmy, slide, freeze, disco, finale

    case chillSway, stepTouch, dougie, twerk, grapevine, runningMan, houseJack, cabbagePatch

    case chestHit, ribSlide, fresno, boogalooRoll, downLock

    case daBlocBoy, sprinkler, toprock, kickout, overheadClap, lighterSway, worm, toeHeel

    static let partyTour: [DanceMove] = [.daBlocBoy, .sprinkler, .toprock, .kickout, .overheadClap, .lighterSway, .worm, .toeHeel]

    var holdsStance: Bool {
        switch self {
        case .twist, .shimmy, .ribSlide, .chestHit, .downLock, .sprinkler, .overheadClap, .lighterSway, .toeHeel, .worm, .kickout: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .daBlocBoy: "Da Bloc Boy (Shoot)"
        case .sprinkler: "The Sprinkler"
        case .toprock: "Toprock Cross Step"
        case .kickout: "CC Kick-Out"
        case .overheadClap: "Overhead Clap"
        case .lighterSway: "Lighter Sway"
        case .worm: "The Worm"
        case .toeHeel: "Toe-Heel"
        case .chestHit: "Chest Hit"
        case .ribSlide: "Rib Slide"
        case .fresno: "Fresno"
        case .boogalooRoll: "Boogaloo Roll Walk"
        case .downLock: "Down Lock"
        case .chillSway: "Chill Sway"
        case .stepTouch: "Step Touch"
        case .dougie: "Dougie"
        case .twerk: "Squat Twerk"
        case .grapevine: "Grapevine"
        case .runningMan: "Running Man"
        case .houseJack: "House Jack"
        case .cabbagePatch: "Cabbage Patch"
        case .kickBounce: "Kick Bounce"
        case .snareSnap: "Snare Snap"
        case .hatShuffle: "Hi-Hat Shuffle"
        case .bassRoll: "Bass Roll"
        case .vocalSway: "Vocal Sway"
        case .trebleTwinkle: "Treble Twinkle"
        case .onsetPop: "Onset Pop"
        case .brightSpin: "Bright Spin"
        case .doubleHop: "Double Hop"
        case .moonwalk: "Moonwalk"
        case .bodyWave: "Body Wave"
        case .robot: "Robot"
        case .twist: "Twist"
        case .stomp: "Stomp"
        case .float: "Float"
        case .shimmy: "Shimmy"
        case .slide: "Slide"
        case .freeze: "Freeze Frame"
        case .disco: "Disco"
        case .finale: "Confetti Finale"
        }
    }

    var detail: String {
        switch self {
        case .daBlocBoy: "Hop on the supporting foot. Cock the near heel and fist back, then shoot both forward on the landing."
        case .sprinkler: "Keep one hand by the ear while the pointing arm ticks across the room and rewinds."
        case .toprock: "Step across, open the arms, recover, then cross on the other side."
        case .kickout: "Drop to one hand, thread a leg across the body, then switch support."
        case .overheadClap: "Open wide, bring both palms together above the crown, and release on the backbeat."
        case .lighterSway: "Draw a lighter, flick it alight, and carry the flame through a slow four-count sway."
        case .worm: "Send a traveling wave from the chest through the hips into a two-foot flick."
        case .toeHeel: "Rock onto one toe and the opposite heel, swivel the shoes, then reverse."
        case .chestHit: "Expand the chest on the hit, stop, then release over soft knees."
        case .ribSlide: "Slide the ribs sideways over a quiet pelvis."
        case .fresno: "Shift onto one leg, hit on that side, then hold the second count."
        case .boogalooRoll: "Lead a traveling circle with the knee and hip, then let it pass through the ribs."
        case .downLock: "Fold into the lock with elbows out, suspend, then rebound through the knees."
        case .chillSway: "Slow weight transfers with loose hands at the hips."
        case .stepTouch: "Step to one side and collect the trailing foot."
        case .dougie: "A bouncing two-step with a shoulder roll and an occasional temple brush."
        case .twerk: "Settle into a wide stance, hinge forward, and pulse the hips twice."
        case .grapevine: "Travel sideways through an open, cross, open, tap sequence."
        case .runningMan: "Lift the trailing knee as the grounded shoe slides back, then land forward and switch."
        case .houseJack: "Ripple from the knees through the chest on the pulse."
        case .cabbagePatch: "Circle both hands together over a side-to-side rock."
        case .kickBounce: "Kicks send the pet springing upward."
        case .snareSnap: "Snare hits snap the pet sideways."
        case .hatShuffle: "Hi-hats drive quick side-to-side steps."
        case .bassRoll: "Bass rolls through a smooth circular sway."
        case .vocalSway: "Vocal-range energy leads a gentle two-beat lean."
        case .trebleTwinkle: "Treble sends sparkles around the pet."
        case .onsetPop: "Sudden attacks make the pet stretch and pop."
        case .brightSpin: "Wind up, gather one knee, spot the turn, and open into the landing."
        case .doubleHop: "Spring off both feet and tuck a knee through the rebound."
        case .moonwalk: "The pet glides backward in a low crouch."
        case .bodyWave: "A bass and vocal groove ripples through the body."
        case .robot: "The pet locks into four stepped poses."
        case .twist: "The pet swivels left and right on alternating beats."
        case .stomp: "Heavy low hits squash the pet and send out a shockwave."
        case .float: "Quiet passages lift the pet in a slow drift."
        case .shimmy: "Alternate the shoulders over planted feet."
        case .slide: "Vocal phrases carry the pet across the stage."
        case .freeze: "The pet hits a pose and holds it through the beat."
        case .disco: "Bright, busy sections bring out a glittering disco ball."
        case .finale: "Strong, loud hits throw confetti."
        }
    }

    func affinity(_ audio: DanceAudio) -> Double {
        switch self {
        case .daBlocBoy: (audio.kick + audio.onset)/2
        case .sprinkler: (audio.snare + audio.hiHat)/2
        case .toprock: (audio.kick + audio.snare)/2
        case .kickout: (audio.bass + audio.onset)/2
        case .overheadClap: audio.snare
        case .lighterSway: (audio.vocal + 1-audio.onset)/2
        case .worm: (audio.kick + audio.level)/2
        case .toeHeel: (audio.hiHat + audio.treble)/2
        case .chestHit: (audio.snare + audio.onset)/2
        case .ribSlide: (audio.vocal + 1-audio.onset)/2
        case .fresno: (audio.kick + audio.snare)/2
        case .boogalooRoll: (audio.bass + audio.level)/2
        case .downLock: (audio.snare + audio.hiHat)/2
        case .chillSway: 1 - audio.onset
        case .stepTouch: 0.5 + audio.level*0.25
        case .dougie: (audio.bass + audio.snare)/2
        case .twerk: (audio.bass + audio.hiHat)/2
        case .grapevine: (audio.treble + audio.vocal)/2
        case .runningMan: (audio.kick + audio.level)/2
        case .houseJack: (audio.kick + audio.onset)/2
        case .cabbagePatch: (audio.bass + audio.treble)/2
        case .kickBounce: audio.kick
        case .snareSnap: audio.snare
        case .hatShuffle: audio.hiHat
        case .bassRoll: audio.bass
        case .vocalSway: audio.vocal
        case .trebleTwinkle: audio.treble
        case .onsetPop: audio.onset
        case .brightSpin: audio.brightness
        case .doubleHop: (audio.kick + audio.hiHat) / 2
        case .moonwalk: (audio.bass + 1 - audio.onset) / 2
        case .bodyWave: (audio.vocal + audio.bass) / 2
        case .robot: (audio.snare + audio.hiHat) / 2
        case .twist: (audio.bass + audio.treble) / 2
        case .stomp: (audio.kick + audio.bass) / 2
        case .float: (audio.vocal + 1 - audio.level) / 2
        case .shimmy: (audio.hiHat + audio.treble) / 2
        case .slide: (audio.vocal + audio.brightness) / 2
        case .freeze: (audio.snare + audio.onset) / 2
        case .disco: (audio.brightness + audio.hiHat + audio.level) / 3
        case .finale: (audio.kick + audio.onset + audio.level) / 3
        }
    }
}

struct DanceAudio {
    var level = 0.0
    var kick = 0.0
    var snare = 0.0
    var hiHat = 0.0
    var bass = 0.0
    var vocal = 0.0
    var treble = 0.0
    var onset = 0.0
    var brightness = 0.0
    var subBass = 0.0
    var midDensity = 0.0
    var roughness = 0.0
    var pulseClarity = 0.0

    private static let fields: [WritableKeyPath<Self, Double>] = [
        \Self.level, \Self.kick, \Self.snare, \Self.hiHat, \Self.bass,
        \Self.vocal, \Self.treble, \Self.onset, \Self.brightness,
        \Self.subBass, \Self.midDensity, \Self.roughness, \Self.pulseClarity
    ]

    mutating func approach(_ target: Self) {
        for field in Self.fields {
            let change = target[keyPath: field] - self[keyPath: field]
            self[keyPath: field] += change * (change > 0 ? 0.35 : 0.08)
        }
    }
}

extension DanceState {
    func drawChoreography(in g: CGContext, articulated: Bool = false, drawPet: (DanceState) -> Void) {
        let strength = (0.28 + 0.72 * move.affinity(audio)) * awake * moveBlend
        guard strength > 0.001 else {
            drawPet(self)
            return
        }

        if articulated {
            g.saveGState()
            g.translateBy(x: 0, y: min(30, (motion?.flight ?? 0) * 54) * awake)
            drawPet(self)
            g.restoreGState()
            drawAccents(in: g, strength: strength)
            return
        }

        let pose = dancePose(strength: strength)
        // Reserve headroom for the tallest pets when the move lifts or turns them.
        let headroom = max(0, pose.y) + abs(sin(pose.angle)) * 75
        let inset = min(1, 238 / (230 * max(1, pose.height) + 1.45 * headroom))
        g.saveGState()
        g.translateBy(x: 100 + pose.x * inset, y: headroom * inset)
        g.rotate(by: pose.angle)
        g.scaleBy(x: pose.width * inset, y: pose.height * inset)
        g.translateBy(x: -100, y: 0)
        var poseState = self
        if move == .freeze {
            poseState.time -= sinceBeat
            poseState.sinceBeat = beatInterval * 0.4
        }
        drawPet(poseState)
        g.restoreGState()
        drawAccents(in: g, strength: strength)
    }

    private func dancePose(strength amount: Double) -> (x: Double, y: Double, angle: Double, width: Double, height: Double) {
        let phase = beatPhase
        let cycle = 2 * Double.pi * phase
        let wave = sin(cycle)
        let arc = sin(.pi * phase)
        let impact = exp(-phase * 7)
        let direction = -side
        // Each pose is relative to the ground-level center of the canvas.
        switch move {
        case .lighterSway, .sprinkler, .overheadClap, .toprock, .daBlocBoy, .toeHeel:
            let m = motion ?? DanceMotion()
            return (12*m.weight*amount, 10*max(m.leftFoot.y,m.rightFoot.y)*amount,
                    -0.15*m.lean*amount, 1, 1-0.055*m.dip*amount)
        case .kickout, .worm:
            let wave = sin((motion?.phraseBeat ?? 0) * .pi)
            return (12*wave*amount, 1, 0.22*wave*amount, 1+0.12*amount, 1-amount*(0.32+0.12*wave))
        case .chestHit, .ribSlide, .fresno, .boogalooRoll, .downLock:
            let body = motion?.body ?? BodyMovement()
            return (24*body.ribSlide, max(0, 22*body.ribLift), body.hipRoll, 1, 1+body.ribLift*0.45)
        case .chillSway: return (6 * side * amount * arc, 0, 0.07 * side * amount * arc, 1, 1)
        case .stepTouch: return (12 * side * amount * arc, 0, 0, 1, 1)
        case .dougie: return (12 * side * amount * arc, 0, 0.17 * side * amount * arc, 1, 1-0.08*amount*impact)
        case .twerk: return (0, 0, 0.08*amount, 1+0.10*amount, 1-amount*(0.22+0.06*cos(2*cycle)))
        case .grapevine: return (19 * side * amount * arc, 0, 0.05*wave*amount, 1, 1)
        case .runningMan: return (9*side*amount*wave, 18*amount*arc, -0.08*side*amount, 1, 1)
        case .houseJack: return (0, 6*amount*arc, 0.10*amount*wave, 1, 1-0.13*amount*impact)
        case .cabbagePatch: return (9*amount*wave, 4*amount*arc, 0.11*amount*wave, 1, 1)
        case .kickBounce: return (0, 38 * amount * arc, 0, 1 + 0.12 * amount * impact, 1 - 0.15 * amount * impact)
        case .snareSnap: return (direction * 18 * amount * impact, 0, direction * 0.26 * amount * impact, 1, 1)
        case .hatShuffle: return (16 * amount * sin(2 * cycle), 9 * amount * abs(sin(2 * cycle)), 0, 1, 1)
        case .bassRoll: return (12 * amount * wave, 6 * amount * (1 - cos(cycle)), 0.15 * amount * wave, 1 + 0.08 * amount * wave, 1 - 0.12 * amount * wave)
        case .vocalSway: return (0, 0, 0.22 * amount * side * arc, 1, 1)
        case .trebleTwinkle: return (0, 7 * amount * arc, 0.04 * amount * wave, 1, 1)
        case .onsetPop: return (0, 15 * amount * impact, 0, 1 - 0.21 * amount * impact, 1 + 0.20 * amount * impact)
        case .brightSpin:
            // Foreshorten and mirror the pet halfway around a full turn.
            let turn = 1 + (cos(cycle) - 1) * min(1, amount * 1.7)
            let width = turn < 0 ? min(-0.06, turn) : max(0.06, turn)
            return (0, 14 * amount * arc, 0.11 * amount * wave, width, 1)
        case .doubleHop: return (0, 32 * amount * abs(wave), 0, 1, 1 - 0.07 * amount * abs(cos(cycle)))
        case .moonwalk: return (side * amount * (38 * phase - 19), 0, -side * 0.08 * amount, 1 + 0.06 * amount, 1 - 0.24 * amount)
        case .bodyWave: return (8 * amount * wave, 4 * amount * arc, 0.10 * amount * wave, 1 - 0.19 * amount * wave, 1 + 0.13 * amount * wave)
        case .robot:
            let step = min(Int(phase * 4), 3)
            let angles = [-0.22, 0, 0.22, 0.04]
            let offsets = [-8.0, 0, 8, 12]
            return (offsets[step] * side * amount, 0, angles[step] * side * amount, 1, 1)
        case .twist: return (0, 0, direction * 0.24 * amount * wave, 1 - 0.24 * amount * abs(wave), 1)
        case .stomp: return (0, amount * min(25, phase * 30), 0, 1 + 0.20 * amount * impact, 1 - 0.24 * amount * impact)
        case .float: return (9 * amount * sin(time * 1.6), amount * (20 + 15 * sin(time * 2)), 0.07 * amount * sin(time * 1.6), 1, 1)
        case .shimmy: return (9 * amount * sin(3 * cycle), 0, 0.11 * amount * sin(3 * cycle), 1, 1)
        case .slide:
            let ease = phase * phase * (3 - 2 * phase)
            return (side * 22 * amount * (2 * ease - 1), 2 * amount, side * 0.12 * amount * arc, 1, 1)
        case .freeze: return (side * 10 * amount, 0, side * 0.17 * amount, 1 + 0.13 * amount, 1 - 0.16 * amount)
        case .disco: return (side * 8 * amount * arc, 8 * amount * arc, -side * 0.17 * amount * arc, 1, 1)
        case .finale: return (0, 28 * amount * arc, 0.12 * side * amount * arc, 1 - 0.1 * amount * arc, 1 + 0.1 * amount * arc)
        }
    }

    private func drawAccents(in g: CGContext, strength: Double) {
        let p = beatPhase
        let pulse = CGFloat(strength * (1 - p))
        switch move {
        case .trebleTwinkle:
            for index in 0..<7 {
                let angle = Double(index) * 2 * .pi / 7 + time * 1.7
                let x = 100 + cos(angle) * (71 + 11 * p)
                let y = 113 + sin(angle) * (77 + 11 * p)
                let radius = 2 + 5 * max(0, sin(angle + time * 10))
                g.setStrokeColor(NSColor(hex: 0xffda76, alpha: strength).cgColor)
                g.setLineWidth(2)
                g.move(to: CGPoint(x: x - radius, y: y))
                g.addLine(to: CGPoint(x: x + radius, y: y))
                g.move(to: CGPoint(x: x, y: y - radius))
                g.addLine(to: CGPoint(x: x, y: y + radius))
                g.strokePath()
            }
        case .stomp:
            Draw.ellipse(g, 100, 12, 80 + 110 * p, 9 + 20 * p, fill: nil,
                         stroke: NSColor(hex: 0xffb052, alpha: pulse), width: 3)
        case .disco:
            // Keep subtle outer-perimeter sparkles clear of the dancer and raised pointing hand.
            let sparkleColors: [UInt32] = [0xff80b4, 0xffda76, 0x8ddefe]
            for index in 0..<6 {
                let side: Double = index < 3 ? -1 : 1
                let slot = Double(index % 3)
                let drift = sin(time * 2.4 + Double(index) * 1.3) * 5
                let x = 100 + side * (78 + 8 * cos(time * 1.9 + slot * 2.1))
                let y = 172 + slot * 26 + drift
                let radius = 1.8 + 2.8 * max(0, sin(time * 7.5 + Double(index) * 1.7))
                g.setStrokeColor(NSColor(hex: sparkleColors[index % sparkleColors.count], alpha: strength * 0.78).cgColor)
                g.setLineWidth(1.6)
                g.move(to: CGPoint(x: x - radius, y: y))
                g.addLine(to: CGPoint(x: x + radius, y: y))
                g.move(to: CGPoint(x: x, y: y - radius))
                g.addLine(to: CGPoint(x: x, y: y + radius))
                g.strokePath()
            }
        case .finale:
            let colors: [UInt32] = [0xff7a9a, 0xffce64, 0x7ee3c2, 0x9ab2ff]
            for index in 0..<16 {
                let direction = Double(index) * .pi / 8
                let radius = 32 + 82 * p
                let point = CGPoint(x: 100 + cos(direction) * radius, y: 140 + sin(direction) * radius - p * p * 41)
                g.saveGState()
                g.translateBy(x: point.x, y: point.y)
                g.rotate(by: direction + p * 6)
                g.setFillColor(NSColor(hex: colors[index % colors.count], alpha: pulse).cgColor)
                g.fill(CGRect(x: -2, y: -5, width: 4, height: 10))
                g.restoreGState()
            }
        default:
            break
        }
    }
}
