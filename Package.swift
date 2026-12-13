// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Idlemark",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Idlemark", targets: ["Idlemark"]),
    ],
    targets: [
        // Pure Foundation logic: grouping, idle rules, parsing, formatting. Unit-tested.
        .target(name: "IdlemarkCore", path: "Sources/IdlemarkCore"),
        // The SwiftUI macOS app.
        .executableTarget(
            name: "Idlemark",
            dependencies: ["IdlemarkCore"],
            path: "Sources/Idlemark"
        ),
        .testTarget(
            name: "IdlemarkCoreTests",
            dependencies: ["IdlemarkCore"],
            path: "Tests/IdlemarkCoreTests"
        ),
    ]
)
