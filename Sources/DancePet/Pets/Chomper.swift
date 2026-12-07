import Cocoa

/// A pixel-art potted chomper plant in sunglasses. Snaps its jaws on every beat.
final class Chomper: Pet {
    static let id = "chomper"
    static let displayName = "Chomper"
    static let author = "alexchunlin"

    init() {}

    private struct Note { var x, y, vx: Double; var born: Double; var sprite: [String]; var color: UInt32 }
    private var notes: [Note] = []
    private var lastHead = (x: 20, y: 30)

    // Palette
    private let outline: UInt32 = 0x1e1a1d
    private let pot: UInt32 = 0xc4532a, potHi: UInt32 = 0xe2683c, potShade: UInt32 = 0x8f3a1c
    private let soil: UInt32 = 0x4a2e1f, soilHi: UInt32 = 0x6b4430
    private let stem: UInt32 = 0x3fae4a, stemHi: UInt32 = 0x7bd36b, stemShade: UInt32 = 0x2a7a35
    private let head: UInt32 = 0x7b3fd0, headHi: UInt32 = 0xa774ee, headShade: UInt32 = 0x55289a
    private let lip: UInt32 = 0xf3e3c3, mouth: UInt32 = 0x4a1028, tongue: UInt32 = 0xe0567a, tooth: UInt32 = 0xffffff
    private let shades: UInt32 = 0x0d0d10, shadesHi: UInt32 = 0x3d4350
    private let noteColors: [UInt32] = [0x2f62e8, 0xe03a2f, 0x0f9a66, 0xa45ee0, 0x1a9cc0, 0xd9539a]

    // Sprites (rows top to bottom)
    private let noteA = ["..##", "..#.", "..#.", "###.", "##.."]
    private let noteB = [".####", ".#..#", ".#..#", "##.##", "##.##"]
    private let zSprite = ["####", "..#.", ".#..", "####"]
    private let leafUp = ["...hgg", ".hggd.", "ggd..."]
    private let leafFlat = [".hhg..", "gggggg", ".dddd."]
    private let leafDown = ["ggh...", ".dggh.", "...dgg"]

    func beat(_ d: DanceState) {
        guard d.awake > 0.5, Double.random(in: 0...1) < 0.4 else { return }
        notes.append(Note(x: Double(lastHead.x) + d.side * 12 - 2, y: Double(lastHead.y) + 10,
                          vx: d.side * Double.random(in: 1...3), born: d.time,
                          sprite: Bool.random() ? noteA : noteB, color: noteColors.randomElement()!))
    }

