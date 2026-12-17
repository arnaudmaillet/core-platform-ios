// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PostGrid",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "PostGrid", targets: ["PostGrid"])
    ],
    dependencies: [
        .package(path: "../../Kit/LaunchArguments"),
        .package(path: "../../Kit/CoreModels"),
        // The seam types (`GalleryPost`, the flight's and the reveal's origins,
        // the band's model), re-exported (`PostGridSeam+Export.swift`) so
        // `import PostGrid` still sees them (#2380).
        .package(path: "../PostGridSeam"),
        .package(path: "../MediaCore"),
        .package(path: "../MediaPlayback"),
        .package(path: "../DesignSystem"),
        // For `RevealStandInShaping` only — the stand-in card a reveal's
        // dismissal flies is a CARD, so it lives beside the cell it copies, and
        // the transition vocabulary it satisfies lives in CoreNavigation.
        // CoreNavigation depends on CoreModels alone, so this adds an edge and
        // no cycle.
        .package(path: "../CoreNavigation"),
        // For `PostCardStaking`: a card's like chip STAKES, and the wallet is
        // the store it spends from. CoreStorage depends on CoreModels alone.
        .package(path: "../CoreStorage"),
        // The cards' live like counts (#896).
        .package(path: "../EntityStore"),
        // Captions and text-post bodies animate their emotes.
        .package(path: "../EmoteKit"),
        // The voice component (#2205): a voice post's caption on cards,
        // tiles and history rows (#2208).
        .package(path: "../VoiceKit")
    ],
    targets: [
        .target(
            name: "PostGrid",
            dependencies: [
                "LaunchArguments",
                "CoreModels", "PostGridSeam", "MediaCore", .product(name: "MediaUI", package: "MediaCore"), "MediaPlayback", "DesignSystem", "CoreNavigation", .product(name: "Transitions", package: "CoreNavigation"),
                "CoreStorage", "EntityStore", "EmoteKit",
                .product(name: "VoiceKitUI", package: "VoiceKit")
            ]
        ),
        .testTarget(
            name: "PostGridTests",
            dependencies: [
                // Mock media (#2516): the offline fetchers the suites draw with.
                .product(name: "MediaCoreFixtures", package: "MediaCore"),
                .product(name: "MediaUI", package: "MediaCore"),
                "PostGrid", "CoreStorage", "EntityStore", "EmoteKit", .product(name: "VoiceKitUI", package: "VoiceKit"),
                // The hero's content poses (#2985): the words' twin is posed by them.
                .product(name: "Transitions", package: "CoreNavigation")
            ]
        )
    ]
)
