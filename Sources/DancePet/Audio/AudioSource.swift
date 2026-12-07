import Foundation
import QuartzCore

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

/// Shared between the audio thread (writes) and the main thread (reads).
final class AudioState {
    struct Snapshot {
        var level: Float
        var beats: Int
        var strength: Float
        var lastAudio: CFTimeInterval
    }

    private let lock = NSLock()
    private var snap = Snapshot(level: 0, beats: 0, strength: 0, lastAudio: -100)

    func push(level: Float, beat: Bool, strength: Float, audible: Bool) {
        lock.lock(); defer { lock.unlock() }
        snap.level = level
        if beat { snap.beats += 1; snap.strength = strength }
        if audible { snap.lastAudio = CACurrentMediaTime() }
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return snap
    }
}
