import UIKit

/// What a marker wears AROUND its face: the border, the corner badge and the
/// lock — everything that says where the marker speaks for and whether the
/// viewer may open it, as opposed to the post it shows.
///
/// ```
///   country   flag-gradient border   round flag badge
///   city      flag-gradient border   city badge  (its COUNTRY's flag colours)
///   generic   neutral ring           no badge
///   locked    any of the above, its face darkened under a lock
/// ```
///
/// ⚠️ NO MARKER IS A PLACE ANY MORE (#2689): the map resolves every marker's
/// dress to the neutral ring and, for a locked country's, the lock
/// (`MapsViewController.dress(for:)`). The place looks — a country's flag
/// badge, a city's badge, the flag-gradient border (the `-maps-flag-borders`
/// experiment) — had their one producer in the hierarchy band, gone with the
/// clusters; `PinCardView` still draws them if handed one. A country's flag
/// disc wears the lock badge (`CountryFlagDiscView`).
///
/// One value, resolved by the map and read back off the marker by every
/// transition (`MapCanvas.markerCard(for:)?.dress`), so the card that flies or the
/// window that opens takes off wearing the marker's exact look.
///
/// The face decides one thing on its own, and the card applies it: a DRESSED
/// icon (an emote or GIF, which has no card around it) wears no border of any
/// kind, only the badge — see `PinCardView.applyFaceVisibility`.
struct MapMarkerDress: Equatable {
    /// The corner badge.
    enum Badge: Equatable {
        /// The country's round flag (ISO 3166-1 alpha-2) — `FlagPalette`.
        case flag(String)
        /// A city: an urban glyph — its country is said by the border.
        case city
        /// A locked country with nothing to show: the lock moves into the
        /// corner, because the flag already IS the face.
        case lock
    }

    /// The corner badge, or none.
    var badge: Badge?
    /// The country whose flag colours paint the border, or nil for the
    /// neutral ring every generic marker has always worn.
    var borderFlag: String?
    /// A locked country's marker: its face darkened, a lock over it, and a tap
    /// that offers the country instead of opening anything.
    var isLocked: Bool

    init(badge: Badge? = nil, borderFlag: String? = nil, isLocked: Bool = false) {
        self.badge = badge
        self.borderFlag = borderFlag
        self.isLocked = isLocked
    }

    /// A marker that speaks for no place: the neutral ring, no badge.
    static let neutral = MapMarkerDress()

    /// The same look, openable — what a transition card wears. A locked marker
    /// never opens, so a card that somehow inherited the lock would be
    /// drawing a state no flight can be in.
    var unlocked: MapMarkerDress {
        var dress = self
        dress.isLocked = false
        return dress
    }
}
