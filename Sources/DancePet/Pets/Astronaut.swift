#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

/// A little EVA suit with a greenhouse growing through its broken faceplate.
final class Astronaut: RiggedPet {
    static let id = "astronaut", displayName = "Orbit Sprout", author = "Dance Pet"
    static let rig = CharacterRig(limbs: [
        RigLimb(.foot, 84, 57, 77, 12, 26, 26, bend: -1, side: -1),
        RigLimb(.foot, 115, 57, 126, 12, 26, 26, bend: 1, side: 1),
        RigLimb(.hand, 67, 94, 44, 51, 27, 26, bend: 1, side: -1, restJointDepth: 40),
        RigLimb(.hand, 133, 94, 156, 51, 27, 26, bend: -1, side: 1, restJointDepth: 40)
    ])

    // k outline, w ivory ceramic, s shadow, a safety orange, v/b/g visor glass,
    // i ice-blue fracture, p fractured seal, l/m/h leaf shadow, green and light.
    private static let colors: [Character: UInt32] = [
        "k": 0x20243a, "w": 0xf7edd5, "s": 0xb2b5b3, "a": 0xe88745,
        "v": 0x22334e, "b": 0x385c71, "g": 0x609194, "i": 0xc8eece,
        "p": 0x343043, "l": 0x245642, "m": 0x62ad57, "h": 0xc8e976
    ]

    // Each view sits on the collar. The seal column anchors the sprout to the crack.
    private static let helmets: [(rows: [String], seal: Int)] = [
        ([
            "......kkkkpkk.....", "....kwwwwwkkwwk...", "...kwwwswwkkkwwk..",
            "..wwkkggbbbibbkwk.", ".kwkgiibbbbvibvksk", ".kskgggbbbbiivvksk",
            "kaskbbbbbbbvivvksk", "kaskbbbbvvivvivksk", "kaskbvvvvvvvvviksk",
            ".kskvvvvvvvvvvvksk", "..wwskkggggkkkss..", "..kwwwsssssssssk..",
            "...kkwwssssskkk...", ".....kkaaakk......",
        ], 10),
        ([
            "......kkkkpkk.....", "....kwwwwskkwsk...", "...kwwwsskkkkwwk..",
            "..wwsskggbbivvkwk.", ".kwssskiigbivvvksk", ".ksssskgbbbivvvksk",
            "kasksskbbbbivvvvss", "kakssskbbvivvvvvss", "kasssskvvvvvvvvvss",
            ".ksssskvvvvvvvvksk", "..wwwsskkgggkkss..", "..kwwwsssssssssk..",
            "...kkwwssssskkk...", ".....kkaaakk......",
        ], 10),
        ([
            "......kkkpkk....", "....kwwwskkwk...", "...kwwwsskkkwk..",
            "..wwwsssskgbivk.", ".kwsskkkssgbivvk", ".kwskaakssgbiivk",
            "kwsskaakssbbiivk", "ksssskksssbbvivk", "ksssssssssvvvvvk",
            ".kswwsssssvvvvkk", "..wwwwssssskkkk.", "..kwwwssssssss..",
            "...kkwwsssskk...", ".....kkaaakk....",
        ], 9),
        ([
            "......kkkpk......", "....kwwwkpkwk....", "...kwwwwkpksswk..",
            "..wwsswwwssssssk.", ".kwsswwwwwskaksvk", ".ksswwwwwwsasakvk",
            "kwsswwwwwwsasakvk", "kssswwwwwsskaksvk", "kssssssssssssssvk",
            ".kskkkkkkkkssssk.", "..wskkkkkkssssk..", "..kwwwssssssskk..",
            "...kkwssssskkk...", ".....kkaaakk.....",
        ], 9),
        ([
            "......kkkpkkk.....", "....kwwwkpkwwsk...", "...kwwwwkpkwwwsk..",
            "..wwswwwwwwwwwssk.", ".kwswwwwssswwwwssk", ".kswwwwswwwswwwsak",
            "kaswwwwswwwswwwsak", "kasswwwwssswwwssak", "kassssssssssssssak",
            ".ksskkkkkkkkkkssk.", "..wwskkkkkkkksss..", "..kwwwsssssssssk..",
            "...kkwwssssskkk...", ".....kkaaakk......",
        ], 9),
    ]
    private static let suit = [
        "...kkkkkkkkk...",
        "..ksawwwwsask..",
        ".kwwawwwwsawsk.",
        ".kwwakkkkkawsk.",
        ".kwwakibbkawsk.",
        ".kwwakaigkawsk.",
        ".kwwakkkkkawsk.",
        "..ksawwwwsask..",
        "..ksssssssssk..",
        "...kkkkaakkk..."
    ]
    private static let suits = [
        suit,
        ["..kkkkkkkkkkk..",".ksaswwwwwsask.","kssakwwwwwsawsk","ksaskwawwwwawsk",
         "ksaskwakkkkawsk","ksaskwakibkawsk","kssskwakggkassk",".ksskwwkkwwssk.",".kssswwsswsssk.","..kkkkkkkkkkk.."],
        [".kkkkkkkkkk..","ksasskwwwwsk.","ksassksawwwsk","ksssskssawssk","kskksskwwsask",
         "ksassskwwsak.","ksassskwwssk.","ksssskwwssk..",".ksskswsssk..","..kkkkkkkk..."],
        ["..kkkkkkkkkkk..",".ksswwwwwwsssk.","ksskkkkkkkkkssk","kskaswwwwsakssk","kskawkkkkwakssk",
         "kskswkasakskssk","kskswwkkwwskssk","kskasssssaskssk",".ksskkkkkkkssk.","..kkkkkkkkkkk.."],
        ["...kkkkkkkkk...","..ksawwwwsask..",".kskkkkkkkkksk.",".kkaswwwwwsakk.",
         ".kkawkkkkkwakk.",".kkswkasakwskk.",".kkswwkkkwwskk.",".kkassssssssakk.",".kskkkkkkkkksk.","..kkkkkkkkkkk.."]
    ]
    private static let seats = [
        [".kkkkkkkkk.","kasswwwssak","kssssaksssk",".ksskkkssk.","..kk...kk.."],
        [".kkkkkkkkk.","kasswwsssak","ksakssssssk",".ksskssssk.","..kk.kkkk.."],
        [".kkkkkkkk..","kasssswwsk.","kssaksssssk","ksssskkssk.",".kkkk..kk.."],
        ["..kkkkkkkkk.",".kasssssssak","ksskkkkssssk","ksskaakssssk",".ksskkssssk","..kkkkkkkk.."],
        [".kkkkkkkkkkk.","kassssassssak","kskkkssskkksk","kssakssskassk",".ksskkskkssk.","..kkkkkkkkk.."]
    ]
    private static let leafLeft = ["llll.....", "lhhmll...", ".lmhhml..", "..llmmml.", "....lllll"]
    private static let leafRight = ["....llll", "..llmhhl", ".lmmhhml", "lmmhmll.", "lllll..."]

