#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

/// Iconic retro pixel-art karate dancer skin. Clean silhouette, zero outlines, attached to solved joints.
final class Visor: RiggedPet {
    static let id = "visor", displayName = "Visor", author = "Dance Pet"
    static let rig = CharacterRig.biped

    private static let pixelWidth = 64
    private static let pixelHeight = 80

    private let canvas = CGContext(
        data: nil,
        width: Visor.pixelWidth,
        height: Visor.pixelHeight,
        bitsPerComponent: 8,
        bytesPerRow: Visor.pixelWidth * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    private let white = NSColor(hex: 0xFFFFFF).cgColor
    private let offWhite = NSColor(hex: 0xEAEFF6).cgColor
    private let coral = NSColor(hex: 0xDE4D5F).cgColor
    private let black = NSColor(hex: 0x000000).cgColor

    private func fillPoly(_ points: [CGPoint], color: CGColor) {
        guard points.count >= 3 else { return }
        canvas.beginPath()
        canvas.addLines(between: points)
        canvas.closePath()
        canvas.setFillColor(color)
        canvas.fillPath()
    }

    private func fillCoords(_ coordinates: [(Double, Double)], color: CGColor) {
        fillPoly(coordinates.map { CGPoint(x: $0.0, y: $0.1) }, color: color)
    }

    private func fillCircle(at p: CGPoint, radius: Double, color: CGColor) {
        canvas.setFillColor(color)
        canvas.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }

    /// Draws a tapered, billowing gi fabric panel between two joints with zero outlines.
    private func fabricSegment(from a: CGPoint, to b: CGPoint, startW: Double, midW: Double, endW: Double,
                               startPad: Double = 0.04, endPad: Double = 0.0, color: CGColor) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(0.001, hypot(dx, dy))
        let nx = -dy / length, ny = dx / length
        func pt(_ t: Double, _ w: Double) -> CGPoint {
            CGPoint(x: a.x + dx * t + nx * w, y: a.y + dy * t + ny * w)
        }
        fillPoly([
            pt(-startPad, startW),
            pt(0.45, midW),
            pt(1.0 + endPad, endW),
            pt(1.0 + endPad, -endW),
            pt(0.45, -midW),
            pt(-startPad, -startW)
        ], color: color)
    }

    private func drawFoot(at tip: CGPoint, side: Double, dance: DanceState) {
        let hips = dance.motion?.body.hips ?? BodyBearing()
        let swivel = dance.motion?.shoeSwivel ?? 0
        let shoe = BodyBearing(yaw: hips.yaw + swivel * 1.36)
        let rawDir = shoe.lateral + side * shoe.frontal * 0.72
        let heel = (side < 0 ? dance.motion?.leftHeel : dance.motion?.rightHeel) ?? 0

        let c = canvas
        c.saveGState()
        c.translateBy(x: tip.x, y: tip.y)

        if abs(rawDir) < 0.22 {
            // Straight-on bare coral foot with clean ankle step.
            let tiltY = -heel * 3.5
            fillCoords([
                (-3.6, 5.5), (3.6, 5.5),
                (4.2, -1.5), (5.8, -2.8 + tiltY),
                (5.5, -5.8 + tiltY), (-5.5, -5.8 + tiltY),
                (-5.8, -2.8 + tiltY), (-4.2, -1.5)
            ], color: coral)
        } else {
            let sign: Double = rawDir >= 0 ? 1.0 : -1.0
            let stretch = 0.78 + 0.30 * min(1.0, abs(rawDir))
            // Lift heel or toe cleanly during Moonwalk / Toe-Heel.
            c.rotate(by: -sign * heel * 0.42)
            c.scaleBy(x: sign * stretch, y: 1.0)
            // Classic bare coral flat pixel foot: visible ankle neck + flat horizontal sole + toe.
            fillCoords([
                (-3.4, 5.8),
                (3.2, 5.8),
                (3.8, -1.5),
                (8.5, -2.2),
                (14.5, -2.5),
                (14.5, -5.8),
                (-4.8, -5.8),
                (-4.8, -2.2),
                (-3.6, -1.5)
            ], color: coral)
        }
        c.restoreGState()
    }

