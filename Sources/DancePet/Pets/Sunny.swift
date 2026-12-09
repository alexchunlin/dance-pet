#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A round yellow penguin. Its head tuft bounces with the hi-hats, cheeks glow with the bass and the
/// beak opens to sing along.
class Sunny: ToonPet {
    override class var id: String { "sunny" }
    override class var displayName: String { "Sunny" }
    override class var ink: UInt32 { 0x6b4310 }
    override class var heart: UInt32 { 0xff7a3d }
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 91, 40, 87, 10, 16, 16, bend: -1, side: -1),
            RigLimb(.foot, 109, 40, 113, 10, 16, 16, bend: 1, side: 1),
            RigLimb(.hand, 65, 102, 57, 66, 19, 19, bend: 1, side: -1),
            RigLimb(.hand, 135, 102, 143, 66, 19, 19, bend: -1, side: 1),
        ])
    }

    let feathers = NSColor(hex: 0xffc229), back = NSColor(hex: 0xec9e17)
    let cream = NSColor(hex: 0xfff4d2), orange = NSColor(hex: 0xff8c2a)
    let outline = NSColor(hex: 0x6b4310), eye = NSColor(hex: 0x2b1d0c)
    let blush: UInt32 = 0xff8f66

    /// Sizes in canvas points. The neck and body centre are rest-pose points on the chest; the head is
    /// measured from the neck.
    struct Build {
        var neck = CGPoint(x: 100, y: 124)
        var head = (rise: 22.0, rx: 33.0, ry: 29.0)
        var body = (center: CGPoint(x: 100, y: 80), rx: 41.0, ry: 52.0)
        /// How narrow the body may get when it turns sideways, as a fraction of its front width.
        var profileWidth = 0.75
        var flipper = 13.0, leg = 8.0
        var foot = (rx: 13.0, ry: 5.5)
    }
    class var build: Build { Build() }
    private var b: Build { Self.build }

    override func paint(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let hips = pose.body.hips, ribs = pose.body.ribs
        let tailInFront = hips.frontal < -0.2
        if !tailInFront { tail(g, pose: pose) }

        let feet = pose.limbs.filter { $0.limb.role == .foot }
        for leg in feet.sorted(by: { $0.limb.side * hips.nearSide < $1.limb.side * hips.nearSide }) {
            tube(g, leg, width: b.leg, fill: orange, outline: outline)
            // Toes point the way the hips face.
            let toe = leg.limb.side * 3 * hips.frontal + 8 * hips.lateral
            oval(g, CGPoint(x: leg.tip.x + toe, y: leg.tip.y), b.foot.rx, b.foot.ry, fill: orange, outline: outline)
        }

        let flippers = pose.limbs.filter { $0.limb.role == .hand }
        for arm in flippers where arm.limb.side != ribs.nearSide && !raised(arm) { flipper(g, arm) }
        tuft(g, pose: pose, dance: d)

        // Head and body share one outline: both outlines go down first, then both fills cover the seam.
        func body(outlined: Bool) {
            onChest(g, pose, b.body.center) { chestX, sy in
                let sx = max(chestX, b.profileWidth)
                oval(g, .zero, b.body.rx * sx, b.body.ry * sy, fill: feathers, outline: outlined ? outline : nil)
                guard !outlined, ribs.frontal > -0.2 else { return }
                oval(g, CGPoint(x: ribs.lateral * b.body.rx * 0.32 * sx, y: -b.body.ry * 0.08 * sy),
                     b.body.rx * 0.7 * sx * max(0.45, ribs.frontal), b.body.ry * 0.8 * sy, fill: cream)
            }
        }
        func head(outlined: Bool) {
            enterHead(g, pose, neck: b.neck)
            oval(g, CGPoint(x: 0, y: b.head.rise), b.head.rx, b.head.ry, fill: feathers, outline: outlined ? outline : nil)
            g.restoreGState()
        }
        body(outlined: true)
        head(outlined: true)
        body(outlined: false)
        head(outlined: false)
        face(g, pose: pose, dance: d)
        if tailInFront { tail(g, pose: pose) }

        for arm in flippers where arm.limb.side == ribs.nearSide && !raised(arm) { flipper(g, arm) }
        for arm in flippers where raised(arm) { flipper(g, arm) }
    }

    /// A flat flipper: broad at the shoulder, narrowing to a rounded tip.
    private func flipper(_ g: CGContext, _ arm: LimbPose) {
        let w = b.flipper
        tube(g, arm.start, arm.joint, arm.joint, width: w * 1.25, fill: back, outline: outline)
        tube(g, arm.joint, arm.joint, arm.tip, width: w * 0.8, fill: back, outline: outline)
        tube(g, arm.start, arm.joint, arm.joint, width: w * 1.25, fill: back, outline: back, border: 0)
    }

    /// A short pointed tail at the bottom of the back, sticking out behind when Sunny turns.
    private func tail(_ g: CGContext, pose: RigPose) {
        let hips = pose.body.hips
        let away: CGFloat = abs(hips.lateral) > 0.25 ? (hips.lateral > 0 ? -1 : 1) : 0
        let root = CGPoint(x: 100 + 26 * away, y: 40).applying(pose.torso)
        let tip = CGPoint(x: 100 + 48 * away, y: 30).applying(pose.torso)
        let mid = CGPoint(x: (root.x + tip.x) / 2, y: (root.y + tip.y) / 2 + 2)
        tube(g, root, mid, tip, width: 12, fill: back, outline: outline)
    }

    /// Three feathers on top of the head that spring up with the hi-hats.
    private func tuft(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let view = pose.body.head
        enterHead(g, pose, neck: b.neck)
        defer { g.restoreGState() }
        let (rise, _, ry) = b.head
        let bounce = 0.35 * d.audio.treble * d.awake - 0.3 * (1 - d.awake)
        for (i, lean) in [-0.5, 0.0, 0.5].enumerated() {
            let wobble = 0.08 * sin(d.time * 4 + Double(i) * 2)
            let angle = lean * (1 - 0.4 * bounce) + wobble + view.lateral * 0.3
            let length = (i == 1 ? 15.0 : 11.0) * (1 + 0.3 * bounce)
            let start = CGPoint(x: lean * 8 + view.lateral * 6, y: rise + ry - 6)
            let tip = CGPoint(x: start.x + length * sin(angle), y: start.y + length * cos(angle))
            let mid = CGPoint(x: (start.x + tip.x) / 2 - 3 * cos(angle), y: (start.y + tip.y) / 2)
            tube(g, start, mid, tip, width: 5, fill: back, outline: outline)
        }
    }

    private func face(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let view = pose.body.head
        guard view.frontal > -0.2 else { return }
        enterHead(g, pose, neck: b.neck)
        defer { g.restoreGState() }
        let (rise, rx, ry) = b.head

        // A cream mask, one patch around each eye, that runs down into the belly.
        let fx = view.lateral * rx * 0.3
        let narrow = max(0.55, view.frontal)
        for side in [-1.0, 1.0] {
            oval(g, CGPoint(x: fx + side * rx * 0.3 * narrow, y: rise - 5), rx * 0.42 * narrow, ry * 0.62, fill: cream)
        }
        oval(g, CGPoint(x: fx, y: rise - 16), rx * 0.5 * narrow, ry * 0.4, fill: cream)
        let glow = 0.35 + 0.4 * d.audio.bass * d.awake
        for side in [-1.0, 1.0] {
            let spread = (1 - 0.2 * side * view.lateral) * narrow
            oval(g, CGPoint(x: fx + side * rx * 0.62 * spread, y: rise - 11), 6, 4, fill: NSColor(hex: blush, alpha: glow))
            eye(g, CGPoint(x: fx + side * rx * 0.33 * spread, y: rise + 1), side: side, dance: d)
        }
        beak(g, CGPoint(x: fx + view.lateral * 6, y: rise - 8), turned: view.lateral, dance: d)
    }

    func eye(_ g: CGContext, _ p: CGPoint, side: Double, dance d: DanceState) {
        g.setStrokeColor(eye.cgColor)
        g.setLineWidth(2.6)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        g.beginPath()
        if d.isBooped {   // > <
            g.addLines(between: [CGPoint(x: p.x + side * 4.5, y: p.y + 4.5), CGPoint(x: p.x - side * 3.5, y: p.y),
                                 CGPoint(x: p.x + side * 4.5, y: p.y - 4.5)])
            g.strokePath()
        } else if d.isAsleep {   // closed and content
            g.move(to: CGPoint(x: p.x - 5, y: p.y))
            g.addQuadCurve(to: CGPoint(x: p.x + 5, y: p.y), control: CGPoint(x: p.x, y: p.y - 6))
            g.strokePath()
        } else if d.time.truncatingRemainder(dividingBy: 3.9) < 0.12 {   // blink
            g.addLines(between: [CGPoint(x: p.x - 4.5, y: p.y), CGPoint(x: p.x + 4.5, y: p.y)])
            g.strokePath()
        } else {
            oval(g, p, 5, 5.8, fill: eye)
            oval(g, CGPoint(x: p.x - 1.6, y: p.y + 2.2), 1.8, 1.8, fill: .white)
        }
    }

    /// A small orange beak that points sideways when Sunny turns and opens when it sings.
    func beak(_ g: CGContext, _ p: CGPoint, turned lateral: Double, dance d: DanceState) {
        let singing = d.audio.vocal * d.awake
        let open = d.isBooped ? 5.0 : (singing > 0.45 ? 2 + 7 * (singing - 0.45) : 0)
        let half = 7.5 * (1 - 0.35 * abs(lateral))
        let point = CGPoint(x: p.x + lateral * 12, y: p.y - 6 + 3.5 * abs(lateral))
        func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            g.beginPath()
            g.move(to: a); g.addLine(to: b); g.addLine(to: c); g.closePath()
            g.setFillColor(orange.cgColor)
            g.setStrokeColor(outline.cgColor)
            g.setLineWidth(line * 0.8)
            g.setLineJoin(.round)
            g.drawPath(using: .fillStroke)
        }
        if open > 0 {
            oval(g, CGPoint(x: p.x + lateral * 4, y: p.y - 2 - open / 2), half * 0.8, open / 2 + 1.5, fill: eye)
            triangle(CGPoint(x: p.x - half, y: p.y - open), CGPoint(x: p.x + half, y: p.y - open),
                     CGPoint(x: point.x, y: point.y - open))
        }
        triangle(CGPoint(x: p.x - half, y: p.y + 2), CGPoint(x: p.x + half, y: p.y + 2), point)
    }
}

