import DesignSystem
import UIKit

/// "Save draft", in the editor's bar and in the publish screen's: one item for
/// both, under one identifier, so the push between them carries it (#1679).
///
/// ⚠️ **AN ICON, NOT THE WORDS "Save draft" — AND THE REASON IS THE BAR'S
/// WIDTH BUDGET.** A navigation bar lays its leading items out from the
/// chevron inwards and collapses what will not fit into a `•••` overflow;
/// `navbar-leading-selector-collapse` records this screen family losing a
/// control to exactly that on an SE. Two words cost more than sixty points
/// beside a chevron, which is more than a small phone has to give.
@MainActor
enum SaveDraftItem {
    static func make(_ save: @escaping () -> Void) -> UIBarButtonItem {
        BarItems.icon(
            id: MediaEditorViewController.ItemID.saveDraft,
            image: AppSymbol.draftScheduled.image(role: .control), label: "Save draft", action: save
        )
    }
}

extension MediaEditorViewController {
    /// Ends a typing session, its words on the picture: they are part of what
    /// is saved.
    func finishTyping() {
        if isTypingText { overlayMode.finishComposing() }
    }
}
