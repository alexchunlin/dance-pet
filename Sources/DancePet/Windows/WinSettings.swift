#if os(Windows)
import Foundation

/// Persists user preferences on Windows under `%APPDATA%\DancePet\settings.json`.
struct WinSettings: Codable {
    var pet: String?
    var claudePet: String?
    var scale: Double = 1.0
    var windowX: Int?
    var windowY: Int?

    static var fileURL: URL {
        let base: URL
        if let appData = ProcessInfo.processInfo.environment["APPDATA"], !appData.isEmpty {
            base = URL(fileURLWithPath: appData, isDirectory: true)
        } else {
            base = FileManager.default.homeDirectoryForCurrentUser
        }
        return base
            .appendingPathComponent("DancePet", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    static func load() -> WinSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(WinSettings.self, from: data) else {
            return WinSettings()
        }
        var copy = decoded
        if !copy.scale.isFinite || copy.scale <= 0 {
            copy.scale = 1.0
        }
        return copy
    }

    func save() {
        let url = Self.fileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
#endif
