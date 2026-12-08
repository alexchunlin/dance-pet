import Darwin
import XCTest
@testable import DancePet

final class ClaudeActivityTests: XCTestCase {
    func testAnyWorkingSessionKeepsPetDancing() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let activity = ClaudeActivity(directory: directory)
        func write(_ pid: Int32, _ status: String) throws {
            let record = try JSONSerialization.data(withJSONObject: ["pid": pid, "status": status])
            try record.write(to: directory.appendingPathComponent("\(pid).json"), options: .atomic)
        }

        try write(getpid(), "busy")
        try write(getppid(), "waiting")
        activity.restart()
        XCTAssertTrue(activity.working)
        try write(getppid(), "busy")
        try write(getpid(), "idle")
        activity.restart()
        XCTAssertTrue(activity.working)
        try write(getppid(), "shell")
        activity.restart()
        XCTAssertFalse(activity.working)
        try write(Int32.max, "busy")
        try write(getppid(), "waiting")
        activity.restart()
        XCTAssertFalse(activity.working)
    }
}
