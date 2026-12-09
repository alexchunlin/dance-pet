// swift-tools-version:5.9
import PackageDescription
import Foundation

// Give the standalone SwiftPM executable the same Bluetooth purpose string as the app bundle.
let infoPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("scripts/DancePet-Info.plist").path

let linux = TargetDependencyCondition.when(platforms: [.linux])

let package = Package(
    name: "DancePet",
    platforms: [.macOS(.v14)],
    targets: [
        // Linux only: the window, menus and drawing come from GTK and cairo, and the audio from PulseAudio.
        .systemLibrary(name: "CGtk", path: "Sources/CGtk", pkgConfig: "gtk+-3.0",
                       providers: [.apt(["libgtk-3-dev"]), .yum(["gtk3-devel"])]),
        .systemLibrary(name: "CPulse", path: "Sources/CPulse", pkgConfig: "libpulse-simple",
                       providers: [.apt(["libpulse-dev"]), .yum(["pulseaudio-libs-devel"])]),
        .executableTarget(
            name: "DancePet",
            dependencies: [.target(name: "CGtk", condition: linux), .target(name: "CPulse", condition: linux)],
            path: "Sources/DancePet",
            resources: [.copy("Resources/motion.json")],
            // Apple's linker only: embeds the Info.plist that carries the Bluetooth purpose string.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                           "-Xlinker", "__info_plist", "-Xlinker", infoPlist],
                                          .when(platforms: [.macOS]))]
        ),
        .testTarget(name: "DancePetTests", dependencies: ["DancePet"]),
    ]
)
