import Foundation

/// The crown for VoiceOver (#2990): a VoiceOver user cannot swipe toward a
/// way, so each satellite is a custom action on the heard face, named by
/// its way and its author — "North-east: Kenji" — listed in a stable order,
/// clockwise from the north (`order`); empty ways are not listed.
/// Activating one steps there as the swipe does
/// (`MapSnappedNavigator.stepToSatellite`). Pure: the canvas makes the
/// actions (`MapboxCanvas.crownAccessibilityActions`), rebuilt with the
/// faces' elements after every layout, so the list follows the crown.
enum MapCrownSpeech {
    /// One satellite's action: the face it steps to, and its name.
    struct Action: Equatable {
        let id: String
        let name: String
    }

    /// The ways in the order VoiceOver lists them (#2990): N, NE, E, SE, S,
    /// SW, W, NW — clockwise from the north, as a compass reads.
    static let order = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    /// `crown`'s satellites as actions, in `order`, each named "<way>:
    /// <author>" (`author`: who posted a face's post, else its words).
    static func actions(in crown: MapSatellites, author: (String) -> String) -> [Action] {
        order.compactMap { name -> Action? in
            guard let way = MapSatellites.ways.firstIndex(where: { $0.name == name }),
                  let satellite = crown.satellites.first(where: { $0.way == way }) else { return nil }
            return Action(id: satellite.id, name: actionName(way: spokenWay(name), author: author(satellite.id)))
        }
    }

    /// "North-east: Kenji".
    static func actionName(way: String, author: String) -> String {
        String(
            localized: "\(way): \(author)", comment: "A map satellite's VoiceOver action: its way, its author (#2990)"
        )
    }

    /// A way's name as VoiceOver says it, from its short name in
    /// `MapSatellites.ways`.
    static func spokenWay(_ name: String) -> String {
        switch name {
        case "N": String(localized: "North", comment: "A way on the map, from the heard post (#2990)")
        case "NE": String(localized: "North-east", comment: "A way on the map, from the heard post (#2990)")
        case "E": String(localized: "East", comment: "A way on the map, from the heard post (#2990)")
        case "SE": String(localized: "South-east", comment: "A way on the map, from the heard post (#2990)")
        case "S": String(localized: "South", comment: "A way on the map, from the heard post (#2990)")
        case "SW": String(localized: "South-west", comment: "A way on the map, from the heard post (#2990)")
        case "W": String(localized: "West", comment: "A way on the map, from the heard post (#2990)")
        case "NW": String(localized: "North-west", comment: "A way on the map, from the heard post (#2990)")
        default: name
        }
    }
}
