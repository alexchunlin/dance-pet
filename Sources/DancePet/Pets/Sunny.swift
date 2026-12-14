#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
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
    // Side-on the same beak, a pixel shorter from back to tip.
    private static let beakSide = [".kkkk.", "kooook", "kppppk", ".kkkk."]
    private static let beakSideOpen = [".kkkk.", "kooook", "kkrrkk", ".kppk.", "..kk.."]
    // Tall, narrow eyes look the same from the front and turned, so the pair always matches.
    private static let eyeOpen = [".k.", "kwk", "kkk", "kkk", ".k."]
    private static let eyeBlink = ["kkk"]
    private static let eyeAsleep = ["k.k", ".k."]
    private static let eyeSquint = ["k..", ".k.", "k.."]   // ">", mirrored for "<"

    /// The head's half-width in cells. A penguin's head is shallower front to back than it is wide,
    /// so it narrows as Sunny turns to profile.
    private func headWidth(_ view: BodyBearing) -> Double { head.rx * (1 - 0.22 * abs(view.lateral)) }
    /// How far the muzzle's centre sits out from the head's centre, as a fraction of its width, and its radius.
    private let muzzle = (reach: 0.6, radius: 3.0)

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

    /// An ellipse turned by `tilt` radians, filled pixel by pixel so it stays crisp at any angle.
    private func ellipse(_ cv: inout PixelCanvas, _ c: (x: Double, y: Double), _ rx: Double, _ ry: Double,
                         tilt: Double, _ color: UInt32) {
        guard rx > 0.3, ry > 0.3 else { return }
        let r = max(rx, ry), ct = cos(tilt), st = sin(tilt)
        for yy in Int((c.y - r).rounded(.down))...Int((c.y + r).rounded(.up)) {
            for xx in Int((c.x - r).rounded(.down))...Int((c.x + r).rounded(.up)) {
                let dx = Double(xx) + 0.5 - c.x, dy = Double(yy) + 0.5 - c.y
                let u = (dx * ct + dy * st) / rx, v = (-dx * st + dy * ct) / ry
                if u * u + v * v <= 1 { cv.set(xx, yy, color) }
            }
        }
    }

    override func paint(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        // Everything is placed in window coordinates and drawn straight onto the pixel grid. Drawing
        // the grid through the stage transform instead would smear it into streaks whenever a move
        // stretches or tips the body.
        g.saveGState()
        defer { g.restoreGState() }
        g.concatenate(pose.stage.inverted())
        // Sunny is rounder than the rig expects, so lying down would sink half of it below the floor.
        let prone = d.motion?.floorwork.worm ?? 0
        let stage = pose.stage.concatenating(CGAffineTransform(translationX: 0, y: 24 * prone))
        func place(_ p: CGPoint) -> (x: Double, y: Double) { cell(p.applying(stage)) }

        var cv = PixelCanvas()
        let ribs = pose.body.ribs, hips = pose.body.hips, view = pose.body.head
        let k = Self.color("k"), y = Self.color("y"), shade = Self.color("d"), cream = Self.color("c"), orange = Self.color("o")

        // Chest and hips are separate shapes that follow the rig, so Sunny can twist, lean and bend.
        let hipCenter = place(CGPoint(x: 100, y: 62).applying(pose.torso))
        var chestCenter = place(CGPoint(x: 100, y: 108).applying(pose.chest))
        // Sunny's body is short, so when the hips push out ahead of the chest, as in Body Wave, a chest and
        // head that only followed the rig would sit far back: the belly would stick out past the bill and
        // the back would hunch. They follow the hips partway instead. Lying down for the Worm, the body is
        // meant to stretch out.
        let sway = (1 - prone) * (hipCenter.x - chestCenter.x)
        chestCenter.x += 0.3 * sway
        // The body's shapes tilt along the line from hips to chest; the head stays upright.
        let tilt = atan2(-(chestCenter.x - hipCenter.x), chestCenter.y - hipCenter.y)
        func along(_ c: (x: Double, y: Double), _ u: Double, _ v: Double) -> (x: Double, y: Double) {
            (c.x + u * cos(tilt) - v * sin(tilt), c.y + u * sin(tilt) + v * cos(tilt))
        }
        // A little bob of the head and flap of the flippers on every beat.
        let impact = exp(-d.sinceBeat * 7) * d.awake * min(1, d.beatStrength)
        var headCenter = place(CGPoint(x: 100, y: 140).applying(pose.chest))
        headCenter.y -= 0.8 * impact
        headCenter.x += 0.65 * sway
        // Penguins are nearly as deep as they are wide, so the body barely narrows when it turns.
        func width(_ bearing: BodyBearing) -> Double { max(0.8, abs(bearing.frontal) + 0.35 * abs(bearing.lateral)) }
        // A middle section between chest and hips keeps the body one smooth shape however it bends.
        let waistCenter = (x: (hipCenter.x + chestCenter.x) / 2, y: (hipCenter.y + chestCenter.y) / 2)
        let waistWidth = (width(hips) + width(ribs)) / 2
        let body = [(hipCenter, pelvis.rx * width(hips), pelvis.ry), (waistCenter, waist.rx * waistWidth, waist.ry),
                    (chestCenter, chest.rx * width(ribs), chest.ry)]
        // In profile a rounded muzzle bulges toward the way Sunny faces, so the face sits on it
        // instead of being pressed against the side of the head.
        let hrx = headWidth(view)
        var headShapes = [(headCenter, hrx, head.ry)]
        let profile = max(0, abs(view.lateral) - 0.3) / 0.7
        if profile > 0, view.frontal > -0.2 {
            headShapes.append(((headCenter.x + view.lateral * hrx * muzzle.reach, headCenter.y - 2.8),
                               muzzle.radius * profile, muzzle.radius * profile))
        }

        let legs = pose.limbs.filter { $0.limb.role == .foot }
        // Feet go behind the body when Sunny faces away, and the far foot goes behind it in side views.
        func footBehind(_ leg: LimbPose) -> Bool {
            hips.frontal < -0.3 || (abs(hips.lateral) > 0.35 && leg.limb.side != hips.nearSide)
        }
        func foot(_ leg: LimbPose) {
            let tip = place(leg.tip)
            // The far foot is a shade darker, like the far flipper.
            let far = abs(hips.lateral) > 0.35 && leg.limb.side != hips.nearSide
            func tone(_ rows: [String]) -> [String] {
                far ? rows.map { String($0.map { $0 == "o" ? "p" : $0 == "p" ? "r" : $0 }) } : rows
            }
            if hips.aspect == 0 || hips.aspect == 4 {
                sprite(&cv, tone(Self.footFront), centerX: tip.x + leg.limb.side * 0.8, top: tip.y + 2)
            } else {
                sprite(&cv, tone(Self.footSide), centerX: tip.x + (hips.lateral > 0 ? 1.5 : -1.5), top: tip.y + 2, mirror: hips.lateral < 0)
            }
        }
        for leg in legs {
            let a = place(leg.start), j = place(leg.joint), t = place(leg.tip)
            stroke(&cv, a, j, 1.7, 1.6, k); stroke(&cv, j, t, 1.6, 1.5, k)
            stroke(&cv, a, j, 0.9, 0.8, orange); stroke(&cv, j, t, 0.8, 0.7, orange)
        }

        let flippers = pose.limbs.filter { $0.limb.role == .hand }
        // Flippers sit in front of the body, except the far one when Sunny is turned sideways.
        let sideways = abs(ribs.lateral) > 0.35
        // In Lighter Sway the flippers hold the lighter up in front of Sunny, so neither goes behind
        // as it sways from side to side.
        let holdsInFront = d.move == .lighterSway
        func behind(_ arm: LimbPose) -> Bool { sideways && !holdsInFront && arm.limb.side != ribs.nearSide }
        func flipper(_ arm: LimbPose, far: Bool) {
            let a = place(arm.start)
            var j = place(arm.joint), t = place(arm.tip)
            j.x += arm.limb.side * 0.6 * impact; t.x += arm.limb.side * 1.6 * impact; t.y += 1.2 * impact
            // Keep outstretched flippers a few pixels inside the window.
            let edge = Double(PixelCanvas.w) - 3
            j.x = min(edge, max(3, j.x)); t.x = min(edge, max(3, t.x))
            let mid = (x: (a.x + j.x) / 2, y: (a.y + j.y) / 2)
            let before = cv.px
            // Broad at the shoulder, tapering to a rounded tip.
            stroke(&cv, a, mid, 3.4, 3.2, k); stroke(&cv, mid, j, 3.2, 2.8, k); stroke(&cv, j, t, 2.8, 1.9, k)
            let fill = far ? shade : y
            stroke(&cv, a, mid, 2.5, 2.3, fill); stroke(&cv, mid, j, 2.3, 1.9, fill); stroke(&cv, j, t, 1.9, 1.0, fill)
            // The flipper is part of Sunny, so where it lies over its feathers its outline is the
            // darker yellow instead of the dark outline, and at the shoulder, where it grows out of the
            // body, there is none. The dark outline stays wherever the flipper is against the background.
            guard !far else { return }
            let ink = k | 0xFF00_0000
            let length = max(0.001, hypot(j.x - a.x, j.y - a.y))
            let along = (x: (j.x - a.x) / length, y: (j.y - a.y) / length)
            let feathers = Set([y, shade, cream].map { $0 | 0xFF00_0000 })
            for i in cv.px.indices where cv.px[i] == ink && feathers.contains(before[i]) {
                let px = Double(i % PixelCanvas.w) + 0.5 - a.x, py = Double(i / PixelCanvas.w) + 0.5 - a.y
                let atShoulder = hypot(px, py) <= 4 && px * along.x + py * along.y < 0.5
                cv.px[i] = (atShoulder ? fill : shade) | 0xFF00_0000
            }
        }
        for leg in legs where footBehind(leg) { foot(leg) }
        for arm in flippers where behind(arm) { flipper(arm, far: true) }

        // The tail points away from where the hips face, sliding smoothly round as Sunny turns.
        let away = -hips.lateral
        func tail() {
            let root = place(CGPoint(x: 100 + 30 * away, y: 36).applying(pose.torso))
            let tip = place(CGPoint(x: 100 + 46 * away, y: 28).applying(pose.torso))
            stroke(&cv, root, tip, 2.0, 1.3, k)
            stroke(&cv, root, tip, 1.1, 0.4, shade)
        }
        if hips.frontal > -0.3 { tail() }

        // One outline goes round head and body together, then each shape is shaded on its lower right.
        for (c, rx, ry) in body { ellipse(&cv, c, rx + 1, ry + 1, tilt: tilt, k) }
        for (c, rx, ry) in headShapes { ellipse(&cv, c, rx + 1, ry + 1, k) }
        for (c, rx, ry) in body { ellipse(&cv, c, rx, ry, tilt: tilt, shade) }
        for (c, rx, ry) in body { ellipse(&cv, (c.x - 0.8, c.y + 0.6), rx - 0.8, ry - 0.6, tilt: tilt, y) }

        // The cream front runs down the chest and belly, shifting toward the side Sunny faces.
        if ribs.frontal > -0.15 {
            ellipse(&cv, along(chestCenter, ribs.lateral * chest.rx * 0.45, -1),
                    chest.rx * 0.5 * max(0.35, ribs.frontal), chest.ry * 0.8, tilt: tilt, cream)
        }
        if ribs.frontal + hips.frontal > -0.3 {
            let turn = (ribs.lateral + hips.lateral) / 2, facing = max(0.35, (ribs.frontal + hips.frontal) / 2)
            ellipse(&cv, along(waistCenter, turn * waist.rx * 0.45, 0), waist.rx * 0.56 * facing, waist.ry * 0.9, tilt: tilt, cream)
        }
        if hips.frontal > -0.15 {
            ellipse(&cv, along(hipCenter, hips.lateral * pelvis.rx * 0.45, 0.5),
                    pelvis.rx * 0.58 * max(0.35, hips.frontal), pelvis.ry * 0.78, tilt: tilt, cream)
        }
        if hips.frontal <= -0.3 { tail() }

        for (c, rx, ry) in headShapes { ellipse(&cv, c, rx, ry, shade) }
        for (c, rx, ry) in headShapes { ellipse(&cv, (c.x - 0.8, c.y + 0.6), rx - 0.8, ry - 0.6, y) }
        propellerCap(&cv, headCenter, view: view, dance: d)
        // The face sits a pixel below the head's centre.
        face(&cv, (headCenter.x, headCenter.y - 1), view: view, profile: profile, dance: d)
        // Flippers on the near side are in front of the body, so they stay in front of the head too,
        // whatever height they reach.
        for arm in flippers where !behind(arm) { flipper(arm, far: false) }

        for leg in legs where !footBehind(leg) { foot(leg) }
        cv.render(in: g)
    }

    /// A cap of red and blue panels with a short brim, topped by a propeller that spins faster when
    /// the music is loud.
    private func propellerCap(_ cv: inout PixelCanvas, _ center: (x: Double, y: Double), view: BodyBearing, dance d: DanceState) {
        let k = Self.color("k"), red: UInt32 = 0xe8424f, blue: UInt32 = 0x3d8fe0, brim: UInt32 = 0x2b6cb8
        // The cap's lowest row sits just above the eyes.
        let low = Int((center.y + 2).rounded(.down)) + 3
        let cx = center.x + view.lateral * 0.6, rx = headWidth(view) - 0.8, ry = 5.6
        let base = low + 1
        cv.ellipse(cx: cx, cy: Double(base), rx: rx + 1, ry: ry + 1, rows: low...(base + 7), k)
        // Panels: alternate red and blue, turning with the head. A point on the cap at angle φ from the
        // front shows at sin(φ + yaw) across it, so each pixel looks up the panel at asin(dx) - yaw.
        for row in (base + 1)...(base + 6) {
            let dy = (Double(row) + 0.5 - Double(base)) / ry
            guard abs(dy) < 1 else { continue }
            let half = rx * (1 - dy * dy).squareRoot()
            for x in Int((cx - half).rounded(.down))...Int((cx + half).rounded(.up)) {
                let dx = (Double(x) + 0.5 - cx) / rx
                guard dx * dx + dy * dy <= 1 else { continue }
                let around = asin(max(-1, min(1, dx))) - view.yaw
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

    private func face(_ cv: inout PixelCanvas, _ center: (x: Double, y: Double), view: BodyBearing, profile: Double,
                      dance d: DanceState) {
        let hrx = headWidth(view)
        // Each eye sits a little around the head. Clamp so an eye never reaches the head's outline.
        let placed: [(side: Double, x: Double, facing: Double)] = [-1.0, 1.0].map { side in
            let angle = view.yaw + side * 0.6
            return (side, center.x + max(-(hrx - 3), min(hrx - 3, sin(angle) * hrx * 0.78)), cos(angle))
        }
        // Both eyes show until Sunny is turned nearly side-on, then only the near one. In side view the
        // near eye moves forward toward the bill, so no eye-sized space is left in front of it.
        let ahead: Double = view.lateral >= 0 ? 1 : -1
        let sideView = abs(view.lateral) >= 0.8
        let muzzleFront = center.x + view.lateral * hrx * muzzle.reach + ahead * muzzle.radius * profile
        // How far the front of the face reaches from the head's centre: the head's side or the muzzle.
        let faceFront = max(hrx, abs(muzzleFront - center.x))
        var near = placed.max { $0.facing < $1.facing }!
        let forward = center.x + ahead * (faceFront - 5)
        let shift = min(1, max(0, (abs(view.lateral) - 0.8) / 0.2))
        near.x += ahead * shift * max(0, ahead * (forward - near.x))
        // Whether a pixel lies inside the head (with its muzzle in profile), not on its outline.
        let headCenter = (x: center.x, y: center.y + 1)
        func onHead(_ x: Int, _ y: Int) -> Bool {
            let px = Double(x) + 0.5, py = Double(y) + 0.5
            var shapes = [(headCenter, hrx, head.ry)]
            if profile > 0, view.frontal > -0.2 {
                shapes.append(((headCenter.x + view.lateral * hrx * muzzle.reach, headCenter.y - 2.8),
                               muzzle.radius * profile, muzzle.radius * profile))
            }
            return shapes.contains { c, rx, ry in
                let dx = (px - c.x) / rx, dy = (py - c.y) / ry
                return dx * dx + dy * dy <= 1
            }
        }
        var eyes = [near]
        // Turned side-on, the far eye sits at the front edge of the face and only the part on the head
        // shows, peeking past it.
        var peeking = false
        if var far = placed.first(where: { $0.side != near.side }) {
            if sideView {
                far.x = center.x + ahead * (faceFront - 0.5)
                peeking = true
                if ahead * (far.x - eyes[0].x) < 5 { eyes[0].x = far.x - ahead * 5 }
            } else {
                // The far eye stays inside the head; if that crowds it against the near eye, the near
                // eye moves back to keep a gap between them.
                let gap = 6.0, limit = center.x + ahead * (faceFront - 1.5)
                far.x = ahead > 0 ? min(limit, max(far.x, near.x + gap)) : max(limit, min(far.x, near.x - gap))
                if ahead * (far.x - near.x) < gap { eyes[0].x = far.x - ahead * gap }
            }
            eyes.append(far)
        }
        let whole = peeking ? [eyes[0]] : eyes
        guard view.frontal > -0.25, let first = whole.min(by: { $0.x < $1.x }), let last = whole.max(by: { $0.x < $1.x }) else { return }
        // The cream mask wraps around the eyes. Turned away from the front it reaches on to the front
        // of the head, clipped to the head's outline, so no yellow shows ahead of the face.
        var left = first.x - 3.2, right = last.x + 3.2
        let toFront = min(1, max(0, (abs(view.lateral) - 0.2) / 0.3))
        if view.lateral > 0 { right += toFront * max(0, center.x + hrx + 5 - right) }
        else { left -= toFront * max(0, left - (center.x - hrx - 5)) }
        let maskCenter = (x: (left + right) / 2, y: center.y - 0.6), mrx = (right - left) / 2, mry = head.ry * 0.78
        let headFill = [Self.color("y") | 0xFF00_0000, Self.color("d") | 0xFF00_0000]
        for yy in Int((maskCenter.y - mry).rounded(.down))...Int((maskCenter.y + mry).rounded(.up)) {
            for xx in Int((maskCenter.x - mrx).rounded(.down))...Int((maskCenter.x + mrx).rounded(.up)) {
                let dx = (Double(xx) + 0.5 - maskCenter.x) / mrx, dy = (Double(yy) + 0.5 - maskCenter.y) / mry
                // Only on the head: a flipper raised beside it keeps its colour.
                guard dx * dx + dy * dy <= 1, xx >= 0, xx < PixelCanvas.w, yy >= 0, yy < PixelCanvas.h,
                      headFill.contains(cv.px[yy * PixelCanvas.w + xx]), onHead(xx, yy) else { continue }
                cv.set(xx, yy, Self.color("c"))
            }
        }

        let glow = d.audio.bass * d.awake
        for (index, (side, x, _)) in eyes.enumerated() {
            let peek = peeking && index == 1
            if view.frontal > 0.3, !peek {
                let cheek = center.x + sin(view.yaw + side * 1.0) * hrx * 0.82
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
            let top = center.y + 2 + Double(rows.count / 2), centerX = x + (rows[0].count % 2 == 0 ? 0.5 : 0)
            if peek {
                let painted = cv
                cv = PixelCanvas()
                sprite(&cv, rows, centerX: centerX, top: top, mirror: mirror)
                let eye = cv
                cv = painted
                for i in eye.px.indices where eye.px[i] != 0 && onHead(i % PixelCanvas.w, i / PixelCanvas.w) {
                    cv.px[i] = eye.px[i]
                }
            } else {
                sprite(&cv, rows, centerX: centerX, top: top, mirror: mirror)
            }
        }

        guard view.frontal > -0.1 else { return }
        let singing = d.awake * d.audio.vocal > 0.5 || d.isBooped
        // One bill, drawn as from the front in every view so it keeps its shape as Sunny turns. It sits
        // just under the eyes and slides smoothly toward the front of the face, sticking out past the
        // head in profile.
        let beakX = center.x + view.lateral * (faceFront - 0.5) + 0.5
        // Its height is counted from the eyes' top row, so the two never shift against each other as
        // the head bobs or turns: its top is always level with the bottom of the eyes.
        let eyeTop = (center.y + 4).rounded(.down)
        // Side-on it is a pixel shorter, its tip staying where it was.
        let beak = sideView ? (singing ? Self.beakSideOpen : Self.beakSide) : (singing ? Self.beakFrontOpen : Self.beakFront)
        sprite(&cv, beak, centerX: beakX + (sideView ? ahead * 0.5 : 0), top: eyeTop - 4)
    }
}

// MARK: - Base class

/// Base for Sunny on the character rig: pixel rendering, music particles and shape helpers.
/// A subclass sets its rig and draws one frame in `paint`; setting `pixelSize` to a whole number
/// of points draws the same art as chunky pixel art, so every skin gets a pixel twin for free.
class ToonPet: RiggedPet {
    class var id: String { fatalError("set id") }
    class var displayName: String { fatalError("set displayName") }
    class var author: String { "ewang360" }
    class var rig: CharacterRig { .biped }
    /// 0 draws smooth vector art. A value such as 4 renders at 1/4 resolution and enlarges without smoothing.
    class var pixelSize: CGFloat { 0 }
    /// Outline and accent colours for particles.
    class var ink: UInt32 { 0x333344 }
    class var heart: UInt32 { 0xff5d8f }

    required init() {}

    private var particles: [Particle] = []
    private var lastSleepy = -10.0
    private lazy var lowRes: CGContext? = {
        let p = Self.pixelSize
        return CGContext(data: nil, width: Int((PetCanvas.size.width / p).rounded(.up)),
                         height: Int((PetCanvas.size.height / p).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }()

    var pixelated: Bool { Self.pixelSize > 0 }
    /// Outline width: one art pixel in pixel mode.
    var line: CGFloat { pixelated ? Self.pixelSize : 3 }

    // MARK: Drawing pipeline

    func draw(in g: CGContext, dance d: DanceState) {
        let pose = Self.rig.pose(for: d)
        guard pixelated, let c = lowRes else { compose(g, pose: pose, dance: d); return }
        let p = Self.pixelSize
        let width = CGFloat(c.width), height = CGFloat(c.height)
        c.clear(CGRect(x: 0, y: 0, width: width, height: height))
        c.saveGState()
        c.scaleBy(x: 1 / p, y: 1 / p)
        c.setShouldAntialias(false)
        compose(c, pose: pose, dance: d)
        c.restoreGState()
        if let image = c.makeImage() {
            g.saveGState()
            g.interpolationQuality = .none
            g.draw(image, in: CGRect(x: 0, y: 0, width: width * p, height: height * p))
            g.restoreGState()
        }
    }

    private func compose(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        g.saveGState()
        g.concatenate(pose.stage)
        draw(in: g, pose: pose, dance: d)
        if let grip = pose.limbs.first(where: { $0.limb.side > 0 && $0.limb.role == .hand }) {
            d.motion?.lighter.draw(in: g, at: grip.tip, time: d.time)
        }
        g.restoreGState()
        if d.isAsleep && d.time - lastSleepy > 1.5 {
            lastSleepy = d.time
            spawn(.sleepy, at: CGPoint(x: 150, y: 170), color: Self.ink, life: 2.2)
        }
        drawParticles(g, time: d.time)
    }

    func draw(in g: CGContext, pose: RigPose, dance: DanceState) {
        paint(g, pose: pose, dance: dance)
    }

    /// Draw the character. Coordinates are canvas points with y up; the stage transform is already applied.
    func paint(_ g: CGContext, pose: RigPose, dance: DanceState) {}

    // MARK: Events

    private static let noteColors: [UInt32] = [0x7c5cff, 0x1fb5a8, 0xffb020]

    func beat(_ d: DanceState) {
        guard d.awake > 0.6, d.beatStrength > 0.6, Double.random(in: 0...1) < 0.45 else { return }
        let side = Bool.random() ? -1.0 : 1.0
        spawn(.note, at: CGPoint(x: 100 + side * Double.random(in: 55...80), y: 130 + Double.random(in: -15...15)),
              color: Self.noteColors.randomElement()!, life: 1.2)
    }

    func booped(_ d: DanceState) {
        for _ in 0..<3 {
            spawn(.heart, at: CGPoint(x: 100 + Double.random(in: -40...40), y: 160 + Double.random(in: -10...10)),
                  color: Self.heart, life: 1.0)
        }
    }

    // MARK: Particles

    private enum Kind { case note, heart, sleepy }

    private struct Particle {
        let kind: Kind
        let position: CGPoint
        let dx, dy: Double
        let color: UInt32
        let born: Double
        let life: Double
    }

    private var clock = 0.0

    private func spawn(_ kind: Kind, at point: CGPoint, color: UInt32, life: Double) {
        particles.append(Particle(kind: kind, position: point, dx: Double.random(in: -14...14),
                                  dy: Double.random(in: 30...48), color: color, born: clock, life: life))
    }

    private static let sprites: [Kind: [String]] = [
        .note: ["..##", "..#.", "..#.", "###.", "###."],
        .heart: [".#.#.", "#####", "#####", ".###.", "..#.."],
        .sleepy: ["####", "..#.", ".#..", "####"],
    ]

    private func drawParticles(_ g: CGContext, time: Double) {
        clock = time
        particles.removeAll { time - $0.born >= $0.life }
        for p in particles {
            let age = time - p.born
            let k = age / p.life
            let alpha = min(1, 4 * k) * pow(1 - k, 0.6)
            let x = p.position.x + p.dx * age
            let y = p.position.y + p.dy * age
            g.saveGState()
            g.setFillColor(NSColor(hex: p.color).cgColor)
            if pixelated, let rows = Self.sprites[p.kind] {
                // Fading pixels flicker away instead of turning translucent.
                if alpha > 0.35 {
                    let s = Self.pixelSize
                    let left = (x / s).rounded() * s, top = (y / s).rounded() * s
                    for (r, row) in rows.enumerated() {
                        for (c, ch) in row.enumerated() where ch == "#" {
                            g.fill(CGRect(x: left + CGFloat(c) * s, y: top - CGFloat(r) * s, width: s, height: s))
                        }
                    }
                }
            } else {
                g.translateBy(x: x, y: y)
                g.rotate(by: 0.3 * sin(age * 5))
                Self.vector(p.kind, in: g, color: NSColor(hex: p.color, alpha: alpha).cgColor)
            }
            g.restoreGState()
        }
    }

    private static func vector(_ kind: Kind, in g: CGContext, color: CGColor) {
        g.setFillColor(color)
        g.setStrokeColor(color)
        switch kind {
        case .note:
            g.fillEllipse(in: CGRect(x: -5.5, y: -4, width: 11, height: 8))
            g.setLineWidth(2.2)
            g.beginPath()
            g.move(to: CGPoint(x: 4.6, y: 0))
            g.addLine(to: CGPoint(x: 4.6, y: 17))
            g.addQuadCurve(to: CGPoint(x: 11, y: 8), control: CGPoint(x: 12, y: 15))
            g.strokePath()
        case .heart:
            g.beginPath()
            g.move(to: CGPoint(x: 0, y: -6))
            g.addCurve(to: CGPoint(x: 0, y: 5), control1: CGPoint(x: -14, y: 4), control2: CGPoint(x: -6, y: 13))
            g.addCurve(to: CGPoint(x: 0, y: -6), control1: CGPoint(x: 6, y: 13), control2: CGPoint(x: 14, y: 4))
            g.fillPath()
        case .sleepy:
            g.setLineWidth(2.4)
            g.setLineCap(.round)
            g.setLineJoin(.round)
            g.beginPath()
            g.addLines(between: [CGPoint(x: -5, y: 5), CGPoint(x: 5, y: 5), CGPoint(x: -5, y: -5), CGPoint(x: 5, y: -5)])
            g.strokePath()
        }
    }

    // MARK: Drawing helpers for skins

    /// Ellipse centred on `c` with radii `rx`, `ry`, filled and optionally outlined.
    func oval(_ g: CGContext, _ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, fill: NSColor, outline: NSColor? = nil) {
        let r = CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)
        g.setFillColor(fill.cgColor)
        g.fillEllipse(in: r)
        if let outline {
            g.setStrokeColor(outline.cgColor)
            g.setLineWidth(line)
            g.strokeEllipse(in: r)
        }
    }

    /// Rounded rectangle, filled and optionally outlined.
    func box(_ g: CGContext, _ r: CGRect, radius: CGFloat, fill: NSColor, outline: NSColor? = nil, width: CGFloat? = nil) {
        let k = min(radius, r.width / 2, r.height / 2) * 0.448   // places Bézier handles for a circular corner
        let rad = min(radius, r.width / 2, r.height / 2)
        g.beginPath()
        g.move(to: CGPoint(x: r.minX + rad, y: r.minY))
        g.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
        g.addCurve(to: CGPoint(x: r.maxX, y: r.minY + rad), control1: CGPoint(x: r.maxX - k, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + k))
        g.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rad))
        g.addCurve(to: CGPoint(x: r.maxX - rad, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.maxY - k), control2: CGPoint(x: r.maxX - k, y: r.maxY))
        g.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        g.addCurve(to: CGPoint(x: r.minX, y: r.maxY - rad), control1: CGPoint(x: r.minX + k, y: r.maxY), control2: CGPoint(x: r.minX, y: r.maxY - k))
        g.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
        g.addCurve(to: CGPoint(x: r.minX + rad, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + k), control2: CGPoint(x: r.minX + k, y: r.minY))
        g.closePath()
        g.setFillColor(fill.cgColor)
        if let outline {
            g.setStrokeColor(outline.cgColor)
            g.setLineWidth(width ?? line)
            g.drawPath(using: .fillStroke)
        } else {
            g.fillPath()
        }
    }

    /// A soft tube from `start` through `joint` to `tip`, with an outline `border` wide on each side.
    func tube(_ g: CGContext, _ start: CGPoint, _ joint: CGPoint, _ tip: CGPoint, width: CGFloat,
              fill: NSColor, outline: NSColor, border: CGFloat? = nil) {
        let control = CGPoint(x: 2 * joint.x - (start.x + tip.x) / 2, y: 2 * joint.y - (start.y + tip.y) / 2)
        let edge = border ?? (pixelated ? Self.pixelSize : 2.5)
        g.setLineCap(.round)
        for (w, color) in [(width + 2 * edge, outline), (width, fill)] {
            g.beginPath()
            g.move(to: start)
            g.addQuadCurve(to: tip, control: control)
            g.setStrokeColor(color.cgColor)
            g.setLineWidth(w)
            g.strokePath()
        }
    }

    func tube(_ g: CGContext, _ limb: LimbPose, width: CGFloat, fill: NSColor, outline: NSColor) {
        tube(g, limb.start, limb.joint, limb.tip, width: width, fill: fill, outline: outline)
    }

    /// Fills whole art pixels around `center`; in smooth mode each cell is `smoothCell` points.
    /// Cells are (column, row) with rows counting up.
    func cells(_ g: CGContext, _ center: CGPoint, _ list: [(Int, Int)], color: NSColor, smoothCell: CGFloat = 2.5) {
        let s = pixelated ? Self.pixelSize : smoothCell
        let x0 = (center.x / s).rounded(.down) * s, y0 = (center.y / s).rounded(.down) * s
        g.setFillColor(color.cgColor)
        for (c, r) in list {
            g.fill(CGRect(x: x0 + CGFloat(c) * s, y: y0 + CGFloat(r) * s, width: s, height: s))
        }
    }

    /// The rest-pose point `p`, carried by the posed chest.
    func onChest(_ pose: RigPose, _ p: CGPoint) -> CGPoint { p.applying(pose.chest) }

    /// The angle the chest leans by, for parts that stay rigid such as heads.
    func chestAngle(_ pose: RigPose) -> CGFloat { atan2(pose.chest.b, pose.chest.a) }

    /// Moves the context to `neck` (a rest-pose point on the chest) and turns it with the chest.
    /// Pixel skins skip a small tilt so their faces stay on the pixel grid.
    func enterHead(_ g: CGContext, _ pose: RigPose, neck: CGPoint, tilt: CGFloat = 0) {
        let n = onChest(pose, neck)
        let angle = chestAngle(pose) + tilt
        g.saveGState()
        if pixelated && abs(angle) < 0.35 {
            let s = Self.pixelSize
            g.translateBy(x: (n.x / s).rounded() * s, y: (n.y / s).rounded() * s)
        } else {
            g.translateBy(x: n.x, y: n.y)
            g.rotate(by: angle)
        }
    }

    /// Draws `shape` centred on the rest-pose point `rest`, moved, turned and narrowed with the chest
    /// but not sheared, so outlines keep an even width.
    func onChest(_ g: CGContext, _ pose: RigPose, _ rest: CGPoint, _ shape: (CGFloat, CGFloat) -> Void) {
        let c = onChest(pose, rest)
        g.saveGState()
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: chestAngle(pose))
        shape(hypot(pose.chest.a, pose.chest.b), hypot(pose.chest.c, pose.chest.d))
        g.restoreGState()
    }

    /// A colour part way from `a` to `b`.
    func mix(_ a: UInt32, _ b: UInt32, _ k: Double, alpha: Double = 1) -> NSColor {
        func channel(_ shift: UInt32) -> Double {
            let x = Double((a >> shift) & 0xff), y = Double((b >> shift) & 0xff)
            return (x + (y - x) * min(1, max(0, k))) / 255
        }
        return NSColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
    }

    /// Arms whose hand is above the shoulder are drawn in front of the head.
    func raised(_ arm: LimbPose) -> Bool { arm.tip.y > arm.start.y + 4 }
}
