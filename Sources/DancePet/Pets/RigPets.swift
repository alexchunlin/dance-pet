import Cocoa

private func stroke(_ g: CGContext, _ points: [CGPoint], _ width: Double, _ color: UInt32) {
    g.setStrokeColor(NSColor(hex: color).cgColor)
    g.setLineWidth(width)
    g.beginPath()
    g.addLines(between: points)
    g.strokePath()
}

private func polygon(_ g: CGContext, _ points: [CGPoint], _ color: UInt32) {
    g.setFillColor(NSColor(hex: color).cgColor)
    g.beginPath()
    g.addLines(between: points)
    g.closePath()
    g.fillPath()
}

private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

final class Hound: RiggedPet {
    static let id = "hound", displayName = "Copper Hound", author = "Dance Pet"
    static let rig = CharacterRig.quadruped

    func draw(in g: CGContext, pose: RigPose, dance d: DanceState) {
        g.saveGState()
        defer { g.restoreGState() }
        g.setLineCap(.round)
        g.setLineJoin(.round)
        for (index, leg) in pose.limbs.enumerated() {
            let fur: UInt32 = index < 2 ? 0x87513c : 0xd38850
            stroke(g, [leg.start, leg.joint, leg.tip, point(leg.tip.x+7,leg.tip.y)], 10, fur)
        }
        g.concatenate(pose.torso)
        let view = pose.body.hips
        let side = view.lateral, front = view.frontal
        let rump = 100-33*side
        let neck = 100+31*side
        func tail() {
            stroke(g, [point(rump,94),point(rump-18*side,105),
                       point(rump-29*side+9*front*sin(d.beatPhase*2 * .pi),123+d.hop*9)], 10, 0xc87846)
        }
        func head() {
            Draw.ellipse(g, neck, 121, 44, 46, fill: NSColor(hex: 0xe29c67))
            if front > -0.48 {
                Draw.ellipse(g, neck+17*side, 113, 27+8*abs(side), 16, fill: NSColor(hex: 0xf1c391))
                Draw.ellipse(g, neck+30*side, 117, 10, 8, fill: NSColor(hex: 0x332735))
                for eye in [-1.0,1.0] where eye*side < 0.70 {
                    Draw.ellipse(g, neck+eye*9*front+12*side, 127, 5, d.isAsleep ? 2 : 6, fill: .black)
                }
            }
            for ear in [-1.0,1.0] where ear*side < 0.80 {
                Draw.ellipse(g, neck+ear*18*front-12*side, 118+d.hop*5, 13, 30, fill: NSColor(hex: 0x87513c))
            }
        }
        if front >= 0 { tail() } else { head() }
        Draw.ellipse(g, 100, 92, 47+42*abs(side), 39, fill: NSColor(hex: 0xd38850))
        if front >= 0 { head() } else {
            Draw.ellipse(g, rump, 90, 39, 36, fill: NSColor(hex: 0xc87846))
            tail()
        }
    }
}

final class Finch: RiggedPet {
    static let id = "finch", displayName = "Ribbon Finch", author = "Dance Pet"
    static let rig = CharacterRig.winged

    func draw(in g: CGContext, pose: RigPose, dance d: DanceState) {
        let aqua: UInt32 = 0x37bbac
        let view = pose.body.ribs
        func wing(_ part: LimbPose) {
            polygon(g, [part.start,part.joint,part.tip,point(part.tip.x,part.tip.y-10),
                        point(part.joint.x,part.joint.y-22),point(part.start.x,part.start.y-15)], aqua)
            stroke(g, [part.joint,part.tip], 4, 0x99e4c7)
        }
        for part in pose.limbs where part.limb.role == .foot {
            stroke(g, [part.start,part.joint,part.tip,point(part.tip.x+6*view.lateral,part.tip.y)], 4, 0xc48137)
        }
        for part in pose.limbs where part.limb.role == .wing && part.limb.side != view.nearSide { wing(part) }
        g.saveGState()
        g.concatenate(pose.torso)
        Draw.ellipse(g, 100, 111, 45, 58, fill: NSColor(hex: aqua))
        if view.frontal > 0 {
            Draw.ellipse(g, 100+13*view.lateral, 109, 28*view.frontal, 38, fill: NSColor(hex: 0xe7eaba))
        } else {
            polygon(g, [point(91,103),point(106,104),point(99-15*view.lateral,66)], 0x198e91)
        }
        let head = 100+6*view.lateral
        Draw.ellipse(g, head, 143, 39, 37, fill: NSColor(hex: 0x198e91))
        let beak = head+15*view.lateral
        if view.frontal > -0.65 {
            polygon(g, [point(beak-5*view.frontal,145),point(beak+17*view.lateral,137),
                        point(beak+5*view.frontal,136)], 0xf4b044)
            for side in [-1.0,1.0] where side*view.lateral < 0.78 {
                Draw.ellipse(g, head+side*9*view.frontal+10*view.lateral, 149, 5, d.isAsleep ? 2 : 6, fill: .black)
            }
        }
        g.restoreGState()
        for part in pose.limbs where part.limb.role == .wing && part.limb.side == view.nearSide { wing(part) }
    }
}
