// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AkkuStat",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AkkuStat",
            path: "Sources/AkkuStat",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
