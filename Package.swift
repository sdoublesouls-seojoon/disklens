// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiskLens",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DiskLensCore", targets: ["DiskLensCore"]),
        .executable(name: "DiskLensApp", targets: ["DiskLensApp"]),
        .executable(name: "disklens-cli", targets: ["DiskLensCLI"]),
    ],
    targets: [
        .target(
            name: "DiskLensCore",
            path: "Sources/DiskLensCore"
        ),
        .executableTarget(
            name: "DiskLensApp",
            dependencies: ["DiskLensCore"],
            path: "Sources/DiskLensApp"
        ),
        .executableTarget(
            name: "DiskLensCLI",
            dependencies: ["DiskLensCore"],
            path: "Sources/DiskLensCLI"
        ),
        .testTarget(
            name: "DiskLensCoreTests",
            dependencies: ["DiskLensCore"],
            path: "Tests/DiskLensCoreTests"
        ),
        .testTarget(
            name: "DiskLensAppTests",
            dependencies: ["DiskLensApp"]
        ),
    ]
)