    private func grid(_ p: CGPoint) -> (Int, Int) {
        (Int((p.x/5).rounded()), Int((p.y/5).rounded()))
    }

    private func drawLeg(_ leg: LimbPose, heel: Double, view: BodyBearing, on cv: inout PixelCanvas) {
        let fabric: UInt32 = leg.limb.side != view.nearSide ? 0xb2b5b3 : 0xf7edd5
        for (a,b) in [(leg.start,leg.joint),(leg.joint,leg.tip)] {
            let steps = max(1, Int(ceil(hypot(a.x-b.x,a.y-b.y)/2.5)))
            for i in 0...steps {
                let t = Double(i)/Double(steps)
                let (x,y) = grid(CGPoint(x: a.x+(b.x-a.x)*t, y: a.y+(b.y-a.y)*t))
                cv.hline(x-2,x+2,y,0x20243a)
                cv.hline(x-1,x+1,y,fabric)
            }
        }
        let (x,y) = grid(leg.tip)
        let boot: [String]
        if heel < -0.4 {
            boot = ["...kswk", ".ksawwk", "kkkk..."]
        } else {
            switch view.aspect {
            case 1, 2: boot = heel > 0.45 ? ["kssk...", ".ksawk.", "...kkkk"] : ["kssk...", "ksawwwk", "kkkkkkk"]
            case 3, 4: boot = [".kssk.", "kassak", "kkkkkk"]
            default: boot = heel > 0.45 ? ["kssk..", ".kawk.", "..kkkk"] : [".kssk.", "ksawwk", "kkkkkk"]
            }
        }
        cv.sprite(boot, x: x+(view.mirrored ? 2 : -2), top: y+1, mirror: view.mirrored, palette: Self.colors)
    }

    private func drawArm(_ arm: LimbPose, far: Bool, on cv: inout PixelCanvas) {
        let shoulder = arm.start, elbow = arm.joint, wrist = arm.tip
        let sleeve: UInt32 = far ? 0xb2b5b3 : 0xfff2d7
        // Two passes keep a continuous outline around both bent and horizontal sleeves.
        for radius in [2, 1] {
            for (a,b) in [(shoulder, elbow), (elbow, wrist)] {
                let steps = max(1, Int(ceil(hypot(b.x-a.x,b.y-a.y)/2.5)))
                for i in 0...steps {
                    let t = Double(i)/Double(steps)
                    let (x,y) = grid(CGPoint(x: a.x+(b.x-a.x)*t, y: a.y+(b.y-a.y)*t))
                    for row in -radius...radius {
                        let half = abs(row) == radius ? radius-1 : radius
                        cv.hline(x-half,x+half,y+row,radius == 2 ? 0x20243a : sleeve)
                    }
                }
            }
        }
        let (ex,ey) = grid(elbow)
        cv.hline(ex-1,ex+1,ey,0x697889)
        let (x,y) = grid(wrist)
        cv.sprite([".kkk.", "ksssk", "kaaak", "kaaak", ".kkk."],
                  x: x-2, top: y+2, palette: Self.colors)
    }

