@preconcurrency import MapboxMaps
import UIKit

/// The selected country's lift on Mapbox (#2613), approximated: the style
/// spec has no drop shadow, so the lift's (offset 6, blur 18, black at 0.4,
/// under a fill and a 1.5 pt white rim) becomes a
/// wide, blurred dark line pushed down the screen, under a translucent white
/// fill and the white rim — all above the basemap's labels, under the flags
/// and the markers.
///
/// ⚠️ **THE OWNER JUDGES IT ON THE DEVICE: EVERY VALUE IS HERE.** Widths,
/// blur and offset are in screen points (Mapbox's "pixels"), constant at any
/// zoom.
enum MapboxCountryLift {
    // MARK: The shadow (a blurred dark line)

    /// How wide the dark line is — the shadow's spread around the outline.
    static let shadowWidth: Double = 14
    /// How soft its edges are (`line-blur`); at the width, it is all edge.
    static let shadowBlur: Double = 14
    /// How dark it is at its core.
    static let shadowOpacity: Double = 0.3
    /// How far it falls down the screen once risen: 6.
    static let shadowDrop: Double = 6

    // MARK: The lifted country

    /// The rim — "a rim, not a marker stroke" — 1.5, as it reads on
    /// screen (`MapboxCountrySpec.strokeScale`).
    static let rimWidth: Double = 1.5 * MapboxCountrySpec.strokeScale
    static let rimColor = UIColor.white
    /// The brighter fill over an open country, and over a locked one.
    static let openFill = UIColor.white.withAlphaComponent(0.12)
    static let lockedFill = UIColor.white.withAlphaComponent(0.2)

    // MARK: The fade

    /// A pick rises over this long; a lowered one falls faster.
    static let riseSeconds: TimeInterval = 0.24
    static let fallSeconds: TimeInterval = 0.18
}

/// The lift's layers and what each step sets on them (#2613).
///
/// ⚠️ **A LIFT IS A FILTER AND A LAYER-WIDE FADE, NOT A FEATURE STATE.**
/// Mapbox transitions a paint property when its VALUE changes, never when a
/// feature state changes what a data-driven expression evaluates to: a
/// `selected` state would stamp the lift in, where it fades. So each
/// lift is a set of layers filtered to its one country, faded as a whole
/// (`*-opacity`, `line-translate`) with Mapbox's own transitions. Two sets
/// (`Slot`) let a lowered country fade out while the next one rises, as
/// two lifted copies fade.
enum MapboxCountryLiftSpec {
    enum Slot: String, CaseIterable, Sendable {
        case first = "a"
        case second = "b"

        var other: Slot { self == .first ? .second : .first }
    }

    static func shadowLayerID(_ slot: Slot) -> String { "countries-lift-\(slot.rawValue)-shadow" }
    static func fillLayerID(_ slot: Slot) -> String { "countries-lift-\(slot.rawValue)-fill" }
    static func rimLayerID(_ slot: Slot) -> String { "countries-lift-\(slot.rawValue)-rim" }

    /// The filter keeping one country, as the style JSON writes it: its
    /// code, in the shipped worldview, never a disputed area (#2772).
    static func filterJSON(code: String) -> [Any] {
        MapboxCountrySpec.countryFilterJSON(code: code)
    }

    static func filter(code: String) -> Exp? {
        MapboxCountrySpec.expression(filterJSON(code: code))
    }

    /// A slot's three layers, bottom to top, faded out and keeping nothing.
    static func layers(_ slot: Slot) -> [any Layer] {
        var shadow = LineLayer(id: shadowLayerID(slot), source: MapboxCountrySpec.sourceID)
        shadow.sourceLayer = MapboxCountrySpec.sourceLayer
        shadow.filter = filter(code: "")
        shadow.lineColor = .constant(StyleColor(UIColor.black))
        shadow.lineWidth = .constant(MapboxCountryLift.shadowWidth)
        shadow.lineBlur = .constant(MapboxCountryLift.shadowBlur)
        shadow.lineJoin = .constant(.round)
        shadow.lineTranslateAnchor = .constant(.viewport)
        shadow.lineTranslate = .constant([0, 0])
        shadow.lineOpacity = .constant(0)
        shadow.lineEmissiveStrength = .constant(1)

        var fill = FillLayer(id: fillLayerID(slot), source: MapboxCountrySpec.sourceID)
        fill.sourceLayer = MapboxCountrySpec.sourceLayer
        fill.filter = filter(code: "")
        fill.fillColor = .expression(Exp(.switchCase) {
            MapboxCountrySpec.isLocked
            MapboxCountryLift.lockedFill
            MapboxCountryLift.openFill
        })
        fill.fillOpacity = .constant(0)
        fill.fillEmissiveStrength = .constant(1)

        var rim = LineLayer(id: rimLayerID(slot), source: MapboxCountrySpec.sourceID)
        rim.sourceLayer = MapboxCountrySpec.sourceLayer
        rim.filter = filter(code: "")
        rim.lineColor = .constant(StyleColor(MapboxCountryLift.rimColor))
        rim.lineWidth = .constant(MapboxCountryLift.rimWidth)
        rim.lineJoin = .constant(.round)
        rim.lineOpacity = .constant(0)
        rim.lineEmissiveStrength = .constant(1)
        return [shadow, fill, rim]
    }

