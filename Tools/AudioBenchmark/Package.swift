// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AudioBenchmark",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.4", traits: ["Diarizer"])
    ],
    targets: [
        .executableTarget(name: "AudioBenchmark", dependencies: [
            .product(name: "FluidAudio", package: "FluidAudio")
        ])
    ]
)