    func draw(in g: CGContext, pose: RigPose, dance d: DanceState) {
        var cv = PixelCanvas()
        let ribs = pose.body.ribs, hips = pose.body.hips
        let legs = pose.limbs.filter { $0.limb.role == .foot }
        for leg in legs.sorted(by: { $0.limb.side*hips.nearSide < $1.limb.side*hips.nearSide }) {
            let heel = (leg.limb.side < 0 ? d.motion?.leftHeel : d.motion?.rightHeel) ?? 0
            let shoe = BodyBearing(yaw: hips.yaw + (d.motion?.shoeSwivel ?? 0)*1.36)
            drawLeg(leg, heel: heel, view: shoe, on: &cv)
        }
        let arms = pose.limbs.filter { $0.limb.role == .hand }.sorted { $0.limb.side*ribs.nearSide < $1.limb.side*ribs.nearSide }
        let handsInFront = (d.motion?.clapReach ?? 0) > 0.1 || [.sprinkler, .daBlocBoy, .lighterSway].contains(d.move)
        for arm in arms where arm.limb.side != ribs.nearSide && !handsInFront {
            drawArm(arm, far: true, on: &cv)
        }
        let (bodyX,bodyY) = grid(CGPoint(x: 100, y: 103).applying(pose.chest))
        let (hipX, hipY) = grid(CGPoint(x: 100, y: 57).applying(pose.torso))
        func stamp(_ rows: [String], at x: Int, top: Int, bearing: BodyBearing, on cv: inout PixelCanvas) {
            let half = (rows.map(\.count).max() ?? 0)/2
            cv.sprite(rows, x: x + (bearing.mirrored ? half : -half), top: top,
                      mirror: bearing.mirrored, palette: Self.colors)
        }
        let suit = Self.suits[ribs.aspect]
        // Shear the suit between the solved collar and waist, keeping both seams attached.
        for (row, pixels) in suit.enumerated() {
            let t = Double(row)/Double(suit.count-1)
            let x = Int((Double(bodyX) + Double(hipX-bodyX)*t).rounded())
            let y = Int((Double(bodyY) + Double(hipY-bodyY)*t).rounded())
            // Overlap a row at full extension so a one-pixel gap cannot open at the waist.
            stamp([pixels], at: x, top: y, bearing: ribs, on: &cv)
            if row < suit.count-1 { stamp([pixels], at: x, top: y-1, bearing: ribs, on: &cv) }
        }
        let seatX = hipX - Int((pose.body.seatDepth*hips.lateral*6).rounded())
        let seat = Self.seats[hips.aspect]
        let fullness = max(0,-hips.frontal)*max(0,pose.body.seatDepth)
        for (row, pixels) in seat.enumerated() {
            let extra = Int((Double(row)*fullness*1.5).rounded())
            let y = hipY + 2 - row - extra
            if extra > 0 { stamp([pixels], at: seatX, top: y+1, bearing: hips, on: &cv) }
            stamp([pixels], at: seatX, top: y, bearing: hips, on: &cv)
        }

        let prone = d.motion?.floorwork.worm ?? 0
        if prone > 0 {
            cv.render(in: g)
            cv = PixelCanvas()
        }
        let gaze = pose.body.head
        let head = Self.helmets[gaze.aspect]
        let top = bodyY + head.rows.count - 1
        let headX = bodyX + Int((gaze.lateral*1.2).rounded())
        stamp(head.rows, at: headX, top: top, bearing: gaze, on: &cv)
        let half = (head.rows.map(\.count).max() ?? 0)/2
        let root = headX + (head.seal-half)*(gaze.mirrored ? -1 : 1)
        let sway = sin(d.time*2.4)*0.55 + d.awake*(d.motion?.sweep ?? 0)*1.6
        let tip = root + Int(sway.rounded())
        for height in 0...6 {
            let t = Double(height)/6
            let x = root + Int((Double(tip-root)*t*t).rounded())
            cv.set(x,top+height,0x245642)
            cv.set(x+1,top+height,0x91c76a)
        }
        cv.sprite(Self.leafLeft, x: tip-7, top: top+9, palette: Self.colors)
        cv.sprite(Self.leafRight, x: tip+1, top: top+10, palette: Self.colors)
        if prone > 0 {
            // Extend the neck as the chest touches down. The helmet pivots on
            // its collar while the shoulders continue to carry the hand contacts.
            let collar = CGPoint(x: bodyX*5, y: bodyY*5)
            let pitch = atan2(pose.stage.b,pose.stage.a)
            g.saveGState()
            g.translateBy(x: collar.x, y: collar.y)
            g.rotate(by: -pitch*0.76*prone)
            g.translateBy(x: -collar.x, y: -collar.y)
            cv.render(in: g)
            g.restoreGState()
            cv = PixelCanvas()
        }
        for arm in arms where arm.limb.side == ribs.nearSide || handsInFront {
            drawArm(arm, far: false, on: &cv)
        }
        cv.render(in: g)
    }
}