    /// One layer property to set at run time.
    struct Setting {
        let layerID: String
        let property: String
        let value: Any
    }

    /// What a slot's rise (or fall) sets, in order: the filter on a rise,
    /// then the transitions, then the values they lead to — a transition
    /// set after its value would not apply to it. Not `animated`: every
    /// transition is zero, the lift is stamped in or out.
    static func settings(_ slot: Slot, rising code: String?, animated: Bool) -> [Setting] {
        let rising = code != nil
        let seconds = animated ? (rising ? MapboxCountryLift.riseSeconds : MapboxCountryLift.fallSeconds) : 0
        let transition: [String: Double] = ["duration": seconds * 1000, "delay": 0]
        let (shadow, fill, rim) = (shadowLayerID(slot), fillLayerID(slot), rimLayerID(slot))
        var settings: [Setting] = []
        if let code {
            settings += [shadow, fill, rim].map {
                Setting(layerID: $0, property: "filter", value: filterJSON(code: code))
            }
        }
        let shadowOpacity: Double = rising ? MapboxCountryLift.shadowOpacity : 0
        let drop: [Double] = [0, rising ? MapboxCountryLift.shadowDrop : 0]
        let opacity: Double = rising ? 1 : 0
        settings += [
            Setting(layerID: shadow, property: "line-opacity-transition", value: transition),
            Setting(layerID: shadow, property: "line-translate-transition", value: transition),
            Setting(layerID: fill, property: "fill-opacity-transition", value: transition),
            Setting(layerID: rim, property: "line-opacity-transition", value: transition),
            Setting(layerID: shadow, property: "line-opacity", value: shadowOpacity),
            Setting(layerID: shadow, property: "line-translate", value: drop),
            Setting(layerID: fill, property: "fill-opacity", value: opacity),
            Setting(layerID: rim, property: "line-opacity", value: opacity),
        ]
        return settings
    }
}

/// Which lift set holds which country (#2613): the selected one rises in a
/// free slot while the one lowered falls in the other. Pure, for tests.
struct MapboxLiftSlots: Equatable {
    /// One slot's change: it rises with `code`, or falls (`code` nil).
    struct Step: Equatable {
        let slot: MapboxCountryLiftSpec.Slot
        let code: String?
    }

    /// The slot the selected country is lifted in, and its code.
    private(set) var lifted: (slot: MapboxCountryLiftSpec.Slot, code: String)?

    static func == (lhs: MapboxLiftSlots, rhs: MapboxLiftSlots) -> Bool {
        lhs.lifted?.slot == rhs.lifted?.slot && lhs.lifted?.code == rhs.lifted?.code
    }

    /// Lifts `code` (nil: none): the lifted one falls first, then the new
    /// one rises in the other slot. Nothing when `code` is lifted already.
    mutating func select(_ code: String?) -> [Step] {
        guard code != lifted?.code else { return [] }
        var steps: [Step] = []
        var slot = MapboxCountryLiftSpec.Slot.first
        if let current = lifted {
            steps.append(Step(slot: current.slot, code: nil))
            slot = current.slot.other
        }
        lifted = code.map { (slot, $0) }
        if let code { steps.append(Step(slot: slot, code: code)) }
        return steps
    }

    /// The style was rebuilt: every slot is empty again; the lifted country,
    /// if any, rises again (stamped, `animated: false`).
    mutating func reset() -> [Step] {
        guard let current = lifted else { return [] }
        lifted = nil
        return select(current.code)
    }
}
