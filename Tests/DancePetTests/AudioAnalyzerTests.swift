import Foundation
#if os(Windows)
import ucrt
#endif
import XCTest
@testable import DancePet

final class AudioAnalyzerTests: XCTestCase {
    private static let sampleRate = 44_100.0

    private struct DeterministicRNG {
        private var state: UInt64 = 0x9E37_79B9_7F4A_7C15

        mutating func nextSigned() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let top = Double((state >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
            return top * 2.0 - 1.0
        }
    }

    private struct MeasuredProfile {
        let beats: Int
        let finalTempoInterval: Double
        let avgSubBass: Double
        let avgMidDensity: Double
        let avgRoughness: Double
        let avgPulseClarity: Double
        let avgKick: Double
        let avgSnare: Double
        let avgHiHat: Double
        let avgBrightness: Double
        let avgBass: Double
        let avgVocal: Double
    }

    private func analyzeTrack(_ mono: [Float]) -> MeasuredProfile {
        let analyzer = AudioAnalyzer()
        let state = AudioState()
        let chunkSize = 1024
        var snapshots: [AudioState.Snapshot] = []
        snapshots.reserveCapacity(mono.count / chunkSize + 1)

        var offset = 0
        while offset < mono.count {
            let count = min(chunkSize, mono.count - offset)
            mono.withUnsafeBufferPointer { buf in
                let ptr = buf.baseAddress!.advanced(by: offset)
                analyzer.ingest(
                    left: ptr, leftStride: 1,
                    right: ptr, rightStride: 1,
                    frames: count, sampleRate: Self.sampleRate, state: state
                )
            }
            snapshots.append(state.snapshot())
            offset += count
        }

        // Measure steady-state averages across the second half of the track.
        let steadyStart = snapshots.count / 2
        let steady = snapshots[steadyStart...]
        let denom = Double(max(1, steady.count))
        let last = snapshots.last ?? state.snapshot()

        return MeasuredProfile(
            beats: last.beats,
            finalTempoInterval: last.tempoInterval,
            avgSubBass: steady.reduce(0) { $0 + $1.subBass } / denom,
            avgMidDensity: steady.reduce(0) { $0 + $1.midDensity } / denom,
            avgRoughness: steady.reduce(0) { $0 + $1.roughness } / denom,
            avgPulseClarity: steady.reduce(0) { $0 + $1.pulseClarity } / denom,
            avgKick: steady.reduce(0) { $0 + $1.kick } / denom,
            avgSnare: steady.reduce(0) { $0 + $1.snare } / denom,
            avgHiHat: steady.reduce(0) { $0 + $1.hiHat } / denom,
            avgBrightness: steady.reduce(0) { $0 + $1.brightness } / denom,
            avgBass: steady.reduce(0) { $0 + $1.bass } / denom,
            avgVocal: steady.reduce(0) { $0 + $1.vocal } / denom
        )
    }

