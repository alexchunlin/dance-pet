// swift-tools-version:5.9
import PackageDescription
import Foundation

// Give the standalone macOS SwiftPM executable the same Info.plist metadata as the app bundle.
let infoPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("scripts/DancePet-Info.plist").path

let package = Package(
    name: "DancePet",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CWinPlatform",
            path: "Sources/CWinPlatform"
        ),
        .executableTarget(
            name: "DancePet",
            dependencies: [
                .target(name: "CWinPlatform", condition: .when(platforms: [.windows])),
            ],
            path: "Sources/DancePet",
            exclude: ["Resources/thor.png"],
            resources: [
                .copy("Resources/motion.json"),
                .copy("Resources/thor-dance.png"),
                .copy("Resources/thunder.wav"),
            ],
            linkerSettings: [
                .unsafeFlags(
                    ["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                     "-Xlinker", "__info_plist", "-Xlinker", infoPlist],
                    .when(platforms: [.macOS])
                ),
                .linkedLibrary("gdiplus", .when(platforms: [.windows])),
                .linkedLibrary("ole32", .when(platforms: [.windows])),
                .linkedLibrary("winmm", .when(platforms: [.windows])),
                .linkedLibrary("ws2_32", .when(platforms: [.windows])),
                .linkedLibrary("bcrypt", .when(platforms: [.windows])),
                .linkedLibrary("user32", .when(platforms: [.windows])),
                .linkedLibrary("gdi32", .when(platforms: [.windows])),
                .linkedLibrary("shell32", .when(platforms: [.windows])),
                .linkedLibrary("comctl32", .when(platforms: [.windows])),
            ]
        ),
        .testTarget(name: "DancePetTests", dependencies: ["DancePet"]),
    ],
    cxxLanguageStandard: .cxx17
)