    private func drawHand(_ p: LimbPose) {
        let dx = p.tip.x - p.joint.x, dy = p.tip.y - p.joint.y
        let length = hypot(dx, dy)
        let ux: Double, uy: Double
        if length > 1.0 {
            ux = dx / length
            uy = dy / length
        } else {
            ux = p.limb.side
            uy = -0.3
        }
        // Perpendicular pointing inward/downward for the curled karate thumb/finger silhouette.
        var nx = -uy, ny = ux
        if ny > 0 { nx = -nx; ny = -ny }

        func pt(_ along: Double, _ across: Double) -> CGPoint {
            CGPoint(x: p.tip.x + ux * along + nx * across, y: p.tip.y + uy * along + ny * across)
        }

        // Sleek bare coral karate hand: wrist cuff -> tapered blade -> subtle curled thumb.
        fillPoly([
            pt(-2.5, -3.0),
            pt(4.5, -3.4),
            pt(11.8, -2.2),
            pt(12.4, 1.0),
            pt(8.2, 2.4),
            pt(6.2, 5.4),
            pt(3.2, 4.8),
            pt(2.0, 2.4),
            pt(-2.5, 2.8)
        ], color: coral)
    }

    private func drawLeg(_ p: LimbPose, far: Bool, hips: BodyBearing, dance: DanceState) {
        let fabric = (far && abs(hips.lateral) > 0.22) ? offWhite : white
        // Bare coral foot below the crisp ankle cuff.
        drawFoot(at: p.tip, side: p.limb.side, dance: dance)
        // Wide baggy karate thighs tapering smoothly down to crisp white ankle cuffs.
        fillCircle(at: p.start, radius: 12.0, color: fabric)
        fabricSegment(from: p.start, to: p.joint, startW: 12.8, midW: 13.5, endW: 10.2, startPad: 0.05, color: fabric)
        fillCircle(at: p.joint, radius: 10.0, color: fabric)
        fabricSegment(from: p.joint, to: p.tip, startW: 10.2, midW: 10.5, endW: 5.8, startPad: 0.02, endPad: -0.08, color: fabric)
    }

    private func drawArm(_ p: LimbPose, far: Bool, ribs: BodyBearing) {
        let fabric = (far && abs(ribs.lateral) > 0.22) ? offWhite : white
        // Bare coral karate hand extending cleanly from the white sleeve cuff.
        drawHand(p)
        // Seamless white gi sleeve from broad shoulder to tapered wrist cuff.
        fillCircle(at: p.start, radius: 9.2, color: fabric)
        fabricSegment(from: p.start, to: p.joint, startW: 9.0, midW: 8.8, endW: 7.4, startPad: 0.05, color: fabric)
        fillCircle(at: p.joint, radius: 7.2, color: fabric)
        fabricSegment(from: p.joint, to: p.tip, startW: 7.2, midW: 6.8, endW: 5.0, startPad: 0.02, endPad: -0.04, color: fabric)
    }

    private func drawFloorShadow(pose: RigPose, dance d: DanceState) {
        // Hide the local ground shadow when RiggedPet rotates the stage for floorwork (.worm, .kickout).
        guard pose.stage.isIdentity else { return }
        let feet = pose.limbs.filter { $0.limb.role == .foot }
        guard feet.count >= 2 else { return }
        let minX = min(feet[0].tip.x, feet[1].tip.x)
        let maxX = max(feet[0].tip.x, feet[1].tip.x)
        let midX = (minX + maxX) * 0.5
        let lowestY = min(feet[0].tip.y, feet[1].tip.y)
        let lift = max(0.0, lowestY - 13.0)
        let span = min(96.0, max(54.0, (maxX - minX) + 18.0))
        let height = 7.5
        let alpha = 0.58 * max(0.25, 1.0 - lift / 60.0)
        canvas.setFillColor(NSColor(hex: 0x000000, alpha: alpha).cgColor)
        canvas.fillEllipse(in: CGRect(x: midX - span * 0.5, y: 7.5 - height * 0.5, width: span, height: height))
    }