    /// Synthesizes a 132 BPM rock track with distorted power chords, crash cymbals, and driving snare.
    private func synthesizeRockTrack(duration: Double = 6.0) -> [Float] {
        let sr = Self.sampleRate
        let total = Int(duration * sr)
        let beatPeriod = 60.0 / 132.0
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()

        // Simple 1-pole high-pass / band-pass state for noisy cymbal and guitar fuzz.
        var prevNoise1 = 0.0
        var prevNoise2 = 0.0
        var lpState = 0.0

        for i in 0..<total {
            let t = Double(i) / sr
            let beatIndex = Int(floor(t / beatPeriod))
            let beatPhase = t - Double(beatIndex) * beatPeriod
            let eighthPhase = t.truncatingRemainder(dividingBy: beatPeriod * 0.5)

            // Distorted electric guitar power-chord wall (dense harmonics + overdrive grit).
            let rawChord = sin(2 * .pi * 164.81 * t) * 0.55
                + sin(2 * .pi * 246.94 * t) * 0.50
                + sin(2 * .pi * 329.63 * t) * 0.45
                + sin(2 * .pi * 493.88 * t) * 0.35
                + sin(2 * .pi * 659.25 * t) * 0.25
                + sin(2 * .pi * 987.77 * t) * 0.20
            let strumEnv = 0.45 + 0.55 * exp(-eighthPhase * 9.0)
            let noise = rng.nextSigned()
            // Band-shaped noise in ~1-6 kHz for amp fuzz + sustained crash/ride cymbal wash.
            let hp = noise - 0.82 * prevNoise1
            prevNoise1 = noise
            lpState += (hp - lpState) * 0.45
            let driven = tanh((rawChord * 5.2 + lpState * 0.9) * strumEnv) * 0.34

            // Crash / ride cymbal shimmer across upper-mid + presence (sustained wash + beat accent).
            let cymNoise = rng.nextSigned()
            let cymHp = cymNoise - 0.72 * prevNoise2
            prevNoise2 = cymNoise
            let cymEnv = 0.32 + 0.45 * exp(-beatPhase * 5.0)
            let cymbal = cymHp * 0.16 * cymEnv

            // Driving rock snare on beats 2 & 4.
            var snare = 0.0
            if beatIndex % 2 == 1 {
                let sEnv = exp(-beatPhase * 26.0)
                snare = (sin(2 * .pi * 210.0 * beatPhase) * 0.28 + cymHp * 0.36) * sEnv
            }

            // Tight rock kick on beats 1 & 3 (mostly 90-130 Hz, not 808 sub-heavy).
            var kick = 0.0
            if beatIndex % 2 == 0 {
                let kEnv = exp(-beatPhase * 20.0)
                let kFreq = 95.0 + 75.0 * exp(-beatPhase * 45.0)
                kick = sin(2 * .pi * kFreq * beatPhase) * 0.20 * kEnv
            }

            samples[i] = Float(max(-0.98, min(0.98, driven + cymbal + snare + kick)))
        }
        return samples
    }

    func testMultiBandDetectorLocksOntoSnareAndAcousticWithoutSubBassKick() {
        let sr = Self.sampleRate
        let bpm = 116.0
        let beatPeriod = 60.0 / bpm
        let duration = 6.0
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise = 0.0

        // Acoustic chord strums on every beat + crisp snare backbeat on 2 & 4, ZERO sub-bass kick (<180 Hz).
        let chordFreqs = [220.0, 277.18, 329.63, 440.0, 554.37, 659.25, 880.0]
        for i in 0..<total {
            let t = Double(i) / sr
            let beatIndex = Int(floor(t / beatPeriod))
            let beatPhase = t - Double(beatIndex) * beatPeriod

            // Clean acoustic triad strum with brief pick transient.
            let strumEnv = exp(-beatPhase * 7.5)
            var chord = 0.0
            for (idx, f) in chordFreqs.enumerated() {
                chord += sin(2 * .pi * f * t) * (0.14 / (1.0 + Double(idx) * 0.28))
            }
            let n = rng.nextSigned()
            let hp = n - 0.85 * prevNoise
            prevNoise = n
            let pickAttack = hp * 0.14 * exp(-beatPhase * 65.0)
            var signal = chord * strumEnv + pickAttack

            // Crisp snare backbeat on beats 2 & 4 (210 Hz body + snare wire).
            if beatIndex % 2 == 1 {
                let snareEnv = exp(-beatPhase * 26.0)
                let snareBody = sin(2 * .pi * 210.0 * beatPhase) * 0.26 * snareEnv
                let snareWire = hp * 0.38 * exp(-beatPhase * 30.0)
                signal += snareBody + snareWire
            }

            samples[i] = Float(max(-0.98, min(0.98, signal)))
        }

        let profile = analyzeTrack(samples)
        XCTAssertGreaterThanOrEqual(profile.beats, 8, "Expected multiple beats detected without sub-bass kick")
        XCTAssertGreaterThan(profile.finalTempoInterval, 0, "Expected comb-filter tempo lock")
        let measuredBPM = 60.0 / profile.finalTempoInterval
        XCTAssertEqual(measuredBPM, bpm, accuracy: 6.0, "Expected tempo near \(bpm) BPM, got \(measuredBPM)")
    }

