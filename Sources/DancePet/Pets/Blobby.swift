import Cocoa

/// The original round orange creature: hops, waves its arms and sings along. Vector drawing.
final class Blobby: Pet {
    static let id = "blobby"
    static let displayName = "Blobby"
    static let author = "alexchunlin"

    init() {}

    private struct Note { var x, y, vx: CGFloat; var born: Double; var glyph: String; var color: NSColor }
    private var notes: [Note] = []
    private var blinkStart = -10.0
    private var nextBlink = -1.0

    private let body = NSColor(hex: 0xe2683c)
    private let outline = NSColor(hex: 0xa9441f)
    private let belly = NSColor(hex: 0xf8e6d6)
    private let dark = NSColor(hex: 0x2a1d18)
    private let cheek = NSColor(hex: 0xf29a8a, alpha: 0.75)
    private let noteColors: [NSColor] = [0x2f62e8, 0xe03a2f, 0x0f9a66, 0xa45ee0, 0x1a9cc0, 0xd9539a].map { NSColor(hex: $0) }

    func beat(_ d: DanceState) {
        guard d.awake > 0.5, Double.random(in: 0...1) < 0.4 else { return }
        notes.append(Note(x: 100 + d.side * 55, y: 150, vx: d.side * CGFloat.random(in: 5...18), born: d.time,
                          glyph: ["♪", "♫", "♬"].randomElement()!, color: noteColors.randomElement()!))
    }

