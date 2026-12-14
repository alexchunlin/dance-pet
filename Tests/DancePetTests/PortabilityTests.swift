#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#elseif canImport(Glibc)
import Glibc
#endif
import XCTest
@testable import DancePet

final class PortabilityTests: XCTestCase {
    func testEveryPetDrawsNonEmptyTransparentFramesAcrossSnapshotPoses() throws {
        XCTAssertGreaterThanOrEqual(PetRegistry.all.count, 4)
        for type in PetRegistry.all {
            for (poseName, dance) in Snapshots.poses {
                let pet = type.init()
                var beatState = dance
                beatState.sinceBeat = 0
                pet.beat(beatState)

                let encoded = try XCTUnwrap(PartySprite.encode { g in
                    dance.drawChoreography(in: g, articulated: pet.animatesBody(for: dance.move)) { state in
                        pet.draw(in: g, dance: state)
                    }
                }, "Failed to encode \(type.id) in pose \(poseName)")

                let image = try XCTUnwrap(PartySprite.decode(encoded), "Failed to decode \(type.id) in pose \(poseName)")
                #if canImport(Cocoa)
                let rgba = try XCTUnwrap(image.dataProvider?.data) as Data
                #elseif os(Windows) || os(Linux)
                let rgba = try XCTUnwrap(image.copyRGBA())
                #endif

                XCTAssertEqual(rgba.count, PartySprite.byteCount)
                var transparentPixels = 0
                var opaquePixels = 0
                for idx in stride(from: 3, to: rgba.count, by: 4) {
                    let a = rgba[idx]
                    if a == 0 { transparentPixels += 1 }
                    if a >= 200 { opaquePixels += 1 }
                }
                XCTAssertGreaterThan(transparentPixels, 100, "\(type.id) \(poseName) should have transparent background")
                XCTAssertGreaterThan(opaquePixels, 100, "\(type.id) \(poseName) should have visible artwork")
            }
        }
    }

    func testAffineTransformMath() {
        let p = CGPoint(x: 10, y: 20)
        XCTAssertEqual(p.applying(.identity), p)

        let translate = CGAffineTransform(translationX: 5, y: -3)
        let ptT = p.applying(translate)
        XCTAssertEqual(ptT.x, 15, accuracy: 1e-9)
        XCTAssertEqual(ptT.y, 17, accuracy: 1e-9)

        let scale = CGAffineTransform(scaleX: 2, y: 0.5)
        let ptS = p.applying(scale)
        XCTAssertEqual(ptS.x, 20, accuracy: 1e-9)
        XCTAssertEqual(ptS.y, 10, accuracy: 1e-9)

        let rot90 = CGAffineTransform(rotationAngle: .pi / 2)
        let ptR = CGPoint(x: 1, y: 0).applying(rot90)
        XCTAssertEqual(ptR.x, 0, accuracy: 1e-9)
        XCTAssertEqual(ptR.y, 1, accuracy: 1e-9)

        // CoreGraphics chaining convention: translate(100, 50).rotated(pi/2).scaled(2, 1).translated(-100, -50)
        let chained = CGAffineTransform(translationX: 100, y: 50)
            .rotated(by: .pi / 2)
            .scaledBy(x: 2, y: 1)
            .translatedBy(x: -100, y: -50)
        // Applying to pivot (100, 50) keeps pivot fixed.
        let pivot = CGPoint(x: 100, y: 50).applying(chained)
        XCTAssertEqual(pivot.x, 100, accuracy: 1e-9)
        XCTAssertEqual(pivot.y, 50, accuracy: 1e-9)

        // Applying to (105, 50): offset (+5, 0) -> scale (+10, 0) -> rot90 (0, +10) -> (100, 60).
        let shifted = CGPoint(x: 105, y: 50).applying(chained)
        XCTAssertEqual(shifted.x, 100, accuracy: 1e-9)
        XCTAssertEqual(shifted.y, 60, accuracy: 1e-9)

        // Concatenation order: p.applying(t1.concatenating(t2)) == p.applying(t1).applying(t2).
        let combined = scale.concatenating(rot90).concatenating(translate)
        let stepByStep = p.applying(scale).applying(rot90).applying(translate)
        let direct = p.applying(combined)
        XCTAssertEqual(direct.x, stepByStep.x, accuracy: 1e-9)
        XCTAssertEqual(direct.y, stepByStep.y, accuracy: 1e-9)

        // Inverse restores original point.
        let inv = chained.inverted()
        let roundTrip = shifted.applying(inv)
        XCTAssertEqual(roundTrip.x, 105, accuracy: 1e-9)
        XCTAssertEqual(roundTrip.y, 50, accuracy: 1e-9)
    }

    func testAudioAnalyzerDetectsEnergyAndBeats() {
        let analyzer = AudioAnalyzer()
        let state = AudioState()
        let sampleRate = 48_000.0

        // Feed initial silence so reference floor settles.
        let silence = [Float](repeating: 0, count: 4096)
        silence.withUnsafeBufferPointer { buf in
            analyzer.ingest(
                left: buf.baseAddress!, leftStride: 1,
                right: buf.baseAddress!, rightStride: 1,
                frames: buf.count, sampleRate: sampleRate, state: state
            )
        }
        XCTAssertEqual(state.snapshot().beats, 0)

        // Feed a strong 65 Hz kick burst (lowBass band: 45-110 Hz).
        var left = [Float](repeating: 0, count: 4096)
        var right = [Float](repeating: 0, count: 4096)
        for i in 0..<4096 {
            let t = Double(i) / sampleRate
            let sample = Float(0.85 * sin(2 * .pi * 65.0 * t))
            left[i] = sample
            right[i] = sample
        }
        left.withUnsafeBufferPointer { lBuf in
            right.withUnsafeBufferPointer { rBuf in
                analyzer.ingest(
                    left: lBuf.baseAddress!, leftStride: 1,
                    right: rBuf.baseAddress!, rightStride: 1,
                    frames: lBuf.count, sampleRate: sampleRate, state: state
                )
            }
        }

        let snap = state.snapshot()
        XCTAssertGreaterThan(snap.level, 0.2)
        XCTAssertGreaterThan(snap.bass, 0.3)
        XCTAssertGreaterThan(snap.kick, 0.2)
        XCTAssertGreaterThanOrEqual(snap.beats, 1)
    }
}
