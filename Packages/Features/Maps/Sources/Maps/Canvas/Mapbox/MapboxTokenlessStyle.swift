import Foundation

/// The map's start without a Mapbox token: a plain ground, no network.
///
/// A simulator build carries no token (`Config/Mapbox.xcconfig`). Every
/// install of the app that starts the map with the token counts as one of the
/// account's monthly active users, and every simulator counts anew — a new
/// one, an erased one, one recreated by an Xcode update. The free quota ran
/// out on the simulators alone (the owner, 2026-12-15). Without a token,
/// Mapbox loads no style and draws nothing, the faces included, so the map
/// starts on this ground instead: the faces, the halo, the row and every
/// transition draw as usual. The base map's own look (labels, roads, water)
/// is checked on a device.
enum MapboxTokenlessStyle {
    /// One background layer, no source: nothing to fetch, nothing counted.
    static let json = """
    {"version":8,"name":"tokenless","sources":{},\
    "layers":[{"id":"background","type":"background","paint":{"background-color":"#E9E5DD"}}]}
    """

    /// The style the map starts on for a build whose token is `token`: this
    /// ground without a public token, nil (the shipped style) with one.
    static func json(for token: String?) -> String? {
        MapFlags.hasPublicToken(token) ? nil : json
    }
}
