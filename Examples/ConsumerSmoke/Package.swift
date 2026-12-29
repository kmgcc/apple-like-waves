// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ConsumerSmoke",
    platforms: [
        .macOS(.v14),
        .iOS(.v16)
    ],
    dependencies: [
        .package(name: "apple-like-waves", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "ConsumerSmoke",
            dependencies: [
                .product(name: "Alwave", package: "apple-like-waves")
            ]
        )
    ]
)
