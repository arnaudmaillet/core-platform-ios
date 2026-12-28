// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Maps",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Maps", targets: ["Maps"])
    ],
    dependencies: [
        .package(path: "../../Kit/LaunchArguments"),
        .package(path: "../../FeatureInterfaces/MapsInterface"),
        .package(path: "../../FeatureInterfaces/FeedInterface"),
        // The place page's builder (#2381).
        .package(path: "../../FeatureInterfaces/PlaceInterface"),
        .package(path: "../../Kit/CoreContracts"),
        .package(path: "../../Kit/CoreModels"),
        .package(path: "../../Core/CoreNavigation"),
        // The stake packs and profile items the Shop sells (#2385).
        .package(path: "../../FeatureInterfaces/WalletInterface"),
        .package(path: "../../Core/CoreNetworking"),
        .package(path: "../../Core/CoreStorage"),
        .package(path: "../../Core/DesignSystem"),
        .package(path: "../../Core/MediaCore"),
        .package(path: "../../Core/PostGrid"),
        .package(path: "../../Core/MediaPlayback"),
        .package(path: "../../Core/CacheKit"),
        .package(path: "../../Core/LocalStore"),
        .package(path: "../../Core/EmoteKit"),
        // The voice component (#2205): a voice pin's mark (#2208).
        .package(path: "../../Core/VoiceKit"),
        // `settle`: the row's tests wait on a follow heard (#2712).
        .package(path: "../../Tools/TestSupport"),
        // The map's engine (#2612, epic #2607; the only one, Debug and
        // Release, since #2675). Pinned: the spike (#2609) measured 11.36.0.
        .package(url: "https://github.com/mapbox/mapbox-maps-ios.git", exact: "11.36.0")
    ],
    targets: [
        .target(
            name: "Maps",
            dependencies: [
                "LaunchArguments",
                "MapsInterface",
                "FeedInterface",
                "PlaceInterface",
                "CoreContracts",
                "CoreModels",
                "CoreNavigation", "WalletInterface", .product(name: "Instrumentation", package: "CoreNavigation"), .product(name: "Transitions", package: "CoreNavigation"),
                // The debug dashboard's "Map usage" (#2935), DEBUG only.
                .product(name: "DebugDashboard", package: "CoreNavigation"),
                // `NetworkFailure`: the repository error keeps why a call
                // failed, so the screen can say "You're offline" (#794).
                "CoreNetworking",
                "CoreStorage",
                "DesignSystem",
                "MediaCore",
                .product(name: "MediaUI", package: "MediaCore"),
                "MediaPlayback",
                "PostGrid",
                // The flag palette lives in the device cache's UI assets class
                // (#971).
                "CacheKit",
                // The pins of the last viewports, on the device (#893).
                "LocalStore",
                // A text post's words on its Shop card, emotes animated (#1075).
                "EmoteKit",
                .product(name: "VoiceKitUI", package: "VoiceKit"),
                .product(name: "MapboxMaps", package: "mapbox-maps-ios")
            ],
            // The world's borders (`CountryAtlas`), imported from Natural
            // Earth by `Scripts/import-country-borders.py`; the round flags
            // (`FlagPalette`), imported from circle-flags (MIT) by
            // `Scripts/import-circle-flags.py`, and their licence.
            resources: [
                .copy("Resources/countries.json"),
                .copy("Resources/disputed-areas.json"),
                .process("Resources/Flags/Flags.xcassets"),
                .copy("Resources/Flags/LICENSE")
            ]
        ),
        .testTarget(
            name: "MapsTests",
            dependencies: [
                // Mock media (#2516): the offline fetchers the suites draw with.
                .product(name: "MediaCoreFixtures", package: "MediaCore"),
                .product(name: "MediaUI", package: "MediaCore"),
                "LaunchArguments",
                "Maps",
                "MapsInterface",
                "FeedInterface",
                "MediaPlayback",
                "PlaceInterface",
                // `AppRoute` / `PlaceLink`: a place's share link opens it (#985).
                "CoreNavigation", "WalletInterface",
                // The focus spot's dashboard rows (#2942), DEBUG only.
                .product(name: "DebugDashboard", package: "CoreNavigation"),
                // The live objects' census (#3128).
                .product(name: "Instrumentation", package: "CoreNavigation"),
                // The hero's conformance kit (#3016).
                .product(name: "TransitionsTestKit", package: "CoreNavigation"),
                "DesignSystem",
                "CoreModels",
                "CoreNetworking",
                "CoreStorage",
                "CacheKit",
                "LocalStore",
                "PostGrid",
                .product(name: "VoiceKitUI", package: "VoiceKit"),
                .product(name: "CoreNetworkingMocks", package: "CoreNetworking"),
                "TestSupport",
                // The Mapbox engine's layer encoding (#2612), tested without a
                // map view or a token.
                .product(name: "MapboxMaps", package: "mapbox-maps-ios")
            ]
        )
    ]
)
