import LaunchArguments
import MapKit

/// What the map is drawn with — ONE configuration, at every zoom: the
/// standard map, flat, muted, its points of interest excluded, no traffic.
///
/// ## Why one, and never a switch
///
/// #302 swapped `preferredConfiguration` from the standard map to hybrid
/// imagery with realistic elevation past 12 000 km, to reach MapKit's 3D
/// globe. On a device that read as two different maps with a cut between
/// them (satellite imagery replacing the drawn map in one frame). It was
/// also the only code that re-created MapKit's renderer mid-session — from
/// inside `regionDidChangeAnimated`, with the clusters reconciled right
/// after — and a zoom-out there stopped on `hit program assert` (a C assert
/// inside MapKit's stack). The map is configured once, in
/// `configureMapView`, and nothing reassigns `preferredConfiguration`.
///
/// ## Why no globe
///
/// The globe Apple Plans draws in its standard style is not MapKit's to
/// give: MapKit curves only its imagery configurations into a globe. The
/// standard map stays a flat world at every elevation style (measured on
/// the iOS 27 simulator; an Apple DTS answer on the Developer Forums says
/// the same of devices — "The Apple Maps app isn't just a MapKit view").
/// So the map is the standard one everywhere, and its widest view is the
/// flat world, where MapKit clamps the camera at ~26 300 km.
///
/// Flat, not realistic: realistic elevation only matters under a pitched
/// camera (terrain, 3D landmarks), which this map is not about, and flat is
/// the look and cost the map had before #302.
///
/// ## Why muted
///
/// MapKit's default emphasis paints parks and woods a strong green, colours
/// the road shields and saturates water and borders: the posts' bubbles and
/// markers competed with the map under them. `.muted` is MapKit's own
/// toned-down style, light and dark, so what sits on the map reads first.
/// It is part of the one configuration, never switched mid-session.
/// DEBUG `-map-emphasis-default` keeps MapKit's default emphasis, to compare
/// the two on a device; read once, at launch.
///
/// ⚠️ The configuration carries its OWN point-of-interest filter: assigning
/// one without it brings back the POIs this map excludes. Traffic is stated
/// off for the same reason: no MapKit default may bring it back.
enum MapBaseConfiguration {
    /// Whether the map keeps MapKit's default emphasis instead of the muted
    /// one (DEBUG `-map-emphasis-default`): read once, at launch.
    static let keepsDefaultEmphasis: Bool = {
        #if DEBUG
        DebugFlags.isOn("-map-emphasis-default")
        #else
        false
        #endif
    }()

    @MainActor
    static func make(keepsDefaultEmphasis: Bool = MapBaseConfiguration.keepsDefaultEmphasis) -> MKMapConfiguration {
        let standard = MKStandardMapConfiguration(
            elevationStyle: .flat,
            emphasisStyle: keepsDefaultEmphasis ? .default : .muted
        )
        standard.pointOfInterestFilter = .excludingAll
        standard.showsTraffic = false
        return standard
    }
}
