#if os(macOS)
// Captures everything the Mac plays with ScreenCaptureKit (before it reaches speakers or Bluetooth)
// and analyzes the frequency content and transients.

import Cocoa
import ScreenCaptureKit
import CoreMedia

// MARK: - System audio capture + beat detection

final class SystemAudio: NSObject, AudioSource, SCStreamOutput, SCStreamDelegate {
    let state = AudioState()
    private(set) var status: CaptureStatus = .starting   // main thread only
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "dancepet.audio")

    private let analyzer = AudioAnalyzer()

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

        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        guard let first = buffers.first, let data = first.mData,
              let format = CMSampleBufferGetFormatDescription(sb),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format) else { return }
        let audioFormat = description.pointee
        guard audioFormat.mFormatID == kAudioFormatLinearPCM,
              audioFormat.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              audioFormat.mBitsPerChannel == 32 else { return }

        let left = data.assumingMemoryBound(to: Float.self)
        let leftStride = Int(max(first.mNumberChannels, 1))
        let leftFrames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / leftStride
        var right = left
        var rightStride = leftStride
        var frames = leftFrames
        if leftStride > 1 {
            right = left.advanced(by: 1)
        } else if buffers.count > 1, let data = buffers[1].mData {
            right = data.assumingMemoryBound(to: Float.self)
            rightStride = Int(max(buffers[1].mNumberChannels, 1))
            let rightFrames = Int(buffers[1].mDataByteSize) / MemoryLayout<Float>.size / rightStride
            frames = min(frames, rightFrames)
        }
        analyzer.ingest(
            left: UnsafePointer(left), leftStride: leftStride,
            right: UnsafePointer(right), rightStride: rightStride,
            frames: frames, sampleRate: audioFormat.mSampleRate, state: state
        )
    }
}
#endif
