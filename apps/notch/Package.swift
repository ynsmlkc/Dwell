// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DwellNotch",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "DwellNotch", path: "Sources/DwellNotch"),
    ]
)
