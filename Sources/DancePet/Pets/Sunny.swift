#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A chubby yellow penguin drawn as pixel art on a 40 × 50 grid. Its tuft springs up with the hi-hats
/// and its beak opens to sing along.
final class Sunny: ToonPet {
    override class var id: String { "sunny" }
    override class var displayName: String { "Sunny" }
    override class var pixelSize: CGFloat { 5 }
    override class var ink: UInt32 { 0x4a2a0c }
    override class var heart: UInt32 { 0xff6f61 }
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 92, 36, 88, 10, 14, 14, bend: -1, side: -1),
            RigLimb(.foot, 108, 36, 112, 10, 14, 14, bend: 1, side: 1),
            RigLimb(.hand, 66, 100, 54, 66, 19, 19, bend: 1, side: -1),
            RigLimb(.hand, 134, 100, 146, 66, 19, 19, bend: -1, side: 1),
        ])
    }

    // k outline, y feathers, d feather shade, c cream, o beak and feet, r inside the beak, w eye shine.
    private static let colors: [Character: UInt32] = [
        "k": 0x4a2a0c, "y": 0xffc629, "d": 0xe8961a, "c": 0xfff3d0,
        "o": 0xff8a24, "r": 0x8c2f1c, "w": 0xffffff,
    ]
    private static func color(_ c: Character) -> UInt32 { colors[c]! }

    // Sizes in grid cells (5 points each).
    private let body = (rx: 9.5, ry: 10.0), head = (rx: 8.0, ry: 7.0)

    // Sprites, rows top to bottom. Side views face right and are mirrored to face left.
    private static let footFront = [".kkkkk.", "kooooook", "kkkkkkk"]
    private static let footSide = ["kkkkk...", "kooooook", "kkkkkkkk"]
    private static let beakFront = [".kkk.", "koook", ".kok.", "..k.."]
    private static let beakFrontOpen = [".kkk.", "koook", "krrrk", "koook", ".kkk."]
    private static let beakSide = ["kkk..", "ooook", "kkkk."]
    private static let beakSideOpen = ["kkk..", "ooook", "rrkk.", "oook.", "kkk.."]
    private static let eyeOpen = [".kk.", "kwkk", "kkkk", ".kk."]
    private static let eyeBlink = ["kkkk"]
    private static let eyeAsleep = ["k..k", ".kk."]
    private static let eyeSquint = ["k..", ".k.", "k.."]   // ">", mirrored for "<"

    private func cell(_ p: CGPoint) -> (x: Double, y: Double) { (Double(p.x) / 5, Double(p.y) / 5) }

    private func ellipse(_ cv: inout PixelCanvas, _ c: (x: Double, y: Double), _ rx: Double, _ ry: Double, _ color: UInt32) {
        guard rx > 0.3, ry > 0.3 else { return }
        cv.ellipse(cx: c.x, cy: c.y, rx: rx, ry: ry, rows: Int((c.y - ry).rounded(.down))...Int((c.y + ry).rounded(.up)), color)
    }

    /// A line of discs whose radius goes from `r0` to `r1`, in grid cells.
    private func stroke(_ cv: inout PixelCanvas, _ a: (x: Double, y: Double), _ b: (x: Double, y: Double),
                        _ r0: Double, _ r1: Double, _ color: UInt32) {
        let steps = max(1, Int((hypot(b.x - a.x, b.y - a.y) * 2).rounded(.up)))
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, r = r0 + (r1 - r0) * t
            cv.set(Int(x.rounded(.down)), Int(y.rounded(.down)), color)
            for yy in Int((y - r).rounded(.down))...Int((y + r).rounded(.up)) {
                for xx in Int((x - r).rounded(.down))...Int((x + r).rounded(.up)) {
                    let dx = Double(xx) + 0.5 - x, dy = Double(yy) + 0.5 - y
                    if dx * dx + dy * dy <= r * r { cv.set(xx, yy, color) }
                }
            }
        }
    }

    private func sprite(_ cv: inout PixelCanvas, _ rows: [String], centerX: Double, top: Double, mirror: Bool = false) {
        let half = (rows.map(\.count).max() ?? 0) / 2
        let x = Int(centerX.rounded(.down))
        cv.sprite(rows, x: mirror ? x + half : x - half, top: Int(top.rounded(.down)), mirror: mirror, palette: Self.colors)
    }

    override func paint(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        // Sunny is rounder than the rig expects, so lying down would sink half of it below the floor.
        let prone = d.motion?.floorwork.worm ?? 0
        if prone > 0 {
            g.concatenate(pose.stage.inverted())
            g.translateBy(x: 0, y: 34 * prone)
            g.concatenate(pose.stage)
        }
        var cv = PixelCanvas()
        let ribs = pose.body.ribs, hips = pose.body.hips, view = pose.body.head
        let k = Self.color("k"), y = Self.color("y"), shade = Self.color("d"), cream = Self.color("c"), orange = Self.color("o")

        let bodyCenter = cell(CGPoint(x: 100, y: 64).applying(pose.torso))
        let headCenter = cell(CGPoint(x: 100, y: 134).applying(pose.chest))
        // Penguins are nearly as deep as they are wide, so the body barely narrows when it turns.
        let width = max(0.82, abs(ribs.frontal) + 0.35 * abs(ribs.lateral))

        // Legs are short and mostly hidden by the belly.
        let legs = pose.limbs.filter { $0.limb.role == .foot }
        for leg in legs {
            stroke(&cv, cell(leg.start), cell(leg.tip), 1.4, 1.4, k)
            stroke(&cv, cell(leg.start), cell(leg.tip), 0.6, 0.6, orange)
        }

        let flippers = pose.limbs.filter { $0.limb.role == .hand }
        // Flippers rest against the sides, behind the body, and come forward for claps and points.
        let inFront = (d.motion?.clapReach ?? 0) > 0.1 || [.sprinkler, .daBlocBoy, .lighterSway].contains(d.move)
        func flipper(_ arm: LimbPose, far: Bool) {
            let a = cell(arm.start), j = cell(arm.joint), t = cell(arm.tip)
            let mid = (x: (a.x + j.x) / 2, y: (a.y + j.y) / 2)
            stroke(&cv, a, mid, 2.4, 2.2, k); stroke(&cv, mid, j, 2.2, 2.0, k); stroke(&cv, j, t, 2.0, 1.5, k)
            let fill = far ? shade : y
            stroke(&cv, a, mid, 1.5, 1.3, fill); stroke(&cv, mid, j, 1.3, 1.1, fill); stroke(&cv, j, t, 1.1, 0.6, fill)
        }
        for arm in flippers where !inFront || arm.limb.side != ribs.nearSide {
            flipper(arm, far: abs(ribs.lateral) > 0.35 && arm.limb.side != ribs.nearSide)
        }

        // The tail pokes out behind when Sunny turns away.
        let away = hips.lateral > 0.25 ? -1.0 : (hips.lateral < -0.25 ? 1.0 : 0.0)
        func tail() {
            let root = cell(CGPoint(x: 100 + 34 * away, y: 30).applying(pose.torso))
            let tip = cell(CGPoint(x: 100 + 50 * away, y: 22).applying(pose.torso))
            stroke(&cv, root, tip, 2.0, 1.3, k)
            stroke(&cv, root, tip, 1.1, 0.4, shade)
        }
        if hips.frontal > -0.3 { tail() }

        // Tuft: three feathers behind the top of the head.
        let bounce = d.audio.treble * d.awake - 0.5 * (1 - d.awake)
        let crown = (x: headCenter.x + view.lateral * 1.5, y: headCenter.y + head.ry - 1.5)
        for (i, lean) in [-1.0, 0.0, 1.0].enumerated() {
            let sway = 0.6 * sin(d.time * 4 + Double(i) * 2)
            let height = (i == 1 ? 4.0 : 3.0) + 1.5 * bounce
            let base = (x: crown.x + lean * 0.6, y: crown.y)
            let tip = (x: crown.x + lean * (1.6 - 0.5 * bounce) + sway, y: crown.y + height)
            stroke(&cv, base, tip, 1.5, 1.4, k)
            stroke(&cv, base, tip, 0.5, 0.5, y)
        }

        // Head and body share one outline, then each is shaded on its lower right.
        ellipse(&cv, bodyCenter, body.rx * width + 1, body.ry + 1, k)
        ellipse(&cv, headCenter, head.rx + 1, head.ry + 1, k)
        ellipse(&cv, bodyCenter, body.rx * width, body.ry, shade)
        ellipse(&cv, headCenter, head.rx, head.ry, shade)
        ellipse(&cv, (bodyCenter.x - 0.9, bodyCenter.y + 0.7), body.rx * width - 0.9, body.ry - 0.7, y)
        ellipse(&cv, (headCenter.x - 0.8, headCenter.y + 0.6), head.rx - 0.8, head.ry - 0.6, y)

        if ribs.frontal > -0.15 {
            let belly = (x: bodyCenter.x + ribs.lateral * body.rx * 0.42, y: bodyCenter.y - 1.2)
            ellipse(&cv, belly, body.rx * 0.7 * max(0.35, ribs.frontal), body.ry * 0.78, cream)
        }
        if hips.frontal <= -0.3 { tail() }

        face(&cv, headCenter, view: view, dance: d)

        for arm in flippers where inFront && arm.limb.side == ribs.nearSide { flipper(arm, far: false) }

        for leg in legs {
            let tip = cell(leg.tip)
            if hips.aspect == 0 || hips.aspect == 4 {
                sprite(&cv, Self.footFront, centerX: tip.x + leg.limb.side * 0.5, top: tip.y + 1)
            } else {
                sprite(&cv, Self.footSide, centerX: tip.x + (hips.lateral > 0 ? 1 : -1), top: tip.y + 1, mirror: hips.lateral < 0)
            }
        }
        cv.render(in: g)
    }

    private func face(_ cv: inout PixelCanvas, _ center: (x: Double, y: Double), view: BodyBearing, dance d: DanceState) {
        guard view.frontal > -0.25 else { return }
        let mask = (x: center.x + view.lateral * head.rx * 0.38, y: center.y - 0.6)
        ellipse(&cv, mask, head.rx * 0.84 * max(0.45, view.frontal), head.ry * 0.72, Self.color("c"))

        let glow = d.audio.bass * d.awake
        for side in [-1.0, 1.0] {
            // Each eye sits a little around the head, so in profile only the near one shows.
            let angle = view.yaw + side * 0.6
            guard cos(angle) > 0.15 else { continue }
            let x = center.x + sin(angle) * head.rx * 0.78
            if view.frontal > 0.3 {
                let cheek = center.x + sin(view.yaw + side * 1.0) * head.rx * 0.82
                cv.hline(Int(cheek.rounded(.down)) - 1, Int(cheek.rounded(.down)), Int((center.y - 2.5).rounded(.down)),
                         glow > 0.5 ? 0xff7f6e : 0xffa391)
            }
            let rows: [String]
            var mirror = false
            if d.isBooped {
                rows = Self.eyeSquint; mirror = side > 0
            } else if d.isAsleep {
                rows = Self.eyeAsleep
            } else if d.time.truncatingRemainder(dividingBy: 3.9) < 0.12 {
                rows = Self.eyeBlink
            } else {
                rows = Self.eyeOpen
            }
            sprite(&cv, rows, centerX: x + (rows[0].count % 2 == 0 ? 0.5 : 0), top: center.y + 2, mirror: mirror)
        }

        guard view.frontal > -0.1 else { return }
        let singing = d.awake * d.audio.vocal > 0.5 || d.isBooped
        let beakX = center.x + view.lateral * head.rx * 0.85
        let top = center.y - 1.5
        if abs(view.lateral) < 0.55 {
            sprite(&cv, singing ? Self.beakFrontOpen : Self.beakFront, centerX: beakX + 0.5, top: top)
        } else {
            sprite(&cv, singing ? Self.beakSideOpen : Self.beakSide, centerX: beakX + (view.lateral > 0 ? 1.5 : -0.5),
                   top: top, mirror: view.lateral < 0)
        }
    }
}
