// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QuotaIsland",
    defaultLocalization: "fr",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "QuotaIsland",
            targets: ["QuotaIsland"]
        )
    ],
    targets: [
        .executableTarget(
            name: "QuotaIsland",
            path: "Sources/QuotaIsland",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Charts"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
