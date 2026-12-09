#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A yellow penguin in a propeller cap, drawn as pixel art on a 40 × 50 grid. The propeller spins with the music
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
            RigLimb(.hand, 65, 98, 38, 66, 22, 22, bend: 1, side: -1),
            RigLimb(.hand, 135, 98, 162, 66, 22, 22, bend: -1, side: 1),
        ])
    }

    // k outline, y feathers, d feather shade, c cream, o beak and feet, p lower bill, r inside the bill, w eye shine.
    private static let colors: [Character: UInt32] = [
        "k": 0x4a2a0c, "y": 0xffc629, "d": 0xe8961a, "c": 0xfff3d0,
        "o": 0xff8a24, "p": 0xe0661a, "r": 0x8c2f1c, "w": 0xffffff,
    ]
    private static func color(_ c: Character) -> UInt32 { colors[c]! }

    // Sizes in grid cells (5 points each).
    private let chest = (rx: 6.8, ry: 7.5), waist = (rx: 7.3, ry: 6.0), pelvis = (rx: 7.6, ry: 7.0), head = (rx: 8.8, ry: 6.6)

    // Sprites, rows top to bottom. Side views face right and are mirrored to face left.
    private static let footFront = [".kkkkkkk.", "koooooook", "kpppppppk", ".kkkkkkk."]
    private static let footSide = ["kkkkkkk..", "kooooookk", "kpppppppk", ".kkkkkkk."]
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
        // A little bob of the head and flap of the flippers on every beat.
        let impact = exp(-d.sinceBeat * 7) * d.awake * min(1, d.beatStrength)
        var headCenter = cell(CGPoint(x: 100, y: 140).applying(pose.chest))
        headCenter.y -= 0.8 * impact
        // Penguins are nearly as deep as they are wide, so the body barely narrows when it turns.
        func width(_ bearing: BodyBearing) -> Double { max(0.8, abs(bearing.frontal) + 0.35 * abs(bearing.lateral)) }
        // A middle section between chest and hips keeps the body one smooth shape however it bends.
        let waistCenter = (x: (hipCenter.x + chestCenter.x) / 2, y: (hipCenter.y + chestCenter.y) / 2)
        let waistWidth = (width(hips) + width(ribs)) / 2
        let body = [(hipCenter, pelvis.rx * width(hips), pelvis.ry), (waistCenter, waist.rx * waistWidth, waist.ry),
                    (chestCenter, chest.rx * width(ribs), chest.ry)]
        // In profile a rounded muzzle bulges toward the way Sunny faces, so the face sits on it
        // instead of being pressed against the side of the head.
        var headShapes = [(headCenter, head.rx, head.ry)]
        let profile = max(0, abs(view.lateral) - 0.3) / 0.7
        if profile > 0, view.frontal > -0.2 {
            headShapes.append(((headCenter.x + view.lateral * head.rx * 0.75, headCenter.y - 1.8), 4.6 * profile, 4.2 * profile))
        }
        let parts = body + headShapes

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
            let a = cell(arm.start)
            var j = cell(arm.joint), t = cell(arm.tip)
            j.x += arm.limb.side * 0.6 * impact; t.x += arm.limb.side * 1.6 * impact; t.y += 1.2 * impact
            // Keep outstretched flippers a few pixels inside the window.
            let edge = Double(PixelCanvas.w) - 3
            j.x = min(edge, max(3, j.x)); t.x = min(edge, max(3, t.x))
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
        func fill(_ list: [((x: Double, y: Double), Double, Double)], on canvas: inout PixelCanvas) {
            for (c, rx, ry) in list { ellipse(&canvas, c, rx, ry, shade) }
            for (c, rx, ry) in list { ellipse(&canvas, (c.x - 0.8, c.y + 0.6), rx - 0.8, ry - 0.6, y) }
        }
        fill(body, on: &cv)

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
        fill(headShapes, on: &cv)

        // The head again, with its cap and face, as one piece drawn on top. Only the top of its outline
        // is drawn, so no seam shows where it meets the chest.
        var headCanvas = PixelCanvas()
        let crown = Int(headCenter.y.rounded(.down))
        for (i, (c, rx, ry)) in headShapes.enumerated() {
            let lowest = i == 0 ? crown : Int((c.y - ry - 1).rounded(.down))
            headCanvas.ellipse(cx: c.x, cy: c.y, rx: rx + 1, ry: ry + 1, rows: lowest...Int((c.y + ry + 1).rounded(.up)), k)
        }
        fill(headShapes, on: &headCanvas)
        propellerCap(&headCanvas, headCenter, view: view, dance: d)
        face(&headCanvas, headCenter, view: view, dance: d)

        for leg in legs {
            let tip = cell(leg.tip)
            if hips.aspect == 0 || hips.aspect == 4 {
                sprite(&cv, Self.footFront, centerX: tip.x + leg.limb.side * 0.8, top: tip.y + 2)
            } else {
                sprite(&cv, Self.footSide, centerX: tip.x + (hips.lateral > 0 ? 1.5 : -1.5), top: tip.y + 2, mirror: hips.lateral < 0)
            }
        }
        cv.render(in: g)

        // When the whole body tips over, as in Kickout or the Worm, the head, cap and face stay nearly
        // upright together, so the bill keeps hanging below the eyes and the cap stays on top.
        let tip = atan2(pose.stage.b, pose.stage.a)
        g.saveGState()
        let pivot = CGPoint(x: headCenter.x * 5, y: headCenter.y * 5)
        g.translateBy(x: pivot.x, y: pivot.y)
        g.rotate(by: -0.85 * tip)
        g.translateBy(x: -pivot.x, y: -pivot.y)
        headCanvas.render(in: g)
        g.restoreGState()
    }

    /// A cap of red and blue panels with a short brim, topped by a propeller that spins faster when
    /// the music is loud.
    private func propellerCap(_ cv: inout PixelCanvas, _ center: (x: Double, y: Double), view: BodyBearing, dance d: DanceState) {
        let k = Self.color("k"), red: UInt32 = 0xe8424f, blue: UInt32 = 0x3d8fe0, brim: UInt32 = 0x2b6cb8
        // The cap's lowest row sits just above the eyes.
        let low = Int((center.y + 2).rounded(.down)) + 3
        let cx = center.x + view.lateral * 0.6, rx = head.rx - 0.8, ry = 5.6
        let base = low + 1
        cv.ellipse(cx: cx, cy: Double(base), rx: rx + 1, ry: ry + 1, rows: low...(base + 7), k)
        // Panels: alternate red and blue, sliding round as Sunny turns.
        for row in (base + 1)...(base + 6) {
            let dy = (Double(row) + 0.5 - Double(base)) / ry
            guard abs(dy) < 1 else { continue }
            let half = rx * (1 - dy * dy).squareRoot()
            for x in Int((cx - half).rounded(.down))...Int((cx + half).rounded(.up)) {
                let dx = (Double(x) + 0.5 - cx) / rx
                guard dx * dx + dy * dy <= 1 else { continue }
                let around = asin(max(-1, min(1, dx))) + view.yaw
                let panel = Int(((around / 0.8) + 0.5).rounded(.down))
                cv.set(x, row, panel % 2 == 0 ? red : blue)
            }
        }
        // The brim sticks out toward the way Sunny faces.
        if view.frontal > -0.3 {
            let reach = 1 + 2 * abs(view.lateral)
            let front = cx + view.lateral * (rx + reach - 2)
            let left = max(2, Int((min(front - 2, cx - rx * view.frontal)).rounded(.down)))
            let right = min(PixelCanvas.w - 3, Int((max(front + 2, cx + rx * view.frontal)).rounded(.down)))
            cv.hline(left - 1, right + 1, low, k)
            cv.hline(left, right, low + 1, brim)
            cv.hline(left - 1, right + 1, low + 2, k)
        }
        // Stem and spinning propeller. A blade seen edge-on is short; seen flat it is long.
        let top = base + Int(ry.rounded()) + 1
        let stemX = Int(cx.rounded(.down))
        cv.set(stemX, top, k); cv.set(stemX, top + 1, k)
        let speed = 5 + 14 * d.audio.level * d.awake
        let spin = d.time * speed
        let reach = Int((4.5 * abs(cos(spin))).rounded())
        let (leftColor, rightColor) = cos(spin) > 0 ? (red, blue) : (blue, red)
        if reach > 0 {
            cv.hline(stemX - reach - 1, stemX + reach + 1, top + 2, k)
            cv.hline(stemX - reach, stemX - 1, top + 2, leftColor)
            cv.hline(stemX + 1, stemX + reach, top + 2, rightColor)
        }
        cv.set(stemX, top + 2, k)
        cv.set(stemX, top + 3, k)
    }

    private func face(_ cv: inout PixelCanvas, _ center: (x: Double, y: Double), view: BodyBearing, dance d: DanceState) {
        guard view.frontal > -0.25 else { return }
        let mask = (x: center.x + view.lateral * head.rx * (0.38 + 0.35 * abs(view.lateral)), y: center.y - 0.6)
        ellipse(&cv, mask, head.rx * 0.84 * max(0.45, view.frontal), head.ry * 0.72, Self.color("c"))

        let glow = d.audio.bass * d.awake
        for side in [-1.0, 1.0] {
            // Each eye sits a little around the head, so in profile only the near one shows.
            let angle = view.yaw + side * 0.6
            guard cos(angle) > 0.4 else { continue }
            // Clamp so the eye never reaches the head's outline.
            let x = center.x + max(-(head.rx - 3), min(head.rx - 3, sin(angle) * head.rx * 0.78))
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
            let beakX = center.x + view.lateral * head.rx * 0.85
            sprite(&cv, singing ? Self.beakSideOpen : Self.beakSide, centerX: beakX + (view.lateral > 0 ? 1.5 : -1.5),
                   top: top, mirror: view.lateral < 0)
        }
    }
}
