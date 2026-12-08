import Cocoa

/// The simplest pet there is. Copy this file to start your own (see the README).
final class Boxy: RiggedPet {
    static let id = "boxy"                 // used with --pet boxy
    static let displayName = "Boxy"        // shown in the right-click menu
    static let author = "alexchunlin"      // your GitHub handle

    static let rig = CharacterRig.compact

    init() {}

    func draw(in g: CGContext, pose: RigPose, dance d: DanceState) {
        // Squash the body on impact while the two legs carry its weight.
        let w = 90 * (1 + 0.25 * d.landing)
        let h = 90 * (1 - 0.25 * d.landing)
        for leg in pose.limbs {
            g.setLineWidth(8)
            g.setLineJoin(.round)
            g.setStrokeColor(NSColor(hex: 0x203975).cgColor)
            g.beginPath()
            g.addLines(between: [leg.start, leg.joint, leg.tip])
            g.strokePath()
            Draw.ellipse(g, leg.tip.x, leg.tip.y, 16, 8, fill: NSColor(hex: 0x2f62e8))
        }

        g.saveGState()
        g.concatenate(pose.torso)
        g.translateBy(x: 100, y: 40)

        // Body: color gets brighter with the music's loudness
        let body = NSColor(hex: 0x2f62e8).blended(withFraction: d.level * 0.3, of: .white) ?? .blue
        let view = pose.body.hips
        let face = w*abs(view.frontal)
        let flank = w*abs(view.lateral)*0.72
        let sign = view.lateral < 0 ? -1.0 : 1.0
        g.scaleBy(x: sign, y: 1)
        let edge = (flank-face)*0.5
        g.setFillColor(NSColor(hex: 0x203975).cgColor)
        g.fill(CGRect(x: edge-flank, y: 0, width: flank, height: h))
        g.setFillColor(body.cgColor)
        g.fill(CGRect(x: edge, y: 0, width: face, height: h))
        if view.frontal < 0 {
            g.setFillColor(NSColor(hex: 0x203975).cgColor)
            for row in 0..<3 {
                g.fill(CGRect(x: edge+face*0.24, y: h*0.55+Double(row)*6, width: face*0.52, height: 3))
            }
        }

        // Eyes: lines when asleep or booped, dots otherwise
        g.setFillColor(NSColor.white.cgColor)
        for ex in [0.28, 0.72] where view.frontal > 0.16 {
            let eye = CGPoint(x: edge+ex*face, y: h * 0.65)
            if d.isAsleep || d.isBooped {
                g.fill(CGRect(x: eye.x - 9, y: eye.y - 2, width: 18, height: 4))
            } else {
                g.fillEllipse(in: CGRect(x: eye.x - 8*view.frontal, y: eye.y - 8, width: 16*view.frontal, height: 16))
            }
        }
        g.restoreGState()

        // A "z" floats up while asleep
        if d.isAsleep {
            let ph = d.time.truncatingRemainder(dividingBy: 2) / 2
            Draw.text("z", at: CGPoint(x: 150, y: 110 + ph * 40), size: 18,
                      color: NSColor(white: 0.55, alpha: 1 - ph))
        }
    }
}