/// Sunny as chunky pixel art. The face is placed pixel by pixel; scaled-down curves turn to mush.
final class PixelSunny: Sunny {
    override class var id: String { "pixel-sunny" }
    override class var displayName: String { "Pixel Sunny" }
    override class var pixelSize: CGFloat { 4 }
    override class var build: Build {
        var b = Build()
        b.head = (rise: 22, rx: 34, ry: 30)
        b.profileWidth = 0.8
        b.flipper = 15; b.leg = 10
        b.foot = (rx: 14, ry: 6)
        return b
    }

    // (column, row) cells around each feature; rows count up.
    private let open = [(-1, -1), (0, -1), (-1, 0), (0, 0), (-1, 1), (0, 1)]
    private let shut = [(-1, 0), (0, 0), (1, 0)]
    private let content = [(-2, 0), (-1, -1), (0, -1), (1, 0)]
    private let squint = [(-1, 1), (0, 0), (-1, -1)]   // ">", mirrored on the right

    override func eye(_ g: CGContext, _ p: CGPoint, side: Double, dance d: DanceState) {
        if d.isBooped {
            cells(g, p, squint.map { (side > 0 ? -$0.0 : $0.0, $0.1) }, color: eye)
        } else if d.isAsleep {
            cells(g, p, content, color: eye)
        } else if d.time.truncatingRemainder(dividingBy: 3.9) < 0.12 {
            cells(g, p, shut, color: eye)
        } else {
            cells(g, p, open, color: eye)
            cells(g, p, [(-1, 1)], color: .white)
        }
    }

    override func beak(_ g: CGContext, _ p: CGPoint, turned lateral: Double, dance d: DanceState) {
        let singing = d.audio.vocal * d.awake
        let gap = d.isBooped || singing > 0.7 ? 2 : (singing > 0.45 ? 1 : 0)
        let lean = lateral > 0.5 ? 1 : (lateral < -0.5 ? -1 : 0)
        cells(g, p, [(-1, 0), (0, 0), (1, 0), (lean, -1)], color: orange)
        if gap > 0 {
            cells(g, p, (1...gap).flatMap { r in [(-1, -1 - r), (0, -1 - r)] }, color: eye)
            cells(g, p, [(-1, -2 - gap), (0, -2 - gap)], color: orange)
        }
    }
}
