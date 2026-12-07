import Cocoa

/// The simplest pet there is. Copy this file to start your own (see the README).
final class Boxy: Pet {
    static let id = "boxy"                 // used with --pet boxy
    static let displayName = "Boxy"        // shown in the right-click menu
    static let author = "alexchunlin"      // your GitHub handle

    init() {}

    func draw(in g: CGContext, dance d: DanceState) {
        // Squash wide on the beat, jump between beats, lean toward the side of the beat.
        let w = 90 * (1 + 0.25 * d.landing)
        let h = 90 * (1 - 0.25 * d.landing)
        let y = 10 + d.hop * 50
        let lean = -d.side * d.hop * 0.25

        g.saveGState()
        g.translateBy(x: 100, y: y)        // rotate around the bottom-centre of the box
        g.rotate(by: lean)

        // Body: color gets brighter with the music's loudness
        let body = NSColor(hex: 0x2f62e8).blended(withFraction: d.level * 0.3, of: .white) ?? .blue
        g.setFillColor(body.cgColor)
        g.fill(CGRect(x: -w / 2, y: 0, width: w, height: h))

        // Eyes: lines when asleep or booped, dots otherwise
        g.setFillColor(NSColor.white.cgColor)
        for ex in [-20.0, 20.0] {
            let eye = CGPoint(x: ex, y: h * 0.65)
            if d.isAsleep || d.isBooped {
                g.fill(CGRect(x: eye.x - 9, y: eye.y - 2, width: 18, height: 4))
            } else {
                g.fillEllipse(in: CGRect(x: eye.x - 8, y: eye.y - 8, width: 16, height: 16))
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
