#if canImport(Accelerate)
import Accelerate
#endif
import Foundation
#if canImport(QuartzCore)
import QuartzCore
#endif
#if os(Windows)
import ucrt
#endif

/// Produces spectral envelopes and transients on the capture queue.
final class AudioAnalyzer {
    private enum Band: Int, CaseIterable {
        case subBass, lowBass, lowMids, lowerMids, upperMids, presence, highs

        static let upperEdges: [Double] = [45, 110, 260, 520, 1800, 4800]
    }

    private static let size = 2048
    #if canImport(Accelerate)
    private let transform = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD)!
    #else
    private let fft = PortableFFT(size: AudioAnalyzer.size)
    #endif
    private let window = (0..<size).map { index in
        Float(0.5 - 0.5 * cos(2 * .pi * Double(index) / Double(size)))
    }
    private var leftRing = [Float](repeating: 0, count: size)
    private var rightRing = [Float](repeating: 0, count: size)
    private var leftWindow = [Float](repeating: 0, count: size)
    private var rightWindow = [Float](repeating: 0, count: size)
    private var real = [Float](repeating: 0, count: size)
    private var imaginary = [Float](repeating: 0, count: size)
    private var writeIndex = 0
    private var remaining = size
    private var sampleRate = 0.0
    private var binBands = [Int](repeating: 0, count: size / 2)
    private var previous = [Double](repeating: 0, count: Band.allCases.count)
    private var reference = [Double](repeating: 0, count: Band.allCases.count)
    private var features = AudioFeatures()
    private var level: Float = 0
    private var lastBeat: CFTimeInterval = -1

    #if canImport(Accelerate)
    deinit { vDSP_DFT_DestroySetup(transform) }
    #endif

    func ingest(
        left: UnsafePointer<Float>, leftStride: Int,
        right: UnsafePointer<Float>, rightStride: Int,
        frames: Int, sampleRate: Double, state: AudioState
    ) {
        guard sampleRate.isFinite, sampleRate > 0 else { return }
        if self.sampleRate != sampleRate {
            self.sampleRate = sampleRate
            for bin in binBands.indices {
                let frequency = Double(bin) * sampleRate / Double(Self.size)
                binBands[bin] = Band.upperEdges.firstIndex { frequency < $0 } ?? Band.highs.rawValue
            }
        }
        for frame in 0..<frames {
            leftRing[writeIndex] = left[frame * leftStride]
            rightRing[writeIndex] = right[frame * rightStride]
            writeIndex = (writeIndex + 1) % Self.size
            remaining -= 1
            if remaining == 0 {
                analyze(state: state)
                remaining = Self.size / 2
            }
        }
    }

    private func analyze(state: AudioState) {
        var totalPower = 0.0
        for index in 0..<Self.size {
            let ringIndex = (writeIndex + index) % Self.size
            let left = leftRing[ringIndex]
            let right = rightRing[ringIndex]
            totalPower += Double(left * left + right * right)
            leftWindow[index] = left * window[index]
            rightWindow[index] = right * window[index]
        }
        #if canImport(Accelerate)
        vDSP_DFT_Execute(transform, leftWindow, rightWindow, &real, &imaginary)
        #else
        fft.forward(inReal: leftWindow, inImag: rightWindow, outReal: &real, outImag: &imaginary)
        #endif

        var power = [Double](repeating: 0, count: Band.allCases.count)
        var spectralPower = 0.0
        var weightedPower = 0.0
        for bin in 1..<(Self.size / 2) {
            // Symmetric bins recover the combined power of the two packed channels.
            let mirror = Self.size - bin
            let energy = Double(real[bin] * real[bin] + imaginary[bin] * imaginary[bin])
                + Double(real[mirror] * real[mirror] + imaginary[mirror] * imaginary[mirror])
            power[binBands[bin]] += energy
            spectralPower += energy
            weightedPower += energy * Double(bin)
        }
        let rms = sqrt(totalPower / Double(2 * Self.size))
        let audible = rms > 0.002
        let normalization = Double(Self.size) * sqrt(0.75)
        let bands = power.map { sqrt($0) / normalization }
        var attack = [Double](repeating: 0, count: bands.count)
        for index in bands.indices {
            let value = bands[index]
            let floor = max(0.0025, reference[index])
            let rise = max(0, value - previous[index])
            attack[index] = min(1, rise / floor * min(1, value / 0.012))
            reference[index] += (value - reference[index]) * (value > reference[index] ? 0.09 : 0.025)
            previous[index] = value
        }
        func amplitude(_ band: Band) -> Double { bands[band.rawValue] }
        func transient(_ band: Band) -> Double { attack[band.rawValue] }

        let kick = transient(.lowBass) * 0.75 + transient(.subBass) * 0.25
        let presenceAttack = transient(.presence)
        let snare = min(transient(.lowMids), presenceAttack) * 0.65 + presenceAttack * 0.35
        let hiHat = transient(.highs) * (0.7 + 0.3 * (1 - transient(.lowBass)))
        let midrangeAttack = transient(.lowerMids) * 0.6 + transient(.upperMids) * 0.4
        let onset = max(kick, snare, hiHat, midrangeAttack)
        let bassEnergy = amplitude(.subBass) * 0.4 + amplitude(.lowBass) + amplitude(.lowMids) * 0.6
        let bass = min(1, bassEnergy * 9)
        let voiceEnergy = amplitude(.lowerMids) * 0.7 + amplitude(.upperMids) + amplitude(.presence) * 0.25
        let vocal = min(1, voiceEnergy * 12) * (1 - onset * 0.4)
        let treble = min(1, (amplitude(.presence) * 0.6 + amplitude(.highs)) * 22)
        let centroid = weightedPower / max(spectralPower, 1e-9) * sampleRate / Double(Self.size)
        let brightness = min(1, sqrt(centroid / 6500))

        func envelope(_ current: Double, _ target: Double, release: Double) -> Double {
            let gated = audible ? target : 0
            return gated > current ? gated : current + (gated - current) * release
        }
        features.kick = envelope(features.kick, kick, release: 0.19)
        features.snare = envelope(features.snare, snare, release: 0.23)
        features.hiHat = envelope(features.hiHat, hiHat, release: 0.27)
        features.bass = envelope(features.bass, bass, release: 0.14)
        features.vocal = envelope(features.vocal, vocal, release: 0.13)
        features.treble = envelope(features.treble, treble, release: 0.2)
        features.onset = envelope(features.onset, onset, release: 0.24)
        features.brightness = envelope(features.brightness, brightness, release: 0.17)

        let target = Float(min(rms * 4, 1))
        level += (target - level) * (target > level ? 0.5 : 0.1)
        let now = CACurrentMediaTime()
        let beat = audible && kick > 0.24 && amplitude(.lowBass) > 0.008 && now - lastBeat > 0.27
        if beat { lastBeat = now }
        state.push(level: level, beat: beat, strength: Float(kick), audible: audible, features: features)
    }
}
