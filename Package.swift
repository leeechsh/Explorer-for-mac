// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Explorer",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Explorer", targets: ["Explorer"]),
        .executable(name: "ExplorerMountWorker", targets: ["ExplorerMountWorker"]),
        .library(name: "ExplorerCore", targets: ["ExplorerCore"]),
    ],
    targets: [
        .target(name: "ExplorerCore"),
        .executableTarget(name: "Explorer", dependencies: ["ExplorerCore"]),
        // Mounts and unmounts network locations in its own short-lived process. Shipped in Explorer.app/Contents/Helpers.
        .executableTarget(name: "ExplorerMountWorker", dependencies: ["ExplorerCore"],
                          linkerSettings: [.linkedFramework("NetFS")]),
        .testTarget(name: "ExplorerCoreTests", dependencies: ["ExplorerCore", "ExplorerMountWorker"]),
    ]
)
