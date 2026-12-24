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
    targets: [
        .target(
            name: "GoodDivePersistence",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "GoodDivePersistenceTests",
            dependencies: ["GoodDivePersistence"],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
