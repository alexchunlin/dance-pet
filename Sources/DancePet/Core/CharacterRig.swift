#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
#if os(Windows)
import ucrt
#endif

enum LimbRole { case foot, hand, wing, stem }

/// Coordinates are in PetCanvas points. The socket follows the body. Targets are in stage space.
struct RigLimb {
    let role: LimbRole
    let socket, restTip: CGPoint
    let upper, lower, bend, side: Double
    let restReach: Double
    private let restJointDepth: Double
    let transverse: Double?  // Rest offset across a lengthwise (quadruped) rig.

    init(_ role: LimbRole, _ x: Double, _ y: Double, _ tx: Double, _ ty: Double,
         _ upper: Double, _ lower: Double, bend: Double, side: Double, transverse: Double? = nil, restJointDepth: Double = 0) {
        self.role = role
        socket = CGPoint(x: x, y: y)
        restTip = CGPoint(x: tx, y: ty)
        // Rest lengths are measured on the sprite. A bent elbow can also
        // project toward the viewer. The resulting 3D bone lengths stay fixed.
        restReach = upper + lower
        self.restJointDepth = restJointDepth
        self.upper = hypot(upper, restJointDepth)
        self.lower = hypot(lower, restJointDepth)
        self.bend = bend
        self.side = side
        self.transverse = transverse
    }

    func restFootX(in motion: DanceMotion) -> Double {
        guard let transverse else {
            let width = side < 0 ? motion.leftStanceWidth : motion.rightStanceWidth
            return 100 + (restTip.x-100)*width
        }
        let axes = side < 0 ? motion.leftPawAxes : motion.rightPawAxes
        return 100 + (restTip.x-100)*axes.x + transverse*axes.y
    }

    /// Two-bone inverse kinematics. Clamp targets to the reachable annulus.
    func solve(socket a: CGPoint, target: CGPoint, poleProjection: Double? = nil) -> LimbPose {
        let dx = target.x - a.x, dy = target.y - a.y
        let length = hypot(dx, dy)
        let ux = length > 0 ? dx / length : 0, uy = length > 0 ? dy / length : -1
        let depth = restJointDepth
        let projectedUpper = sqrt(max(0, upper * upper - depth * depth))
        let projectedLower = sqrt(max(0, lower * lower - depth * depth))
        let reach = min(projectedUpper + projectedLower, max(abs(projectedUpper - projectedLower), length))
        let along = reach > 0 ? (upper * upper - lower * lower + reach * reach) / (2 * reach) : 0
        let radius = sqrt(max(0, projectedUpper * projectedUpper - along * along))
        let pole = min(1, max(-1, poleProjection ?? bend))
        let across = radius * pole
        return LimbPose(limb: self, start: a, depth: hypot(depth, radius * sqrt(max(0, 1 - pole*pole))),
                        poleProjection: pole,
                        joint: CGPoint(x: a.x + along * ux - across * uy, y: a.y + along * uy + across * ux),
                        tip: CGPoint(x: a.x + reach * ux, y: a.y + reach * uy))
    }
}

struct LimbPose {
    let limb: RigLimb
    let start: CGPoint
    let depth: Double // joint distance out of the image plane; socket and tip lie in the plane
    let poleProjection: Double
    let joint, tip: CGPoint
}

struct RigPose {
    let torso: CGAffineTransform
    let chest: CGAffineTransform
    let facing: Double
    let body: BodyMovement
    var turnProjection: Double { body.ribs.frontal }
    let limbs: [LimbPose]
    var stage = CGAffineTransform.identity
}

struct CharacterRig {
    let limbs: [RigLimb]
    var strideScale = 1.0

