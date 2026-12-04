// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Search",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Search", targets: ["Search"])
    ],
    dependencies: [
        .package(path: "../../FeatureInterfaces/AuthInterface"),
        .package(path: "../../FeatureInterfaces/SearchInterface"),
        // "View on map" asks the map whether a person has posts there (#2713).
        .package(path: "../../FeatureInterfaces/MapsInterface"),
        .package(path: "../../Kit/CoreContracts"),
        .package(path: "../../Kit/CoreModels"),
        // Its launch arguments, declared (#2374).
        .package(path: "../../Kit/LaunchArguments"),
        .package(path: "../../Core/CoreNavigation"),
        .package(path: "../../Core/CoreNetworking"),
        .package(path: "../../Core/CoreStorage"),
        .package(path: "../../Core/DesignSystem"),
        .package(path: "../../Core/MediaCore"),
        .package(path: "../../Core/LocalStore"),
        .package(path: "../../Core/CacheKit")
    ],
    targets: [
        .target(
            name: "Search",
            dependencies: [
                // `ViewerScoped`: the person rows' follow state is the
                // viewer's, and drops on a viewer change (#892).
                "AuthInterface",
                "SearchInterface",
                "MapsInterface",
                "CoreContracts",
                "CoreModels",
                "LaunchArguments",
                "CoreNavigation", .product(name: "Transitions", package: "CoreNavigation"),
                // `NetworkFailure`: the repository error keeps why a call
                // failed, so the screen can say "You're offline" (#794).
                "CoreNetworking",
                "CoreStorage",
                "DesignSystem",
                "MediaCore",
                .product(name: "MediaUI", package: "MediaCore"),
                // The resting screen's trending people, on the device (#893).
                "LocalStore"
            ]
        ),
        .testTarget(
            name: "SearchTests",
            dependencies: [
                // Mock media (#2516): the offline fetchers the suites draw with.
                .product(name: "MediaCoreFixtures", package: "MediaCore"),
                "Search",
                "AuthInterface",
                "MapsInterface",
                "CoreNavigation",
                "CoreNetworking",
                "CoreStorage",
                "MediaCore",
                .product(name: "MediaUI", package: "MediaCore"),
                "LocalStore",
                // `ManualCacheClock`: the store and the screens share one
                // clock in the cold-start tests.
                "CacheKit",
                .product(name: "CoreNetworkingMocks", package: "CoreNetworking")
            ]
        )
    ]
)
