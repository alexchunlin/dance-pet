// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DancePet",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DancePet", path: "Sources/DancePet", resources: [.copy("Resources/motion.json")]),
        .testTarget(name: "DancePetTests", dependencies: ["DancePet"]),
    ]
)
