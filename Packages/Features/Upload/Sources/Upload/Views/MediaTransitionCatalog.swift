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
    /// The SF Symbol drawn for this kind.
    var glyph: String {
        switch self {
        case .dipToBlack: "moon.fill"
        case .dipToWhite: "sun.max.fill"
        case .zoom: "arrow.up.left.and.arrow.down.right"
        case .dissolve: "circle.lefthalf.filled"
        case .swipe: "arrow.right.square"
        case .bars: "rectangle.split.3x1"
        case .copyMachine: "core.copy"
        case .flash: "bolt.fill"
        case .mod: "hurricane"
        case .pageCurl: "book.pages"
        case .pageCurlShadow: "book.closed.fill"
        case .ripple: "water.waves"
        case .accordion: "rectangle.compress.vertical"
        case .disintegrate: "sparkles"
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
    static let addGlyph = "core.plus"
    /// The card that takes a transition away.
    static let noneGlyph = "circle.slash"
    /// The button that leaves the transitions.
    static let closeGlyph = "xmark"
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