    private func drawEye(at worldPoint: CGPoint, dance d: DanceState) {
        let px = Double(PetCanvas.size.width) / Double(Self.pixelWidth)
        canvas.setFillColor(black)
        if d.isBooped {
            // Expressive 1x2 wide/alert pixel eye on boop (wakes even when booped asleep).
            let gx = floor(worldPoint.x / px) * px
            let gy = floor((worldPoint.y - px * 0.5) / px) * px
            canvas.fill(CGRect(x: gx, y: gy, width: px, height: px * 2.0))
        } else if d.isAsleep {
            // Razor-sharp 2x1 horizontal blink/sleep line.
            let gx = floor((worldPoint.x - px * 0.5) / px) * px
            let gy = floor(worldPoint.y / px) * px
            canvas.fill(CGRect(x: gx, y: gy, width: px * 2.0, height: px))
        } else {
            // Single razor-sharp 1x1 pixel eye matching the Karateka reference.
            let gx = floor(worldPoint.x / px) * px
            let gy = floor(worldPoint.y / px) * px
            canvas.fill(CGRect(x: gx, y: gy, width: px, height: px))
        }
    }

    private func drawHead(pose: RigPose, dance d: DanceState) {
        let c = canvas
        let collar = CGPoint(x: 101, y: 156).applying(pose.chest)
        let angle = atan2(pose.chest.b, pose.chest.a)
        let gaze = pose.body.head

        var headTransform = CGAffineTransform(translationX: collar.x, y: collar.y)
            .rotated(by: angle)
            .translatedBy(x: -101, y: -156 - d.landing * 2.5)
        if gaze.mirrored {
            headTransform = headTransform.translatedBy(x: 202, y: 0).scaledBy(x: -1, y: 1)
        }

        c.saveGState()
        // Rigidly anchored at the displaced collar so the head keeps its sleek
        // retro proportions during chest shear, isolations, and spins.
        c.concatenate(headTransform)

        var eyeLocal: CGPoint?
        switch gaze.aspect {
        case 0:
            // Iconic Karateka head: sleek white hood on back & bold flat sweeping top crest,
            // clean coral-red face extending to the front edge, single crisp pixel eye.
            fillCoords([
                (89, 155), (88, 190), (92, 195), (116, 195),
                (116, 189), (113, 187), (113, 161), (108, 155)
            ], color: white)
            fillCoords([
                (99, 187), (113, 187), (113, 162), (107, 157), (99, 159)
            ], color: coral)
            eyeLocal = CGPoint(x: 106.5, y: 181.5)
        case 1:
            // Front-quarter facing right: clean vertical coral face & sweeping flat brow crest.
            fillCoords([
                (88, 155), (87, 190), (91, 195), (117, 195),
                (117, 189), (114, 187), (114, 161), (108, 155)
            ], color: white)
            fillCoords([
                (100, 187), (114, 187), (114, 162), (108, 157), (100, 159)
            ], color: coral)
            eyeLocal = CGPoint(x: 108.5, y: 181.5)
        case 2:
            // Profile facing right: crisp sweeping flat top crest & sleek profile face.
            fillCoords([
                (88, 155), (87, 190), (91, 195), (118, 195),
                (118, 189), (115, 187), (115, 161), (107, 155)
            ], color: white)
            fillCoords([
                (101, 187), (115, 187), (115, 162), (108, 157), (101, 160)
            ], color: coral)
            eyeLocal = CGPoint(x: 110.5, y: 181.5)
        case 3:
            // Back-quarter: sleek white hood with subtle cool off-white back contour & slim coral cheek sliver.
            fillCoords([
                (88, 155), (87, 190), (91, 195), (115, 195),
                (116, 188), (114, 160), (107, 155)
            ], color: white)
            fillCoords([
                (89, 160), (88, 187), (95, 187), (95, 158)
            ], color: offWhite)
            fillCoords([
                (112, 184), (116, 182), (116, 167), (112, 165)
            ], color: coral)
        default:
            // Full back view: clean white martial-arts hood silhouette.
            fillCoords([
                (88, 155), (87, 190), (92, 195), (112, 195),
                (116, 190), (115, 155)
            ], color: white)
            fillCoords([
                (91, 163), (112, 163), (112, 158), (91, 158)
            ], color: offWhite)
        }

        c.restoreGState()

        if let eyeLocal {
            drawEye(at: eyeLocal.applying(headTransform), dance: d)
        }
    }