    func testEDMFourOnTheFloorProducesHighPulseClarityAndAccurateBPM() {
        let sr = Self.sampleRate
        let bpm = 128.0
        let beatPeriod = 60.0 / bpm
        let duration = 6.0
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise = 0.0

        for i in 0..<total {
            let t = Double(i) / sr
            let beatPhase = t.truncatingRemainder(dividingBy: beatPeriod)
            let offBeatPhase = (t + beatPeriod * 0.5).truncatingRemainder(dividingBy: beatPeriod)

            // 4-on-the-floor punchy EDM kick (pitch sweep 150 Hz -> 52 Hz).
            let kickEnv = exp(-beatPhase * 11.0)
            let kickPhase = 2 * .pi * (52.0 * beatPhase + 98.0 * (1.0 - exp(-beatPhase * 35.0)) / 35.0)
            let kick = sin(kickPhase) * 0.62 * kickEnv

            // Bright supersaw-style off-beat stab + crisp hi-hat.
            let synthEnv = exp(-offBeatPhase * 12.0)
            let synth = (sin(2 * .pi * 523.25 * t) * 0.14
                + sin(2 * .pi * 1046.5 * t) * 0.12
                + sin(2 * .pi * 2093.0 * t) * 0.10
                + sin(2 * .pi * 3139.5 * t) * 0.08) * synthEnv

            let n = rng.nextSigned()
            let hp = n - 0.90 * prevNoise
            prevNoise = n
            let hat = hp * 0.22 * exp(-offBeatPhase * 42.0)

            samples[i] = Float(max(-0.98, min(0.98, kick + synth + hat)))
        }

        let profile = analyzeTrack(samples)
        XCTAssertGreaterThan(profile.avgPulseClarity, 0.4, "Expected high pulseClarity for 4-on-the-floor EDM")
        XCTAssertGreaterThan(profile.finalTempoInterval, 0, "Expected valid tempoInterval for EDM")
        let measuredBPM = 60.0 / profile.finalTempoInterval
        XCTAssertEqual(measuredBPM, bpm, accuracy: 4.0, "Expected tempo within ±4 BPM of \(bpm), got \(measuredBPM)")
        XCTAssertGreaterThanOrEqual(profile.beats, 9)
    }

    func testHipHop808ProfileProducesHighSubBassAndLowRoughness() {
        let sr = Self.sampleRate
        let bpm = 92.0
        let beatPeriod = 60.0 / bpm
        let sixteenth = beatPeriod / 4.0
        let duration = 6.0
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise1 = 0.0
        var prevNoise2 = 0.0

        for i in 0..<total {
            let t = Double(i) / sr
            let barPeriod = beatPeriod * 4.0
            let barPos = t.truncatingRemainder(dividingBy: barPeriod)
            let beatIndex = Int(floor(barPos / beatPeriod))
            let beatPhase = barPos - Double(beatIndex) * beatPeriod
            let sixteenthPhase = t.truncatingRemainder(dividingBy: sixteenth)

            // Deep 55 Hz 808 sub-bass hitting on beat 1 and beat 3.5 (trap pattern).
            let bassHitTime: Double
            if barPos < beatPeriod * 2.5 {
                bassHitTime = barPos
            } else {
                bassHitTime = barPos - beatPeriod * 2.5
            }
            let bassEnv = exp(-bassHitTime * 2.8)
            let sub808 = (sin(2 * .pi * 55.0 * t) * 0.62 + sin(2 * .pi * 110.0 * t) * 0.14) * bassEnv

            // Crisp 16th-note high-passed hi-hats (> 6 kHz, very short decay).
            let n = rng.nextSigned()
            let hp1 = n - 0.94 * prevNoise1
            prevNoise1 = n
            let hp2 = hp1 - 0.90 * prevNoise2
            prevNoise2 = hp1
            let hiHat = hp2 * 0.16 * exp(-sixteenthPhase * 85.0)

            // Spaced clean snare on beats 2 & 4.
            var snare = 0.0
            if beatIndex == 1 || beatIndex == 3 {
                let sEnv = exp(-beatPhase * 34.0)
                snare = (sin(2 * .pi * 190.0 * beatPhase) * 0.18 + hp1 * 0.24) * sEnv
            }

            samples[i] = Float(max(-0.98, min(0.98, sub808 + hiHat + snare)))
        }

        let profile = analyzeTrack(samples)
        XCTAssertGreaterThan(profile.avgSubBass, 0.45, "Expected high subBass for 808 Hip-Hop, got \(profile.avgSubBass)")
        XCTAssertGreaterThan(profile.avgSubBass, profile.avgRoughness,
                             "Expected subBass (\(profile.avgSubBass)) > roughness (\(profile.avgRoughness))")
    }