    func draw(in g: CGContext, dance d: DanceState) {
        let t = d.time
        if nextBlink < 0 { nextBlink = t + 2 }
        if t > nextBlink { blinkStart = t; nextBlink = t + Double.random(in: 2.5...5) }
        g.setLineCap(.round)
        g.setLineJoin(.round)

        let energy = CGFloat(d.level), awake = CGFloat(d.awake), dir = CGFloat(d.side)
        let hop = CGFloat(d.hop), squash = CGFloat(d.landing), p = d.beatPhase
        let boop = CGFloat(max(0, 1 - d.sinceBoop / 0.45))
        let breathe = CGFloat(sin(t * 2.2)) * 0.03 * (1 - awake)
        let sy = 1 - 0.16 * squash + 0.07 * hop + breathe - 0.18 * boop
        let sx = 1 + 0.14 * squash - 0.04 * hop + 0.12 * boop
        let lean = dir * CGFloat(sin(.pi * p)) * 0.16 * awake
        let groundY: CGFloat = 20
        let lift = hop * 36

        Draw.ellipse(g, 100, groundY - 6, 100 * (1 - 0.35 * hop), 14, fill: NSColor(white: 0, alpha: 0.22 * (1 - 0.4 * hop)))

        g.saveGState()
        g.translateBy(x: 100, y: groundY + lift)
        g.rotate(by: -lean)

        // Feet (the leading foot kicks up on each beat)
        for s: CGFloat in [-1, 1] {
            let kick = (s == dir ? 1 : 0) * hop * 10
            Draw.ellipse(g, s * 30, 4 + kick, 38, 17, fill: outline)
        }

        g.scaleBy(x: sx, y: sy)

        // Antenna
        let sway = CGFloat(sin(t * 3)) * 0.5 * awake + dir * CGFloat(sin(.pi * p)) * 0.8 * awake
        let tip = CGPoint(x: sway * 12, y: 148)
        g.setStrokeColor(outline.cgColor); g.setLineWidth(3)
        g.move(to: CGPoint(x: 0, y: 114))
        g.addQuadCurve(to: tip, control: CGPoint(x: sway * 2, y: 134))
        g.strokePath()
        Draw.ellipse(g, tip.x, tip.y, 14 + 26 * energy, 14 + 26 * energy, fill: NSColor(hex: 0xffd166, alpha: 0.25 * energy))
        Draw.ellipse(g, tip.x, tip.y, 14, 14, fill: NSColor(hex: 0xffd166).blended(withFraction: 1 - min(energy * 3, 1), of: body), stroke: outline)

        // Body + belly
        Draw.ellipse(g, 0, 62, 124, 112, fill: body, stroke: outline)
        Draw.ellipse(g, 0, 44, 80, 62, fill: belly)

        // Eyes
        let blinking = t - blinkStart < 0.13
        for s: CGFloat in [-1, 1] {
            let ex = s * 23, ey: CGFloat = 80
            g.setStrokeColor(dark.cgColor); g.setLineWidth(3)
            if boop > 0 {                                         // >  <
                g.move(to: CGPoint(x: ex - s * 7, y: ey + 7)); g.addLine(to: CGPoint(x: ex + s * 6, y: ey))
                g.addLine(to: CGPoint(x: ex - s * 7, y: ey - 7)); g.strokePath()
            } else if d.isAsleep {                                // closed
                g.move(to: CGPoint(x: ex - 8, y: ey + 1)); g.addQuadCurve(to: CGPoint(x: ex + 8, y: ey + 1), control: CGPoint(x: ex, y: ey - 6))
                g.strokePath()
            } else if energy > 0.5 && d.sinceBeat < 0.3 {         // ^ ^ on a big beat
                g.move(to: CGPoint(x: ex - 8, y: ey - 3)); g.addLine(to: CGPoint(x: ex, y: ey + 6))
                g.addLine(to: CGPoint(x: ex + 8, y: ey - 3)); g.strokePath()
            } else if blinking {
                g.move(to: CGPoint(x: ex - 8, y: ey)); g.addLine(to: CGPoint(x: ex + 8, y: ey)); g.strokePath()
            } else {
                Draw.ellipse(g, ex, ey, 19, 23, fill: .white, stroke: dark, width: 2)
                let px = ex + dir * 2.5 * awake, py = ey - 1 + hop * 3
                Draw.ellipse(g, px, py, 10, 12, fill: dark)
                Draw.ellipse(g, px + 2, py + 3, 4, 4, fill: .white)
            }
            Draw.ellipse(g, s * 41, 64, 16, 9, fill: cheek)
        }

        // Mouth: sings along when there's music
        if awake > 0.5 && energy > 0.08 {
            let h = 4 + 14 * energy
            Draw.ellipse(g, 0, 60 - h / 2, 12 + 6 * energy, h, fill: dark)
        } else {
            g.setStrokeColor(dark.cgColor); g.setLineWidth(2.5)
            g.move(to: CGPoint(x: -8, y: 63)); g.addQuadCurve(to: CGPoint(x: 8, y: 63), control: CGPoint(x: 0, y: 56))
            g.strokePath()
        }

        // Arms: hang down when idle, go up and wave with the beat
        let raise = awake * (0.35 + 0.65 * min(energy * 1.6, 1))
        let beatPhase = 2 * Double.pi * d.sinceBeat / d.beatInterval
        for s: CGFloat in [-1, 1] {
            let wave = CGFloat(sin(beatPhase + (s > 0 ? 0 : .pi))) * 0.45 * awake
            let a = 0.45 + raise * 1.9 + wave * raise
            let shoulder = CGPoint(x: s * 52, y: 64)
            let hand = CGPoint(x: shoulder.x + s * sin(a) * 34, y: shoulder.y - cos(a) * 34)
            g.setStrokeColor(outline.cgColor); g.setLineWidth(9)
            g.move(to: shoulder); g.addLine(to: hand); g.strokePath()
            Draw.ellipse(g, hand.x, hand.y, 14, 14, fill: body, stroke: outline)
        }
        g.restoreGState()

        // Zzz when asleep
        if awake < 0.4 {
            for k in 0..<3 {
                let ph = CGFloat((t * 0.45 + Double(k) / 3).truncatingRemainder(dividingBy: 1))
                Draw.text("z", at: CGPoint(x: 135 + ph * 30, y: 150 + ph * 45), size: 12 + ph * 10,
                          color: NSColor(hex: 0x8b8e93, alpha: (1 - ph) * (1 - awake * 2.5)))
            }
        }

        // Music notes
        notes.removeAll { t - $0.born > 1.6 }
        for n in notes {
            let age = CGFloat(t - n.born)
            Draw.text(n.glyph, at: CGPoint(x: n.x + n.vx * age + sin(age * 6) * 4, y: n.y + age * 50),
                      size: 22, color: n.color.withAlphaComponent(1 - age / 1.6))
        }
    }
}
