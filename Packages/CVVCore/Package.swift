// swift-tools-version:5.9
import PackageDescription

// CVVCore: all of cvv Library's logic with no user interface —
// models, local storage, tracking, ratings, search, sources, intelligence, statistics, journal and backups.
// Tested with `swift test` on macOS (GitHub Actions), no simulator needed.
let package = Package(
    name: "CVVCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "CVVCore", targets: ["CVVCore"])],
    targets: [
        .target(name: "CVVCore", path: "Sources/CVVCore"),
        .testTarget(name: "CVVCoreTests", dependencies: ["CVVCore"], path: "Tests/CVVCoreTests",
                    resources: [.copy("Fixtures")]),
    ]
)
