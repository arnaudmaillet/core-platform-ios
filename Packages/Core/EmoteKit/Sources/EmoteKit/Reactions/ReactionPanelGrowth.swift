import CoreGraphics
import Foundation

/// The rail growing into the full panel (#3078, #3215), a function of one
/// share: 0 the rail, 1 the library. The finger, the pace's spring and the
/// way back all read the same frames, so it can stop and turn round anywhere.
///
/// | share | what shows |
/// |---|---|
/// | the card | from the rail's capsule to the library: the edge that does not grow stays (`RailPlacement`), its corners from the rail's to 30 pt |
/// | the first row | the rail's emotes, moving down to make room for the section's title, which comes in once its line fits (`titleAlpha`) |
/// | the arrow | from the rail's end to the library's bottom right corner, riding the card's bottom edge; it folds over on the way (`arrowFold`) |
/// | the categories bar | last: it comes in past `barShows`, leaves under `barHides`, or as soon as the library folds by itself; never under `barGone`, where it would lie on the counts |
struct ReactionPanelGrowth: Equatable, Sendable {
    /// The library's bar and the arrow's bubble (#3215): 44 pt tall, 8 pt
    /// from the sides, from the foot and from each other…
    static let barHeight: CGFloat = 44
    static let barMargin: CGFloat = 8
    /// …and the card's corners concentric with their round ends.
    static let cornerRadius: CGFloat = barHeight / 2 + barMargin

    /// Apart, so a finger resting on the line does not make the bar flicker.
    static let barShows: CGFloat = 0.8
    static let barHides: CGFloat = 0.7
    /// A fast fold is quicker than the bar's own way out.
    static let barGone: CGFloat = 0.35

    let rail: CGRect
    let panel: CGRect
    /// The rail's round ends' radius.
    let railRadius: CGFloat
    /// The first row's top in the panel.
    let rowOffset: CGFloat
    /// The first section's title's top in the panel.
    var titleTop: CGFloat = 0

    /// The card, `share` of the way.
    func card(_ share: CGFloat) -> CGRect { ReactionPresence.mix(rail, panel, share) }

    func cornerRadius(_ share: CGFloat) -> CGFloat {
        railRadius + (Self.cornerRadius - railRadius) * share
    }

    /// Where the panel's top stands: its first row on the rail's emotes at 0.
    func panelTop(_ share: CGFloat) -> CGFloat {
        let start = rail.minY - rowOffset
        return start + (panel.minY - start) * share
    }

    /// The arrow's bubble: concentric with the card's bottom right corner all
    /// the way, from the rail's 34 pt to the bar's 44.
    func arrow(_ share: CGFloat) -> CGRect {
        let card = card(share)
        let inset = cornerRadius(share)
        let side = ReactionRailLayout.expandSide + (Self.barHeight - ReactionRailLayout.expandSide) * share
        return CGRect(x: card.maxX - inset - side / 2, y: card.maxY - inset - side / 2, width: side, height: side)
    }

    /// How far the arrow is folded: 1 as on the rail, 0 a flat line, −1
    /// folded the other way.
    static func arrowFold(_ share: CGFloat) -> CGFloat { 1 - 2 * ReactionPresence.ramp(share) }

    /// The first section's title: in once its whole line is inside the card,
    /// whose top it slides under as the card starts from the rail.
    func titleAlpha(_ share: CGFloat) -> CGFloat {
        guard rowOffset > 0 else { return ReactionPresence.ramp(share) }
        let fits = min(max(1 - titleTop / rowOffset, 0), 0.95)
        return ReactionPresence.ramp((share - fits) / (1 - fits))
    }

    /// Whether the bar shows at `share`, `shown` as it stands now; not once
    /// the library is `folding` by itself.
    static func showsBar(_ share: CGFloat, shown: Bool, folding: Bool = false) -> Bool {
        !folding && share >= (shown ? barHides : barShows)
    }

    /// The finger's travel from the rail to the library: the growing edge's,
    /// so it stays under the finger; never under 120 pt.
    var travel: CGFloat { max(120, panel.height - rail.height) }
}
