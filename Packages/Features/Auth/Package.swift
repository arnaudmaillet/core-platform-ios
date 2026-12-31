// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Auth",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Auth", targets: ["Auth"])
    ],
    dependencies: [
        .package(path: "../../Kit/LaunchArguments"),
        .package(path: "../../FeatureInterfaces/AuthInterface"),
        .package(path: "../../Kit/CoreContracts"),
        .package(path: "../../Kit/CoreModels"),
        .package(path: "../../Core/CoreNetworking"),
        .package(path: "../../Core/CoreStorage"),
        .package(path: "../../Core/DesignSystem"),
        .package(path: "../../Tools/TestSupport")
    ],
    targets: [
        .target(
            name: "Auth",
            dependencies: [
                "LaunchArguments",
                "AuthInterface",
                "CoreContracts",
                "CoreModels",
                "CoreNetworking",
                "CoreStorage",
                "DesignSystem"
            ]
        ),
        .testTarget(
            name: "AuthTests",
            dependencies: [
                "Auth",
                // The passkey authenticator's seam and its simulated one (#551).
                "AuthInterface",
                "TestSupport",
                .product(name: "CoreNetworkingMocks", package: "CoreNetworking")
            ]
        )
    ]
)
