// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ColabPilot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ColabPilot", targets: ["ColabPilot"])
    ],
    targets: [
        .executableTarget(
            name: "ColabPilot",
            path: "Sources/ColabPilot"
        )
    ]
)
