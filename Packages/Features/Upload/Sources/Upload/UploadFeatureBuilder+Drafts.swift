import CoreModels
import CoreStorage
import DesignSystem
import FeedInterface
import UIKit
import UploadInterface

// Posts taken up again (#3106): from the Drafts list, which Feed draws and
// which holds every kind, and from the "+" menu, after a crash.
extension UploadFeatureBuilder {
    /// The Text Post screen, with every draft within reach.
    func makeTextPostScreen(attaching embed: PostEmbed?, openingDraft id: String?) -> UIViewController {
        textPostScreens().makeTextPostScreen(
            // One per screen: its retries share a key.
            publisher: OutboxTextPostPublisher(
                outbox: outbox, showcases: ComposerTextPostPublisher(composer: composer)
            ),
            attaching: embed,
            drafting: TextPostDrafting(openingDraftID: id) { [self] in try await makeDraftViewController($0) }
        )
    }

    /// The Drafts list, pushed from `flow`'s picker.
    func makeDraftsList(for flow: MediaPostFlow) -> UIViewController {
        textPostScreens().makeDraftsScreen { [self, weak navigation = flow.keeper.navigation] choice in
            guard let stack = navigation as? UploadNavigationController else { return }
            try await take(choice, in: stack)
        }
    }

    /// Opens a draft in the stack its list was pushed on. What was being made
    /// there is kept as a draft of its own first.
    private func take(_ choice: PostDraftChoice, in stack: UploadNavigationController) async throws {
        switch choice {
        case .media(let id):
            // The draft already open keeps what is on screen.
            if stack.keeper?.openedFrom == id {
                stack.topViewController?.closeScreen()
                return
            }
            if let words = try takeUpWords(id) {
                await stack.keeper?.setAside()
                stack.replacePresentation(with: words)
                return
            }
            // Read first: a draft that cannot be opened leaves all as it was.
            let restored = try await restore(openCopy(of: id), isSaved: true)
            await stack.keeper?.setAside()
            stack.turn(to: screens(of: restored), keeper: restored.flow.keeper)
        case .text(let id):
            guard drafts.draft(id) != nil else { throw DraftOpenError.gone }
            await stack.keeper?.setAside()
            stack.replacePresentation(with: makeTextPostScreen(attaching: nil, openingDraft: id))
        }
    }

    /// A media draft, in a flow of its own.
    func makeDraftViewController(_ id: String) async throws -> UIViewController {
        if let words = try takeUpWords(id) { return words }
        return try await makeNavigation(for: openCopy(of: id), isSaved: true)
    }

    /// A text or voice post that did not go out (#3107) is written on the Text
    /// Post page, whose drafts are the text ones: it joins them, and opens.
    /// Nil for a post with media.
    private func takeUpWords(_ id: String) throws -> UIViewController? {
        guard let failed = drafts.media.drafts.first(where: { $0.id == id }), failed.words != nil else { return nil }
        let folder = drafts.media.folder(of: id)
        let post = try StoredPost.read(folder.content())
        let voice = post.voice.map {
            PostDraftVoiceTake(fileURL: folder.file(named: $0.file), duration: $0.seconds, waveform: $0.waveform)
        }
        guard let draft = drafts.save(post.caption ?? "", voice: voice, place: post.place) else {
            throw DraftOpenError.unreadable
        }
        drafts.media.remove([id]).commit()
        return makeTextPostScreen(attaching: nil, openingDraft: draft.id)
    }

    private func openCopy(of id: String) async throws -> MediaDraftWork {
        do { return try await drafts.media.open(id) } catch { throw DraftOpenError.gone }
    }

    private func makeNavigation(for work: MediaDraftWork, isSaved: Bool) async throws -> UIViewController {
        let restored = try await restore(work, isSaved: isSaved)
        return makeNavigation(screens(of: restored), for: restored.flow)
    }

    private func restore(_ work: MediaDraftWork, isSaved: Bool) async throws -> MediaPostFlow.Restored {
        try await MediaPostFlow.restore(
            work, library: makeLibrary(), places: placeChoosers, isSaved: isSaved
        )
    }

    /// The screens the author had walked through, the last one on top: stepping
    /// back finds the editor, then what was chosen, as it would have then.
    func screens(of restored: MediaPostFlow.Restored) -> [UIViewController] {
        let flow = restored.flow
        var screens: [UIViewController] = []
        let hasCamera = flow.holdsCaptures || !flow.draft.take.clips.isEmpty
        if hasCamera { screens.append(makeCamera(for: flow)) }
        if !flow.holdsCaptures, restored.step != .camera {
            screens.append(makePicker(for: flow, isRoot: !hasCamera))
        }
        if restored.step == .editor || restored.step == .details { screens.append(makeEditor(for: flow)) }
        if restored.step == .details { screens.append(makeFinalisation(for: flow)) }
        return screens
    }

    // MARK: - "Continue your post?"

    public var unfinishedPost: UnfinishedPost? {
        drafts.media.unfinished.map { UnfinishedPost(itemsText: $0.itemsText, text: $0.text) }
    }

    public func observeUnfinishedPost(_ onChange: @escaping @MainActor () -> Void) -> AnyObject {
        drafts.media.changes.observeOnMain { onChange() }
    }

    public func continueUnfinishedPost() async throws -> UIViewController {
        guard let work = drafts.media.continueUnfinished() else { throw DraftOpenError.gone }
        return try await makeNavigation(for: work, isSaved: false)
    }

    public func keepUnfinishedPost() { drafts.media.keepUnfinished() }

    public func discardUnfinishedPost(from source: UIViewController) {
        let removal = drafts.media.removeUnfinished()
        Feedback.undoable(
            "Post discarded", symbol: AppSymbol.trash.name(role: .mark), from: source,
            commit: { removal.commit() }, undo: { removal.undo() }
        )
    }
}
