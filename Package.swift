// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DancePet",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DancePet", path: "Sources/DancePet"),
    ]
)
