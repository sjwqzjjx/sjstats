// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SJStats",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SJStats", targets: ["SJStats"]),
        .library(name: "SJStatsCore", targets: ["SJStatsCore"]),
    ],
    targets: [
        .target(name: "CSocketTable"),
        .target(name: "CSMC"),
        .target(
            name: "SJStatsCore",
            dependencies: ["CSocketTable", "CSMC"],
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("SystemConfiguration"), .linkedFramework("CoreWLAN")]
        ),
        .executableTarget(
            name: "SJStats",
            dependencies: ["SJStatsCore"]
        ),
        .testTarget(
            name: "SJStatsCoreTests",
            dependencies: ["SJStatsCore"]
        ),
    ]
)
