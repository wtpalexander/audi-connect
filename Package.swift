// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AudiConnect",
    platforms: [.iOS(.v16), .macOS(.v13), .watchOS(.v9), .tvOS(.v16)],
    products: [
        .executable(name: "AudiConnectCLT", targets: ["AudiConnectCLT"]),
        .library(name: "AudiConnect", targets: ["AudiConnect"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.2.2"),
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.6.0"),
    ],
    targets: [
        .target(
            name: "AudiConnect",
            dependencies: [
                .product(name: "SwiftSoup", package: "SwiftSoup"),
            ]
        ),
        .testTarget(
            name: "AudiConnectTests",
            dependencies: ["AudiConnect"]
        ),
        .executableTarget(
            name: "AudiConnectCLT",
            dependencies: [
                .target(name: "AudiConnect", condition: .when(platforms: [.macOS])),
                .product(
                    name: "ArgumentParser",
                    package: "swift-argument-parser",
                    condition: .when(platforms: [.macOS])
                ),
            ]
        ),
    ]
)
