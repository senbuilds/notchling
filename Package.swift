// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Notchling",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Notchling",
            path: "Sources"
        )
    ]
)
