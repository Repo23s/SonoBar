// swift-tools-version: 5.9
import PackageDescription

// The protocol target is pure Swift so `swift test` runs on Linux.
// The menu-bar app is compiled by scripts/build-macos.sh on macOS.
let package = Package(
    name: "SonoBar",
    products: [
        .library(name: "SonoBarProtocol", targets: ["SonoBarProtocol"]),
    ],
    targets: [
        .target(
            name: "SonoBarProtocol",
            path: "Sources/SonoBarProtocol"
        ),
        .testTarget(
            name: "SonoBarProtocolTests",
            dependencies: ["SonoBarProtocol"],
            path: "Tests/SonoBarProtocolTests"
        ),
    ]
)
