// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Psst",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Psst"),
        .testTarget(name: "PsstTests", dependencies: ["Psst"])
    ]
)
