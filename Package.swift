// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "EVCCMenuBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "EVCCMenuBar", targets: ["EVCCMenuBar"])
    ],
    targets: [
        .executableTarget(
            name: "EVCCMenuBar",
            path: "Sources"
        )
    ]
)