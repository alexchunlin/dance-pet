#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// Shared base for skins on the character rig, such as Sunny: pixel rendering, music particles and shape helpers.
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
