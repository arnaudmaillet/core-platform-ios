import CoreModels

/// The words of a post's place on the map (#3102): the row's value, each
/// level's, and why one is refused. The result is said, never the setting:
/// "Around Bercy", not "Neighbourhood". Pure.
struct PostPlaceCopy {
    static let rowTitle = "On the map"
    static let addPlace = "Add a place"
    static let changePlace = "Change place…"
    /// Under the levels, always: a face marks the post, never its author.
    static let footer = "Marks where the post was made, not where you are."
    /// Over the levels, the first time only.
    static let explanation = "Your posts show around the neighbourhood unless you choose otherwise."
    static let locationOff = "Location is off for this app. Add a place, or turn location on in Settings."
    static let findingExact = "Finding the exact place…"
    static let findExact = "Tap the map, or search, to set the exact place."
    static let moveExact = "Tap the map to move it."

    let choice: PostPlaceChoice
    let rules: PostPlaceRules
    let areas: PostPlaceAreas
    /// What the map's provider names around the place (`MapAreaNaming`).
    var area: MapArea?
    /// Whether "Exact place" comes with "Show it after I leave" here.
    var exactCanWait = false

    /// What the row says: where others will see the post.
    var value: String {
        if choice.level == .offMap || rules.published(choice.level) == .offMap { return Self.offMap }
        guard choice.place != nil else { return Self.addPlace }
        let place = value(at: rules.published(choice.level)) ?? Self.offMap
        return rules.waits(choice) ? place + ", in 3 hours" : place
    }

    static let waitTitle = "Show it after I leave"
    /// Under "Exact place", chosen or not: the switch only shows once it is,
    /// and the owner didn't find it (2026-12-23). It stays when it is chosen,
    /// so the row keeps its height while the switch comes in.
    static let waitHint = "You can show it only after you leave"

    /// Under the switch: what happens, whatever it is set to.
    var waitDetail: String {
        guard rules.waits(choice), let around = value(at: .neighbourhood) else {
            return "Others see the exact place as soon as you post."
        }
        return "Appears at the exact place in about 3 hours. Until then, "
            + around.prefix(1).lowercased() + around.dropFirst() + "."
    }

    /// What the preview shows, in one sentence.
    var spokenPreview: String {
        guard choice.place != nil else { return "No place yet. Your post isn't on the map." }
        switch rules.published(choice.level) {
        case .offMap: return "Your post won't appear on the map"
        case .neighbourhood:
            let around = value(at: .neighbourhood) ?? ""
            return "Your post will appear " + around.prefix(1).lowercased() + around.dropFirst()
        case .precise:
            return "Your post will appear at the exact place" + (rules.waits(choice) ? " in about 3 hours" : "")
        case .city, .country:
            guard let name = value(at: rules.published(choice.level)) else {
                return "Your post won't appear on the map"
            }
            return "Your post will appear with the posts of \(name)"
        }
    }

    static func title(_ level: PostPlacePrecision) -> String {
        switch level {
        case .neighbourhood: "Around the neighbourhood"
        case .precise: "Exact place"
        case .city: "City"
        case .country: "Country"
        case .offMap: offMap
        }
    }

    /// Under a level's title: what it gives for this place, or why it is
    /// refused. Nil when there is nothing to say yet.
    func detail(_ level: PostPlacePrecision) -> String? {
        if let cap = rules.cap(on: level) { return Self.reason(cap) }
        if level == .offMap { return "On your profile only" }
        guard let place = choice.place else { return nil }
        if level == .precise {
            let spot = place.name ?? "The exact spot"
            return exactCanWait ? spot + "\n" + Self.waitHint : spot
        }
        return value(at: level) ?? "No country here"
    }

    static func reason(_ cap: PostPlaceRules.Cap) -> String {
        switch cap {
        case .under18: "Not available under 18"
        case .cityLevel: "Your profile shows cities only"
        case .ghostMode: "Ghost Mode is on"
        }
    }

    /// The place at `level`, by name; nil at Country level where there is no
    /// country.
    private func value(at level: PostPlacePrecision) -> String? {
        guard let place = choice.place else { return nil }
        switch level {
        case .precise:
            return place.name ?? area?.neighbourhood.map { "Exact place, \($0)" } ?? "Exact place"
        case .neighbourhood:
            let known = areas.city(latitude: place.latitude, longitude: place.longitude).name
            let name = area?.neighbourhood ?? area?.city ?? known ?? place.name
            return name.map { "Around \($0)" } ?? "Around this neighbourhood"
        case .city:
            if let city = areas.city(latitude: place.latitude, longitude: place.longitude).name { return city }
            // No city: the area is not named after a village in it.
            return country(of: place).map { "An area of \($0)" } ?? "The area around it"
        case .country:
            return country(of: place)
        case .offMap:
            return Self.offMap
        }
    }

    private func country(of place: PostPlace) -> String? {
        areas.country(latitude: place.latitude, longitude: place.longitude)?.name
    }

    private static let offMap = "Not on the map"
}
