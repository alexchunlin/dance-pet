#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A golden axolotl. Gills flare with the hi-hats, cheeks glow with the bass and the mouth sings along.
class Pip: ToonPet {
    override class var id: String { "pip" }
    override class var displayName: String { "Pip" }
    override class var ink: UInt32 { 0x7a4a12 }
    override class var heart: UInt32 { 0xff8a3d }
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 87, 52, 83, 13, 22, 22, bend: -1, side: -1),
            RigLimb(.foot, 113, 52, 117, 13, 22, 22, bend: 1, side: 1),
            RigLimb(.hand, 76, 96, 62, 66, 21, 21, bend: 1, side: -1),
            RigLimb(.hand, 124, 96, 138, 66, 21, 21, bend: -1, side: 1),
        ])
    }

    let skin = NSColor(hex: 0xffd84d), belly = NSColor(hex: 0xfff3b8)
    let gill = NSColor(hex: 0xff9f1c), gillTip = NSColor(hex: 0xffbe55)
    let outline = NSColor(hex: 0x7a4a12), eye = NSColor(hex: 0x2e1f0e)
    let blush: UInt32 = 0xff8a5c

    /// Sizes in canvas points. The neck and body centre are rest-pose points on the chest; the head is
    /// measured from the neck.
    struct Build {
        var neck = CGPoint(x: 100, y: 104)
        var head = (rise: 36.0, rx: 42.0, ry: 37.0)
        var body = (center: CGPoint(x: 100, y: 78), rx: 29.0, ry: 32.0)
        /// How narrow the body may get when it turns sideways, as a fraction of its front width.
        var profileWidth = 0.0
        var leg = 11.0, arm = 9.0, hand = 6.5
        var foot = (rx: 11.0, ry: 6.5)
        var tail = 0.8, gill = 1.0
    }
    class var build: Build { Build() }
    private var b: Build { Self.build }

    /// (attachment as a fraction of the head's radii from its centre, resting angle, length).
    /// Positive angles droop; the gills sweep up and back so Pip stays inside its window. Mirrored on the left.
    private let gills: [(CGPoint, Double, Double)] = [
        (CGPoint(x: 0.58, y: 0.62), -1.30, 22), (CGPoint(x: 0.82, y: 0.30), -0.85, 23), (CGPoint(x: 0.92, y: -0.05), -0.40, 18),
    ]

    override func paint(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let hips = pose.body.hips, ribs = pose.body.ribs
        let tailInFront = hips.frontal < -0.2
        if !tailInFront { tail(g, pose: pose, dance: d) }

        let feet = pose.limbs.filter { $0.limb.role == .foot }
        for leg in feet.sorted(by: { $0.limb.side * hips.nearSide < $1.limb.side * hips.nearSide }) {
            tube(g, leg, width: b.leg, fill: skin, outline: outline)
            let toe = leg.limb.side * 4 * hips.frontal + 6 * hips.lateral
            oval(g, CGPoint(x: leg.tip.x + toe, y: leg.tip.y), b.foot.rx, b.foot.ry, fill: skin, outline: outline)
        }

        let arms = pose.limbs.filter { $0.limb.role == .hand }
        for arm in arms where arm.limb.side != ribs.nearSide && !raised(arm) { self.arm(g, arm) }

        onChest(g, pose, b.body.center) { chestX, sy in
            let sx = max(chestX, b.profileWidth)
            let (rx, ry) = (b.body.rx, b.body.ry)
            oval(g, .zero, rx * sx, ry * sy, fill: skin, outline: outline)
            if ribs.frontal > -0.2 {
                oval(g, CGPoint(x: ribs.lateral * rx * 0.3 * sx, y: -ry * 0.12 * sy),
                     rx * 0.62 * sx * max(0.4, ribs.frontal), ry * 0.66 * sy, fill: belly)
            }
        }
        if tailInFront { tail(g, pose: pose, dance: d) }

        for arm in arms where arm.limb.side == ribs.nearSide && !raised(arm) { self.arm(g, arm) }
        head(g, pose: pose, dance: d)
        for arm in arms where raised(arm) { self.arm(g, arm) }
    }

    private func arm(_ g: CGContext, _ arm: LimbPose) {
        tube(g, arm, width: b.arm, fill: skin, outline: outline)
        oval(g, arm.tip, b.hand, b.hand, fill: skin, outline: outline)
    }

    private func tail(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let hips = pose.body.hips
        let swing = 0.3 * sin(d.time * 2.3) + (d.motion?.sweep ?? 0) * 0.6 * d.awake
        // The tail trails behind: to the right when facing us, away from the way the hips point when turned.
        let away: CGFloat = abs(hips.lateral) > 0.25 ? (hips.lateral > 0 ? -1 : 1) : 1
        let size = b.tail, hip = b.body.center.y - 16
        let p0 = CGPoint(x: 100 + 6 * away, y: hip).applying(pose.torso)
        let p1 = CGPoint(x: 100 + (40 + 8 * swing) * size * away, y: hip - 18 * size).applying(pose.torso)
        let p2 = CGPoint(x: 100 + (58 + 10 * swing) * size * away, y: hip + (10 + 16 * swing) * size).applying(pose.torso)
        var dots: [(CGPoint, CGFloat)] = []
        for i in 0..<16 {
            let k = Double(i) / 15, a = (1 - k) * (1 - k), m = 2 * k * (1 - k), c = k * k
            dots.append((CGPoint(x: a * p0.x + m * p1.x + c * p2.x, y: a * p0.y + m * p1.y + c * p2.y), (13 - 9 * k) * size))
        }
        let edge: CGFloat = pixelated ? Self.pixelSize : 2.5
        for (grow, color) in [(edge, outline), (0, skin)] {
            for (p, r) in dots { oval(g, p, r + grow, r + grow, fill: color) }
        }
    }

    private func head(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let view = pose.body.head
        enterHead(g, pose, neck: b.neck)
        defer { g.restoreGState() }
        let (rise, rx, ry) = b.head
        // Where a point on the head lands on the canvas, so gills can curl up before they leave the window.
        let neck = onChest(pose, b.neck), turn = chestAngle(pose)
        func onCanvas(_ p: CGPoint) -> CGPoint {
            CGPoint(x: neck.x + p.x * cos(turn) - p.y * sin(turn),
                    y: neck.y + p.x * sin(turn) + p.y * cos(turn)).applying(pose.stage)
        }
        let margin = pixelated ? 14.0 : 10.0
        let flare = 0.35 * d.audio.treble * d.awake - 0.25 * (1 - d.awake)
        for side in [-1.0, 1.0] {
            for (i, (base, rest, length)) in gills.enumerated() {
                let wobble = 0.07 * sin(d.time * 3.1 + Double(i) * 1.7 + side)
                // Flaring lifts the gills rather than spreading them, which keeps them inside the window.
                var angle = max(-1.5, min(1.2, rest - flare * (1.2 - 0.5 * Double(i)) + wobble))
                let start = CGPoint(x: side * base.x * rx, y: rise + base.y * ry)
                let reach = length * b.gill
                func tipAt(_ angle: Double) -> CGPoint {
                    CGPoint(x: start.x + side * reach * cos(angle), y: start.y - reach * sin(angle))
                }
                while angle > -2.4, !(margin...(PetCanvas.size.width - margin)).contains(onCanvas(tipAt(angle)).x) {
                    angle -= 0.1
                }
                let tip = tipAt(angle)
                let mid = CGPoint(x: (start.x + tip.x) / 2, y: (start.y + tip.y) / 2 + 5)
                tube(g, start, mid, tip, width: 8, fill: gill, outline: outline)
                oval(g, tip, 3, 3, fill: gillTip)
            }
        }
        oval(g, CGPoint(x: 0, y: rise), rx, ry, fill: skin, outline: outline)
        guard view.frontal > -0.2 else { return }

        let fx = view.lateral * rx * 0.25
        let glow = 0.35 + 0.4 * d.audio.bass * d.awake
        for side in [-1.0, 1.0] {
            let spread = 1 - 0.18 * side * view.lateral
            oval(g, CGPoint(x: fx + side * rx * 0.65 * spread, y: rise - 13), 7.5, 4.5, fill: NSColor(hex: blush, alpha: glow))
            eye(g, CGPoint(x: fx + side * rx * 0.46 * spread, y: rise - 1), side: side, dance: d)
        }
        mouth(g, CGPoint(x: fx, y: rise - 13), dance: d)
    }

    func eye(_ g: CGContext, _ p: CGPoint, side: Double, dance d: DanceState) {
        g.setStrokeColor(eye.cgColor)
        g.setLineWidth(2.6)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        g.beginPath()
        if d.isBooped {   // > <
            g.addLines(between: [CGPoint(x: p.x + side * 5, y: p.y + 5), CGPoint(x: p.x - side * 4, y: p.y),
                                 CGPoint(x: p.x + side * 5, y: p.y - 5)])
            g.strokePath()
        } else if d.isAsleep {   // closed and content
            g.move(to: CGPoint(x: p.x - 5.5, y: p.y))
            g.addQuadCurve(to: CGPoint(x: p.x + 5.5, y: p.y), control: CGPoint(x: p.x, y: p.y - 7))
            g.strokePath()
        } else if d.time.truncatingRemainder(dividingBy: 4.3) < 0.12 {   // blink
            g.addLines(between: [CGPoint(x: p.x - 5, y: p.y), CGPoint(x: p.x + 5, y: p.y)])
            g.strokePath()
        } else {
            oval(g, p, 5.8, 5.8, fill: eye)
            oval(g, CGPoint(x: p.x - 1.8, y: p.y + 2.2), 2, 2, fill: .white)
        }
    }

    func mouth(_ g: CGContext, _ p: CGPoint, dance d: DanceState) {
        let singing = d.audio.vocal * d.awake
        if d.isBooped || singing > 0.45 {
            let opening = d.isBooped ? 6 : 2.5 + 6 * (singing - 0.45)
            oval(g, CGPoint(x: p.x, y: p.y - 1), 5, opening, fill: eye)
            oval(g, CGPoint(x: p.x, y: p.y - 1 - opening * 0.45), 3, opening * 0.4, fill: gill)
            return
        }
        g.setStrokeColor(eye.cgColor)
        g.setLineWidth(2.4)
        g.setLineCap(.round)
        g.beginPath()
        if d.isAsleep {
            g.move(to: CGPoint(x: p.x - 3, y: p.y))
            g.addQuadCurve(to: CGPoint(x: p.x + 3, y: p.y), control: CGPoint(x: p.x, y: p.y - 3))
        } else {
            g.move(to: CGPoint(x: p.x - 5.5, y: p.y + 1))
            g.addQuadCurve(to: CGPoint(x: p.x + 5.5, y: p.y + 1), control: CGPoint(x: p.x, y: p.y - 6))
        }
        g.strokePath()
    }
}

