#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

/// A spotted, potted piranha plant that snaps its jaws on the beat.
final class Chomper: Pet {
    static let id = "chomper"
    static let displayName = "Chomper"
    static let author = "alexchunlin"

    init() {}

    func animatesBody(for move: DanceMove) -> Bool { move == .brightSpin }

    func makeRoutine() -> PetRoutine? { PlantGarden() }

    private struct Note { var x, y, vx: Double; var born: Double; var sprite: [String]; var color: UInt32 }
    private var notes: [Note] = []
    private var lastHead = (x: 20, y: 30)

    // Palette
    private let stalk = RigLimb(.stem, 20, 13, 20, 22, 5.8, 6.0, bend: 1, side: 1)
    private let outline: UInt32 = 0x1e1a1d
    private let pot: UInt32 = 0xc4532a, potHi: UInt32 = 0xe2683c, potShade: UInt32 = 0x8f3a1c
    private let soil: UInt32 = 0x4a2e1f, soilHi: UInt32 = 0x6b4430
    private let stem: UInt32 = 0x3fae4a, stemHi: UInt32 = 0x7bd36b, stemShade: UInt32 = 0x2a7a35
    private let head: UInt32 = 0xe53f39, headHi: UInt32 = 0xff6f52, headShade: UInt32 = 0xad2536
    private let lip: UInt32 = 0xffd9ac, lipShade: UInt32 = 0xde9879
    private let mouth: UInt32 = 0x440e25, tongue: UInt32 = 0xe0567a, tooth: UInt32 = 0xfff6dc
    private let shades: UInt32 = 0x161429, shadesHi: UInt32 = 0x38375d, reflection: UInt32 = 0x91d9e8
    private let noteColors: [UInt32] = [0x2f62e8, 0xe03a2f, 0x0f9a66, 0xa45ee0, 0x1a9cc0, 0xd9539a]

    // Sprites (rows top to bottom)
    private let noteA = ["..##", "..#.", "..#.", "###.", "##.."]
    private let noteB = [".####", ".#..#", ".#..#", "##.##", "##.##"]
    private let zSprite = ["####", "..#.", ".#..", "####"]
    private let leafUp = ["......oo", "....oohgo", "..oohggdo", ".ogggddo.", "ogddooo..", ".ooo....."]
    private let leafFlat = ["...oooo..", ".oohhggoo", "oggggggdo", ".oodddoo.", "...ooo..."]
    private let leafDown = ["oooo.....", "ogghoo...", ".oggggoo.", "..odggggo", "...ooodgo", "......oo."]

    private let glasses = [
        ".oooooooo...oooooooo.",
        "offfffffloooffffffffo",
        "ofrrfffflooofrrfffffo",
        "ofrllllll...ofrlllllo",
        ".ollllllo...ollllllo.",
        "..oooooo.....oooooo..",
    ]
    private let upperTeeth = [".ttt...ttt...ttt.", "..t.....t.....t.."]
    private let lowerTeeth = ["....t.......t....", "...ttt.....ttt..."]

    func beat(_ d: DanceState) {
        guard d.awake > 0.5, Double.random(in: 0...1) < 0.4 else { return }
        notes.append(Note(x: Double(lastHead.x) + d.side * 15 - 2, y: Double(lastHead.y) + 5,
                          vx: d.side * Double.random(in: 1...3), born: d.time,
                          sprite: Bool.random() ? noteA : noteB, color: noteColors.randomElement()!))
    }

