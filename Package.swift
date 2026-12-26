// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Maestro",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Maestro", path: "Sources/Maestro"),
        .testTarget(name: "MaestroTests", dependencies: ["Maestro"], path: "Tests/MaestroTests")
    ]
)
