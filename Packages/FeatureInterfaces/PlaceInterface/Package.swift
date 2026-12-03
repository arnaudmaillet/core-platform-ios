// swift-tools-version: 6.0
import PackageDescription

// The Place feature's contract (#2381): the place page's builder, and the
// values the map hands it (its identity, query and dock pin). Maps and the
// app shell depend on this, never on Place itself.
let package = Package(
    name: "PlaceInterface",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "PlaceInterface", targets: ["PlaceInterface"])
    ],
    targets: [
        .target(name: "PlaceInterface")
    ]
)
