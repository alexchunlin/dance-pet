import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import DancePet

/// Checks the pieces that let the same code run on macOS and Linux.
final class PortabilityTests: XCTestCase {
    func testPortableFFTMatchesDirectDFT() {
        let n = 64
        let fft = PortableFFT(size: n)
        let re = (0..<n).map { Float(sin(Double($0) * 0.7) + 0.3 * cos(Double($0) * 2.1)) }
        let im = (0..<n).map { Float(cos(Double($0) * 0.4)) }
        var outRe = [Float](repeating: 0, count: n), outIm = [Float](repeating: 0, count: n)
        fft.execute(re, im, &outRe, &outIm)
        for k in 0..<n {
            var sumRe = 0.0, sumIm = 0.0
            for t in 0..<n {
                let angle = -2 * Double.pi * Double(k * t) / Double(n)
                sumRe += Double(re[t]) * cos(angle) - Double(im[t]) * sin(angle)
                sumIm += Double(re[t]) * sin(angle) + Double(im[t]) * cos(angle)
            }
            XCTAssertEqual(Double(outRe[k]), sumRe, accuracy: 1e-3)
            XCTAssertEqual(Double(outIm[k]), sumIm, accuracy: 1e-3)
        }
    }

    func testTransformsComposeLikeCoreGraphics() {
        let t = CGAffineTransform(translationX: 10, y: 0).rotated(by: .pi / 2).scaledBy(x: 2, y: 1)
        // Scale first, then rotate, then translate.
        let p = CGPoint(x: 1, y: 0).applying(t)
        XCTAssertEqual(p.x, 10, accuracy: 1e-9)
        XCTAssertEqual(p.y, 2, accuracy: 1e-9)
        let back = p.applying(t.inverted())
        XCTAssertEqual(back.x, 1, accuracy: 1e-9)
        XCTAssertEqual(back.y, 0, accuracy: 1e-9)
    }

    func testEveryPetDrawsEveryMove() throws {
        let g = try XCTUnwrap(CGContext(data: nil, width: 200, height: 250, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for type in PetRegistry.all {
            for move in DanceMove.allCases {
                let pet = type.init()
                var score = DanceScore()
                var state = DanceState(time: 0, level: 0.6, awake: 1, beatCount: 0, sinceBeat: 0, beatInterval: 0.5,
                                       beatStrength: 0.9, side: 1, sinceBoop: 99, move: move, moveBlend: 1)
                for frame in 0..<45 {
                    state.time = Double(frame) / 60
                    state.sinceBeat = state.time.truncatingRemainder(dividingBy: 0.5)
                    state.motion = score.advance(seconds: 1.0 / 60, beat: frame % 30 == 0, interval: 0.5, state: state)
                    if frame % 30 == 0 { pet.beat(state) }
                    state.drawChoreography(in: g, articulated: pet.animatesBody(for: move)) { pet.draw(in: g, dance: $0) }
                }
            }
        }
    }
}
