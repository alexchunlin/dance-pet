#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A yellow penguin in a knit beanie, drawn as pixel art on a 40 × 50 grid. Its pom-pom bounces with the hi-hats
/// and its beak opens to sing along.
final class Sunny: ToonPet {
    override class var id: String { "sunny" }
    override class var displayName: String { "Sunny" }
    override class var pixelSize: CGFloat { 5 }
    override class var ink: UInt32 { 0x4a2a0c }
    override class var heart: UInt32 { 0xff6f61 }
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 91, 46, 87, 10, 19, 19, bend: -1, side: -1),
            RigLimb(.foot, 109, 46, 113, 10, 19, 19, bend: 1, side: 1),
            RigLimb(.hand, 68, 104, 50, 68, 21, 21, bend: 1, side: -1),
            RigLimb(.hand, 132, 104, 150, 68, 21, 21, bend: -1, side: 1),
        ])
    }

    // k outline, y feathers, d feather shade, c cream, o beak and feet, p lower bill, r inside the bill, w eye shine.
    private static let colors: [Character: UInt32] = [
        "k": 0x4a2a0c, "y": 0xffc629, "d": 0xe8961a, "c": 0xfff3d0,
        "o": 0xff8a24, "p": 0xe0661a, "r": 0x8c2f1c, "w": 0xffffff,
    ]
    private static func color(_ c: Character) -> UInt32 { colors[c]! }

    // Sizes in grid cells (5 points each).
    private let chest = (rx: 6.8, ry: 7.5), waist = (rx: 7.3, ry: 6.0), pelvis = (rx: 7.6, ry: 7.0), head = (rx: 8.2, ry: 7.6)

    // Sprites, rows top to bottom. Side views face right and are mirrored to face left.
    private static let footFront = [".kkkkk.", "kooooook", "kkkkkkk"]
    private static let footSide = ["kkkkk...", "kooooook", "kkkkkkkk"]
    // A wide, flat bill: upper half orange, lower half a darker orange.
    private static let beakFront = [".kkkkk.", "koooook", "kpppppk", ".kkkkk."]
    private static let beakFrontOpen = [".kkkkk.", "koooook", "kkrrrkk", ".kpppk.", "..kkk.."]
    private static let beakSide = ["kkkkk.", "oooook", "ppppk.", "kkkk.."]
    private static let beakSideOpen = ["kkkkk.", "oooook", "kkkkk.", "rrk...", "ppk...", "kk...."]
    private static let eyeOpen = [".kk.", "kwkk", "kkkk", "kkwk", ".kk."]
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
            g.translateBy(x: 0, y: 24 * prone)
            g.concatenate(pose.stage)
        }
        var cv = PixelCanvas()
        let ribs = pose.body.ribs, hips = pose.body.hips, view = pose.body.head
        let k = Self.color("k"), y = Self.color("y"), shade = Self.color("d"), cream = Self.color("c"), orange = Self.color("o")

        // Chest and hips are separate shapes that follow the rig, so Sunny can twist, lean and bend.
        let hipCenter = cell(CGPoint(x: 100, y: 62).applying(pose.torso))
        let chestCenter = cell(CGPoint(x: 100, y: 108).applying(pose.chest))
        let headCenter = cell(CGPoint(x: 100, y: 144).applying(pose.chest))
        // Penguins are nearly as deep as they are wide, so the body barely narrows when it turns.
        func width(_ bearing: BodyBearing) -> Double { max(0.8, abs(bearing.frontal) + 0.35 * abs(bearing.lateral)) }
        // A middle section between chest and hips keeps the body one smooth shape however it bends.
        let waistCenter = (x: (hipCenter.x + chestCenter.x) / 2, y: (hipCenter.y + chestCenter.y) / 2)
        let waistWidth = (width(hips) + width(ribs)) / 2
        let parts = [(hipCenter, pelvis.rx * width(hips), pelvis.ry), (waistCenter, waist.rx * waistWidth, waist.ry),
                     (chestCenter, chest.rx * width(ribs), chest.ry), (headCenter, head.rx, head.ry)]

        let legs = pose.limbs.filter { $0.limb.role == .foot }
        for leg in legs {
            stroke(&cv, cell(leg.start), cell(leg.joint), 1.7, 1.6, k); stroke(&cv, cell(leg.joint), cell(leg.tip), 1.6, 1.5, k)
            stroke(&cv, cell(leg.start), cell(leg.joint), 0.9, 0.8, orange); stroke(&cv, cell(leg.joint), cell(leg.tip), 0.8, 0.7, orange)
        }

        let flippers = pose.limbs.filter { $0.limb.role == .hand }
        // Flippers sit in front of the body, except the far one when Sunny is turned sideways.
        let sideways = abs(ribs.lateral) > 0.35
        func behind(_ arm: LimbPose) -> Bool { sideways && arm.limb.side != ribs.nearSide }
        func flipper(_ arm: LimbPose, far: Bool) {
            let a = cell(arm.start), j = cell(arm.joint), t = cell(arm.tip)
            let mid = (x: (a.x + j.x) / 2, y: (a.y + j.y) / 2)
            // Broad at the shoulder, tapering to a rounded tip.
            stroke(&cv, a, mid, 3.4, 3.2, k); stroke(&cv, mid, j, 3.2, 2.8, k); stroke(&cv, j, t, 2.8, 1.9, k)
            let fill = far ? shade : y
            stroke(&cv, a, mid, 2.5, 2.3, fill); stroke(&cv, mid, j, 2.3, 1.9, fill); stroke(&cv, j, t, 1.9, 1.0, fill)
        }
        for arm in flippers where behind(arm) { flipper(arm, far: true) }

        // The tail points away from where the hips face, sliding smoothly round as Sunny turns.
        let away = -hips.lateral
        func tail() {
            let root = cell(CGPoint(x: 100 + 30 * away, y: 36).applying(pose.torso))
            let tip = cell(CGPoint(x: 100 + 46 * away, y: 28).applying(pose.torso))
            stroke(&cv, root, tip, 2.0, 1.3, k)
            stroke(&cv, root, tip, 1.1, 0.4, shade)
        }
        if hips.frontal > -0.3 { tail() }

        // Head and body share one outline, then each is shaded on its lower right.
        // One outline goes round head and body together. The head is filled after the flippers so they
        // pass under the face, and its fill covers the seam with the chest.
        for (c, rx, ry) in parts { ellipse(&cv, c, rx + 1, ry + 1, k) }
        func fill(_ list: ArraySlice<((x: Double, y: Double), Double, Double)>) {
            for (c, rx, ry) in list { ellipse(&cv, c, rx, ry, shade) }
            for (c, rx, ry) in list { ellipse(&cv, (c.x - 0.8, c.y + 0.6), rx - 0.8, ry - 0.6, y) }
        }
        fill(parts.dropLast())

        // The cream front runs down the chest and belly, shifting toward the side Sunny faces.
        if ribs.frontal > -0.15 {
            ellipse(&cv, (chestCenter.x + ribs.lateral * chest.rx * 0.45, chestCenter.y - 1),
                    chest.rx * 0.5 * max(0.35, ribs.frontal), chest.ry * 0.8, cream)
        }
        if ribs.frontal + hips.frontal > -0.3 {
            let turn = (ribs.lateral + hips.lateral) / 2, facing = max(0.35, (ribs.frontal + hips.frontal) / 2)
            ellipse(&cv, (waistCenter.x + turn * waist.rx * 0.45, waistCenter.y), waist.rx * 0.56 * facing, waist.ry * 0.9, cream)
        }
        if hips.frontal > -0.15 {
            ellipse(&cv, (hipCenter.x + hips.lateral * pelvis.rx * 0.45, hipCenter.y + 0.5),
                    pelvis.rx * 0.58 * max(0.35, hips.frontal), pelvis.ry * 0.78, cream)
        }
        if hips.frontal <= -0.3 { tail() }


        for arm in flippers where !behind(arm) { flipper(arm, far: false) }
        fill(parts.suffix(1))
        beanie(&cv, headCenter, view: view, dance: d)
        var faceCanvas = PixelCanvas()
        face(&faceCanvas, headCenter, view: view, dance: d)

        for leg in legs {
            let tip = cell(leg.tip)
            if hips.aspect == 0 || hips.aspect == 4 {
                sprite(&cv, Self.footFront, centerX: tip.x + leg.limb.side * 0.5, top: tip.y + 1)
            } else {
                sprite(&cv, Self.footSide, centerX: tip.x + (hips.lateral > 0 ? 1 : -1), top: tip.y + 1, mirror: hips.lateral < 0)
            }
        }
        cv.render(in: g)

        // When the whole body tips over, as in Kickout or the Worm, the face stays nearly upright
        // so the bill keeps hanging below the eyes instead of slanting into them.
        let tip = atan2(pose.stage.b, pose.stage.a)
        g.saveGState()
        let pivot = CGPoint(x: headCenter.x * 5, y: headCenter.y * 5)
        g.translateBy(x: pivot.x, y: pivot.y)
        g.rotate(by: -0.85 * tip)
        g.translateBy(x: -pivot.x, y: -pivot.y)
        faceCanvas.render(in: g)
        g.restoreGState()
    }

    /// A knit beanie with a turned-up cuff and a pom-pom that bounces with the hi-hats.
    private func beanie(_ cv: inout PixelCanvas, _ center: (x: Double, y: Double), view: BodyBearing, dance d: DanceState) {
        let k = Self.color("k"), knit: UInt32 = 0x3d8fe0, knitShade: UInt32 = 0x2b6cb8, cuff: UInt32 = 0x7cc0f5
        let base = center.y + 5.2, low = Int(base.rounded(.down))
        let dome = (x: center.x + view.lateral * 0.5, y: base)
        let bounce = d.audio.treble * d.awake
        let pom = (x: dome.x - view.lateral * 1.2 + 0.4 * sin(d.time * 3), y: base + 8.6 + 0.8 * bounce)
        ellipse(&cv, pom, 2.6, 2.4, k)
        ellipse(&cv, pom, 1.7, 1.5, 0xffffff)
        cv.ellipse(cx: dome.x, cy: dome.y, rx: head.rx + 1.4, ry: 8.0, rows: low...(low + 10), k)
        cv.ellipse(cx: dome.x, cy: dome.y, rx: head.rx + 0.4, ry: 7.0, rows: (low + 1)...(low + 10), knitShade)
        cv.ellipse(cx: dome.x - 0.7, cy: dome.y, rx: head.rx - 0.3, ry: 6.5, rows: (low + 1)...(low + 10), knit)
        cv.ellipse(cx: dome.x, cy: dome.y, rx: head.rx + 0.4, ry: 7.0, rows: (low + 1)...(low + 2), cuff)
        // A row of ribbing on the cuff.
        let left = Int((dome.x - head.rx).rounded(.down)), right = Int((dome.x + head.rx).rounded(.down))
        for x in stride(from: left + 1, through: right - 1, by: 2) { cv.set(x, low + 2, knitShade) }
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
                cv.hline(Int(cheek.rounded(.down)) - 1, Int(cheek.rounded(.down)) + 1, Int((center.y - 1).rounded(.down)),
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
            sprite(&cv, rows, centerX: x + (rows[0].count % 2 == 0 ? 0.5 : 0), top: center.y + 2 + Double(rows.count / 2), mirror: mirror)
        }

        guard view.frontal > -0.1 else { return }
        let singing = d.awake * d.audio.vocal > 0.5 || d.isBooped
        let top = center.y - 1.5
        if abs(view.lateral) < 0.55 {
            let beakX = center.x + view.lateral * head.rx * 0.6
            sprite(&cv, singing ? Self.beakFrontOpen : Self.beakFront, centerX: beakX + 0.5, top: top)
        } else {
            // The bill's base sits on the face and the rest sticks out past the head.
            let beakX = center.x + view.lateral * head.rx * 0.7
            sprite(&cv, singing ? Self.beakSideOpen : Self.beakSide, centerX: beakX + (view.lateral > 0 ? 1.5 : -1.5),
                   top: top, mirror: view.lateral < 0)
        }
    }
}
