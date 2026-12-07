// Captures everything the Mac plays with ScreenCaptureKit (before it reaches speakers or Bluetooth)
// and finds beats in it with a simple bass-energy detector.

import Cocoa
import ScreenCaptureKit
import CoreMedia

// MARK: - System audio capture + beat detection

final class SystemAudio: NSObject, AudioSource, SCStreamOutput, SCStreamDelegate {
    let state = AudioState()
    private(set) var status: CaptureStatus = .starting   // main thread only
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "dancepet.audio")

    // Analysis state, touched only on `queue`.
    private var lp1: Float = 0, lp2: Float = 0
    private let lpAlpha: Float = 1 - expf(-2 * .pi * 150 / 48000)   // ~150 Hz low-pass for the kick/bass
    private var bassAvg: Float = 0
    private var prevBass: Float = 0
    private var smoothLevel: Float = 0
    private var lastBeat: CFTimeInterval = 0

    func start() {
        setStatus(.starting)
        Task { await startStream() }
    }

    func restart() {
        let old = stream
        stream = nil
        Task {
            try? await old?.stopCapture()
            await startStream()
        }
    }

    private func setStatus(_ s: CaptureStatus) {
        DispatchQueue.main.async { self.status = s }
    }

    private func startStream() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else {
                throw NSError(domain: "DancePet", code: 1, userInfo: [NSLocalizedDescriptionKey: "No display found"])
            }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let cfg = SCStreamConfiguration()
            cfg.capturesAudio = true
            cfg.excludesCurrentProcessAudio = true
            cfg.sampleRate = 48000
            cfg.channelCount = 2
            // Video is required by the API but unused: keep it tiny and slow.
            cfg.width = 2
            cfg.height = 2
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            cfg.showsCursor = false

            let s = SCStream(filter: filter, configuration: cfg, delegate: self)
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
            try await s.startCapture()
            stream = s
            setStatus(.listening)
        } catch {
            if CGPreflightScreenCaptureAccess() {
                setStatus(.failed(error.localizedDescription))
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.restart() }
            } else {
                // Asking again would pop the system prompt again, so wait quietly for the grant instead.
                setStatus(.needsPermission)
                DispatchQueue.main.async { self.waitForPermission() }
            }
        }
    }

    private var permissionTimer: Timer?

    /// Polls without prompting. macOS only applies a new grant to a fresh process, so relaunch once it lands.
    private func waitForPermission() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            guard CGPreflightScreenCaptureAccess() else { return }
            self.permissionTimer?.invalidate()
            guard Bundle.main.bundleURL.pathExtension == "app" else {
                // Dev build: the permission belongs to your terminal app, which has to restart to use it.
                print("Permission granted. Quit your terminal app (⌘Q), reopen it and run `swift run` again.")
                NSApp.terminate(nil)
                return
            }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        setStatus(.failed(error.localizedDescription))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.restart() }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid, CMSampleBufferGetNumSamples(sb) > 0 else { return }

        var needed = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: &needed, bufferListOut: nil, bufferListSize: 0,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
        guard needed > 0 else { return }

        let raw = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 16)
        defer { raw.deallocate() }
        let abl = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        var block: CMBlockBuffer?
        let err = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: nil, bufferListOut: abl, bufferListSize: needed,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block)
        guard err == noErr else { return }

        let bufs = UnsafeMutableAudioBufferListPointer(abl)
        guard let first = bufs.first, let data = first.mData else { return }
        let channels = Int(max(first.mNumberChannels, 1))
        let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / channels
        analyze(data.assumingMemoryBound(to: Float.self), frames: frames, stride: channels)
    }

    private func analyze(_ p: UnsafePointer<Float>, frames n: Int, stride: Int) {
        guard n > 0 else { return }
        var sum: Float = 0, bassSum: Float = 0
        for i in 0..<n {
            let x = p[i * stride]
            sum += x * x
            lp1 += lpAlpha * (x - lp1)
            lp2 += lpAlpha * (lp1 - lp2)
            bassSum += lp2 * lp2
        }
        let rms = sqrtf(sum / Float(n))
        let bass = sqrtf(bassSum / Float(n))
        bassAvg = bassAvg == 0 ? bass : bassAvg * 0.96 + bass * 0.04

        let now = CACurrentMediaTime()
        var beat = false
        var strength: Float = 0
        if bass > bassAvg * 1.3, bass > prevBass, bass > 0.008, now - lastBeat > 0.27 {
            beat = true
            lastBeat = now
            strength = min(bass / max(bassAvg, 1e-5) - 1, 1)
        }
        prevBass = bass

        let target = min(rms * 4, 1)
        smoothLevel += (target - smoothLevel) * (target > smoothLevel ? 0.5 : 0.1)
        state.push(level: smoothLevel, beat: beat, strength: strength, audible: rms > 0.002)
    }
}
