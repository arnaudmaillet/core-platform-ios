// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Feed",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Feed", targets: ["Feed"])
    ],
    dependencies: [
        // The tests' wait for a condition (#2389).
        .package(path: "../../Tools/TestSupport"),
        .package(path: "../../Kit/LaunchArguments"),
        .package(path: "../../FeatureInterfaces/FeedInterface"),
        // The text composer's "On the map" row is the map's (#3102).
        .package(path: "../../FeatureInterfaces/MapsInterface"),
        .package(path: "../../FeatureInterfaces/AuthInterface"),
        .package(path: "../../FeatureInterfaces/ProfileInterface"),
        .package(path: "../../Kit/CoreContracts"),
        .package(path: "../../Kit/CoreModels"),
        .package(path: "../../Core/MediaCore"),
        .package(path: "../../Core/MediaPlayback"),
        // The text post's voice caption (#2209): its draft (`VoiceDraft`).
        .package(path: "../../Core/VoiceKit"),
        .package(path: "../../Core/CoreNavigation"),
        .package(path: "../../Core/CoreNetworking"),
        .package(path: "../../Core/CoreRealtime"),
        .package(path: "../../Core/CoreStorage"),
        // Each tab's last pages on the device (#893).
        .package(path: "../../Core/CacheKit"),
        .package(path: "../../Core/LocalStore"),
        // One post and one profile per id, shared by every screen (#896).
        .package(path: "../../Core/EntityStore"),
        .package(path: "../../Core/DesignSystem"),
        .package(path: "../../Core/EmoteKit"),
        .package(path: "../../Core/PostGrid"),
        // The grid and list surfaces the place page, post sets and the
        // builder's pages are drawn with (#2379).
        .package(path: "../../Core/PostSurfaces"),
        .package(path: "../../Core/ShareSheet"),
        // The place page is a hero page, the profile's container (#1656).
        .package(path: "../../Core/HeroPage"),
        // The thread rows and the conversation's row values (#2380).
        .package(path: "../../Core/ThreadKit"),
        // A like batch's `first_tap_at` is a `Google_Protobuf_Timestamp` (#676).
        .package(url: "https://github.com/apple/swift-protobuf.git", from: "1.28.0")
    ],
    targets: [
        .target(
            name: "Feed",
            dependencies: [
                "LaunchArguments",
                "ThreadKit",
                "FeedInterface",
                "MapsInterface",
                "AuthInterface",
                "ProfileInterface",
                "CoreContracts",
                "CoreModels",
                "MediaCore",
                .product(name: "MediaUI", package: "MediaCore"),
                "MediaPlayback",
                "VoiceKit",
                // The voice component, shared with every surface that draws
                // a voice post (#2205).
                .product(name: "VoiceKitUI", package: "VoiceKit"),
                "CoreNavigation", .product(name: "Transitions", package: "CoreNavigation"),
                "CoreRealtime",
                "CoreStorage",
                "CacheKit",
                "LocalStore",
                "EntityStore",
                "DesignSystem",
                "EmoteKit",
                // ⚠️ The library target, not only the test one. `PostCounterReader`
                // lives in CoreNetworking and this feature reads its counters
                // through it — declared here because a warm derived-data tree
                // resolves a module the whole graph can see, and only a clean
                // build asks whether THIS target was entitled to it.
                "CoreNetworking",
                "PostGrid",
                "PostSurfaces",
                // The place page's QR bubble opens the profile's share sheet.
                "ShareSheet",
                "HeroPage",
                .product(name: "SwiftProtobuf", package: "swift-protobuf")
            ]
        ),
        .testTarget(
            name: "FeedTests",
            dependencies: [
                "TestSupport",
                // The hero's conformance kit (#3016).
                .product(name: "TransitionsTestKit", package: "CoreNavigation"),
                // Mock media (#2516): the offline fetchers the suites draw with.
                .product(name: "MediaCoreFixtures", package: "MediaCore"),
                .product(name: "MediaUI", package: "MediaCore"),
                "ThreadKit",
                "Feed",
                "MapsInterface",
                "DesignSystem",
                .product(name: "VoiceKitUI", package: "VoiceKit"),
                "EmoteKit",
                "CoreNavigation", .product(name: "Transitions", package: "CoreNavigation"),
                "CoreNetworking",
                "CoreStorage",
                "CacheKit",
                "LocalStore",
                "EntityStore",
                "PostGrid",
                "PostSurfaces",
                "HeroPage",
                // `SnapShareInPlaceTests` drives the post's share sheet (#2719).
                "ShareSheet",
                .product(name: "CoreNetworkingMocks", package: "CoreNetworking"),
                .product(name: "CoreRealtimeMocks", package: "CoreRealtime")
            ]
        )
    ]
)
