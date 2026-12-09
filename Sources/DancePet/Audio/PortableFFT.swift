import Foundation

/// A forward complex FFT with the same inputs and outputs as Accelerate's `vDSP_DFT_zop` setup,
/// for platforms without Accelerate. `size` must be a power of two.
final class PortableFFT {
    let size: Int
    private let cosines: [Float]
    private let sines: [Float]
    private let reversed: [Int]

    init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        cosines = (0..<size / 2).map { Float(cos(-2 * Double.pi * Double($0) / Double(size))) }
        sines = (0..<size / 2).map { Float(sin(-2 * Double.pi * Double($0) / Double(size))) }
        let bits = size.trailingZeroBitCount
        reversed = (0..<size).map { index in
            var out = 0
            for bit in 0..<bits where index & (1 << bit) != 0 { out |= 1 << (bits - 1 - bit) }
            return out
        }
    }

    /// X[k] = Σ (re[n] + i·im[n]) · e^(−2πikn/N), unscaled.
    func execute(_ re: [Float], _ im: [Float], _ outRe: inout [Float], _ outIm: inout [Float]) {
        for index in 0..<size {
            outRe[reversed[index]] = re[index]
            outIm[reversed[index]] = im[index]
        }
        var span = 1
        while span < size {
            let step = size / (span * 2)
            var start = 0
            while start < size {
                for k in 0..<span {
                    let wr = cosines[k * step], wi = sines[k * step]
                    let a = start + k, b = a + span
                    let tr = outRe[b] * wr - outIm[b] * wi
                    let ti = outRe[b] * wi + outIm[b] * wr
                    outRe[b] = outRe[a] - tr
                    outIm[b] = outIm[a] - ti
                    outRe[a] += tr
                    outIm[a] += ti
                }
                start += span * 2
            }
            span *= 2
        }
    }
}
