// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "JARVIS",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "JARVIS", targets: ["JARVIS"])
    ],
    targets: [
        .executableTarget(
            name: "JARVIS",
            path: "Sources/JARVIS",
            resources: [.process("Resources")]
        )
    ]
)
