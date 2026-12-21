// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PiDoor",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PiDoor",
            path: "Sources/PiDoor"
        )
    ]
)
