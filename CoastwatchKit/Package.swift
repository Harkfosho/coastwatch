// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoastwatchKit",
    defaultLocalization: "en",
    platforms: [.iOS("27.0"), .macOS(.v15)],
    products: [
        .library(name: "CoastwatchCore", targets: ["CoastwatchCore"]),
        .library(name: "CoastwatchFixtures", targets: ["CoastwatchFixtures"]),
    ],
    targets: [
        // Domain models, networking, caching, repositories and scoring. No UI.
        .target(name: "CoastwatchCore"),
        // Recorded API responses and a fake HTTP client, for tests, previews and UI-test runs.
        .target(
            name: "CoastwatchFixtures",
            dependencies: ["CoastwatchCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "CoastwatchCoreTests",
            dependencies: ["CoastwatchCore", "CoastwatchFixtures"]
        ),
    ]
)
