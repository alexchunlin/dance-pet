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
}

/// Shared between the audio thread (writes) and the main thread (reads).
final class AudioState {
    struct Snapshot {
        var level: Float
        var beats: Int
        var strength: Float
        var lastAudio: CFTimeInterval
        var features = AudioFeatures()
        var kick: Double { features.kick }
        var snare: Double { features.snare }
        var hiHat: Double { features.hiHat }
        var bass: Double { features.bass }
        var vocal: Double { features.vocal }
        var treble: Double { features.treble }
        var onset: Double { features.onset }
        var brightness: Double { features.brightness }
    }

    private let lock = NSLock()
    private var snap = Snapshot(level: 0, beats: 0, strength: 0, lastAudio: -100)

    func push(level: Float, beat: Bool, strength: Float, audible: Bool, features: AudioFeatures = AudioFeatures()) {
        lock.lock(); defer { lock.unlock() }
        snap.level = level
        snap.features = features
        if beat { snap.beats += 1; snap.strength = strength }
        if audible { snap.lastAudio = CACurrentMediaTime() }
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return snap
    }
}
