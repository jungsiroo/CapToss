// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CapToss",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "CapToss", path: "Sources/CapToss")
    ]
)