    private func drawBelt(hips: BodyBearing, body: BodyMovement, dance d: DanceState) {
        // Thin crisp horizontal black belt snugly tied right at the waist.
        fillCoords([
            (86.5, 108.0), (113.5, 108.0),
            (113.5, 104.0), (86.5, 104.0)
        ], color: black)

        // Two slender black belt tails hanging down over the front of the white pants (hidden on back views).
        guard hips.aspect <= 2 else { return }

        let knotX: Double
        switch hips.aspect {
        case 0: knotX = 102.0
        case 1: knotX = 105.5
        default: knotX = 109.5
        }

        let motionWeight = d.motion?.weight ?? 0
        let sway = motionWeight * 4.5 + body.hipRoll * 12.0 + (hips.mirrored ? -1.0 : 1.0) * hips.lateral * 1.8

        // Compact knot right under the belt band.
        fillCoords([
            (knotX - 3.0, 105.0), (knotX + 3.0, 105.0),
            (knotX + 2.6, 101.2), (knotX - 2.6, 101.2)
        ], color: black)

        // Left belt tail: slender 1-pixel ribbon curving slightly outward-left.
        let leftTipX = knotX - 9.8 + sway
        fillCoords([
            (knotX - 3.6, 102.0), (knotX - 0.8, 102.0),
            (leftTipX + 2.9, 82.5), (leftTipX, 82.5)
        ], color: black)

        // Right belt tail: slender 1-pixel ribbon with a crisp white gap between the two tails.
        let rightTipX = knotX + 2.6 + sway * 0.7
        fillCoords([
            (knotX + 1.4, 102.0), (knotX + 4.2, 102.0),
            (rightTipX + 2.8, 80.0), (rightTipX, 80.0)
        ], color: black)
    }

