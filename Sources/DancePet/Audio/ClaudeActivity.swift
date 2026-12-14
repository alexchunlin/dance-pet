#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import CWinPlatform
#endif
import Dispatch
import Foundation

/// Drives a silent beat while any live Claude Code session reports work.
final class ClaudeActivity: AudioSource {
    let state = AudioState()
    let status: CaptureStatus = .listening
    private let lock = NSLock()
    private var _working = false
    var working: Bool {
        lock.lock(); defer { lock.unlock() }
        return _working
    }
    private let queue = DispatchQueue(label: "dancepet.claude", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let directory: URL

    convenience init() {
        let config: URL
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            config = URL(fileURLWithPath: dir, isDirectory: true)
        } else {
            config = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        }
        self.init(directory: config.appendingPathComponent("sessions"))
    }

    init(directory: URL) {
        self.directory = directory
    }

    deinit {
        timer?.cancel()
        timer = nil
    }

    func start() {
        sample()
        queue.sync {
            timer?.cancel()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(50))
            t.setEventHandler { [weak self] in self?.sample() }
            t.resume()
            timer = t
        }
    }

    func restart() { sample() }

    private struct Session: Decodable {
        let pid: Int32
        let status: String
    }

    private static func isProcessAlive(_ pid: Int32) -> Bool {
        #if os(Windows)
        return dpw_is_process_alive(pid)
        #elseif canImport(Darwin) || canImport(Glibc)
        return kill(pid, 0) == 0 || errno == EPERM
        #else
        return false
        #endif
    }

    private func sample() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let active = files.contains { file in
            guard file.pathExtension == "json",
                  let pid = Int32(file.deletingPathExtension().lastPathComponent), pid > 0,
                  Self.isProcessAlive(pid),
                  let data = try? Data(contentsOf: file),
                  let session = try? JSONDecoder().decode(Session.self, from: data),
                  session.pid == pid else { return false }
            return session.status == "busy"
        }
        lock.lock()
        _working = active
        lock.unlock()

        var rhythm = AudioFeatures()
        if active {
            rhythm.kick = 0.9
            rhythm.hiHat = 0.7
            rhythm.bass = 0.8
        }
        state.push(level: active ? 0.65 : 0, beat: active, strength: 0.85, audible: active, features: rhythm)
    }
}
