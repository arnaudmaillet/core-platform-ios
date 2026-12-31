#if DEBUG || LOAD_SUITE
import Instrumentation
import MediaCore
import MediaPlayback
import UIKit

// What the map holds alive, for the load suite (#3128), the endurance journey
// and the debug dashboard's "Live objects" (`LiveCensus`).

extension MapboxCanvas {
    /// The map's counts: its faces and markers, the views and gestures on it,
    /// and the canvas itself — two canvases mean a second map.
    var heldCounts: [String: Int] {
        var counts = faces.heldCounts.merging(store.heldCounts) { $0 + $1 }
        let tree = Self.tree(of: container)
        counts["map.canvases"] = 1
        counts["map.views"] = tree.views
        counts["map.gestures"] = tree.gestures
        counts["map.concealed"] = concealedIDs.count
        counts["map.movers"] = movers
        return counts
    }

    /// The views under `root`, itself included, and their recognisers.
    static func tree(of root: UIView) -> (views: Int, gestures: Int) {
        var views = 0, gestures = 0
        var stack: [UIView] = [root]
        while let view = stack.popLast() {
            views += 1
            gestures += view.gestureRecognizers?.count ?? 0
            stack += view.subviews
        }
        return (views, gestures)
    }
}

/// The decoded images something keeps alive (#3166), each counted once
/// however many hold it: they are megabytes each, and nothing else in the
/// census says so.
struct MapHeldImages {
    private var bytes: [ObjectIdentifier: Int] = [:]

    var count: Int { bytes.count }
    var kilobytes: Int { bytes.values.reduce(0, +) / 1_024 }

    mutating func add(_ image: CGImage?) {
        guard let image else { return }
        bytes[ObjectIdentifier(image)] = image.bytesPerRow * image.height
    }

    mutating func add(_ art: AnimatedIconArt?) {
        switch art {
        case .sheet(let sheet): add(sheet.sheet.cgImage)
        case .decomposed(let still): add(still.mark.cgImage)
        case nil: break
        }
    }
}

extension MapboxMarkerStore {
    /// The whole preview sheets the markers' cards wear.
    var heldSheets: MapHeldImages {
        order.reduce(into: MapHeldImages()) { $0.add(entry($1)?.builtView?.card.wornPreview?.art) }
    }

    /// The covers and authors' faces the markers' cards wear.
    var heldCovers: MapHeldImages {
        order.reduce(into: MapHeldImages()) { held, id in
            let card = entry(id)?.builtView?.card
            held.add(card?.wholeCover?.cgImage)
            held.add(card?.textAvatar?.cgImage)
        }
    }
}

extension MapsViewController {
    /// The screen's counts: the pins it follows and what it keeps by post.
    var heldCounts: [String: Int] {
        [
            "screen.maps": 1, "screen.pins": pins.count, "screen.displayed": displayed.count,
            "screen.territories": pinTerritories.count, "screen.authors": mvp.postAuthors?.known.count ?? 0,
            "screen.avatars": mvp.avatarsGiven.count, "screen.heard": heardFace.current == nil ? 0 : 1,
            "screen.heardKept": heardFace.kept == nil ? 0 : 1,
        ]
    }

    /// The census follows this screen, its canvas and the players they share.
    func watchHeldObjects() {
        LiveCensus.watch(self) { $0.heldCounts }
        if let mapbox = canvas as? MapboxCanvas { LiveCensus.watch(mapbox) { $0.heldCounts } }
        if let videoPool { LiveCensus.watch(videoPool) { $0.heldCounts } }
    }
}
#endif