    func draw(in g: CGContext, pose: RigPose, dance d: DanceState) {
        let c = canvas
        c.saveGState()
        c.clear(CGRect(x: 0, y: 0, width: Self.pixelWidth, height: Self.pixelHeight))
        c.scaleBy(x: Double(Self.pixelWidth) / Double(PetCanvas.size.width),
                  y: Double(Self.pixelHeight) / Double(PetCanvas.size.height))
        c.setShouldAntialias(false)

        let ribs = pose.body.ribs
        let hips = pose.body.hips

        func mirror(_ bearing: BodyBearing) {
            if bearing.mirrored {
                c.translateBy(x: 200, y: 0)
                c.scaleBy(x: -1, y: 1)
            }
        }

        // 1. Subtle flat dark oval floor shadow anchored beneath the feet.
        drawFloorShadow(pose: pose, dance: d)

        // 2. Far leg & far arm behind the body.
        for leg in pose.limbs where leg.limb.role == .foot && leg.limb.side != hips.nearSide {
            drawLeg(leg, far: true, hips: hips, dance: d)
        }
        for arm in pose.limbs where arm.limb.role == .hand && arm.limb.side != ribs.nearSide {
            drawArm(arm, far: true, ribs: ribs)
        }

        // 3. Near leg.
        for leg in pose.limbs where leg.limb.role == .foot && leg.limb.side == hips.nearSide {
            drawLeg(leg, far: false, hips: hips, dance: d)
        }

        // 4. White karate gi hips / upper trousers (seamless, no outline, no black diaper).
        c.saveGState()
        c.concatenate(pose.torso)
        mirror(hips)
        let fullness = max(0.0, -hips.frontal) * max(0.0, pose.body.seatDepth)
        c.translateBy(x: 100, y: 107)
        c.scaleBy(x: 1.0 + 0.65 * fullness, y: 1.0 + 0.85 * fullness)
        c.translateBy(x: -100, y: -107)
        let seat = abs(hips.lateral) * (4.0 + 28.0 * max(0.0, pose.body.seatDepth))
        fillCoords([
            (85.5, 108), (114.5, 108),
            (122, 96), (119, 86),
            (105, 84), (95, 84),
            (80 - seat, 88), (78 - seat, 97)
        ], color: white)
        c.restoreGState()

        // 5. White karate gi jacket torso: broad confident shoulders tapering cleanly into the waist.
        c.saveGState()
        c.concatenate(pose.chest)
        mirror(ribs)
        fillCoords([
            (86.5, 104), (82.5, 134), (77.5, 149),
            (87, 158), (114, 158), (123.5, 151),
            (119.5, 134), (113.5, 104)
        ], color: white)
        // Subtle off-white karate gi lapel (front) and center-back seam (back) so torso rotation reads clearly.
        if ribs.aspect <= 1 {
            let cx = ribs.aspect == 0 ? 100.5 : 105.0
            // Left lapel descending to the V-apex and wrapping over toward the belt.
            fillCoords([
                (cx - 11.5, 157.5), (cx - 7.0, 157.5),
                (cx + 3.0, 127.0), (cx - 1.5, 127.0)
            ], color: offWhite)
            // Right lapel descending into the V-apex.
            fillCoords([
                (cx + 7.0, 157.5), (cx + 11.5, 157.5),
                (cx + 2.5, 129.0), (cx - 1.5, 129.0)
            ], color: offWhite)
            // Lower crossover fold from V-apex down to the black belt.
            fillCoords([
                (cx - 1.5, 128.0), (cx + 2.5, 128.0),
                (cx + 6.5, 107.0), (cx + 2.5, 107.0)
            ], color: offWhite)
        } else if ribs.aspect >= 3 {
            let cx = ribs.aspect == 4 ? 100.5 : 95.0
            // Subtle center-back vertical gi seam + shoulder yoke.
            fillCoords([
                (cx - 2.0, 156.5), (cx + 2.0, 156.5),
                (cx + 2.0, 107.0), (cx - 2.0, 107.0)
            ], color: offWhite)
            fillCoords([
                (85.0, 154.5), (116.0, 154.5),
                (116.0, 150.5), (85.0, 150.5)
            ], color: offWhite)
        } else {
            // Side profile: subtle cool back-edge shading so front vs back reads cleanly mid-turn.
            fillCoords([
                (82.5, 107.0), (87.0, 107.0),
                (83.5, 151.0), (79.0, 149.0)
            ], color: offWhite)
        }
        c.restoreGState()

        // 6. Thin black martial-arts belt & swaying tails tied snugly at the waist.
        c.saveGState()
        c.concatenate(pose.torso)
        mirror(hips)
        drawBelt(hips: hips, body: pose.body, dance: d)
        c.restoreGState()

        // 7. Sleek martial-arts head & hood.
        drawHead(pose: pose, dance: d)

        // 8. Near arm in front of the torso.
        for arm in pose.limbs where arm.limb.role == .hand && arm.limb.side == ribs.nearSide {
            drawArm(arm, far: false, ribs: ribs)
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
