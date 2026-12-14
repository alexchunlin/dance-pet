#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

/// A low-resolution procedural skin. All clothing geometry is attached to solved joints.
final class Visor: RiggedPet {
    static let id = "visor", displayName = "Visor", author = "Dance Pet"
    static let rig = CharacterRig.biped
    private let canvas = CGContext(data: nil, width: 100, height: 125, bitsPerComponent: 8, bytesPerRow: 400,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    private let white = NSColor(hex: 0xfffbf4).cgColor
    private let shadow = NSColor(hex: 0xd5cbd2).cgColor
    private let ink = NSColor(hex: 0x271c31).cgColor
    private let coral = NSColor(hex: 0xe88097).cgColor

    private func piece(_ points: [CGPoint], color: CGColor) {
        canvas.beginPath()
        canvas.addLines(between: points)
        canvas.closePath()
        canvas.setFillColor(color)
        canvas.setStrokeColor(ink)
        canvas.setLineWidth(1.8)
        canvas.drawPath(using: .fillStroke)
    }

    private func cloth(from a: CGPoint, to b: CGPoint, cuff: Double, shoulder: Double, color: CGColor) {
        let length = max(0.001, hypot(b.x-a.x, b.y-a.y))
        let nx = -(b.y-a.y)/length, ny = (b.x-a.x)/length
        func edge(_ t: Double, _ w: Double) -> CGPoint {
            CGPoint(x: a.x+(b.x-a.x)*t+nx*w, y: a.y+(b.y-a.y)*t+ny*w)
        }
        piece([edge(-0.04, shoulder), edge(0.45, shoulder+2), edge(1,cuff),
               edge(1,-cuff), edge(0.55,-shoulder-1), edge(-0.04,-shoulder)], color: color)
    }

    private func limb(_ p: LimbPose, far: Bool, dance: DanceState) {
        let foot = p.limb.role == .foot
        let fabric = far ? shadow : white
        cloth(from: p.start, to: p.joint, cuff: foot ? 8 : 6, shoulder: foot ? 9 : 7, color: fabric)
        cloth(from: p.joint, to: p.tip, cuff: foot ? 5 : 3, shoulder: foot ? 8 : 6, color: fabric)
        // Join the two cloth panels at the knee or elbow.
        let radius = foot ? 6.0 : 4.5
        canvas.setFillColor(fabric)
        canvas.fillEllipse(in: CGRect(x: p.joint.x-radius, y: p.joint.y-radius, width: radius*2, height: radius*2))
        let hips = dance.motion?.body.hips ?? BodyBearing()
        let swivel = dance.motion?.shoeSwivel ?? 0
        let shoe = BodyBearing(yaw: hips.yaw+swivel*1.36)
        let direction = shoe.lateral + p.limb.side*shoe.frontal*0.72
        let heel = (p.limb.side < 0 ? dance.motion?.leftHeel : dance.motion?.rightHeel) ?? 0
        let end = CGPoint(x: p.tip.x + (foot ? direction*(11-6*heel) : (p.tip.x-p.joint.x)*0.17),
                          y: p.tip.y + (foot ? -3-7*heel : (p.tip.y-p.joint.y)*0.17))
        cloth(from: p.tip, to: end, cuff: foot ? 3 : 2, shoulder: foot ? 4 : 3, color: coral)
    }

    func draw(in g: CGContext, pose: RigPose, dance d: DanceState) {
        let c = canvas
        c.saveGState()
        c.clear(CGRect(x: 0, y: 0, width: 100, height: 125))
        c.scaleBy(x: 0.5, y: 0.5)
        c.setShouldAntialias(false)
        c.setLineJoin(.round)
        let ribs = pose.body.ribs, hips = pose.body.hips
        for leg in pose.limbs where leg.limb.role == .foot && leg.limb.side != hips.nearSide {
            limb(leg, far: true, dance: d)
        }
        for arm in pose.limbs where arm.limb.role == .hand && arm.limb.side != ribs.nearSide {
            limb(arm, far: true, dance: d)
        }
        for leg in pose.limbs where leg.limb.role == .foot && leg.limb.side == hips.nearSide {
            limb(leg, far: false, dance: d)
        }

        func silhouette(_ coordinates: [(Double, Double)], _ color: CGColor) {
            piece(coordinates.map { CGPoint(x: $0.0, y: $0.1) }, color: color)
        }
        func mirror(_ bearing: BodyBearing) {
            if bearing.mirrored {
                c.translateBy(x: 200, y: 0)
                c.scaleBy(x: -1, y: 1)
            }
        }
        c.saveGState()
        c.concatenate(pose.chest)
        mirror(ribs)
        silhouette([(88,97),(80,139),(78,150),(94,160),(108,162),(122,154),(118,139),(110,97)], white)
        if ribs.aspect >= 3 {
            silhouette([(80,149),(94,156),(105,155),(119,151),(118,146),(102,150),(82,143)], shadow)
            silhouette([(98,149),(102,149),(104,111),(101,112)], shadow)
        } else if ribs.aspect >= 1 {
            silhouette([(104,158),(115,156),(121,152),(114,137),(110,143)], shadow)
        }
        c.restoreGState()
        c.saveGState()
        // Attach the hood at the displaced collar, but give it a rigid silhouette
        // when the jacket stretches or shears during a chest isolation.
        let collar = CGPoint(x: 101, y: 156).applying(pose.chest)
        c.translateBy(x: collar.x, y: collar.y)
        c.rotate(by: atan2(pose.chest.b, pose.chest.a))
        c.scaleBy(x: hypot(pose.chest.a, pose.chest.b), y: 1)
        c.translateBy(x: -101, y: -156)
        let gaze = pose.body.head
        mirror(gaze)
        // A hood retains its rounded depth even when the jacket turns edge-on.
        c.translateBy(x: 101 + abs(gaze.lateral)*4, y: -d.landing*3)
        c.scaleBy(x: 1 + 0.55*abs(gaze.lateral), y: 1)
        c.translateBy(x: -101, y: 0)
        switch gaze.aspect {
        case 0, 1:
            silhouette([(89,157),(87,180),(92,192),(111,194),(119,188),(118,165),(109,155)], white)
            let x = Double(gaze.aspect)*5
            silhouette([(94+x,182),(114+x,182),(114+x,168),(107+x,161),(97+x,165)], coral)
            c.setFillColor(ink)
            c.fill(CGRect(x: 104+x, y: 176, width: 4, height: d.isAsleep ? 1 : 3))
        case 2:
            silhouette([(89,157),(86,176),(91,190),(106,194),(118,188),(119,180),(124,173),(118,171),(116,161),(105,156)], white)
            silhouette([(112,182),(119,182),(122,174),(116,171),(115,163),(110,166)], coral)
        case 3:
            silhouette([(88,158),(85,179),(92,191),(108,194),(119,187),(120,169),(113,157)], white)
            silhouette([(88,180),(95,184),(111,183),(118,180),(117,177),(94,179),(88,175)], shadow)
            silhouette([(118,179),(121,177),(119,167),(117,169)], coral)
        default:
            silhouette([(88,158),(85,178),(90,190),(101,194),(114,191),(119,180),(116,158),(103,153)], white)
            silhouette([(87,180),(101,184),(118,180),(118,176),(102,179),(87,176)], shadow)
        }
        c.restoreGState()

        c.saveGState()
        c.concatenate(pose.torso)
        mirror(hips)
        // The seat projects farther toward the viewer in a rear stance. Anchor the
        // waistband while the trouser volume moves below it.
        let fullness = max(0, -hips.frontal)*max(0,pose.body.seatDepth)
        c.translateBy(x: 100, y: 107)
        c.scaleBy(x: 1 + 0.70*fullness, y: 1 + 0.96*fullness)
        c.translateBy(x: -100, y: -107)
        let seat = abs(hips.lateral) * (5 + 32*max(0,pose.body.seatDepth))
        silhouette([(84,108),(112,109),(117,97),(114,89),(104,83),(94,85),(83-seat,91),(80-seat,97)], white)
        silhouette([(83,107),(113,108),(115,105),(82,103)], ink)
        if hips.aspect >= 3 {
            silhouette([(85-seat,98),(95,98),(94,91),(88-seat,90)], shadow)
            silhouette([(103,99),(113,99),(112,93),(105,91)], shadow)
        } else if hips.aspect == 2 {
            silhouette([(84-seat,99),(93,100),(92,93),(86-seat,92)], shadow)
        } else {
            silhouette([(98,104),(102,104),(106,88),(103,84),(100,96),(96,87),(93,89)], ink)
        }
        c.restoreGState()
        for arm in pose.limbs where arm.limb.role == .hand && arm.limb.side == ribs.nearSide {
            limb(arm, far: false, dance: d)
        }
        c.restoreGState()
        if let frame = c.makeImage() {
            g.saveGState()
            g.interpolationQuality = .none
            g.draw(frame, in: CGRect(origin: .zero, size: PetCanvas.size))
            g.restoreGState()
        }
    }
}
