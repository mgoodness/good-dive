// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoodDiveUI",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
    ],
    products: [
        .library(name: "GoodDiveUI", targets: ["GoodDiveUI"]),
    ],
    targets: [
        .target(
            name: "GoodDiveUI",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "GoodDiveUITests",
            dependencies: ["GoodDiveUI"],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
