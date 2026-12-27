// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MyappCore",
    products: [
        .library(name: "SharedKernel", targets: ["SharedKernel"]),
        .library(name: "StudyDomain", targets: ["StudyDomain"]),
        .library(name: "SyncContracts", targets: ["SyncContracts"]),
        .library(name: "CoachDomain", targets: ["CoachDomain"]),
        .library(name: "LifeDomain", targets: ["LifeDomain"]),
        .library(name: "MemoryAI", targets: ["MemoryAI"])
    ],
    targets: [
        .target(name: "SharedKernel"),
        .target(name: "StudyDomain", dependencies: ["SharedKernel"]),
        .target(name: "SyncContracts", dependencies: ["SharedKernel"]),
        .target(name: "CoachDomain", dependencies: ["SharedKernel"]),
        .target(name: "LifeDomain", dependencies: ["SharedKernel"]),
        .target(name: "MemoryAI", dependencies: ["SharedKernel"]),
        .testTarget(name: "SharedKernelTests", dependencies: ["SharedKernel"]),
        .testTarget(name: "StudyDomainTests", dependencies: ["StudyDomain", "SharedKernel"]),
        .testTarget(name: "SyncContractsTests",
                    dependencies: ["SyncContracts", "SharedKernel", "CoachDomain", "LifeDomain", "StudyDomain", "MemoryAI"],
                    exclude: ["Fixtures"]),
        .testTarget(name: "CoachDomainTests", dependencies: ["CoachDomain", "SharedKernel"]),
        .testTarget(name: "LifeDomainTests", dependencies: ["LifeDomain", "SharedKernel"]),
        .testTarget(name: "MemoryAITests", dependencies: ["MemoryAI", "CoachDomain", "SharedKernel"]),
        // The app's own coach screen model (links into App/Coach) with the
        // Keychain replaced by a dictionary (Shims.swift).
        .testTarget(name: "CoachScreenTests",
                    dependencies: ["MemoryAI", "CoachDomain", "LifeDomain", "StudyDomain", "SyncContracts", "SharedKernel"])
    ]
)
