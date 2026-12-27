import MapboxMaps
import MediaCore

/// Which frame is the first that shows the map (#3196): the style is in, the
/// first camera is applied, and the ground's tiles are there.
///
/// ⚠️ NOT MAPBOX'S "FULL" FRAME ALONE, nor `onMapLoaded`: they also wait for
/// everything else on the map, and never came in 100 frames with the faces
/// moving on a map that showed all it had (traced on the simulator,
/// 2026-12-27). Pure.
struct MapFirstFrame {
    /// The sources laid over the ground: theirs being in says nothing of it.
    static let overlays: Set<String> = [MapboxCountrySpec.sourceID, MapboxCalmBase.sourceID]

    /// Whether a ground is to come; a build without a token has none
    /// (`MapboxTokenlessStyle`).
    var awaitsTiles = true

    /// `source` says every tile the view needs of it is in (`allIn`), or not.
    mutating func tileCame(source: String, allIn: Bool) {
        if allIn, !Self.overlays.contains(source) { awaitsTiles = false }
    }

    func shows(isFull: Bool, isStyleLoaded: Bool, isCameraSet: Bool) -> Bool {
        isStyleLoaded && isCameraSet && (isFull || !awaitsTiles)
    }
}

extension MapboxCanvas {
    func whenDrawn(_ drawn: @escaping @MainActor () -> Void) {
        var first = MapFirstFrame(awaitsTiles: !isTokenless)
        let tiles = map.onSourceDataLoaded.observe { event in
            guard event.type == .tile else { return }
            first.tileCame(source: event.sourceId, allIn: event.loaded == true)
            if !first.awaitsTiles { LaunchTimeline.mark("map.tiles") }
        }
        let frames = map.onRenderFrameFinished.observe { [weak self] frame in
            guard let self, first.shows(
                isFull: frame.renderMode == .full, isStyleLoaded: isStyleLoaded, isCameraSet: pendingCamera == nil
            ) else { return }
            firstFrame = []
            drawn()
        }
        firstFrame = [tiles, frames]
    }
}
