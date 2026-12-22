import CoreStorage
import DesignSystem
import FeedInterface
import UIKit

// The Drafts list from the Text Post sheet (#3106): every kind of draft in it,
// the text ones opened here, the media ones by the upload flow, which takes
// this sheet's place.
extension TextPostComposerViewController {
    func showDrafts() {
        guard takesDrafts else { return }
        let list = PostDraftsViewController(store: drafts, listsMedia: drafting != nil) { [weak self] choice in
            try await self?.take(choice)
        }
        navigationController?.pushViewController(list, animated: true)
    }

    /// The draft the sheet was opened for, from the media picker's list.
    func openTheFirstDraft() {
        guard let id = drafting?.openingDraftID, let draft = drafts.draft(id) else { return }
        open(draft)
    }

    private func take(_ choice: PostDraftChoice) async throws {
        switch choice {
        case .text(let id):
            guard let draft = drafts.draft(id) else { return }
            open(draft)
        case .media(let id):
            guard takesDrafts, let drafting else { return }
            // Opened first: a draft that cannot be leaves everything as it was.
            let screen = try await drafting.makeMediaDraftScreen(id)
            await keepWriting()
            view.endEditing(true)
            replacePresentation(with: screen)
        }
    }

    /// What was being written is kept as a draft of its own, as when another
    /// text draft is opened.
    private func keepWriting() async {
        guard hasUnsavedChanges else { return }
        await withCheckedContinuation { continuation in
            saveDraft { continuation.resume() }
        }
    }
}
