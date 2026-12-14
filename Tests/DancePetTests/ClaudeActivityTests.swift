#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif
import Foundation
import XCTest
@testable import DancePet

final class ClaudeActivityTests: XCTestCase {
    func testAnyWorkingSessionKeepsPetDancing() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(Foundation.UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let activity = ClaudeActivity(directory: directory)
        func write(_ pid: Int32, _ status: String) throws {
            let record = try JSONSerialization.data(withJSONObject: ["pid": pid, "status": status])
            try record.write(to: directory.appendingPathComponent("\(pid).json"), options: .atomic)
        }

        #if canImport(Darwin) || canImport(Glibc)
        let selfPID = getpid()
        let parentPID = getppid()
        try write(selfPID, "busy")
        try write(parentPID, "waiting")
        activity.restart()
        XCTAssertTrue(activity.working)
        try write(parentPID, "busy")
        try write(selfPID, "idle")
        activity.restart()
        XCTAssertTrue(activity.working)
        try write(parentPID, "shell")
        activity.restart()
        XCTAssertFalse(activity.working)
        try write(Int32.max, "busy")
        try write(parentPID, "waiting")
        activity.restart()
        XCTAssertFalse(activity.working)
        #elseif os(Windows)
        let selfPID = Int32(GetCurrentProcessId())
        try write(selfPID, "busy")
        activity.restart()
        XCTAssertTrue(activity.working)
        try write(selfPID, "idle")
        activity.restart()
        XCTAssertFalse(activity.working)
        try write(Int32.max, "busy")
        activity.restart()
        XCTAssertFalse(activity.working)
        #endif
    }
}
