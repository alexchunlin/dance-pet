import Darwin
import Foundation

/// Drives a silent beat while any live Claude Code session reports work.
final class ClaudeActivity: AudioSource {
    let state = AudioState()
    let status: CaptureStatus = .listening
    private(set) var working = false
    private var timer: Timer?
    private let directory: URL

    convenience init() {
        let config = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        self.init(directory: config.appendingPathComponent("sessions"))
    }

    init(directory: URL) {
        self.directory = directory
    }

    func start() {
        sample()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.sample() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func restart() { sample() }

    private struct Session: Decodable {
        let pid: Int32
        let status: String
    }

    private func sample() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        working = files.contains { file in
            guard file.pathExtension == "json",
                  let pid = Int32(file.deletingPathExtension().lastPathComponent), pid > 0,
                  kill(pid, 0) == 0,
                  let data = try? Data(contentsOf: file),
                  let session = try? JSONDecoder().decode(Session.self, from: data),
                  session.pid == pid else { return false }
            return session.status == "busy"
        }
        var rhythm = AudioFeatures()
        if working {
            rhythm.kick = 0.9
            rhythm.hiHat = 0.7
            rhythm.bass = 0.8
        }
        state.push(level: working ? 0.65 : 0, beat: working, strength: 0.85, audible: working, features: rhythm)
    }
}
