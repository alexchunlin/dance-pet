// swift-tools-version:5.9
import PackageDescription
import Foundation

// Give the standalone SwiftPM executable the same Bluetooth purpose string as the app bundle.
let infoPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("scripts/DancePet-Info.plist").path

let package = Package(
    name: "DancePet",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DancePet", path: "Sources/DancePet", resources: [.copy("Resources/motion.json")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                           "-Xlinker", "__info_plist", "-Xlinker", infoPlist])]
        ),
        .testTarget(name: "DancePetTests", dependencies: ["DancePet"]),
    ]
)
