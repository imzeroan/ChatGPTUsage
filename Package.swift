// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "UsageBar",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "UsageBarCore", targets: ["UsageBarCore"]),
        .executable(name: "UsageBar", targets: ["UsageBar"]),
    ],
    targets: [
        .target(
            name: "UsageBarCore",
            path: "Sources/UsageBarCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .executableTarget(
            name: "UsageBar",
            dependencies: ["UsageBarCore"],
            path: "Sources/UsageBar"
        ),
        .testTarget(
            name: "UsageBarCoreTests",
            dependencies: ["UsageBarCore"],
            path: "Tests/UsageBarCoreTests"
        ),
    ]
)
