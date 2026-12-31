// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "HomeWatchCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "HomeWatchCore", targets: ["HomeWatchCore"])],
    targets: [
        .target(name: "HomeWatchCore"),
        .testTarget(name: "HomeWatchCoreTests", dependencies: ["HomeWatchCore"]),
    ]
)
