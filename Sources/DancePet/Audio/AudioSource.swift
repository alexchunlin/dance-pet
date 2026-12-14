import Foundation
#if canImport(QuartzCore)
import QuartzCore
#endif

enum CaptureStatus: Equatable {
    case starting, listening, needsPermission, failed(String)
}

/// Where the beats come from: real system audio, or a fake metronome for development.
protocol AudioSource: AnyObject {
    var state: AudioState { get }
    var status: CaptureStatus { get }
    func start()
    func restart()
}

/// Normalized estimates from the mixed audio, not isolated instrument tracks.
struct AudioFeatures: Codable {
    var kick = 0.0
    var snare = 0.0
    var hiHat = 0.0
    var bass = 0.0
    var vocal = 0.0
    var treble = 0.0
    var onset = 0.0
    var brightness = 0.0
    var subBass = 0.0      // Deep 20-100 Hz 808 / sub-bass prominence
    var midDensity = 0.0   // Harmonic midrange 260-1800 Hz body (guitars, vocals, keys)
    var roughness = 0.0    // Spectral flatness / high-mid grit (distorted guitars, cymbals)
    var pulseClarity = 0.0 // Comb-filter beat periodicity confidence

    init(
        kick: Double = 0.0,
        snare: Double = 0.0,
        hiHat: Double = 0.0,
        bass: Double = 0.0,
        vocal: Double = 0.0,
        treble: Double = 0.0,
        onset: Double = 0.0,
        brightness: Double = 0.0,
        subBass: Double = 0.0,
        midDensity: Double = 0.0,
        roughness: Double = 0.0,
        pulseClarity: Double = 0.0
    ) {
        self.kick = kick
        self.snare = snare
        self.hiHat = hiHat
        self.bass = bass
        self.vocal = vocal
        self.treble = treble
        self.onset = onset
        self.brightness = brightness
        self.subBass = subBass
        self.midDensity = midDensity
        self.roughness = roughness
        self.pulseClarity = pulseClarity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kick = try c.decode(Double.self, forKey: .kick)
        snare = try c.decode(Double.self, forKey: .snare)
        hiHat = try c.decode(Double.self, forKey: .hiHat)
        bass = try c.decode(Double.self, forKey: .bass)
        vocal = try c.decode(Double.self, forKey: .vocal)
        treble = try c.decode(Double.self, forKey: .treble)
        onset = try c.decode(Double.self, forKey: .onset)
        brightness = try c.decode(Double.self, forKey: .brightness)
        subBass = try c.decodeIfPresent(Double.self, forKey: .subBass) ?? 0.0
        midDensity = try c.decodeIfPresent(Double.self, forKey: .midDensity) ?? 0.0
        roughness = try c.decodeIfPresent(Double.self, forKey: .roughness) ?? 0.0
        pulseClarity = try c.decodeIfPresent(Double.self, forKey: .pulseClarity) ?? 0.0
    }
}

/// Shared between the audio thread (writes) and the main thread (reads).
final class AudioState {
    struct Snapshot {
        var level: Float
        var beats: Int
        var strength: Float
        var lastAudio: CFTimeInterval
        var features = AudioFeatures()
        var tempoInterval: Double = 0
        var kick: Double { features.kick }
        var snare: Double { features.snare }
        var hiHat: Double { features.hiHat }
        var bass: Double { features.bass }
        var vocal: Double { features.vocal }
        var treble: Double { features.treble }
        var onset: Double { features.onset }
        var brightness: Double { features.brightness }
        var subBass: Double { features.subBass }
        var midDensity: Double { features.midDensity }
        var roughness: Double { features.roughness }
        var pulseClarity: Double { features.pulseClarity }
    }

    private let lock = NSLock()
    private var snap = Snapshot(level: 0, beats: 0, strength: 0, lastAudio: -100)

    func push(
        level: Float,
        beat: Bool,
        strength: Float,
        audible: Bool,
        features: AudioFeatures = AudioFeatures(),
        tempoInterval: Double = 0
    ) {
        lock.lock(); defer { lock.unlock() }
        snap.level = level
        snap.features = features
        snap.tempoInterval = tempoInterval
        if beat { snap.beats += 1; snap.strength = strength }
        if audible { snap.lastAudio = CACurrentMediaTime() }
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return snap
    }
}
