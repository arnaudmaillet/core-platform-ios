import UIKit

/// Entry point contract for the Maps feature. The app shell depends on this
/// interface package — never on the Maps implementation — so editing Maps
/// internals recompiles nothing but Maps itself.
///
/// Maps is a client-side product surface over the existing `geo_discovery.v1`
/// contract: the map view pans/zooms and queries lightweight pins (the Radar
/// path), and — from Step B — a pin tap opens a vertical snap feed via a custom
/// hero transition (the Focus path). This builder vends only the map surface;
/// the tap-to-feed hand-off is wired inside the feature.
@MainActor
public protocol MapsFeatureBuilding {
    /// The map surface for the Explore tab: a Mapbox map rendering post pins
    /// in the current viewport, re-queried on pan/zoom settle.
    func makeMapViewController() -> UIViewController

    /// The map's favourites as a person's profile sees them (#2703): is this
    /// person one, and the row that adds or removes them.
    ///
    /// Vended here rather than built by the caller because it is STATE, not a
    /// factory: the map's own row writes through this exact list, and a second
    /// one made elsewhere would be a second opinion about who is a favourite.
    /// See `MapProfileFavoriting`.
    var profileFavorites: any MapProfileFavoriting { get }

    /// Whether a person has posts on the map, for the search's "View on
    /// map" (#2713). Vended here for the same reason: it is the answer the
    /// map's own selection reads. See `MapPresenceChecking`.
    var presence: any MapPresenceChecking { get }
}
