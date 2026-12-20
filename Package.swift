// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JARVIS",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "JARVISCore", targets: ["JARVISCore"]),
        .library(name: "JARVISServices", targets: ["JARVISServices"]),
        .executable(name: "JARVIS", targets: ["JARVIS"])
    ],
    targets: [
        .target(
            name: "JARVISCore",
            path: "Sources/JARVISCore"
        ),
        .target(
            name: "JARVISServices",
            dependencies: ["JARVISCore"],
            path: "Sources/JARVISServices"
        ),
        .executableTarget(
            name: "JARVIS",
            dependencies: ["JARVISCore", "JARVISServices"],
            path: "Sources/JARVIS",
            exclude: ["Resources/Earth/earth-day-original.jpg"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "JARVISCoreTests",
            dependencies: ["JARVISCore", "JARVISServices"],
            path: "Tests/JARVISCoreTests"
        )
    ]
)