    func testRockDistortedGuitarProfileProducesHighRoughnessAndMidDensity() {
        let profile = analyzeTrack(synthesizeRockTrack())
        XCTAssertGreaterThan(profile.avgRoughness, 0.35,
                             "Expected high roughness for distorted Rock guitar, got \(profile.avgRoughness)")
        XCTAssertGreaterThan(profile.avgMidDensity, 0.35,
                             "Expected high midDensity for Rock guitar wall, got \(profile.avgMidDensity)")
        XCTAssertGreaterThan(profile.avgRoughness, profile.avgSubBass,
                             "Expected roughness (\(profile.avgRoughness)) > subBass (\(profile.avgSubBass))")
    }

    func testCountryAcousticProfileSeparatesFromRapAndRock() {
        let sr = Self.sampleRate
        let bpm = 112.0
        let beatPeriod = 60.0 / bpm
        let duration = 6.0
        let total = Int(duration * sr)
        var samples = [Float](repeating: 0, count: total)
        var rng = DeterministicRNG()
        var prevNoise = 0.0

        // Clean harmonic G-major acoustic guitar triad strums + walking acoustic bass + clean two-step snare.
        let guitarHarmonics: [(Double, Double)] = [
            (196.0, 0.16), (246.94, 0.15), (293.66, 0.16),
            (392.0, 0.18), (493.88, 0.14), (587.33, 0.13),
            (783.99, 0.10), (1174.66, 0.06), (1567.98, 0.04),
        ]

        for i in 0..<total {
            let t = Double(i) / sr
            let beatIndex = Int(floor(t / beatPeriod))
            let beatPhase = t - Double(beatIndex) * beatPeriod

            // Acoustic strumming envelope (clean harmonic tones, zero distortion).
            let strumEnv = 0.35 + 0.65 * exp(-beatPhase * 5.0)
            var guitar = 0.0
            for (freq, amp) in guitarHarmonics {
                guitar += sin(2 * .pi * freq * t) * amp
            }
            guitar *= strumEnv

            // Alternating root-fifth walking acoustic bass (146.8 Hz / 196.0 Hz -> warm lowMids, minimal sub-bass).
            let bassFreq = (beatIndex % 2 == 0) ? 146.83 : 196.0
            let walkingBass = sin(2 * .pi * bassFreq * t) * 0.14 * exp(-beatPhase * 4.5)

            // Clean tight snare two-step on beats 2 & 4.
            let n = rng.nextSigned()
            let hp = n - 0.88 * prevNoise
            prevNoise = n
            var snare = 0.0
            if beatIndex % 2 == 1 {
                let sEnv = exp(-beatPhase * 32.0)
                snare = (sin(2 * .pi * 220.0 * beatPhase) * 0.16 + hp * 0.22) * sEnv
            }

            samples[i] = Float(max(-0.98, min(0.98, guitar + walkingBass + snare)))
        }

        let country = analyzeTrack(samples)
        let rock = analyzeTrack(synthesizeRockTrack())

        XCTAssertGreaterThan(country.avgMidDensity, 0.30,
                             "Expected rich midDensity for Country acoustic, got \(country.avgMidDensity)")
        XCTAssertLessThan(country.avgSubBass, 0.35,
                          "Expected low subBass for Country acoustic, got \(country.avgSubBass)")
        XCTAssertLessThan(country.avgRoughness, rock.avgRoughness,
                          "Expected Country roughness (\(country.avgRoughness)) < Rock roughness (\(rock.avgRoughness))")
    }

