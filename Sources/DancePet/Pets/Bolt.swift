#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A boxy robot. Its mouth is a little equaliser and its chest speaker thumps with the bass.
class Bolt: ToonPet {
    override class var id: String { "bolt" }
    override class var displayName: String { "Bolt" }
    override class var ink: UInt32 { 0x3a2e1f }
    override class var heart: UInt32 { 0xff5964 }
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 88, 55, 83, 13, 23, 23, bend: -1, side: -1),
            RigLimb(.foot, 112, 55, 117, 13, 23, 23, bend: 1, side: 1),
            RigLimb(.hand, 70, 101, 56, 71, 22, 22, bend: 1, side: -1),
            RigLimb(.hand, 130, 101, 144, 71, 22, 22, bend: -1, side: 1),
        ])
    }

    let body = NSColor(hex: 0xffc93c), bodyDark = NSColor(hex: 0xe0a320), metal = NSColor(hex: 0x8d99ae)
    let outline = NSColor(hex: 0x3a2e1f), screen = NSColor(hex: 0x17262b)
    let glow = NSColor(hex: 0x7cffb2), dim = NSColor(hex: 0x3e6b58)
    let bulb: UInt32 = 0xff5964
    private let neck = CGPoint(x: 100, y: 113)

    override func paint(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let hips = pose.body.hips, ribs = pose.body.ribs
        let back = ribs.frontal < -0.2
        let feet = pose.limbs.filter { $0.limb.role == .foot }
        for leg in feet.sorted(by: { $0.limb.side * hips.nearSide < $1.limb.side * hips.nearSide }) {
            tube(g, leg, width: 8, fill: metal, outline: outline)
            let toe = leg.limb.side * 3 * hips.frontal + 6 * hips.lateral
            box(g, CGRect(x: leg.tip.x + toe - 11, y: leg.tip.y - 6, width: 22, height: 13), radius: 5, fill: body, outline: outline)
        }
        let arms = pose.limbs.filter { $0.limb.role == .hand }
        for arm in arms where arm.limb.side != ribs.nearSide && !raised(arm) { self.arm(g, arm) }

        onChest(g, pose, CGPoint(x: 100, y: 84)) { sx, sy in
            box(g, CGRect(x: -25 * sx, y: -27 * sy, width: 50 * sx, height: 54 * sy), radius: 10, fill: body, outline: outline)
            if back {
                box(g, CGRect(x: -15 * sx, y: -15 * sy, width: 30 * sx, height: 30 * sy), radius: 4,
                    fill: bodyDark, outline: outline, width: pixelated ? line : 2)
            } else {
                let x = ribs.lateral * 5 * sx
                oval(g, CGPoint(x: x, y: 1), 12 * sx, 12, fill: screen, outline: outline)
                let r = (3.5 + 6 * d.audio.bass * d.awake) * sx
                if pixelated {
                    oval(g, CGPoint(x: x, y: 1), r + 2, r + 2, fill: d.isAsleep ? dim : glow)
                    oval(g, CGPoint(x: x, y: 1), max(0, r - 2), max(0, r - 2), fill: screen)
                } else {
                    g.setStrokeColor((d.isAsleep ? dim : glow).cgColor)
                    g.setLineWidth(2.5)
                    g.strokeEllipse(in: CGRect(x: x - r, y: 1 - r, width: 2 * r, height: 2 * r))
                }
            }
        }

        for arm in arms { oval(g, arm.start, 6.5, 6.5, fill: metal, outline: outline) }
        for arm in arms where arm.limb.side == ribs.nearSide && !raised(arm) { self.arm(g, arm) }
        head(g, pose: pose, dance: d)
        for arm in arms where raised(arm) { self.arm(g, arm) }
    }

    private func arm(_ g: CGContext, _ arm: LimbPose) {
        tube(g, arm, width: 7, fill: metal, outline: outline)
        oval(g, arm.tip, 7.5, 7.5, fill: body, outline: outline)
    }

    private func head(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let view = pose.body.head
        enterHead(g, pose, neck: neck)
        defer { g.restoreGState() }
        let pulse = exp(-6 * d.beatPhase) * d.awake

        g.setStrokeColor(outline.cgColor)
        g.setLineWidth(pixelated ? line : 3)
        g.beginPath()
        g.addLines(between: [CGPoint(x: 0, y: 68), CGPoint(x: 0, y: 83)])
        g.strokePath()
        oval(g, CGPoint(x: 0, y: 85), 5 + 5 * pulse, 5 + 5 * pulse, fill: NSColor(hex: bulb, alpha: 0.35 * pulse))
        oval(g, CGPoint(x: 0, y: 85), 5, 5, fill: mix(bulb, 0xffe3e5, pulse), outline: pixelated ? nil : outline)

        for side in [-1.0, 1.0] {
            box(g, CGRect(x: side * 45 - 5, y: 28, width: 10, height: 18), radius: 3, fill: metal, outline: outline)
        }
        box(g, CGRect(x: -42, y: 2, width: 84, height: 66), radius: 15, fill: body, outline: outline)
        if view.frontal < -0.2 {
            g.setStrokeColor(bodyDark.cgColor)
            g.setLineWidth(pixelated ? line : 3)
            g.setLineCap(.round)
            for y in [46.0, 36, 26] {
                g.beginPath()
                g.addLines(between: [CGPoint(x: -18, y: y), CGPoint(x: 18, y: y)])
                g.strokePath()
            }
            return
        }
        let fx = view.lateral * 6
        box(g, CGRect(x: fx - 33, y: 12, width: 66, height: 48), radius: 9, fill: screen, outline: outline,
            width: pixelated ? line : 2.5)
        face(g, fx: fx, dance: d)
    }

    func face(_ g: CGContext, fx: CGFloat, dance d: DanceState) {
        let lit = d.isAsleep ? dim : glow
        g.setFillColor(lit.cgColor)
        let blink = d.isAsleep || d.time.truncatingRemainder(dividingBy: 3.7) < 0.12
        for side in [-1.0, 1.0] {
            let x = fx + side * 15
            if d.isBooped {
                g.fillEllipse(in: CGRect(x: x - 7.5, y: 35.5, width: 15, height: 15))
            } else if blink {
                g.fill(CGRect(x: x - 6, y: 39, width: 12, height: 3))
            } else {
                box(g, CGRect(x: x - 4.5, y: 36, width: 9, height: 15), radius: 3, fill: lit)
            }
        }
        // Equaliser mouth: treble at the edges, bass in the middle.
        let levels = [d.audio.treble, d.audio.vocal, d.audio.bass, d.audio.vocal, d.audio.treble]
        g.setFillColor(lit.cgColor)
        for (i, level) in levels.enumerated() {
            g.fill(CGRect(x: fx - 19 + CGFloat(i) * 8, y: 18, width: 6, height: 3 + 9 * level * d.awake))
        }
    }
}

