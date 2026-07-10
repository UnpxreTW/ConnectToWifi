// swift-tools-version:6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ConnectToWifi",
    platforms: [.iOS(.v14)],
    products: [
        .library(name: "ConnectToWifi", targets: ["ConnectToWifi"])
    ],
    targets: [
        .target(name: "ConnectToWifi", dependencies: [], swiftSettings: [.swiftLanguageMode(.v6)]),
        // 測試 target 暫留 Swift 5 語言模式：既有 XCTest Linux 探索殘骸（`allTests` / `XCTestManifests` / `LinuxMain`）
        // 是 Swift 6 前的可變 static 樣板，全面遷移屬後續測試重整；本次先讓正式產物（library）走 Swift 6 strict concurrency。
        .testTarget(name: "ConnectToWifiTests", dependencies: ["ConnectToWifi"], swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
