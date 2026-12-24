// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoodDiveDomain",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
    ],
    products: [
        .library(name: "GoodDiveDomain", targets: ["GoodDiveDomain"]),
        .library(name: "GoodDiveStoreContract", targets: ["GoodDiveStoreContract"]),
    ],
    targets: [
        .target(
            name: "GoodDiveDomain",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "GoodDiveStoreContract",
            dependencies: ["GoodDiveDomain"],
            path: "Sources/GoodDiveStoreContract",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "GoodDiveDomainTests",
            dependencies: ["GoodDiveDomain", "GoodDiveStoreContract"],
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
