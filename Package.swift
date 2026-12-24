// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LiveCaptions",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: [])
    ],
    targets: [
        .executableTarget(name: "LiveCaptions", dependencies: ["FluidAudio"]),
        .testTarget(name: "LiveCaptionsTests", dependencies: ["LiveCaptions"])
    ],
    swiftLanguageModes: [.v5]
)
