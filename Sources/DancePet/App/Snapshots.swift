#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

/// Renders pets in fixed poses to PNG files, so you can check a pet (or show it in a PR) without music.
enum Snapshots {
    static let poses: [(name: String, dance: DanceState)] = [
        ("asleep", pose(awake: 0, level: 0, sinceBeat: 5)),
        ("groove", pose(awake: 1, level: 0.5, sinceBeat: 0.25)),
        ("beat", pose(awake: 1, level: 0.9, sinceBeat: 0.03)),
        ("loud", pose(awake: 1, level: 1, sinceBeat: 0.3)),
        ("booped", pose(awake: 1, level: 0.4, sinceBeat: 0.2, sinceBoop: 0.1)),
    ]

    private static func pose(awake: Double, level: Double, sinceBeat: Double, sinceBoop: Double = 99) -> DanceState {
        var state = DanceState(time: 10, level: level, awake: awake, beatCount: 8, sinceBeat: sinceBeat, beatInterval: 0.5,
                   beatStrength: 0.9, side: 1, sinceBoop: sinceBoop)
        var score = DanceScore()
        let frames = 60 + Int(state.beatPhase * 30)
        for i in 0..<frames {
            state.motion = score.advance(seconds: 1.0/60, beat: i.isMultiple(of: 30), interval: 0.5, state: state)
        }
        return state
    }

    static func render(to dir: String, only id: String?) {
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let scale = 2   // retina-sized PNGs
        for type in PetRegistry.all where id == nil || type.id == id {
            for (name, dance) in poses {
                let pet = type.init()
                var beatTime = dance
                beatTime.sinceBeat = 0
                pet.beat(beatTime)     // lets pets spawn their beat effects

                let file = url.appendingPathComponent("\(type.id)-\(name).png")
                #if canImport(Cocoa)
                guard let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(PetCanvas.size.width) * scale,
                    pixelsHigh: Int(PetCanvas.size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let ctx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = ctx
                ctx.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                pet.draw(in: ctx.cgContext, dance: dance)
                ctx.flushGraphics()
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?.write(to: file)
                print(file.path)
                #elseif os(Windows)
                guard let ctx = CGContext(width: Int(PetCanvas.size.width) * scale,
                                          height: Int(PetCanvas.size.height) * scale) else { continue }
                CGContext.withCurrent(ctx) {
                    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                    pet.draw(in: ctx, dance: dance)
                }
                _ = ctx.savePNG(to: file)
                print(file.path)
                #elseif os(Linux)
                guard let ctx = CGContext(data: nil, width: Int(PetCanvas.size.width) * scale,
                                          height: Int(PetCanvas.size.height) * scale, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: nil, bitmapInfo: 0) else { continue }
                ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                pet.draw(in: ctx, dance: dance)
                _ = ctx.writePNG(to: file.path)
                print(file.path)
                #endif
            }
        }
    }
}
