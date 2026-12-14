import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
#if canImport(Accelerate)
import Accelerate
#endif
@testable import DancePet

final class PortableFFTTests: XCTestCase {
    private func naiveForwardDFT(inReal: [Float], inImag: [Float]) -> (real: [Float], imag: [Float]) {
        let n = inReal.count
        var outReal = [Float](repeating: 0, count: n)
        var outImag = [Float](repeating: 0, count: n)
        let twoPiOverN = -2.0 * Double.pi / Double(n)
        for k in 0..<n {
            var sumR = 0.0
            var sumI = 0.0
            for j in 0..<n {
                let angle = twoPiOverN * Double(k * j)
                let c = cos(angle)
                let s = sin(angle)
                let xr = Double(inReal[j])
                let xi = Double(inImag[j])
                sumR += xr * c - xi * s
                sumI += xr * s + xi * c
            }
            outReal[k] = Float(sumR)
            outImag[k] = Float(sumI)
        }
        return (outReal, outImag)
    }

    func testSmallSizesMatchDirectDFT() {
        for size in [2, 8, 16, 64] {
            var inReal = [Float](repeating: 0, count: size)
            var inImag = [Float](repeating: 0, count: size)
            for i in 0..<size {
                let t = Double(i) / Double(size)
                inReal[i] = Float(0.7 * cos(2 * .pi * 3 * t) - 0.35 * sin(2 * .pi * 7 * t) + (i == 2 ? 0.5 : 0))
                inImag[i] = Float(-0.4 * sin(2 * .pi * 5 * t) + 0.25 * cos(2 * .pi * 2 * t) - (i == size - 1 ? 0.3 : 0))
            }

            let expected = naiveForwardDFT(inReal: inReal, inImag: inImag)
            let fft = PortableFFT(size: size)
            var outReal = [Float](repeating: 0, count: size)
            var outImag = [Float](repeating: 0, count: size)
            fft.forward(inReal: inReal, inImag: inImag, outReal: &outReal, outImag: &outImag)

            var maxErr: Float = 0
            for k in 0..<size {
                maxErr = max(maxErr, abs(outReal[k] - expected.real[k]))
                maxErr = max(maxErr, abs(outImag[k] - expected.imag[k]))
            }
            XCTAssertLessThan(maxErr, 1e-4, "Size \(size) max error \(maxErr) exceeded tolerance")
        }
    }

    func testImpulseAndDCResponse() {
        let size = 32
        let fft = PortableFFT(size: size)
        var inReal = [Float](repeating: 0, count: size)
        let inImag = [Float](repeating: 0, count: size)
        inReal[0] = 1.0

        var outReal = [Float](repeating: 0, count: size)
        var outImag = [Float](repeating: 0, count: size)
        fft.forward(inReal: inReal, inImag: inImag, outReal: &outReal, outImag: &outImag)

        for k in 0..<size {
            XCTAssertEqual(outReal[k], 1.0, accuracy: 1e-5)
            XCTAssertEqual(outImag[k], 0.0, accuracy: 1e-5)
        }
    }

    #if canImport(Accelerate)
    func testSize2048MatchesVDSP() throws {
        let size = 2048
        let setup = try XCTUnwrap(vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD))
        defer { vDSP_DFT_DestroySetup(setup) }

        let sampleRate = 48_000.0
        var leftWindow = [Float](repeating: 0, count: size)
        var rightWindow = [Float](repeating: 0, count: size)

        for i in 0..<size {
            let hann = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(size))
            let t = Double(i) / sampleRate
            // Realistic stereo multi-sine (sub-bass, kick, vocal, hi-hat) + impulses
            var left = 0.65 * sin(2 * .pi * 60.0 * t)
                + 0.35 * sin(2 * .pi * 440.0 * t + 0.4)
                + 0.20 * sin(2 * .pi * 6200.0 * t)
            var right = 0.55 * cos(2 * .pi * 82.0 * t)
                + 0.30 * sin(2 * .pi * 1250.0 * t + 1.1)
                + 0.15 * sin(2 * .pi * 9400.0 * t)
            if i == 137 { left += 0.9 }
            if i == 1024 { right -= 0.85 }
            if i == 1511 {
                left -= 0.5
                right += 0.6
            }
            leftWindow[i] = Float(left * hann)
            rightWindow[i] = Float(right * hann)
        }

        var vdspReal = [Float](repeating: 0, count: size)
        var vdspImag = [Float](repeating: 0, count: size)
        vDSP_DFT_Execute(setup, leftWindow, rightWindow, &vdspReal, &vdspImag)

        let fft = PortableFFT(size: size)
        var portableReal = [Float](repeating: 0, count: size)
        var portableImag = [Float](repeating: 0, count: size)
        fft.forward(inReal: leftWindow, inImag: rightWindow, outReal: &portableReal, outImag: &portableImag)

        var maxErr: Float = 0
        for k in 0..<size {
            maxErr = max(maxErr, abs(portableReal[k] - vdspReal[k]))
            maxErr = max(maxErr, abs(portableImag[k] - vdspImag[k]))
        }
        XCTAssertLessThan(maxErr, 1e-3, "Max error vs vDSP_DFT_zop_Execute was \(maxErr)")
    }
    #endif
}
