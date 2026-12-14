#if canImport(Accelerate)
import Accelerate
#endif
import Foundation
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
    private static let onsetHistoryCapacity = 384
    private static let localWindowSeconds = 0.55
    private static let combWindowSeconds = 4.2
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
    private var hopDuration = 0.0
    private var binBands = [Int](repeating: 0, count: size / 2)
    private var flatBinStart = 1
    private var flatBinEnd = 2
    private var previous = [Double](repeating: 0, count: Band.allCases.count)
    private var reference = [Double](repeating: 0, count: Band.allCases.count)
    private var features = AudioFeatures()
    private var level: Float = 0

    // Multi-band onset history & comb-filter tempo estimator state (stream-time based).
    private var onsetHistory = [Double](repeating: 0, count: onsetHistoryCapacity)
    private var onsetScratch = [Double](repeating: 0, count: onsetHistoryCapacity)
    private var onsetWriteIndex = 0
    private var onsetCount = 0
    private var framesAnalyzed = 0
    private var streamTime = 0.0
    private var lastBeatStreamTime = -10.0
    private var estimatedInterval = 0.0
    private var rawPulseClarity = 0.0

    #if canImport(Accelerate)
    deinit { vDSP_DFT_DestroySetup(transform) }
    #endif

    func ingest(
        left: UnsafePointer<Float>, leftStride: Int,
        right: UnsafePointer<Float>, rightStride: Int,
        frames: Int, sampleRate: Double, state: AudioState
    ) {
        guard frames > 0, sampleRate.isFinite, (8_000...384_000).contains(sampleRate) else { return }
        if self.sampleRate != sampleRate {
            if self.sampleRate != 0 {
                onsetCount = 0
                onsetWriteIndex = 0
                estimatedInterval = 0
                rawPulseClarity = 0
            }
            self.sampleRate = sampleRate
            hopDuration = Double(Self.size / 2) / sampleRate
            let binHz = sampleRate / Double(Self.size)
            for bin in binBands.indices {
                let frequency = Double(bin) * binHz
                binBands[bin] = Band.upperEdges.firstIndex { frequency < $0 } ?? Band.highs.rawValue
            }
            flatBinStart = max(1, min(Self.size / 2 - 1, Int(ceil(800.0 / binHz))))
            flatBinEnd = min(Self.size / 2, max(flatBinStart + 1, Int(floor(6500.0 / binHz)) + 1))
        }
        for frame in 0..<frames {
            let l = left[frame * leftStride]
            let r = right[frame * rightStride]
            leftRing[writeIndex] = l.isFinite ? l : 0
            rightRing[writeIndex] = r.isFinite ? r : 0
            writeIndex = (writeIndex + 1) % Self.size
            remaining -= 1
            if remaining == 0 {
                analyze(state: state)
                remaining = Self.size / 2
            }
        }
    }

    private func analyze(state: AudioState) {
        streamTime += hopDuration
        framesAnalyzed += 1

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
        var logEnergySum = 0.0
        var arithEnergySum = 0.0
        var flatCount = 0
        for bin in 1..<(Self.size / 2) {
            // Symmetric bins recover the combined power of the two packed channels.
            let mirror = Self.size - bin
            let energy = Double(real[bin] * real[bin] + imaginary[bin] * imaginary[bin])
                + Double(real[mirror] * real[mirror] + imaginary[mirror] * imaginary[mirror])
            power[binBands[bin]] += energy
            spectralPower += energy
            weightedPower += energy * Double(bin)
            if bin >= flatBinStart && bin < flatBinEnd {
                logEnergySum += log(max(energy, 1e-12))
                arithEnergySum += energy
                flatCount += 1
            }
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

        // Timbral descriptors computed from the same FFT pass.
        let flatness: Double
        let flatBandAmplitude: Double
        if flatCount > 0 {
            let meanEnergy = arithEnergySum / Double(flatCount)
            flatBandAmplitude = sqrt(arithEnergySum) / normalization
            if meanEnergy > 1e-9 {
                let geomMean = exp(logEnergySum / Double(flatCount))
                flatness = min(1, max(0, geomMean / meanEnergy))
            } else {
                flatness = 0
            }
        } else {
            flatness = 0
            flatBandAmplitude = 0
        }
        let crunchWeight = min(1, flatBandAmplitude * 24)
        // Compress power-domain Wiener entropy toward magnitude domain so real distorted guitars
        // & crash cymbals score 0.40-0.85 while clean harmonic acoustic chords stay < 0.18.
        let roughnessTarget = min(1, pow(flatness, 0.6) * 1.85 * crunchWeight)

        let subEnergy = amplitude(.subBass) * 1.15 + amplitude(.lowBass) * 0.65
        let totalBody = max(1e-5, subEnergy + amplitude(.lowMids) + amplitude(.lowerMids) + amplitude(.upperMids))
        let subBassTarget = min(1, min(1, subEnergy * 16) * (0.45 + 0.85 * (subEnergy / totalBody)))

        let midEnergy = amplitude(.lowMids) * 0.5 + amplitude(.lowerMids) + amplitude(.upperMids)
        let midShare = midEnergy / max(1e-5, amplitude(.subBass) + amplitude(.lowBass) + midEnergy + amplitude(.presence) + amplitude(.highs))
        let midDensityTarget = min(1, min(1, midEnergy * 11) * (0.4 + 0.9 * midShare))

        // Multi-band onset strength + adaptive local stats (before pushing current hop).
        let onsetFlux = audible ? (0.45 * kick + 0.30 * snare + 0.15 * midrangeAttack + 0.10 * hiHat) : 0.0
        let (localMean, localStd) = localOnsetStats()

        // Push onsetFlux into 4-second circular buffer and periodically update comb-filter tempo.
        onsetHistory[onsetWriteIndex] = onsetFlux
        onsetWriteIndex = (onsetWriteIndex + 1) % Self.onsetHistoryCapacity
        if onsetCount < Self.onsetHistoryCapacity { onsetCount += 1 }
        if !audible {
            rawPulseClarity = 0
        } else if onsetCount >= 48 && framesAnalyzed % 4 == 0 {
            updateCombTempo()
        }

        func envelope(_ current: Double, _ target: Double, release: Double) -> Double {
            let gated = audible ? target : 0
            return gated > current ? gated : current + (gated - current) * release
        }
        func smooth(_ current: Double, _ target: Double, attack: Double, release: Double) -> Double {
            let gated = audible ? target : 0
            let rate = gated > current ? attack : release
            return current + (gated - current) * rate
        }
        features.kick = envelope(features.kick, kick, release: 0.19)
        features.snare = envelope(features.snare, snare, release: 0.23)
        features.hiHat = envelope(features.hiHat, hiHat, release: 0.27)
        features.bass = envelope(features.bass, bass, release: 0.14)
        features.vocal = envelope(features.vocal, vocal, release: 0.13)
        features.treble = envelope(features.treble, treble, release: 0.2)
        features.onset = envelope(features.onset, onset, release: 0.24)
        features.brightness = envelope(features.brightness, brightness, release: 0.17)
        features.subBass = smooth(features.subBass, subBassTarget, attack: 0.30, release: 0.12)
        features.midDensity = smooth(features.midDensity, midDensityTarget, attack: 0.28, release: 0.12)
        features.roughness = smooth(features.roughness, roughnessTarget, attack: 0.20, release: 0.10)
        features.pulseClarity = smooth(features.pulseClarity, rawPulseClarity, attack: 0.18, release: 0.08)

        let target = Float(min(rms * 4, 1))
        level += (target - level) * (target > level ? 0.5 : 0.1)

        // Adaptive phase-locked beat detector using stream sample time.
        let sinceBeat = streamTime - lastBeatStreamTime
        let hasTempo = estimatedInterval > 0 && features.pulseClarity > 0.20
        let minGap = hasTempo ? max(0.24, estimatedInterval * 0.55) : 0.27
        var effectiveThreshold = max(0.18, localMean + 0.85 * localStd)
        var minOnset = 0.20
        if estimatedInterval > 0 && features.pulseClarity > 0.30 {
            let nearestBeatCount = max(1.0, (sinceBeat / estimatedInterval).rounded())
            let phaseErr = abs(sinceBeat - nearestBeatCount * estimatedInterval) / estimatedInterval
            if phaseErr < 0.18 {
                effectiveThreshold *= 0.80
                minOnset *= 0.80
            } else if sinceBeat < estimatedInterval * 0.72 {
                effectiveThreshold *= 1.35
            }
        }
        let strongKick = kick > 0.24 && amplitude(.lowBass) > 0.008
        let strongOnset = onsetFlux > effectiveThreshold && onsetFlux > minOnset
        let beat = audible && sinceBeat >= minGap && (strongKick || strongOnset)
        if beat { lastBeatStreamTime = streamTime }
        let beatStrength = Float(min(1, max(kick, onsetFlux)))
        let reportedTempo = hasTempo ? estimatedInterval : 0
        state.push(
            level: level,
            beat: beat,
            strength: beatStrength,
            audible: audible,
            features: features,
            tempoInterval: reportedTempo
        )
    }

    private func localOnsetStats() -> (mean: Double, std: Double) {
        let targetHops = hopDuration > 0 ? max(12, min(Self.onsetHistoryCapacity, Int((Self.localWindowSeconds / hopDuration).rounded()))) : 24
        let count = min(onsetCount, targetHops)
        guard count > 0 else { return (0, 0) }
        var sum = 0.0
        for offset in 1...count {
            let idx = (onsetWriteIndex - offset + Self.onsetHistoryCapacity) % Self.onsetHistoryCapacity
            sum += onsetHistory[idx]
        }
        let mean = sum / Double(count)
        var variance = 0.0
        for offset in 1...count {
            let idx = (onsetWriteIndex - offset + Self.onsetHistoryCapacity) % Self.onsetHistoryCapacity
            let diff = onsetHistory[idx] - mean
            variance += diff * diff
        }
        return (mean, sqrt(variance / Double(count)))
    }

    private func updateCombTempo() {
        guard hopDuration > 0 else { return }
        let targetWindow = max(48, min(Self.onsetHistoryCapacity, Int((Self.combWindowSeconds / hopDuration).rounded())))
        let n = min(onsetCount, targetWindow)
        guard n >= 48 else { return }

        // Copy circular onset history chronologically into scratch buffer and mean-subtract.
        let start = (onsetWriteIndex - n + Self.onsetHistoryCapacity) % Self.onsetHistoryCapacity
        var mean = 0.0
        for i in 0..<n {
            let value = onsetHistory[(start + i) % Self.onsetHistoryCapacity]
            onsetScratch[i] = value
            mean += value
        }
        mean /= Double(n)

        var zeroLagEnergy = 0.0
        for i in 0..<n {
            let centered = onsetScratch[i] - mean
            onsetScratch[i] = centered
            zeroLagEnergy += centered * centered
        }
        zeroLagEnergy /= Double(n)
        guard zeroLagEnergy > 1e-6 else {
            rawPulseClarity = 0
            return
        }

        let minLag = max(8, Int((60.0 / 185.0 / hopDuration).rounded()))
        let maxLag = min(n - 12, Int((60.0 / 72.0 / hopDuration).rounded()))
        guard minLag <= maxLag else { return }

        func combScore(at lag: Int) -> (score: Double, r1: Double, r2: Double) {
            let count1 = n - lag
            var sum1 = 0.0
            for i in lag..<n {
                sum1 += onsetScratch[i] * onsetScratch[i - lag]
            }
            let r1 = sum1 / Double(count1)

            var r2 = 0.0
            if n - 2 * lag >= 12 {
                let count2 = n - 2 * lag
                var sum2 = 0.0
                for i in (2 * lag)..<n {
                    sum2 += onsetScratch[i] * onsetScratch[i - 2 * lag]
                }
                r2 = sum2 / Double(count2)
            }

            let bpm = 60.0 / (Double(lag) * hopDuration)
            let prior = exp(-0.5 * pow(log2(bpm / 118.0) / 0.55, 2))
            let score = (r1 + 0.5 * r2) * (0.65 + 0.35 * prior)
            return (score, r1, r2)
        }

        var bestLag = minLag
        var bestScore = -Double.infinity
        var bestR1 = 0.0
        var bestR2 = 0.0
        for lag in minLag...maxLag {
            let result = combScore(at: lag)
            if result.score > bestScore {
                bestScore = result.score
                bestLag = lag
                bestR1 = result.r1
                bestR2 = result.r2
            }
        }

        // Sub-hop parabolic refinement for sub-BPM precision.
        var refinedLag = Double(bestLag)
        if bestLag > minLag && bestLag < maxLag {
            let sPrev = combScore(at: bestLag - 1).score
            let sNext = combScore(at: bestLag + 1).score
            let denom = sPrev - 2 * bestScore + sNext
            if denom < -1e-9 {
                let delta = min(0.5, max(-0.5, 0.5 * (sPrev - sNext) / denom))
                refinedLag += delta
            }
        }

        let rawPeriod = min(0.85, max(0.32, refinedLag * hopDuration))
        let periodicCorrelation = max(bestR1, 0.75 * bestR2)
        // Require meaningful onset modulation so steady ambient pads or fade-ins don't falsely lock tempo.
        let modulationWeight = min(1, sqrt(zeroLagEnergy) / 0.045)
        let clarity = min(1, max(0, periodicCorrelation / zeroLagEnergy * 2.2 * modulationWeight))
        rawPulseClarity = clarity

        guard clarity > 0.22 else { return }
        if estimatedInterval <= 0 {
            estimatedInterval = rawPeriod
        } else if clarity > 0.45 {
            if abs(rawPeriod - estimatedInterval) / estimatedInterval > 0.25 {
                estimatedInterval = rawPeriod
            } else {
                estimatedInterval += (rawPeriod - estimatedInterval) * 0.45
            }
        } else {
            var targetPeriod = rawPeriod
            if abs(rawPeriod * 0.5 - estimatedInterval) / estimatedInterval < 0.15, rawPeriod * 0.5 >= 0.32 {
                targetPeriod = rawPeriod * 0.5
            } else if abs(rawPeriod * 2.0 - estimatedInterval) / estimatedInterval < 0.15, rawPeriod * 2.0 <= 0.85 {
                targetPeriod = rawPeriod * 2.0
            }
            estimatedInterval += (targetPeriod - estimatedInterval) * 0.20
        }
        estimatedInterval = min(0.85, max(0.32, estimatedInterval))
    }
}