    static let biped = CharacterRig(limbs: [
        RigLimb(.foot, 94, 98, 71, 13, 48, 48, bend: -1, side: -1),
        RigLimb(.foot, 110, 98, 131, 13, 48, 48, bend: 1, side: 1),
        RigLimb(.hand, 84, 150, 70, 104, 32, 31, bend: 1, side: -1),
        RigLimb(.hand, 115, 154, 156, 156, 32, 31, bend: -1, side: 1)
    ])
    static let compact = CharacterRig(limbs: [
        RigLimb(.foot, 78, 44, 71, 10, 21, 20, bend: -1, side: -1),
        RigLimb(.foot, 122, 44, 129, 10, 21, 20, bend: 1, side: 1)
    ])
    static let quadruped = CharacterRig(limbs: [
        RigLimb(.foot, 65, 83, 47, 12, 40, 40, bend: -1, side: 1, transverse: -13),
        RigLimb(.foot, 127, 85, 146, 12, 42, 42, bend: 1, side: -1, transverse: -13),
        RigLimb(.foot, 58, 86, 69, 12, 42, 42, bend: -1, side: -1, transverse: 13),
        RigLimb(.foot, 123, 86, 118, 12, 41, 41, bend: 1, side: 1, transverse: 13)
    ], strideScale: 0.62) // Diagonal pairs travel together on the longer four-legged body.
    static let winged = CharacterRig(limbs: [
        RigLimb(.wing, 89, 127, 26, 150, 39, 38, bend: 1, side: -1),
        RigLimb(.wing, 111, 127, 174, 150, 39, 38, bend: -1, side: 1),
        RigLimb(.foot, 91, 91, 80, 62, 19, 19, bend: -1, side: -1),
        RigLimb(.foot, 107, 91, 116, 62, 19, 19, bend: 1, side: 1)
    ])

