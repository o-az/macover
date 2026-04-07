// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Macover",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Macover",
            path: "Sources",
            swiftSettings: [.swiftLanguageMode(.v6)],
        ),
    ],
)
