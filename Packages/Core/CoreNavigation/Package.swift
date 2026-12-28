// swift-tools-version: 6.0
import PackageDescription

// Five targets, one per responsibility (#2384), each built on the ones above
// it in this list:
//
//   Instrumentation   interaction latency, the zoom census, settle watches
//   CoreNavigation    routes, tabs, the drawer, the arbiters, the viewport
//                     share and the screen covers
//   Transitions       the hero, zoom, reveal and slide transition engine
//   DebugDashboard    the DEBUG dashboard and its interface tools
//   TransitionsTestKit  the rules every hero adopter keeps (#3016): linked by
//                     test targets only, it does not build in Release
//
// One package, so they share `package` access.
let package = Package(
    name: "CoreNavigation",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "CoreNavigation", targets: ["CoreNavigation"]),
        .library(name: "Transitions", targets: ["Transitions"]),
        .library(name: "Instrumentation", targets: ["Instrumentation"]),
        .library(name: "DebugDashboard", targets: ["DebugDashboard"]),
        .library(name: "TransitionsTestKit", targets: ["TransitionsTestKit"])
    ],
    dependencies: [
        .package(path: "../../Kit/LaunchArguments"),
        .package(path: "../../Kit/CoreModels"),
        // `MotionPreference`: the hero motion policy and the drawer honour the
        // app-level Reduce Motion alongside the iOS setting (#468).
        .package(path: "../DesignSystem"),
        // The tests' wait for a condition (#2389).
        .package(path: "../../Tools/TestSupport")
    ],
    targets: [
        .target(name: "Instrumentation", dependencies: ["LaunchArguments", "CoreModels", "DesignSystem"]),
        .target(
            name: "CoreNavigation",
            dependencies: ["Instrumentation", "LaunchArguments", "CoreModels", "DesignSystem"]
        ),
        .target(
            name: "Transitions",
            dependencies: ["CoreNavigation", "Instrumentation", "LaunchArguments", "CoreModels", "DesignSystem"]
        ),
        .target(
            name: "DebugDashboard",
            dependencies: ["CoreNavigation", "Transitions", "Instrumentation", "LaunchArguments", "CoreModels", "DesignSystem"]
        ),
        // Under Tests/: test code, held to no rule of the product's sources.
        .target(
            name: "TransitionsTestKit", dependencies: ["Transitions", "DesignSystem", "TestSupport"],
            path: "Tests/TransitionsTestKit"
        ),
        .testTarget(
            name: "CoreNavigationTests",
            dependencies: ["CoreNavigation", "Transitions", "Instrumentation", "DebugDashboard", "TransitionsTestKit", "TestSupport"]
        )
    ]
)
