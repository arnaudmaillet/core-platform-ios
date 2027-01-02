// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Upload",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Upload", targets: ["Upload"])
    ],
    dependencies: [
        .package(path: "../../FeatureInterfaces/AuthInterface"),
        // The Text Post screen is drawn by Feed. The INTERFACE only — Upload
        // hands it a publisher, the way Chat hands it a thread driver.
        .package(path: "../../FeatureInterfaces/FeedInterface"),
        // The "On the map" row and its sheet are the map's (#3102).
        .package(path: "../../FeatureInterfaces/MapsInterface"),
        // What the app opens from here (#2375): `UploadFeatureBuilding`.
        .package(path: "../../FeatureInterfaces/UploadInterface"),
        .package(path: "../../Kit/CoreContracts"),
        .package(path: "../../Kit/CoreModels"),
        // Its launch arguments, declared (#2374).
        .package(path: "../../Kit/LaunchArguments"),
        // A screen closes itself through its stack's arbiter (#1144).
        .package(path: "../../Core/CoreNavigation"),
        // The picker wears the app's chrome: the segmented strip in its bottom
        // toolbar, the spacing scale, the empty states.
        .package(path: "../../Core/DesignSystem"),
        .package(path: "../../Core/MediaCore"),
        .package(path: "../../Core/MediaPlayback"),
        // An edited caption shows on every screen at once (#3109).
        .package(path: "../../Core/EntityStore"),
        // The stickers the editor lays over a picture — the catalogue Chat's
        // strip plays, moved where two features can share it.
        .package(path: "../../Core/StickerKit"),
        // The caption field's emote panel and `:query` suggestions.
        .package(path: "../../Core/EmoteKit"),
        // The audio session while the camera films to a sound (#3113): the voice
        // engine's, so the two never take it from each other half way.
        .package(path: "../../Core/VoiceKit"),
        .package(path: "../../Core/CoreNetworking"),
        // The drafts, and the safety copy of the post being made (#3106).
        .package(path: "../../Core/CoreStorage"),
        // A published clip moves into the device cache (#898).
        .package(path: "../../Core/CacheKit"),
        // Tests only: `settle(until:)`.
        .package(path: "../../Tools/TestSupport")
    ],
    targets: [
        .target(
            name: "Upload",
            dependencies: [
                "AuthInterface",
                "FeedInterface",
                "MapsInterface",
                "UploadInterface",
                "CoreContracts",
                "CoreModels",
                "LaunchArguments",
                "CoreNavigation",
                .product(name: "Transitions", package: "CoreNavigation"),
                "CoreNetworking",
                "CoreStorage",
                "DesignSystem",
                "EntityStore",
                "MediaCore",
                .product(name: "MediaUI", package: "MediaCore"),
                "MediaPlayback",
                "StickerKit",
                "EmoteKit",
                "VoiceKit",
                "CacheKit"
            ],
            // The photograph a VIDEO's look cards are drawn from, read back
            // through `Bundle.module` by `MediaLookReference`.
            //
            // .copy, not .process: StickerKit's shape, and for its second
            // reason as well as its first — the folder keeps its structure in
            // the bundle, so the licence note beside the picture travels with
            // it rather than being left behind in a commit message. There is
            // nothing for an asset-catalogue rule to do to one JPEG that the
            // cards do not already do themselves.
            resources: [.copy("Resources/LookReference")]
        ),
        .testTarget(
            name: "UploadTests",
            dependencies: [
                // Mock media (#2516): the offline fetchers the suites draw with.
                .product(name: "MediaCoreFixtures", package: "MediaCore"),
                .product(name: "MediaPlaybackFixtures", package: "MediaPlayback"),
                "Upload",
                .product(name: "Transitions", package: "CoreNavigation"),
                "CoreStorage",
                "TestSupport",
                "EntityStore",
                "UploadInterface",
                "FeedInterface",
                "MapsInterface",
                // Declared because the tests import it: the editor's tests read
                // what its category strip is wearing, and `PagedTabBar` is
                // DesignSystem's. It would compile without this line — SwiftPM
                // puts every package dependency's module on the search path for
                // each target here, which is why the composer's tests import
                // five modules this list never names — so this states intent
                // rather than fixing a break.
                "DesignSystem",
                // Same reason: `NewPostTests` synthesises a real clip with
                // `PlaceholderVideoFetcher` (MediaPlaybackFixtures, below) so the
                // publish path opens genuine H.264 bytes rather than a URL that
                // merely looks like one.
                "MediaPlayback",
                "CoreNetworking",
                .product(name: "CoreNetworkingMocks", package: "CoreNetworking")
            ]
        )
    ]
)