/// Pip as chunky pixel art. The face is placed pixel by pixel; scaled-down curves turn to mush.
final class PixelPip: Pip {
    override class var id: String { "pixel-pip" }
    override class var displayName: String { "Pixel Pip" }
    override class var pixelSize: CGFloat { 4 }

    // Built like the other pixel pets: a big head, a sturdy body that stays wide when it turns,
    // and limbs about 24 points thick with their outline.
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 85, 54, 80, 13, 22, 22, bend: -1, side: -1),
            RigLimb(.foot, 115, 54, 120, 13, 22, 22, bend: 1, side: 1),
            RigLimb(.hand, 69, 98, 58, 64, 22, 22, bend: 1, side: -1),
            RigLimb(.hand, 131, 98, 142, 64, 22, 22, bend: -1, side: 1),
        ])
    }
    override class var build: Build {
        var b = Build()
        b.neck = CGPoint(x: 100, y: 106)
        b.head = (rise: 34, rx: 42, ry: 35)
        b.body = (center: CGPoint(x: 100, y: 80), rx: 34, ry: 30)
        b.profileWidth = 0.8
        b.leg = 16; b.arm = 14; b.hand = 9
        b.foot = (rx: 14, ry: 8)
        b.tail = 0.95; b.gill = 0.85
        return b
    }

    // (column, row) cells around each feature; rows count up.
    private let open = [(-1, -1), (0, -1), (-1, 0), (0, 0), (-1, 1), (0, 1)]
    private let shut = [(-1, 0), (0, 0), (1, 0)]
    private let content = [(-2, 0), (-1, -1), (0, -1), (1, 0)]
    private let squint = [(-1, 1), (0, 0), (-1, -1)]   // ">", mirrored on the right
    private let smile = [(-2, 0), (-1, -1), (0, -1), (1, -1), (2, 0)]
    private let snooze = [(-1, 0), (0, 0)]

    override func eye(_ g: CGContext, _ p: CGPoint, side: Double, dance d: DanceState) {
        if d.isBooped {
            cells(g, p, squint.map { (side > 0 ? -$0.0 : $0.0, $0.1) }, color: eye)
        } else if d.isAsleep {
            cells(g, p, content, color: eye)
        } else if d.time.truncatingRemainder(dividingBy: 4.3) < 0.12 {
            cells(g, p, shut, color: eye)
        } else {
            cells(g, p, open, color: eye)
            cells(g, p, [(-1, 1)], color: .white)
        }
    }

    override func mouth(_ g: CGContext, _ p: CGPoint, dance d: DanceState) {
        let singing = d.audio.vocal * d.awake
        if d.isBooped || singing > 0.45 {
            let rows = d.isBooped || singing > 0.7 ? 3 : 2
            cells(g, p, (0..<rows).flatMap { r in [-1, 0, 1].map { ($0, -r) } }, color: eye)
            cells(g, p, [(0, 1 - rows)], color: gill)
        } else {
            cells(g, p, d.isAsleep ? snooze : smile, color: eye)
        }
    }
}
