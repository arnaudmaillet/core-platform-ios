#if DEBUG
import CoreLocation
import UIKit

/// The countries on the Mapbox engine, for now (#2612): nothing drawn — no
/// borders, no lift, no flag discs. The countries on Mapbox are #2613 (a
/// GeoJSON source with fill and line layers, the flags in a symbol layer).
///
/// What a tap on the map means still reaches the host, so the map's own flow
/// is whole: a tap names the country under the finger (`CountryAtlas`, the
/// same lookup `CountryLayer` makes), a locked one opens its offer, and the
/// offer's close flies home.
@MainActor
final class MapboxCountryLayer: MapCountryLayer {
    var onMapTapped: ((CountryAtlas.Country?) -> Void)?
    var onTouchDown: (() -> Void)?
    var onMapGesture: (() -> Void)?
    var onLockedCountryTapped: ((CountryAtlas.Country) -> Void)?
    var onCountryTapped: ((CountryAtlas.Country) -> Void)?
    var access: (any CountryAccess)?
    private(set) var selectedCode: String?
    /// No borders on this map until #2613.
    var hasBorders: Bool { false }
    private let atlas: CountryAtlas

    init(atlas: CountryAtlas = .shared) {
        self.atlas = atlas
    }

    /// Decodes the atlas off the main thread, so the first tap does not.
    func install() {
        Task.detached(priority: .utility) { _ = CountryAtlas.shared.countries }
    }

    func setCountriesWithMarkers(_ codes: Set<String>) {}
    func refreshStyles() {}

    /// Kept, so the host's logic reads what it chose; nothing is lifted.
    func select(_ code: String?, animated: Bool) {
        selectedCode = code
    }

    /// The map was tapped at `coordinate` (not a marker).
    func mapTapped(at coordinate: CLLocationCoordinate2D) {
        onMapTapped?(atlas.country(containing: coordinate))
    }
}
#endif
