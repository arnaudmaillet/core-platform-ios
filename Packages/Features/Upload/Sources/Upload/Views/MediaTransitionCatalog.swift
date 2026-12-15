import DesignSystem
import MediaPlayback
import UIKit

/// How each transition is shown to the author: the symbol on its card and on
/// the cut that carries it, and the word under it.
///
/// ⚠️ **ONE PLACE, BECAUSE THREE VIEWS DRAW THE SAME CHOICE.** The row's card
/// offers a kind, and the disc on a cut and the held cap standing on it state
/// it; a symbol spelled twice is a cut that shows a different picture from the
/// card that set it.
extension VideoTransitionKind {
    /// The owner's glyph drawn for this kind (#2957). The kinds the system
    /// drew filled keep the fill, the kind's own picture (black, white, the
    /// flash, the curl's shadow beside the plain page): a mark, not a state.
    var glyph: String {
        switch self {
        case .dipToBlack: AppSymbol.moon.name(role: .mark)
        case .dipToWhite: AppSymbol.display.name(role: .mark)
        case .zoom: AppSymbol.expandArrows.rawValue
        case .dissolve: AppSymbol.contrastCircle.rawValue
        case .swipe: AppSymbol.continueArrow.rawValue
        case .bars: AppSymbol.splitStrip.rawValue
        case .copyMachine: AppSymbol.copy.rawValue
        case .flash: AppSymbol.bolt.name(role: .mark)
        case .mod: AppSymbol.swirl.rawValue
        case .pageCurl: AppSymbol.book.rawValue
        case .pageCurlShadow: AppSymbol.book.name(role: .mark)
        case .ripple: AppSymbol.waves.rawValue
        case .accordion: AppSymbol.compress.rawValue
        case .disintegrate: AppSymbol.sparkles.rawValue
        }
    }

    /// The word on the card.
    var label: String {
        switch self {
        case .dipToBlack: "Black"
        case .dipToWhite: "White"
        case .zoom: "Zoom"
        case .dissolve: "Dissolve"
        case .swipe: "Swipe"
        case .bars: "Bars"
        case .copyMachine: "Scan"
        case .flash: "Flash"
        case .mod: "Swirl"
        case .pageCurl: "Page"
        case .pageCurlShadow: "Curl"
        case .ripple: "Ripple"
        case .accordion: "Fold"
        case .disintegrate: "Crumble"
        }
    }

    /// What VoiceOver says for it.
    var spokenLabel: String {
        switch self {
        case .dipToBlack: "Fade through black"
        case .dipToWhite: "Fade through white"
        case .zoom: "Zoom"
        case .dissolve: "Cross-dissolve"
        case .swipe: "Swipe"
        case .bars: "Bars"
        case .copyMachine: "Scanner copy"
        case .flash: "Flash"
        case .mod: "Swirl"
        case .pageCurl: "Page turn"
        case .pageCurlShadow: "Page curl with shadow"
        case .ripple: "Ripple"
        case .accordion: "Accordion fold"
        case .disintegrate: "Crumble"
        }
    }
}

/// The symbols that belong to no kind.
enum MediaTransitionCatalog {
    /// A cut with nothing on it yet.
    static let addGlyph = AppSymbol.plus.rawValue
    /// The card that takes a transition away.
    static let noneGlyph = AppSymbol.prohibited.rawValue
    /// The button that leaves the transitions.
    static let closeGlyph = AppSymbol.closeMark.rawValue
    /// The word on the card that takes a transition away.
    static let noneLabel = "None"

    /// Every choice the row offers, in order: nothing first.
    static let choices: [VideoTransitionKind?] = [nil] + VideoTransitionKind.allCases.map { $0 }

    static func glyph(for kind: VideoTransitionKind?) -> String { kind?.glyph ?? noneGlyph }
    /// The symbol a CUT shows — on its disc or on a held cap: `+` while it
    /// carries nothing, where a card says "None".
    static func markGlyph(for kind: VideoTransitionKind?) -> String { kind?.glyph ?? addGlyph }
    static func label(for kind: VideoTransitionKind?) -> String { kind?.label ?? noneLabel }
}

#if DEBUG
extension MediaTransitionCatalog {
    /// Internal for tests: which mark symbol `image` draws — read off the image
    /// itself (`symbol(system: plus) …`), never off the state that asked for it.
    static func debugSymbol(drawnIn image: UIImage?) -> String? {
        let names = VideoTransitionKind.allCases.map(\.glyph) + [addGlyph]
        let drawn = image?.description ?? ""
        // A system glyph reads "symbol(system: name)", the app's own
        // "symbol(…resources: core.name)" (#2693): the name after the colon.
        return names.first { drawn.contains(": \($0))") }
    }
}
#endif
