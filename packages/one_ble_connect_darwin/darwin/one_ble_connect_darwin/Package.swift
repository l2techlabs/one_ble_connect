// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "one_ble_connect_darwin",
    platforms: [
        .iOS("13.0")
        // Stage 2: .macOS(...)
    ],
    products: [
        .library(name: "one-ble-connect-darwin", targets: ["one_ble_connect_darwin"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "one_ble_connect_darwin",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
