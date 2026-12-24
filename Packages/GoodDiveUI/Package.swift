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
    dependencies: [
        .package(path: "../GoodDiveDomain"),
    ],
    targets: [
        .target(
            name: "GoodDiveUI",
            dependencies: [
                .product(name: "GoodDiveDomain", package: "GoodDiveDomain"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "GoodDiveUITests",
            dependencies: [
                "GoodDiveUI",
                .product(name: "GoodDiveDomain", package: "GoodDiveDomain"),
            ],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
