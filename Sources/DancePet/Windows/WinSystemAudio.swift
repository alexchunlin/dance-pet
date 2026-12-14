#if os(Windows)
import CWinPlatform
import Dispatch
import Foundation

/// Captures system loopback audio on Windows 10/11 via WASAPI and feeds `AudioAnalyzer`.
final class WinSystemAudio: AudioSource {
    let state = AudioState()
    private let lock = NSLock()
    private var _status: CaptureStatus = .starting
    var status: CaptureStatus {
        lock.lock(); defer { lock.unlock() }
        return _status
    }

    private let analyzer = AudioAnalyzer()
    private let retryQueue = DispatchQueue(label: "dancepet.wasapi.retry", qos: .utility)
    private var handle: OpaquePointer?
    private var retryWorkItem: DispatchWorkItem?
    private var generation: UInt64 = 0
    private var disconnected = false
    private var stopped = false

    deinit {
        stop()
    }

    func start() {
        lock.lock()
        stopped = false
        disconnected = false
        generation &+= 1
        let myGen = generation
        retryWorkItem?.cancel()
        retryWorkItem = nil
        let old = handle
        handle = nil
        _status = .starting
        lock.unlock()

        if let old {
            dpw_wasapi_stop(old)
        }

        var errBuf = [CChar](repeating: 0, count: 256)
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let started = errBuf.withUnsafeMutableBufferPointer { buf in
            dpw_wasapi_start(
                winWasapiCallback,
                winWasapiErrorCallback,
                userData,
                buf.baseAddress,
                Int32(buf.count)
            )
        }

        if let started {
            lock.lock()
            if stopped || generation != myGen {
                lock.unlock()
                dpw_wasapi_stop(started)
                return
            }
            handle = started
            if !disconnected {
                _status = .listening
            }
            lock.unlock()
        } else {
            let reason = String(cString: errBuf)
            let message = reason.isEmpty ? "WASAPI loopback unavailable" : reason
            lock.lock()
            if generation == myGen && !stopped {
                _status = .failed(message)
                scheduleRetryLocked(after: 5.0, expectedGeneration: myGen)
            }
            lock.unlock()
        }
    }

    func restart() {
        start()
    }

    func stop() {
        lock.lock()
        stopped = true
        generation &+= 1
        retryWorkItem?.cancel()
        retryWorkItem = nil
        let old = handle
        handle = nil
        lock.unlock()

        if let old {
            dpw_wasapi_stop(old)
        }
    }

    private func scheduleRetryLocked(after delay: TimeInterval, expectedGeneration: UInt64) {
        retryWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let shouldStart = !self.stopped && self.generation == expectedGeneration
            self.lock.unlock()
            if shouldStart {
                self.start()
            }
        }
        retryWorkItem = item
        retryQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    fileprivate func handleDisconnect(message: String) {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        disconnected = true
        _status = .failed(message)
        let myGen = generation
        scheduleRetryLocked(after: 1.0, expectedGeneration: myGen)
        lock.unlock()
    }

    fileprivate func handleSamples(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        stride: Int,
        frames: Int,
        sampleRate: Double
    ) {
        analyzer.ingest(
            left: left, leftStride: stride,
            right: right, rightStride: stride,
            frames: frames, sampleRate: sampleRate, state: state
        )
    }
}

private func winWasapiCallback(
    left: UnsafePointer<Float>?,
    right: UnsafePointer<Float>?,
    stride: Int32,
    frames: Int32,
    sampleRate: Double,
    userData: UnsafeMutableRawPointer?
) {
    guard let left, let right, let userData, frames > 0, stride > 0 else { return }
    let audio = Unmanaged<WinSystemAudio>.fromOpaque(userData).takeUnretainedValue()
    audio.handleSamples(
        left: left,
        right: right,
        stride: Int(stride),
        frames: Int(frames),
        sampleRate: sampleRate
    )
}

private func winWasapiErrorCallback(
    message: UnsafePointer<CChar>?,
    userData: UnsafeMutableRawPointer?
) {
    guard let userData else { return }
    let text = message.map { String(cString: $0) } ?? "Audio output device changed"
    let audio = Unmanaged<WinSystemAudio>.fromOpaque(userData).takeUnretainedValue()
    audio.handleDisconnect(message: text.isEmpty ? "Audio output device changed" : text)
}
#endif
