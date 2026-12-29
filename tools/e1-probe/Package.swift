// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "E1Probe", targets: [
    .target(name: "SharedKernel"),
    .target(name: "MemoryAI", dependencies: ["SharedKernel"]),
    .testTarget(name: "E1ProbeTests", dependencies: ["MemoryAI", "SharedKernel"])
])
