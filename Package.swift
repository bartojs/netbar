// swift-tools-version:5.5
import PackageDescription

let package = Package(
    name: "NetBar",
    platforms: [.macOS(.v10_15)],
    targets: [
        .executableTarget(
            name: "NetBar",
            path: "Sources/NetBar"
        )
    ]
)