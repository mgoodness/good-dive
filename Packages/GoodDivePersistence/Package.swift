// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoodDivePersistence",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
    ],
    products: [
        .library(name: "GoodDivePersistence", targets: ["GoodDivePersistence"]),
    ],
    dependencies: [
        .package(path: "../GoodDiveDomain"),
    ],
    targets: [
        .target(
            name: "GoodDivePersistence",
            dependencies: [
                .product(name: "GoodDiveDomain", package: "GoodDiveDomain"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "GoodDivePersistenceTests",
            dependencies: [
                "GoodDivePersistence",
                .product(name: "GoodDiveDomain", package: "GoodDiveDomain"),
                .product(name: "GoodDiveStoreContract", package: "GoodDiveDomain"),
            ],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
