#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// A small astronaut. The antenna blinks on the beat, the visor glows with the bass, and a spin shows the oxygen pack.
class Cosmo: ToonPet {
    override class var id: String { "cosmo" }
    override class var displayName: String { "Cosmo" }
    override class var ink: UInt32 { 0x2d3350 }
    override class var heart: UInt32 { 0xff8a3d }
    override class var rig: CharacterRig {
        CharacterRig(limbs: [
            RigLimb(.foot, 87, 49, 82, 13, 20, 20, bend: -1, side: -1),
            RigLimb(.foot, 113, 49, 118, 13, 20, 20, bend: 1, side: 1),
            RigLimb(.hand, 73, 95, 59, 65, 22, 22, bend: 1, side: -1),
            RigLimb(.hand, 127, 95, 141, 65, 22, 22, bend: -1, side: 1),
        ])
    }

    let suit = NSColor(hex: 0xf4f6fb), shade = NSColor(hex: 0xcdd4e4), pack = NSColor(hex: 0xa9b4cc)
    let outline = NSColor(hex: 0x2d3350), eyes = NSColor(hex: 0x8df5ff)
    let accent: UInt32 = 0xff8a3d, visor: UInt32 = 0x1d2b53, visorLit: UInt32 = 0x2f6fd0
    private let lamps: [UInt32] = [0xff5964, 0xffd23f, 0x3be08a]
    private let neck = CGPoint(x: 100, y: 103)

    override func paint(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let hips = pose.body.hips, ribs = pose.body.ribs
        let back = ribs.frontal < -0.2
        if !back {
            onChest(g, pose, CGPoint(x: 100, y: 85)) { sx, sy in
                box(g, CGRect(x: -33 * sx, y: -22 * sy, width: 66 * sx, height: 44 * sy), radius: 9, fill: pack, outline: outline)
            }
        }
        let feet = pose.limbs.filter { $0.limb.role == .foot }
        for leg in feet.sorted(by: { $0.limb.side * hips.nearSide < $1.limb.side * hips.nearSide }) {
            tube(g, leg, width: 13, fill: suit, outline: outline)
            let toe = leg.limb.side * 3 * hips.frontal + 6 * hips.lateral
            oval(g, CGPoint(x: leg.tip.x + toe, y: leg.tip.y), 12.5, 7, fill: NSColor(hex: accent), outline: outline)
        }
        let arms = pose.limbs.filter { $0.limb.role == .hand }
        for arm in arms where arm.limb.side != ribs.nearSide && !raised(arm) { self.arm(g, arm) }

        onChest(g, pose, CGPoint(x: 100, y: 79)) { sx, sy in
            box(g, CGRect(x: -27 * sx, y: -28 * sy, width: 54 * sx, height: 56 * sy), radius: 16, fill: suit, outline: outline)
            if back {
                box(g, CGRect(x: -24 * sx, y: -14 * sy, width: 48 * sx, height: 40 * sy), radius: 8, fill: pack, outline: outline)
                for side in [-1.0, 1.0] {
                    box(g, CGRect(x: (side * 11 - 7) * sx, y: -8 * sy, width: 14 * sx, height: 30 * sy), radius: 6,
                        fill: shade, outline: outline, width: pixelated ? line : 2)
                }
            } else {
                let px = ribs.lateral * 5 * sx
                box(g, CGRect(x: px - 14 * sx, y: -8 * sy, width: 28 * sx, height: 14 * sy), radius: 4,
                    fill: shade, outline: outline, width: pixelated ? line : 2)
                let lit = d.awake > 0.3 ? d.beatCount % 3 : -1
                for (i, lamp) in lamps.enumerated() {
                    oval(g, CGPoint(x: px + CGFloat(i - 1) * 8 * sx, y: -1 * sy), 2.8, 2.8,
                         fill: i == lit ? NSColor(hex: lamp) : mix(lamp, 0xcdd4e4, 0.7))
                }
            }
        }

        for arm in arms where arm.limb.side == ribs.nearSide && !raised(arm) { self.arm(g, arm) }
        helmet(g, pose: pose, dance: d)
        for arm in arms where raised(arm) { self.arm(g, arm) }
    }

