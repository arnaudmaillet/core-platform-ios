import FeedInterface
import LaunchArguments

/// How a tapped marker opens its post(s).
///
/// The map has two presentations and the choice is a property of the MARKER,
/// not of the destination: both land on the same snap feed.
///
/// A media pin flies. The pin's face and the flying card are the same
/// component, so the card takes off as the marker's exact twin and the viewer
/// watches the photograph they tapped become the page — that is the whole
/// argument for a hero, and it needs a photograph to make it.
///
/// A text marker has no cover at either end of a flight, and flying a symbol
/// on a tinted circle was a hero animation about nothing.
///
/// ⚠️ IT OPENS WITH THE PLATFORM'S PUSH (#2015, the owner 2026-11-01): a text
/// marker, an avatar, an emote, a GIF — the page slides in from the right and
/// goes back the native way, uncovering the map. It opened as a window growing
/// out of the disc from #125 (2026-08-21) until then. A heard text post's tile
/// (#2952) flew through the hero until #3019 (the owner 2026-12-18): every
/// text post opens with the push, on the map as on every other surface.
///
/// ⚠️ OR THROUGH THE HERO, behind `-map-text-hero` (#3229, the owner
/// 2026-12-29): the page of words grows out of its marker and goes back into
/// it, the live page riding the same flight as a picture's. The map only: a
/// text row in a list keeps the push. Off, nothing changes.
///
/// "A screen closes the way it opened": a plain-pushed feed closes with the
/// native pop whatever page is on screen by then (the plain push pins it).
///
/// Pure and marker-shaped so the decision can be pinned by a test: the view
/// controller needs a live map to exist at all, and the rule does not.
enum MapMarkerPresentation: Equatable {
    /// The custom zoom flight, card and all.
    case hero
    /// A standard push: right-to-left slide in, swipe or chevron back. Every
    /// non-media marker (#2015), and every marker under Reduce Motion.
    case plainPush

    /// Whether the map's text posts fly (#3229). ⚠️ THE ONE PLACE THAT READS
    /// THE SWITCH, at each opening.
    static var fliesWords: Bool { DebugFlags.isOn("-map-text-hero") }

    /// Decided by the face the marker is WEARING: text face → push, media
    /// face → flight. That is not an approximation of the group's
    /// contents, it is exact about the one post the feed opens on — the
    /// representative leads `memberIDs`, so the face, the transition and the
    /// landing page are the same post. The rest of the group (photos included)
    /// is a swipe away either way.
    /// With `reducesMotion` (`HeroMotionPolicy`), every face opens with the
    /// plain push: no zoom.
    init(face: PinCardView.Face, reducesMotion: Bool, fliesWords: Bool = Self.fliesWords) {
        self = reducesMotion ? .plainPush : MapMarkerPresentation(face: face, fliesWords: fliesWords)
    }

    init(face: PinCardView.Face, fliesWords: Bool = Self.fliesWords) {
        // ⚠️ Written as "is it media" rather than "is it text", so a face
        // added later gets the PLAIN PUSH by default. An icon pin is a text
        // post — its page is a text page — and the old form would silently have
        // flown it as a photograph.
        self = face == .media || fliesWords ? .hero : .plainPush
    }

    /// What the feed's first page will be, read off the same face (#2723): a
    /// plain push of a post the app does not hold yet slides in on the floor
    /// this picks. Written as "is it media" for the same reason as above, so a
    /// face added later opens on the text ground.
    static func openingPage(face: PinCardView.Face) -> SnapFeedOpeningPage {
        face == .media ? .media : .text
    }
}