final class PixelBolt: Bolt {
    override class var id: String { "pixel-bolt" }
    override class var displayName: String { "Pixel Bolt" }
    override class var pixelSize: CGFloat { 4 }

    override func face(_ g: CGContext, fx: CGFloat, dance d: DanceState) {
        let lit = d.isAsleep ? dim : glow
        let blink = d.isAsleep || d.time.truncatingRemainder(dividingBy: 3.7) < 0.12
        for side in [-1.0, 1.0] {
            let shape: [(Int, Int)]
            if d.isBooped {
                shape = [-2, -1, 0, 1].flatMap { c in [-2, -1, 0, 1].map { (c, $0) } }
            } else if blink {
                shape = [(-1, 0), (0, 0), (1, 0)]
            } else {
                shape = [-1, 0].flatMap { c in [-2, -1, 0, 1].map { (c, $0) } }
            }
            cells(g, CGPoint(x: fx + side * 15, y: 43), shape, color: lit)
        }
        let levels = [d.audio.treble, d.audio.vocal, d.audio.bass, d.audio.vocal, d.audio.treble]
        var bars: [(Int, Int)] = []
        for (i, level) in levels.enumerated() {
            let height = 1 + Int((3 * level * d.awake).rounded())
            bars += (0..<height).flatMap { r in [i * 3 - 7, i * 3 - 6].map { ($0, r) } }
        }
        cells(g, CGPoint(x: fx, y: 18), bars, color: lit)
    }
}
