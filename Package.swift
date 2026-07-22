// swift-tools-version:6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ConnectToWifi",
    platforms: [.iOS(.v14)],
    products: [
        .library(name: "ConnectToWifi", targets: ["ConnectToWifi"])
    ],
    dependencies: [
        .package(url: "https://github.com/UnpxreTW/SwiftStyleKit.git", exact: "2.1.0"),
    ],
    targets: [
        .target(
            name: "ConnectToWifi",
            dependencies: [],
            swiftSettings: [.swiftLanguageMode(.v6)],
            plugins: [
                .plugin(name: "SwiftStyleLint", package: "SwiftStyleKit"),
            ]
        ),
        .testTarget(
            name: "ConnectToWifiTests",
            dependencies: ["ConnectToWifi"],
            swiftSettings: [.swiftLanguageMode(.v6)],
            plugins: [
                .plugin(name: "SwiftStyleLint", package: "SwiftStyleKit"),
            ]
        )
    ]
)
