// swift-tools-version:5.9
import PackageDescription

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
            resources: [.copy("Resources/motion.json")]),
        .testTarget(name: "DancePetTests", dependencies: ["DancePet"]),
    ]
)