    func pose(for dance: DanceState) -> RigPose {
        let motion = dance.motion ?? DanceMotion()
        let awake = dance.awake
        let facing = motion.facing * awake
        let angle = -(motion.lean * 0.16 + motion.weight * 0.09) * awake
        let feet = limbs.filter { $0.role == .foot }
        let legLength = feet.first.map { $0.upper + $0.lower } ?? 64
        let body = motion.body
        let center = (motion.leftFoot.x + motion.rightFoot.x) * 0.5
        let hipY = feet.map(\.socket.y).reduce(0, +) / Double(max(1, feet.count))
        let humanoid = limbs.contains { $0.role == .hand }
        var shift = (center*strideScale + motion.weight*0.18*awake - body.seatDepth*body.hips.lateral) * legLength
        if motion.pivotWeight > 0 {
            let support = feet.filter { $0.side == motion.pivotSide }
            if !support.isEmpty {
                let offset = motion.pivotSide < 0 ? motion.leftFoot.x : motion.rightFoot.x
                let pivot = support.map { $0.restFootX(in: motion)-100 + offset*($0.upper+$0.lower)*strideScale }.reduce(0,+)/Double(support.count)
                shift += (pivot-shift)*motion.pivotWeight
            }
        }
        let hipWidth = humanoid ? 0.58 + 0.42*abs(body.hips.frontal) : 1
        let chestWidth = humanoid ? 0.53 + 0.47*abs(body.ribs.frontal) : 1
        var torso = CGAffineTransform(translationX: 100 + shift, y: hipY)
            .rotated(by: angle + body.hipRoll)
            .scaledBy(x: hipWidth, y: 1)
            .translatedBy(x: -100, y: -hipY)

        func socketPosition(_ limb: RigLimb) -> CGPoint {
            if let transverse = limb.transverse {
                let x = (limb.socket.x-100)*body.hips.lateral + transverse*body.hips.frontal
                return CGPoint(x: 100+x, y: limb.socket.y)
            }
            if !humanoid {
                guard limb.role == .foot else { return limb.socket }
                // Short-legged bodies pivot over the support joint and move the opposite
                // socket across with its paw. Rotating both early can exceed leg reach.
                let width = limb.side < 0 ? motion.leftStanceWidth : motion.rightStanceWidth
                return CGPoint(x: 100+(limb.socket.x-100)*width, y: limb.socket.y)
            }
            let projection = limb.role == .hand ? body.ribs.frontal/chestWidth : body.hips.frontal/hipWidth
            return CGPoint(x: 100 + (limb.socket.x-100)*projection, y: limb.socket.y)
        }

        func footprint(_ limb: RigLimb) -> CGPoint {
            let offset = limb.side < 0 ? motion.leftFoot : motion.rightFoot
            let length = limb.upper + limb.lower
            return CGPoint(x: limb.restFootX(in: motion) + offset.x*length*strideScale,
                           y: limb.restTip.y + offset.y*length*awake)
        }

        // Constrain the requested lateral shift before fitting the height. This also
        // accommodates short-legged skins with widely spaced sockets.
        var minX = -Double.infinity, maxX = Double.infinity
        for leg in feet {
            let distance = footprint(leg).x - socketPosition(leg).applying(torso).x
            let radius = leg.upper + leg.lower
            minX = max(minX, distance - radius)
            maxX = min(maxX, distance + radius)
        }
        if minX <= maxX { torso.tx += min(maxX, max(minX, 0)) }

        // Lower the pelvis into the intersection of the supporting legs' reach disks.
        // This keeps contacts on stage even during a lean or a deeply crossed step.
        var drop = legLength * body.hipLift - legLength * (0.12 * motion.dip * awake + 0.065 * (1-awake))
        for leg in feet {
            let hip = socketPosition(leg).applying(torso)
            let foot = footprint(leg)
            let reach = leg.upper + leg.lower - 0.01
            let dx = hip.x - foot.x
            let verticalReach = sqrt(max(0, reach*reach - dx*dx))
            drop = min(drop, foot.y + verticalReach - hip.y)
        }
        torso.ty += drop
        let waist = CGPoint(x: 100, y: hipY).applying(torso)
        let shoulderRoll = (motion.sweep*0.10 + (motion.reference?.shoulderTilt ?? 0)*0.48 - motion.lean*0.10)*awake
        let chestAxes = CGAffineTransform(translationX: waist.x + body.seatDepth*body.hips.lateral*legLength*0.48,
                                      y: waist.y - body.hipLift*legLength*0.55)
            .rotated(by: angle + shoulderRoll + body.shoulderBank - body.pitch*body.ribs.lateral)
        let chest = CGAffineTransform(a: chestWidth, b: 0, c: body.ribSlide, d: cos(body.pitch)+body.ribLift, tx: 0, ty: 0)
            .concatenating(chestAxes)
            .translatedBy(x: -100, y: -hipY)
        // Intersect the natural high-clap reach of both arms (keeping elbows visibly bent)
        // to obtain one reachable clap point without straight-arm hyperextension.
        let clapCenter = CGPoint(x: 100, y: hipY).applying(chest)
        var clapY = Double.infinity
        if motion.clapReach > 0 {
            for limb in limbs where limb.role == .hand || limb.role == .wing {
                let socket = socketPosition(limb).applying(limb.role == .hand ? chest : torso)
                let dx: Double = socket.x - clapCenter.x
                let naturalReach = limb.restReach * 0.88
                let maxNaturalRise: Double = sqrt(max(0, naturalReach * naturalReach - dx * dx))
                clapY = min(clapY, Double(socket.y) + maxNaturalRise)
            }
        }
        let poses = limbs.map { limb in
            let socket = socketPosition(limb).applying(limb.role == .hand ? chest : torso)
            let length = limb.restReach
            var target: CGPoint
            switch limb.role {
            case .foot:
                target = footprint(limb)
            case .hand:
                let hand = limb.side < 0 ? motion.leftHand : motion.rightHand
                let idle = limb.restTip.applying(torso)
                let accent = 0.83 + 0.16*dance.audio.snare
                let xProjection = dance.move == .brightSpin
                    ? body.ribs.frontal
                    : (1 + motion.hinge * (body.ribs.frontal - 1))
                target = CGPoint(x: idle.x*(1-awake) + (socket.x + hand.x*length*accent*xProjection)*awake,
                                 y: idle.y*(1-awake) + (socket.y + hand.y*length*accent)*awake)
            case .stem:
                target = limb.restTip.applying(torso)
            case .wing:
                let hand = limb.side < 0 ? motion.leftHand : motion.rightHand
                target = CGPoint(x: socket.x + limb.side*length*(0.82 + 0.12*hand.x*awake)*body.ribs.frontal - 0.45*length*body.ribs.lateral,
                                 y: socket.y + length*(0.18 + awake*(hand.y*0.49 + motion.sweep*0.25 + dance.audio.hiHat*0.14)))
            }
            if motion.clapReach > 0 && (limb.role == .hand || limb.role == .wing) {
                let contact = motion.clapContact
                let clap = CGPoint(x: clapCenter.x + limb.side * (1 - contact) * length * 0.68,
                                   y: clapY - (1 - contact) * length * 0.22)
                let blend = motion.clapReach * awake
                target.x += (clap.x - target.x) * blend
                target.y += (clap.y - target.y) * blend
            }
            // Knees point partly toward the camera in a front view and across the
            // stage in profile. Swiveling around the socket-tip axis preserves 3D lengths.
            var pole = limb.bend
            if humanoid && limb.role == .foot {
                let authored = 0.32*limb.bend*body.hips.frontal + 0.67*body.hips.lateral
                let walking = motion.slidingSupport ? 0.93 : 0.60*authored + 0.40*(motion.reference?.knee(side: limb.side) ?? authored)
                let squat = 0.83*limb.side*body.hips.frontal + 0.43*body.hips.lateral
                pole = walking + (squat-walking)*motion.hinge + body.kneeSwivel
            } else if limb.role == .hand {
                // Project a down-and-out elbow preference onto the swivel circle.
                // A small depth component keeps it continuous as the wrist passes the hip.
                let dx = target.x-socket.x, dy = target.y-socket.y
                let reach = max(1, hypot(dx, dy))
                let outward = (-dy*limb.side*body.ribs.frontal*0.62 - dx*0.86) / reach
                let preferred = outward / hypot(outward, 0.70)
                pole = 0.36*preferred + 0.64*(motion.reference?.elbow(side: limb.side) ?? preferred)
                if dance.move == .downLock {
                    let lock = BodyMovement.lockAmount(at: motion.phraseBeat)
                    pole += (limb.side * 0.72 - pole) * lock * 0.85
                }
            }
            if motion.pointing > 0 && limb.role == .hand {
                // The pointing arm foreshortens through camera depth. The other
                // elbow stays flared to hold the temple-hand silhouette.
                let preferred = limb.side < 0 ? 0.94 : 0.03
                pole += (preferred-pole)*motion.pointing
            }
            if motion.clapReach > 0 && (limb.role == .hand || limb.role == .wing) {
                // -limb.side bends both elbows outward when hands meet and downward as they open.
                pole += (-limb.side * 0.68 - pole) * motion.clapReach
            }
            return limb.solve(socket: socket, target: target, poleProjection: pole)
        }
        let standing = RigPose(torso: torso, chest: chest, facing: facing, body: body, limbs: poses)
        return motion.floorwork.perform(standing)
    }
}

/// A skin only needs to draw the solved joints. The normal Pet pipeline supplies choreography.
protocol RiggedPet: Pet {
    static var rig: CharacterRig { get }
    func draw(in g: CGContext, pose: RigPose, dance: DanceState)
}

extension RiggedPet {
    func draw(in g: CGContext, dance: DanceState) {
        let pose = Self.rig.pose(for: dance)
        g.saveGState()
        g.concatenate(pose.stage)
        draw(in: g, pose: pose, dance: dance)
        if let grip = pose.limbs.first(where: { $0.limb.side > 0 && ($0.limb.role == .hand || $0.limb.role == .wing) }) {
            dance.motion?.lighter.draw(in: g, at: grip.tip, time: dance.time)
        }
        g.restoreGState()
    }
}
