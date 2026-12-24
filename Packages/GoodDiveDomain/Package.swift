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
    ],
    targets: [
        .target(
            name: "GoodDiveDomain",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "GoodDiveDomainTests",
            dependencies: ["GoodDiveDomain"],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