    func draw(in g: CGContext, dance d: DanceState) {
        // Soft shadow under the pot
        g.setFillColor(NSColor(white: 0, alpha: 0.22).cgColor)
        g.fill(CGRect(x: 45, y: 0, width: 110, height: 5))

        buildFrame(d).render(in: g)
        d.motion?.lighter.draw(in: g, at: leafGrip, time: d.time)

        if d.awake < 0.4 {
            for k in 0..<3 {
                let ph = (d.time * 0.45 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                PixelCanvas.blit(g, zSprite, x: lastHead.x + 7 + Int(ph * 4), top: lastHead.y + 11 + Int(ph * 7),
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

    private var leafGrip = CGPoint.zero

    private func buildFrame(_ d: DanceState) -> PixelCanvas {
        var cv = PixelCanvas()
        drawPot(&cv)

        let spring = min(2, d.hop * (1 + d.level + d.audio.bass) - 2 * d.landing)
        let flinch = d.isBooped ? sin(d.sinceBoop * 45) * (1 - d.sinceBoop / 0.45) : 0
        let stemLength = d.isAsleep ? 7 : 9 + Int(spring.rounded())
        let lean = (1 - d.awake) * 2 + d.side * d.hop * (3 + 2 * d.audio.bass) + flinch * 3 + (d.motion?.lean ?? 0) * d.awake * 2
        let chain = stalk.solve(socket: stalk.socket,
                                target: CGPoint(x: 20 + lean + 6*(d.motion?.body.ribSlide ?? 0), y: 13 + Double(stemLength) + 6*(d.motion?.body.ribLift ?? 0)))
        // Rasterize both solved segments into the pixel grid, including near-horizontal bends.
        let spinFrontal = d.move == .brightSpin ? (d.motion?.body.ribs.frontal ?? 1.0) : 1.0
        for (a, b) in [(chain.start, chain.joint), (chain.joint, chain.tip)] {
            let steps = max(1, Int(ceil(hypot(b.x-a.x, b.y-a.y)*2)))
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let x = Int((a.x+(b.x-a.x)*t).rounded()), y = Int((a.y+(b.y-a.y)*t).rounded())
                cv.hline(x-2, x+1, y, outline)
                if spinFrontal >= 0 {
                    cv.set(x-1, y, stemHi)
                    cv.set(x, y, stem)
                } else {
                    cv.set(x-1, y, stem)
                    cv.set(x, y, stemHi)
                }
            }
        }

        let leafSway = cos(2 * .pi * d.beatPhase)
        let hatFlutter = sin(8 * .pi * d.beatPhase)
        let wristLift = (d.motion?.reference?.rightHand.y ?? -0.6) + 0.6
        let flutter = wristLift*0.45*d.awake + (leafSway + d.audio.hiHat * (hatFlutter - leafSway)) * d.side * d.awake
        let leafPalette: [Character: UInt32] = ["g": stem, "h": stemHi, "d": stemShade, "o": outline]
        let leafCenter = Int(chain.joint.x.rounded())
        let leafTop = Int(chain.joint.y.rounded()) + 1
        let rightLeaf = d.isAsleep ? leafDown : leaf(for: flutter)
        let leftLeaf = d.isAsleep ? leafDown : leaf(for: -flutter)
        leafGrip = CGPoint(x: (leafCenter+8)*5, y: (leafTop-1)*5)
        if d.move == .brightSpin, let ribs = d.motion?.body.ribs {
            let rightNear = ribs.lateral >= 0
            if rightNear {
                drawSpinningLeaf(leftLeaf, center: leafCenter, baseOffset: -2, step: -1, top: leafTop, frontal: ribs.frontal, palette: leafPalette, on: &cv)
                drawSpinningLeaf(rightLeaf, center: leafCenter, baseOffset: 1, step: 1, top: leafTop, frontal: ribs.frontal, palette: leafPalette, on: &cv)
            } else {
                drawSpinningLeaf(rightLeaf, center: leafCenter, baseOffset: 1, step: 1, top: leafTop, frontal: ribs.frontal, palette: leafPalette, on: &cv)
                drawSpinningLeaf(leftLeaf, center: leafCenter, baseOffset: -2, step: -1, top: leafTop, frontal: ribs.frontal, palette: leafPalette, on: &cv)
            }
        } else {
            cv.sprite(rightLeaf, x: leafCenter + 1, top: leafTop, palette: leafPalette)
            cv.sprite(leftLeaf, x: leafCenter - 2, top: leafTop, mirror: true, palette: leafPalette)
        }

        let center = Int(chain.tip.x.rounded())
        let chin = Int(chain.tip.y.rounded()) - 1
        let rebound = min(1, max(0, (d.sinceBeat - 0.055) / 0.13))
        let mouthHeight = min(5, 2.8 + 1.4 * d.level + 2.4 * d.audio.vocal)
        let gape = d.isAsleep || d.isBooped ? 0 : Int((rebound * d.awake * mouthHeight).rounded())
        drawHead(&cv, center: center, chin: chin, gape: gape, dance: d)
        if let motion = d.motion, d.awake > 0.25 {
            switch d.move {
            case .daBlocBoy, .sprinkler, .overheadClap, .lighterSway, .toprock:
                let shoulder = CGPoint(x: center, y: chin+1)
                for side in [-1.0, 1.0] {
                    let hand = side < 0 ? motion.leftHand : motion.rightHand
                    var tip = CGPoint(x: shoulder.x+side*7+hand.x*10, y: shoulder.y+4+hand.y*10)
                    if d.move == .lighterSway && side > 0 {
                        tip.x = shoulder.x+13+hand.x*6
                        tip.y += max(0,hand.y)*11
                    } else if d.move == .overheadClap {
                        let reach = motion.clapReach
                        tip.x += (shoulder.x+side*16*(1-motion.clapContact)-tip.x)*reach
                        tip.y += (Double(chin+22+gape)-tip.y)*reach
                    }
                    tip.x = min(38,max(1,tip.x))
                    tip.y = min(48,max(2,tip.y))
                    drawVine(from: shoulder, to: tip, side: side, on: &cv)
                    if side > 0 { leafGrip = CGPoint(x: tip.x*5, y: tip.y*5) }
                }
            default: break
            }
        }
        return cv
    }

    private func drawVine(from base: CGPoint, to tip: CGPoint, side: Double, on cv: inout PixelCanvas) {
        // Bow the stalk around the jaw so raised leaves keep their silhouette.
        let root = CGPoint(x: base.x+side*6, y: base.y)
        let control = CGPoint(x: base.x+side*21, y: (root.y+tip.y)/2-3)
        for i in 0...32 {
            let t = CGFloat(i)/32, u = 1-t
            let start = u*u, mid = 2*u*t, end = t*t
            let x = Int((start*root.x + mid*control.x + end*tip.x).rounded())
            let y = Int((start*root.y + mid*control.y + end*tip.y).rounded())
            cv.hline(x-1,x+1,y,stemShade)
            cv.set(x,y,stemHi)
        }
        let x = Int(tip.x.rounded()), y = Int(tip.y.rounded())
        cv.hline(x-2,x+2,y,stemShade)
        cv.hline(x-1,x+1,y+1,stemHi)
        cv.set(x,y+2,stem)
    }

    private func drawSpinningLeaf(_ rows: [String], center: Int, baseOffset: Int, step: Int, top: Int,
                                  frontal: Double, palette: [Character: UInt32], on cv: inout PixelCanvas) {
        for (i, row) in rows.enumerated() {
            for (j, ch) in row.enumerated() {
                guard let c = palette[ch] else { continue }
                let localX = Double(baseOffset + step * j)
                let x = center + Int((localX * frontal).rounded())
                cv.set(x, top - i, c)
            }
        }
    }

    private func leaf(for flutter: Double) -> [String] {
        if flutter > 0.3 { return leafUp }
        if flutter < -0.3 { return leafDown }
        return leafFlat
    }

    private func drawHead(_ cv: inout PixelCanvas, center: Int, chin: Int, gape: Int, dance d: DanceState) {
        let view = d.motion?.body.ribs ?? BodyBearing()
        if view.aspect >= 2 {
            let sign = view.mirrored ? -1 : 1
            let cy = chin + 10
            let shell = view.aspect >= 3
            let radius = shell ? 13 : 12
            cv.ellipse(cx: Double(center), cy: Double(cy), rx: Double(radius), ry: 13,
                       rows: (cy-13)...(cy+13), outline)
            cv.ellipse(cx: Double(center), cy: Double(cy), rx: Double(radius-1), ry: 12,
                       rows: (cy-12)...(cy+12), head)
            for (dx,dy) in [(-7,3),(-2,8),(4,-5),(6,6),(-6,-6)] {
                let x = center+dx*sign
                cv.hline(x-1,x+1,cy+dy,tooth)
                cv.hline(x-1,x,cy+dy+1,tooth)
            }
            cv.hline(center-11,center+10,cy+3,shades)
            if view.aspect < 4 {
                let x = center + sign*(shell ? 10 : 6)
                let lens = shell ? [".ooo.","offro",".ooo."] : [".ooooooo.","offrrfffo","ofrfffffo","ofllllllo",".ooooooo."]
                cv.sprite(lens, x: x-(shell ? 1 : 3)*sign, top: cy+5,
                          mirror: sign < 0, palette: ["o":shades,"f":shadesHi,"r":reflection,"l":shades])
            }
            if !shell {
                for y in 0...max(1,gape) {
                    let start = center+sign*(2+y)
                    let end = center+sign*12
                    cv.hline(min(start,end),max(start,end),cy-y-1,y == 0 || y == gape ? lip : mouth)
                }
            }
            lastHead = (center,cy+8)
            return
        }
        let cx = Double(center)
        let lowerLip = chin + 6
        let upperLip = lowerLip + 1 + gape

        cv.ellipse(cx: cx, cy: Double(lowerLip + 1), rx: 12, ry: 8, rows: chin...lowerLip, outline)
        cv.ellipse(cx: cx, cy: Double(lowerLip + 1), rx: 11, ry: 7, rows: chin...lowerLip, headShade)
        cv.ellipse(cx: cx - 0.8, cy: Double(lowerLip + 1), rx: 10, ry: 6, rows: chin...lowerLip, head)
        cv.hline(center - 6, center - 4, chin + 4, tooth)
        cv.set(center - 5, chin + 3, lipShade)
        cv.hline(center + 4, center + 5, chin + 3, tooth)

        for y in (lowerLip + 1)..<upperLip {
            cv.hline(center - 12, center + 11, y, outline)
            cv.hline(center - 11, center + 10, y, mouth)
        }
        if gape >= 4 {
            cv.hline(center - 3, center + 3, lowerLip + 1, tongue)
            cv.sprite(lowerTeeth, x: center - 9, top: lowerLip + 2, palette: ["t": tooth])
            cv.sprite(upperTeeth, x: center - 8, top: upperLip - 1, palette: ["t": tooth])
        }

        cv.ellipse(cx: cx, cy: Double(upperLip), rx: 13, ry: 13, rows: upperLip...(upperLip + 12), outline)
        cv.ellipse(cx: cx, cy: Double(upperLip), rx: 12, ry: 12, rows: upperLip...(upperLip + 11), headShade)
        cv.ellipse(cx: cx - 0.7, cy: Double(upperLip) + 0.6, rx: 11.3, ry: 11.3,
                   rows: (upperLip + 1)...(upperLip + 11), head)
        cv.hline(center - 6, center - 3, upperLip + 10, headHi)
        cv.hline(center - 8, center - 6, upperLip + 9, tooth)
        cv.hline(center - 7, center - 6, upperLip + 10, tooth)
        cv.hline(center + 1, center + 3, upperLip + 10, tooth)
        cv.set(center + 2, upperLip + 11, tooth)
        cv.set(center + 6, upperLip + 8, lip)

        cv.hline(center - 11, center + 10, lowerLip, gape == 0 ? lipShade : lip)
        cv.hline(center - 12, center + 11, upperLip, outline)
        cv.hline(center - 11, center + 10, upperLip + 1, lip)
        if gape > 0 {
            cv.hline(center - 10, center + 9, upperLip, lipShade)
        }

        if view.aspect == 1 {
            let sign = view.mirrored ? -1 : 1
            for y in lowerLip...upperLip+1 {
                let edge = center-11*sign
                let jaw = center-sign*(5+abs(y-lowerLip-2)/2)
                cv.hline(min(edge,jaw),max(edge,jaw),y,headShade)
            }
        }
        let tilt = d.isBooped && Int(d.sinceBoop * 18) % 2 == 0 ? 1 : 0
        let glassesTop = upperLip + 8 + tilt
        let glassesX = center - 10 + Int((view.lateral*3).rounded())
        cv.hline(center - 12, center + 11, glassesTop - 1, shades)
        cv.sprite(glasses, x: glassesX, top: glassesTop, palette: [
            "o": shades, "f": shadesHi, "l": shades, "r": reflection,
        ])
        let beatGlint = d.sinceBeat < 0.18 && d.beatStrength > 0.7
        let hatGlint = d.audio.hiHat > 0.45
        if d.awake > 0.5 && (beatGlint || hatGlint) {
            let sweep = hatGlint ? (d.beatPhase * 4).truncatingRemainder(dividingBy: 1) : d.sinceBeat / 0.18
            let glint = Int(sweep * 5)
            for lens in [glassesX + 2, glassesX + 13] {
                cv.set(lens + glint, glassesTop - 2, tooth)
                cv.set(lens + glint, glassesTop - 3, reflection)
            }
        }

        lastHead = (center, upperLip + 1)
    }
}
