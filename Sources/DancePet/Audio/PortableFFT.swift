import Foundation
#if os(Windows)
import ucrt
#endif

/// Pure-Swift radix-2 Cooley-Tukey forward complex DFT matching `vDSP_DFT_zop_Execute`.
///
/// Computes:
/// `X[k] = sum_{n=0}^{N-1} (inReal[n] + i * inImag[n]) * exp(-i * 2 * pi * k * n / N)`
final class PortableFFT {
    let size: Int
    private let bitReversed: [Int]
    private let twiddleCos: [Float]
    private let twiddleSin: [Float]

    init(size: Int) {
        precondition(size >= 2 && (size & (size - 1)) == 0, "PortableFFT size must be a power of 2 >= 2")
        self.size = size

        let bits = size.trailingZeroBitCount
        var reversed = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var x = i
            var r = 0
            for _ in 0..<bits {
                r = (r << 1) | (x & 1)
                x >>= 1
            }
            reversed[i] = r
        }
        self.bitReversed = reversed

        let half = size >> 1
        var cosTable = [Float](repeating: 0, count: half)
        var sinTable = [Float](repeating: 0, count: half)
        let angleStep = -2.0 * Double.pi / Double(size)
        for k in 0..<half {
            let angle = angleStep * Double(k)
            cosTable[k] = Float(cos(angle))
            sinTable[k] = Float(sin(angle))
        }
        self.twiddleCos = cosTable
        self.twiddleSin = sinTable
    }

    func forward(inReal: [Float], inImag: [Float], outReal: inout [Float], outImag: inout [Float]) {
        let n = size
        precondition(inReal.count >= n && inImag.count >= n, "Input buffers must have at least \(n) elements")
        precondition(outReal.count >= n && outImag.count >= n, "Output buffers must have at least \(n) elements")

        bitReversed.withUnsafeBufferPointer { bitRev in
            twiddleCos.withUnsafeBufferPointer { wCos in
                twiddleSin.withUnsafeBufferPointer { wSin in
                    inReal.withUnsafeBufferPointer { ir in
                        inImag.withUnsafeBufferPointer { ii in
                            outReal.withUnsafeMutableBufferPointer { or in
                                outImag.withUnsafeMutableBufferPointer { oi in
                                    for i in 0..<n {
                                        let rev = bitRev[i]
                                        or[i] = ir[rev]
                                        oi[i] = ii[rev]
                                    }

                                    var half = 1
                                    while half < n {
                                        let m = half << 1
                                        let step = n / m
                                        var start = 0
                                        while start < n {
                                            var twiddleIndex = 0
                                            for j in 0..<half {
                                                let wr = wCos[twiddleIndex]
                                                let wi = wSin[twiddleIndex]
                                                twiddleIndex += step

                                                let even = start + j
                                                let odd = even + half
                                                let oddR = or[odd]
                                                let oddI = oi[odd]
                                                let tr = wr * oddR - wi * oddI
                                                let ti = wr * oddI + wi * oddR

                                                let evenR = or[even]
                                                let evenI = oi[even]
                                                or[even] = evenR + tr
                                                oi[even] = evenI + ti
                                                or[odd] = evenR - tr
                                                oi[odd] = evenI - ti
                                            }
                                            start += m
                                        }
                                        half = m
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
