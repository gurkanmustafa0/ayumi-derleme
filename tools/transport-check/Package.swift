// swift-tools-version: 5.9
import PackageDescription

// The app's own network code (App/Coach/CoachTransport.swift) against a
// local server on the Mac: Linux has no `URLSession.bytes`. Copied with
// `cp -RL` before the run (the sources are links). Never calls the provider.
let package = Package(
    name: "TransportCheck",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SharedKernel"),
        .target(name: "MemoryAI", dependencies: ["SharedKernel"]),
        .target(name: "Transport", dependencies: ["MemoryAI"]),
        .testTarget(name: "TransportTests", dependencies: ["Transport", "MemoryAI"])
    ]
)