    func draw(in g: CGContext, dance d: DanceState) {
        // Soft shadow under the pot
        g.setFillColor(NSColor(white: 0, alpha: 0.22).cgColor)
        g.fill(CGRect(x: 45, y: 0, width: 110, height: 5))

        buildFrame(d).render(in: g)

        if d.awake < 0.4 {
            for k in 0..<3 {
                let ph = (d.time * 0.45 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                PixelCanvas.blit(g, zSprite, x: lastHead.x + 7 + Int(ph * 4), top: lastHead.y + 10 + Int(ph * 10),
                                 color: 0x8b8e93, alpha: (1 - ph) * (1 - d.awake * 2.5))
            }
        }

        notes.removeAll { d.time - $0.born > 1.6 }
        for n in notes {
            let age = d.time - n.born
            PixelCanvas.blit(g, n.sprite, x: Int((n.x + n.vx * age).rounded()), top: Int((n.y + age * 9).rounded()),
                             color: n.color, alpha: 1 - age / 1.6)
        }
    }

    private func drawPot(_ cv: inout PixelCanvas) {
        cv.hline(12, 27, 0, outline)
        for y in 1...7 {
            let hw = 8 + (y - 1) / 3
            let l = 20 - hw, r = 19 + hw
            cv.set(l - 1, y, outline); cv.set(r + 1, y, outline)
            cv.hline(l, r, y, pot)
            cv.set(l + 1, y, potHi)
            cv.hline(r - 1, r, y, potShade)
        }
        cv.hline(6, 33, 8, outline)
        for y in 9...11 {
            cv.set(6, y, outline); cv.set(33, y, outline)
            cv.hline(7, 32, y, y == 9 ? potShade : pot)
            cv.hline(8, 9, y, potHi)
        }
        cv.hline(10, 29, 11, soil)
        cv.set(13, 11, soilHi); cv.set(24, 11, soilHi); cv.set(27, 11, soilHi)
        cv.hline(6, 33, 12, outline)
    }

    private func buildFrame(_ d: DanceState) -> PixelCanvas {
        var cv = PixelCanvas()
        let since = d.sinceBeat
        let asleep = d.isAsleep
        let booping = d.isBooped

        drawPot(&cv)

        // Stem: curves toward the sway direction, stretches on the beat, droops when asleep
        let stemBase = 13
        let stemLen = asleep ? 7 : 9 + Int((d.hop * 3).rounded())
        var swayTop = asleep ? 2.0 : d.side * sin(.pi * d.beatPhase) * d.awake * 3
        if booping { swayTop += Int(d.time * 30) % 2 == 0 ? 1 : -1 }
        func shift(_ i: Int) -> Int { let t = Double(i + 1) / Double(stemLen); return Int((swayTop * t * t).rounded()) }
        for i in 0..<stemLen {
            let s = shift(i), y = stemBase + i
            cv.set(18 + s, y, outline); cv.set(21 + s, y, outline)
            cv.set(19 + s, y, stemHi); cv.set(20 + s, y, stem)
        }

        // Leaves flap with the beat
        let wave = sin(2 * .pi * since / d.beatInterval) * d.awake
        let leafPal: [Character: UInt32] = ["g": stem, "h": stemHi, "d": stemShade]
        let ls = shift(2)
        let right = asleep ? leafDown : wave > 0.3 ? leafUp : wave < -0.3 ? leafDown : leafFlat
        let left = asleep ? leafDown : wave < -0.3 ? leafUp : wave > 0.3 ? leafDown : leafFlat
        cv.sprite(right, x: 22 + ls, top: stemBase + 4, palette: leafPal)
        cv.sprite(left, x: 17 + ls, top: stemBase + 4, mirror: true, palette: leafPal)

        // Head
        let cxI = 20 + Int(swayTop.rounded())
        let cx = Double(cxI)
        let by = stemBase + stemLen
        var open = 0
        if !asleep && !booping {
            let target = 1 + 4 * d.level
            open = since < 0.09 ? 0 : Int((target * min(1, (since - 0.09) / 0.12)).rounded())   // CHOMP on the beat
            open = max(0, min(5, open))
        }

        // Lower jaw
        cv.ellipse(cx: cx, cy: Double(by + 6), rx: 9, ry: 7, rows: (by - 1)...(by + 5), outline)
        cv.ellipse(cx: cx, cy: Double(by + 6), rx: 8, ry: 6, rows: by...(by + 5), headShade)
        cv.ellipse(cx: cx - 0.8, cy: Double(by + 6), rx: 7.2, ry: 5.2, rows: (by + 1)...(by + 5), head)
        cv.hline(cxI - 7, cxI + 6, by + 5, lip)

        // Mouth
        let u = by + 6 + open
        for y in (by + 6)..<u {
            cv.set(cxI - 9, y, outline); cv.set(cxI + 8, y, outline)
            cv.hline(cxI - 8, cxI + 7, y, mouth)
        }
        if open >= 3 { cv.hline(cxI - 2, cxI + 1, by + 6, tongue) }
        if open >= 2 {
            for x in [cxI - 6, cxI - 3, cxI + 2, cxI + 5] { cv.set(x, by + 6, tooth) }
            for x in [cxI - 5, cxI - 1, cxI, cxI + 4] { cv.set(x, u - 1, tooth) }
        }

        // Upper jaw
        cv.ellipse(cx: cx, cy: Double(u), rx: 10, ry: 10, rows: u...(u + 9), outline)
        cv.ellipse(cx: cx, cy: Double(u), rx: 9, ry: 9, rows: u...(u + 8), headShade)
        cv.ellipse(cx: cx - 0.8, cy: Double(u) + 0.8, rx: 8.2, ry: 8.2, rows: (u + 1)...(u + 8), head)
        cv.hline(cxI - 7, cxI - 6, u + 7, headHi); cv.set(cxI - 8, u + 6, headHi); cv.set(cxI - 5, u + 8, headHi)
        cv.hline(cxI - 8, cxI + 7, u, open > 0 ? lip : outline)

        // Sunglasses
        cv.hline(cxI - 8, cxI + 7, u + 5, shades)
        cv.hline(cxI - 7, cxI - 2, u + 4, shades); cv.hline(cxI - 7, cxI - 2, u + 3, shades); cv.hline(cxI - 6, cxI - 3, u + 2, shades)
        cv.hline(cxI + 1, cxI + 6, u + 4, shades); cv.hline(cxI + 1, cxI + 6, u + 3, shades); cv.hline(cxI + 2, cxI + 5, u + 2, shades)
        cv.set(cxI - 6, u + 4, shadesHi); cv.set(cxI + 1, u + 4, shadesHi)
        if since < 0.3 && d.beatStrength > 0.75 && !asleep {     // glint sweeps across on big beats
            let k = Int(since / 0.3 * 6)
            cv.set(cxI - 7 + k, u + 4, tooth); cv.set(cxI + 1 + k, u + 4, tooth)
        } else {
            cv.set(cxI - 5, u + 4, tooth); cv.set(cxI + 2, u + 4, tooth)
        }

        lastHead = (cxI, u)
        return cv
    }
}
