// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SJStats",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SJStats", targets: ["SJStats"]),
        .library(name: "SJStatsCore", targets: ["SJStatsCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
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
            dependencies: ["SJStatsCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "SJStatsCoreTests",
            dependencies: ["SJStatsCore"]
        ),
    ]
)
