// swift-tools-version: 5.9
import PackageDescription

// Exercise the shared sources without requesting administrator access.
let package = Package(
    name: "HALSwitchCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "HALSwitchCore", path: "Shared"),
        .testTarget(name: "CoreTests", dependencies: ["HALSwitchCore"], path: "Tests")
    ]
)
