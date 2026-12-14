// Captures what Linux is playing by recording the monitor of the default output device through
// PulseAudio (PipeWire answers the same API), then hands it to the shared AudioAnalyzer.
// Nothing comes from the microphone, and nothing is stored.

#if os(Linux)
import CPulse
import Foundation

final class SystemAudio: AudioSource {
    let state = AudioState()
    private let lock = NSLock()
    private var currentStatus = CaptureStatus.starting
    private var generation = 0
    private var thread: Thread?

    /// Set `DANCE_PET_SOURCE` to listen to another source from `pactl list short sources`.
    private let device = ProcessInfo.processInfo.environment["DANCE_PET_SOURCE"] ?? "@DEFAULT_MONITOR@"
    private static let rate: UInt32 = 48000
    private static let framesPerRead = 1024

    var status: CaptureStatus {
        lock.lock(); defer { lock.unlock() }
        return currentStatus
    }

    private func setStatus(_ s: CaptureStatus) {
        lock.lock(); currentStatus = s; lock.unlock()
    }

    private var isCurrent: (Int) -> Bool {
        { [weak self] run in
            guard let self else { return false }
            self.lock.lock(); defer { self.lock.unlock() }
            return self.generation == run
        }
    }

    func start() { launch() }

    func restart() { launch() }

    private func launch() {
        lock.lock()
        generation += 1
        let run = generation
        lock.unlock()
        setStatus(.starting)
        let t = Thread { [weak self] in self?.capture(run: run) }
        t.name = "dance-pet audio"
        t.start()
        thread = t
    }

    private func capture(run: Int) {
        let analyzer = AudioAnalyzer()
        let frames = Self.framesPerRead
        var samples = [Float](repeating: 0, count: frames * 2)
        while isCurrent(run) {
            var spec = pa_sample_spec(format: PA_SAMPLE_FLOAT32LE, rate: Self.rate, channels: 2)
            // About 20 ms per read keeps the dance close to the music.
            var attr = pa_buffer_attr(maxlength: UInt32.max, tlength: UInt32.max, prebuf: UInt32.max,
                                      minreq: UInt32.max, fragsize: UInt32(frames * 2 * MemoryLayout<Float>.size))
            var error: Int32 = 0
            guard let stream = pa_simple_new(nil, "Dance Pet", PA_STREAM_RECORD, device, "Listening for beats",
                                             &spec, nil, &attr, &error) else {
                guard isCurrent(run) else { break }
                setStatus(.failed(String(cString: pa_strerror(error))))
                Thread.sleep(forTimeInterval: 3)
                continue
            }
            guard isCurrent(run) else {
                pa_simple_free(stream)
                break
            }
            setStatus(.listening)
            while isCurrent(run) {
                let ok = samples.withUnsafeMutableBytes { buffer in
                    pa_simple_read(stream, buffer.baseAddress, buffer.count, &error) == 0
                }
                guard isCurrent(run) else { break }
                guard ok else {
                    setStatus(.failed(String(cString: pa_strerror(error))))
                    break
                }
                samples.withUnsafeBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return }
                    analyzer.ingest(left: base, leftStride: 2, right: base + 1, rightStride: 2,
                                    frames: frames, sampleRate: Double(Self.rate), state: state)
                }
            }
            pa_simple_free(stream)
            if isCurrent(run) { Thread.sleep(forTimeInterval: 3) }
        }
    }
}
#endif
