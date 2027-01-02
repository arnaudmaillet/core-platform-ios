import CoreModels
import CoreStorage
import DesignSystem
import FeedInterface
import UIKit

// The page's drafts (#3106): what it was opened from, what it is kept as, and
// the list of every kind. A text draft is opened here; a media one by the
// upload flow, which takes this page's place.
extension TextPostComposerViewController {
    func showDrafts() {
        guard !isPosting else { return }
        let list = PostDraftsViewController(store: drafts, listsMedia: drafting != nil) { [weak self] choice in
            try await self?.take(choice)
        }
        navigationController?.pushViewController(list, animated: true)
    }

    /// The draft the page was opened for, from the media picker's list.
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
            guard !isPosting, let drafting else { return }
            // Opened first: a draft that cannot be leaves everything as it was.
            let screen = try await drafting.makeMediaDraftScreen(id)
            if hasUnsavedChanges { saveDraft() }
            view.endEditing(true)
            replacePresentation(with: screen)
        }
    }

    /// Opens `draft` on the page. What was being written is not lost: it is
    /// kept as a draft of its own first.
    func open(_ draft: PostDraft) {
        guard !isPosting else { return }
        // The draft already open keeps the edits on screen: its row was read
        // before they were made.
        if draft.id != editingDraftID {
            if hasUnsavedChanges { saveDraft() }
            editingDraftID = draft.id
            field.text = draft.text
            placeChooser?.restore(draft.place)
            refreshPost()
        }
        if let navigationController, navigationController.topViewController !== self {
            navigationController.popToViewController(self, animated: true)
        }
    }

    // MARK: - What leaving would lose

    private var saved: PostDraft? { editingDraftID.flatMap { drafts.draft($0) } }

    /// A draft's recording. It is kept with the words, and goes out with them;
    /// the page has no way to hear it, nor to make one (`-voice-posts`).
    var keptVoice: TextPostVoice? {
        saved?.voice.map {
            TextPostVoice(fileURL: drafts.voiceURL($0), duration: $0.duration, waveform: $0.waveform)
        }
    }

    /// Words, or their place, that are in no draft. A place alone is nothing to
    /// lose: the app chose it.
    var hasUnsavedChanges: Bool {
        guard !isPosting, !words.isEmpty || keptVoice != nil else { return false }
        guard let saved else { return true }
        return words != saved.text || placeDiffers(from: saved)
    }

    private func placeDiffers(from saved: PostDraft) -> Bool {
        guard let kept = saved.place, let choice = placeChooser?.choice else { return false }
        return choice.place != kept.place || choice.level != kept.level
    }

    /// What is on the page, over the draft it came from.
    func saveDraft() {
        let voice = saved?.voice.map {
            PostDraftVoiceTake(fileURL: drafts.voiceURL($0), duration: $0.duration, waveform: $0.waveform)
        }
        drafts.save(field.text, voice: voice, place: placeChooser?.choice, replacing: editingDraftID)
    }

    func saveDraftAndClose() {
        saveDraft()
        close()
    }

    func deleteDraftAndClose() {
        if let editingDraftID { drafts.delete(editingDraftID) }
        close()
    }
}
