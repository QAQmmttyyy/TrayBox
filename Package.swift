// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrayBox",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TrayBox", targets: ["TrayBox"])
    ],
    targets: [
        .executableTarget(
            name: "TrayBox",
            path: "Sources/TrayBox",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
