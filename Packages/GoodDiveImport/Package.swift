// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoodDiveImport",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
    ],
    products: [
        .library(name: "GoodDiveImport", targets: ["GoodDiveImport"]),
    ],
    dependencies: [
        .package(path: "../GoodDiveDomain"),
    ],
    targets: [
        .target(
            name: "GoodDiveImport",
            dependencies: [
                .product(name: "GoodDiveDomain", package: "GoodDiveDomain"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "GoodDiveImportTests",
            dependencies: [
                "GoodDiveImport",
                .product(name: "GoodDiveDomain", package: "GoodDiveDomain"),
            ],
            path: "Tests",
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
