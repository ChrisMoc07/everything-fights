// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "EverythingFightsKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "EverythingFightsKit", targets: ["EverythingFightsKit"]),
    ],
    targets: [
        .target(
            name: "EverythingFightsKit",
            resources: [.copy("Resources/catalog.json")]
        ),
        .testTarget(
            name: "EverythingFightsKitTests",
            dependencies: ["EverythingFightsKit"]
        ),
    ]
)