    func testBackwardCompatibleJSONDecodingAndPartyBeatValidation() throws {
        // Legacy peer JSON missing the 4 new AudioFeatures fields and tempoInterval.
        let legacyJSON = """
        {
          "level": 0.6,
          "beats": 12,
          "strength": 0.75,
          "audible": true,
          "features": {
            "kick": 0.7,
            "snare": 0.3,
            "hiHat": 0.2,
            "bass": 0.5,
            "vocal": 0.4,
            "treble": 0.3,
            "onset": 0.7,
            "brightness": 0.4
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PartyBeat.self, from: legacyJSON)
        XCTAssertNil(decoded.tempoInterval)
        XCTAssertEqual(decoded.features.subBass, 0.0)
        XCTAssertEqual(decoded.features.midDensity, 0.0)
        XCTAssertEqual(decoded.features.roughness, 0.0)
        XCTAssertEqual(decoded.features.pulseClarity, 0.0)
        let snap = try XCTUnwrap(decoded.snapshot)
        XCTAssertEqual(snap.tempoInterval, 0.0)

        // New fields & tempoInterval validation in PartyBeat.
        let validNew = PartyBeat(
            level: 0.5, beats: 4, strength: 0.6, audible: true,
            features: AudioFeatures(subBass: 0.7, midDensity: 0.5, roughness: 0.4, pulseClarity: 0.8),
            tempoInterval: 0.5
        )
        XCTAssertEqual(validNew.snapshot?.tempoInterval, 0.5)
        XCTAssertEqual(validNew.snapshot?.subBass, 0.7)

        let badTempo = PartyBeat(level: 0.5, beats: 4, strength: 0.6, audible: true,
                                 features: AudioFeatures(), tempoInterval: 2.5)
        XCTAssertNil(badTempo.snapshot)

        let nanTempo = PartyBeat(level: 0.5, beats: 4, strength: 0.6, audible: true,
                                 features: AudioFeatures(), tempoInterval: .nan)
        XCTAssertNil(nanTempo.snapshot)

        let badRoughness = PartyBeat(level: 0.5, beats: 4, strength: 0.6, audible: true,
                                     features: AudioFeatures(roughness: 1.2))
        XCTAssertNil(badRoughness.snapshot)

        let badSubBass = PartyBeat(level: 0.5, beats: 4, strength: 0.6, audible: true,
                                   features: AudioFeatures(subBass: -0.1))
        XCTAssertNil(badSubBass.snapshot)
    }

    func testSteadyAmbientDroneDoesNotFalselyLockTempo() {
        let sr = Self.sampleRate
        let total = Int(5.0 * sr)
        var samples = [Float](repeating: 0, count: total)
        for i in 0..<total {
            let t = Double(i) / sr
            let fade = min(1.0, t / 0.5)
            let pad = (sin(2 * .pi * 220.0 * t) * 0.20
                + sin(2 * .pi * 329.63 * t) * 0.16
                + sin(2 * .pi * 440.0 * t) * 0.12) * fade
            samples[i] = Float(pad)
        }
        let profile = analyzeTrack(samples)
        XCTAssertLessThan(profile.avgPulseClarity, 0.20)
        XCTAssertEqual(profile.finalTempoInterval, 0.0)
    }
}
