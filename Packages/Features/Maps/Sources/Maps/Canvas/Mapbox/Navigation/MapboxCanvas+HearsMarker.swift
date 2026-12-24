import UIKit

/// A canvas that can be asked for one marker's face by name: on the reticle
/// and heard (#3108). `MapboxCanvas` in the app, a fake in tests.
@MainActor
protocol MapMarkerHearing: MapCanvas {
    /// How many times a finger has landed on the map.
    var fingerTouches: Int { get }
    /// `marker`'s face, once the map has drawn it at its camera now.
    func drawnMarkerFrame(for marker: any MapMarker) -> CGRect?
    /// Whether `marker`'s face is the one being looked at: heard, large.
    func hears(_ marker: any MapMarker) -> Bool
    /// Brings `marker`'s face onto the reticle and hears it, as a long press
    /// on it does (#3064, `bringOntoReticle`).
    func hear(_ marker: any MapMarker)
}

extension MapboxCanvas: MapMarkerHearing {
    var fingerTouches: Int { fingerWatch.touches }

    func hears(_ marker: any MapMarker) -> Bool {
        guard !focusIsFree, let id = store.id(of: marker) else { return false }
        return faces.topIDs.first == id
    }

    func hear(_ marker: any MapMarker) {
        guard let id = store.id(of: marker) else { return }
        bringOntoReticle(id) {}
    }
}
