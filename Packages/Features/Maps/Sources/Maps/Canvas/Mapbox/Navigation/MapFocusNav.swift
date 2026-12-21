import CoreGraphics
import Foundation

// The heard focus on the map (#2996, the map's only navigation since #3037):
// one finger pans the map freely, and the post in the viewfinder — its face
// on the reticle at the free map's centre, the focus spot (#3067,
// `MapFocusViewfinder`) — is the one heard; none there, none heard. Any move
// of the viewer's frees the map: no face is heard while it moves. The pan let
// go with a glide, the post the glide will stop on is heard at once
// (`MapFocusNavigator.hopBackAtLift`); any other move, `MapFreeNav.restDelay`
// after the rest. This file is the pure half: the tunables, the pick, the
// mode's clock and the three's order. The navigator holds the state
// (`MapFocusNavigator`), the canvas wires it (`MapboxCanvas+Focus`,
// `MapboxCanvas+FreeNav`).

/// The focus's tunables, in one place.
struct MapFocusTuning: Equatable {
    /// The dwell before the heard post's sound and live picture: a run of
    /// quick changes starts no sound but the last one's.
    var dwell: TimeInterval = 0.25
    /// The halo comes back this long after the map rests (`MapFreeNav
    /// .restDelay`); a move before then cancels it.
    var restDelay: TimeInterval = MapFreeNav.restDelay
    /// Which faces may be heard: those on the reticle (#3067).
    var viewfinder = MapFocusViewfinder.standard
    /// The room a heard face keeps off the free map's edge (#2811).
    var faceMargin: CGFloat = 16

    static let standard = MapFocusTuning()
}

/// The post nearest a spot, and the one in the viewfinder
/// (`MapFocusViewfinder`). Pure.
enum MapFocusPick {
    struct Candidate: Equatable {
        let id: String
        /// Where the pass laid its face on the screen (#2863): the nearest
        /// to the focus spot is measured on it.
        let centre: CGPoint
        /// Its outline at its plain size around `centre` (#3067): what must
        /// reach the reticle for it to be heard.
        var outline: Outline = .point
    }

    /// The candidate nearest `spot`.
    static func nearest(to spot: CGPoint, among candidates: [Candidate]) -> String? {
        candidates.min { lhs, rhs in
            hypot(lhs.centre.x - spot.x, lhs.centre.y - spot.y) < hypot(rhs.centre.x - spot.x, rhs.centre.y - spot.y)
        }?.id
    }
}

/// The mode's clock: heard, or free while the map moves and for a moment
/// after, till the halo comes back (#2923). Pure: the canvas tells it what
/// happens, with the time.
struct MapFocusMode: Equatable {
    /// Free: the halo is out, no face is heard.
    private(set) var isFree = false
    /// When the map came to rest while free.
    private var restedAt: TimeInterval?
    /// A finger is down, or the map moves.
    private var isBusy = false

    /// A move of the viewer's began: free.
    mutating func becameFree() {
        isFree = true
        isBusy = true
        restedAt = nil
    }

    /// The map is at rest (every gesture and glide over).
    mutating func mapRested(at now: TimeInterval) {
        isBusy = false
        if isFree, restedAt == nil { restedAt = now }
    }

    /// The map moves again (a glide, an animation).
    mutating func mapMoved() {
        isBusy = true
        restedAt = nil
    }

    /// Whether the halo comes back now: free, at rest for `delay`.
    func hopsBack(at now: TimeInterval, delay: TimeInterval) -> Bool {
        guard isFree, !isBusy, let restedAt else { return false }
        return now - restedAt >= delay
    }

    /// Heard again (on the post in the viewfinder).
    mutating func heardAgain() {
        isFree = false
        restedAt = nil
    }

    /// Nothing in the viewfinder (#3067): nothing heard — free, the halo out
    /// — until the next rest looks again.
    mutating func heardNothing() {
        isFree = true
        restedAt = nil
    }

    /// Free at rest with nothing heard (`heardNothing`): no move under way
    /// and no hop due — only a new look at rest may hear a face.
    var hearsNothingAtRest: Bool { isFree && !isBusy && restedAt == nil }
}

/// Which face the focus is shown on. Pure.
enum MapFocusShown {
    /// `focus` when it is drawn, or hidden by the first of the three — the
    /// heard face — itself; else the face hiding it, if any.
    ///
    /// ⚠️ HIDDEN BY THE HEARD FACE ITSELF (#2811): the post comes forward as
    /// the first and is drawn. Sent back to the hider, the focus went
    /// nowhere and the map was stuck on the large face (the owner's
    /// recording, 2026-12-10).
    static func shown(_ focus: String, drawn: Set<String>, hider: String?, first: String?) -> String? {
        if drawn.contains(focus) { return focus }
        if let hider, hider == first { return focus }
        return hider
    }
}

/// The three with the focus first: the focused post takes the rank-1 size,
/// the halo and the sound while it is focused; popularity orders the rest.
/// Nil focus: the three by popularity. Pure.
enum MapFocusOrder {
    static func three(focus: String?, ranked: [String]) -> [String] {
        guard let focus else { return ranked }
        return Array(([focus] + ranked.filter { $0 != focus }).prefix(3))
    }
}