    private func arm(_ g: CGContext, _ arm: LimbPose) {
        tube(g, arm, width: 11, fill: suit, outline: outline)
        oval(g, arm.tip, 7.5, 7.5, fill: NSColor(hex: accent), outline: outline)
    }

    private func helmet(_ g: CGContext, pose: RigPose, dance d: DanceState) {
        let view = pose.body.head
        enterHead(g, pose, neck: neck)
        defer { g.restoreGState() }
        let pulse = exp(-6 * d.beatPhase) * d.awake

        g.setStrokeColor(outline.cgColor)
        g.setLineWidth(pixelated ? line : 3)
        g.setLineCap(.round)
        g.beginPath()
        g.addLines(between: [CGPoint(x: 16, y: 68), CGPoint(x: 25, y: 87)])
        g.strokePath()
        oval(g, CGPoint(x: 25, y: 87), 5 + 5 * pulse, 5 + 5 * pulse, fill: NSColor(hex: accent, alpha: 0.35 * pulse))
        oval(g, CGPoint(x: 25, y: 87), 5, 5, fill: mix(accent, 0xffe066, pulse), outline: pixelated ? nil : outline)

        oval(g, CGPoint(x: 0, y: 34), 41, 41, fill: suit, outline: outline)
        if view.frontal < -0.2 {
            g.setStrokeColor(shade.cgColor)
            g.beginPath()
            g.move(to: CGPoint(x: -26, y: 20))
            g.addQuadCurve(to: CGPoint(x: 26, y: 20), control: CGPoint(x: 0, y: 2))
            g.strokePath()
            return
        }
        let fx = view.lateral * 9
        oval(g, CGPoint(x: fx, y: 32), 31 - 5 * abs(view.lateral), 25,
             fill: mix(visor, visorLit, 0.45 * d.audio.bass * d.awake), outline: outline)
        if !pixelated {
            g.saveGState()
            g.translateBy(x: fx - 15, y: 44)
            g.rotate(by: 0.6)
            oval(g, .zero, 7, 3, fill: NSColor(white: 1, alpha: 0.45))
            g.restoreGState()
        } else {
            cells(g, CGPoint(x: fx - 16, y: 44), [(0, 0), (1, 1)], color: NSColor(hex: 0x6f86b8))
        }
        for side in [-1.0, 1.0] { eye(g, CGPoint(x: fx + side * 10, y: 29), dance: d) }
    }

    func eye(_ g: CGContext, _ p: CGPoint, dance d: DanceState) {
        g.setStrokeColor(eyes.cgColor)
        g.setLineWidth(2.6)
        g.setLineCap(.round)
        g.beginPath()
        if d.isBooped {   // happy arches
            g.move(to: CGPoint(x: p.x - 4.5, y: p.y - 1))
            g.addQuadCurve(to: CGPoint(x: p.x + 4.5, y: p.y - 1), control: CGPoint(x: p.x, y: p.y + 6))
            g.strokePath()
        } else if d.isAsleep || d.time.truncatingRemainder(dividingBy: 5.1) < 0.12 {
            g.addLines(between: [CGPoint(x: p.x - 4, y: p.y), CGPoint(x: p.x + 4, y: p.y)])
            g.strokePath()
        } else {
            oval(g, p, 3.6, 4.6, fill: eyes)
        }
    }
}

final class PixelCosmo: Cosmo {
    override class var id: String { "pixel-cosmo" }
    override class var displayName: String { "Pixel Cosmo" }
    override class var pixelSize: CGFloat { 4 }

    override func eye(_ g: CGContext, _ p: CGPoint, dance d: DanceState) {
        if d.isBooped {
            cells(g, p, [(-1, 0), (0, 1), (1, 0)], color: eyes)
        } else if d.isAsleep || d.time.truncatingRemainder(dividingBy: 5.1) < 0.12 {
            cells(g, p, [(-1, 0), (0, 0), (1, 0)], color: eyes)
        } else {
            cells(g, p, [(-1, -1), (0, -1), (-1, 0), (0, 0), (-1, 1), (0, 1)], color: eyes)
        }
    }
}
