import CoreModels
import CoreStorage
import DesignSystem
import UIKit

/// Keeps one post in the making on disk (#3106): the silent safety copy while
/// its author works, the draft when they save it, nothing once it is out.
///
/// ⚠️ IT NEVER HOLDS A SCREEN. The stack holds it, and so does the publish
/// under way (through `NewPostViewController.onPublished`): a post that lands,
/// or fails, after the flow has closed still finds its copy here.
@MainActor
final class DraftKeeper: PostDraftKeeping {
    let draft: PostDraft
    /// The flow's stack: where the author is, and what closes.
    weak var navigation: UINavigationController?
    /// Said once, over the first screen of a post taken up again.
    var notice: String?

    private let work: MediaDraftWork
    private let captures: CapturedMediaLibrary
    private let library: any MediaLibraryReading
    private let delay: Duration
    private let observers = NotificationTokens()

    /// The post as it was opened, when that is a draft already saved: until it
    /// changes there is nothing to keep, and nothing to ask on the way out.
    private var opened: StoredPost?
    /// What the working copy holds now; nil until it is first written.
    private var written: StoredPost?
    /// The name each file outside the working copy is kept under.
    private var names: [URL: String] = [:]
    private var pendingWrite: Task<Void, Never>?
    /// The picture the list shows, and what it was made from.
    private var cover: (signature: String, task: Task<Void, Never>)?
    /// The keys on disk are behind the ones in hand.
    private var keysAreStale = false
    private var lastStep: StoredPost.Step = .selection
    private(set) var isOver = false

    /// The saved draft this post was opened from.
    var openedFrom: String? { work.openedFrom }

    /// - Parameter delay: how long the author must pause before a change is
    ///   written: a dial under a finger is one write, not sixty a second.
    init(
        draft: PostDraft, work: MediaDraftWork, captures: CapturedMediaLibrary,
        library: any MediaLibraryReading, delay: Duration = .milliseconds(700)
    ) {
        self.draft = draft
        self.work = work
        self.captures = captures
        self.library = library
        self.delay = delay
        draft.keeper = self
        draft.keys.onChange = { [weak self] in self?.keysAreStale = true }
        // Leaving the app is where a kill comes from: no waiting then.
        observers.replace(with: [
            NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.writeNow() }
            },
        ])
    }

    /// The post was just filled in from a stored one. `isSaved`: from a draft
    /// of the list, as opposed to a copy nobody saved.
    func didOpen(at step: StoredPost.Step, isSaved: Bool) {
        lastStep = step
        pendingWrite?.cancel()
        let post = snapshot().post
        if isSaved { opened = post } else { written = post }
    }

    // MARK: - What there is to keep

    /// Whether leaving now would lose something: work that is neither nothing
    /// at all, nor the saved draft exactly as it was opened.
    var hasUnsavedWork: Bool {
        guard !isOver, !draft.isPublishing else { return false }
        let post = snapshot().post
        guard post.holdsSomething else { return false }
        return opened.map { !$0.isTheSamePost(as: post) } ?? true
    }

    /// Whether the silent copy is worth taking: from the editor on, or with a
    /// clip in the camera. A few pictures ticked in the grid are not a post
    /// yet, and offering them back after a kill would be noise.
    private func isWorthACopy(_ post: StoredPost, at step: StoredPost.Step) -> Bool {
        if written != nil { return true }
        if let opened { return !opened.isTheSamePost(as: post) }
        return post.holdsSomething && (step == .editor || step == .details || !draft.take.clips.isEmpty)
    }

    private var step: StoredPost.Step {
        for screen in (navigation?.viewControllers ?? []).reversed() {
            switch screen {
            case is CaptureViewController: lastStep = .camera
            case is MediaPickerViewController: lastStep = .selection
            case is MediaEditorViewController: lastStep = .editor
            case is NewPostViewController: lastStep = .details
            default: continue
            }
            return lastStep
        }
        return lastStep
    }

    /// The post as it would be stored now, and the files it names.
    private func snapshot() -> (post: StoredPost, files: [MediaDraftPage.File]) {
        var files: [MediaDraftPage.File] = []
        let name: (URL) -> String = { [self] url in
            let name = keptName(of: url)
            files.append(MediaDraftPage.File(source: url, name: name))
            return name
        }
        var post = StoredPost()
        post.step = step.rawValue
        post.items = draft.items.map { item in
            var stored = StoredPost.Item(id: item.id)
            if case .video(let seconds) = item.kind { stored.videoSeconds = seconds }
            stored.file = captures.url(for: item.id).map(name)
            if stored.file != nil { stored.place = captures.place(for: item.id) }
            stored.edits = draft.edits[item.id].map { StoredPost.Edits($0, name: name) }
            return stored
        }
        if !draft.take.clips.isEmpty {
            post.take = StoredPost.Take(
                clips: draft.take.clips.map { .init(file: name($0.url), seconds: $0.duration) },
                ratio: draft.take.ratio.rawValue, filter: draft.take.filter.rawValue
            )
        }
        post.presetSound = draft.presetSound.map { StoredPost.Song($0, name: name) }
        post.coverID = draft.coverID
        post.title = draft.title.isEmpty ? nil : draft.title
        post.caption = draft.caption.isEmpty ? nil : draft.caption
        post.settings = StoredPost.Settings(draft.settings)
        post.place = draft.placeChoice == PostPlaceChoice() ? nil : draft.placeChoice
        return (post, files)
    }

    /// The file's own name, unless another file of this post has it already.
    /// `PublishKeyring` counts on a song keeping its name.
    private func keptName(of file: URL) -> String {
        if let name = work.folder.name(of: file) { return name }
        if let name = names[file] { return name }
        let own = file.lastPathComponent
        let isTaken = names.values.contains(own)
            || FileManager.default.fileExists(atPath: work.folder.file(named: own).path)
        let name = isTaken ? UUID().uuidString + "-" + own : own
        names[file] = name
        return name
    }

    // MARK: - The safety copy

    func draftChanged() {
        guard !isOver else { return }
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    /// Without waiting for the author to pause: the app is being left, or the
    /// flow was closed by something other than them.
    func writeNow() {
        guard !isOver else { return }
        pendingWrite?.cancel()
        // Strong: the flow may be gone before the write is.
        Task { await self.flush() }
    }

    func flush() async {
        guard !isOver else { return }
        let (post, files) = snapshot()
        if post != written, isWorthACopy(post, at: step) {
            // A copy that failed (no room left) is tried again at the next
            // change; the post itself is still on screen.
            if (try? await work.write(page(of: post, files: files))) != nil { written = post }
            refreshCover()
        }
        if keysAreStale, written != nil, let keys = draft.keys.data {
            keysAreStale = false
            await work.writePublishKeys(keys)
        }
    }

    private func page(of post: StoredPost, files: [MediaDraftPage.File]) throws -> MediaDraftPage {
        let videos = draft.items.filter(\.isVideo).count
        // A take not handed over yet is the one video it will become.
        let isTakeOnly = draft.items.isEmpty && !draft.take.clips.isEmpty
        return MediaDraftPage(
            content: try post.data(), files: files,
            text: draft.caption.isEmpty ? draft.title : draft.caption,
            photoCount: draft.items.count - videos, videoCount: isTakeOnly ? 1 : videos
        )
    }

    // MARK: - Leaving

    /// ✕ or Cancel: *Save draft / Discard / Keep editing* when there is work,
    /// straight out when there is none.
    func leave() {
        guard let navigation, navigation.presentedViewController == nil else { return }
        guard hasUnsavedWork else { return close(keepingCopy: draft.isPublishing) }
        // An alert: anchored to its button, a sheet leaves "Keep Editing" out,
        // and the three answers are what the author is choosing between.
        let sheet = UIAlertController(
            title: opened == nil ? "Save this post as a draft?" : "Save your changes?",
            message: nil, preferredStyle: .alert
        )
        sheet.addAction(UIAlertAction(title: "Save Draft", style: .default) { [weak self] _ in self?.saveDraft() })
        // Of a saved draft, only what was done since is lost, and it says so.
        // (The text composer's "Delete Draft" is another question: it deletes.)
        let discard = opened == nil ? "Discard" : "Discard Changes"
        sheet.addAction(UIAlertAction(title: discard, style: .destructive) { [weak self] _ in
            self?.close(keepingCopy: false)
        })
        sheet.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        navigation.present(sheet, animated: true)
    }

    /// `keepingCopy`: the post is on its way, and its copy goes when it lands.
    private func close(keepingCopy: Bool) {
        if !keepingCopy { throwAway() }
        navigation?.closePresentation()
    }

    private func throwAway() {
        end()
        Task { await work.discard() }
    }

    private func end() {
        isOver = true
        pendingWrite?.cancel()
    }

    func saveDraft() {
        guard !isOver, !draft.isPublishing, let navigation else { return }
        // Words being typed over a picture are part of the post.
        (navigation.topViewController as? MediaEditorViewController)?.finishTyping()
        navigation.view.endEditing(true)
        guard snapshot().post.holdsSomething else { return }
        navigation.view.isUserInteractionEnabled = false
        Task {
            let isSaved = await self.save()
            navigation.view.isUserInteractionEnabled = true
            guard isSaved else {
                Feedback.failure("Couldn't save the draft", from: navigation)
                return
            }
            let presenter = navigation.presentingViewController
            navigation.closePresentation {
                guard let presenter else { return }
                Feedback.success(
                    "Draft saved", symbol: AppSymbol.draftScheduled.name(role: .mark), from: presenter
                )
            }
        }
    }

    /// The author opened another draft from this flow: what they were making
    /// is kept, not lost with it.
    func setAside() async {
        // On its way, it needs no place in the drafts: it lands, or fails and
        // takes one (`publishFailedAfterClosing`).
        guard !draft.isPublishing else { return }
        guard hasUnsavedWork else { return throwAway() }
        _ = await save()
    }

    private func save() async -> Bool {
        let (post, files) = snapshot()
        end()
        refreshCover()
        do {
            try await work.write(page(of: post, files: files))
            if let keys = draft.keys.data { await work.writePublishKeys(keys) }
            try await work.save(keeping: Set(files.map(\.name)))
            return true
        } catch {
            isOver = false
            return false
        }
    }

    // MARK: - Publishing

    /// The post is out: its draft goes now, never before.
    func published() {
        end()
        Task { await work.published() }
    }

    /// ⚠️ ONLY ONCE THE FLOW HAS CLOSED. Its author may merely have stepped
    /// back to the editor, where the post is still in their hands.
    func publishFailedAfterClosing() -> Bool {
        guard !isOver, !isStillInFront else { return false }
        Task { _ = await self.save() }
        return true
    }

    /// Whether the flow is up, and still making this post rather than another
    /// one opened since.
    private var isStillInFront: Bool {
        guard let stack = navigation as? UploadNavigationController, stack.keeper === self else { return false }
        return stack.presentingViewController != nil && !stack.isBeingDismissed
    }

    // MARK: - The list's picture

    nonisolated static let coverSide: CGFloat = 240

    /// Draws the cover again when what it shows changed. It lands on its own:
    /// a picture still in iCloud must not hold "Save draft" back.
    private func refreshCover() {
        let first = draft.items.first { $0.id == draft.coverID } ?? draft.items.first
        guard let first else { return }
        let edits = draft.edits[first.id] ?? .untouched
        let signature = first.id + edits.signature
        guard cover?.signature != signature else { return }
        cover?.task.cancel()
        let library: any MediaLibraryReading = captures.url(for: first.id) == nil ? library : captures
        let task = Task { [work] in
            let size = CGSize(width: Self.coverSide / 2, height: Self.coverSide / 2)
            guard let picture = await library.thumbnail(for: first.id, size: size), !Task.isCancelled else { return }
            let jpeg = await Task.detached(priority: .utility) { () -> Data? in
                let dressed = edits.applied(to: picture, artwork: nil)
                let side = max(dressed.size.width, dressed.size.height)
                let scale = min(1, Self.coverSide / max(side, 1))
                let target = CGSize(width: dressed.size.width * scale, height: dressed.size.height * scale)
                return (dressed.preparingThumbnail(of: target) ?? dressed).jpegData(compressionQuality: 0.8)
            }.value
            guard let jpeg, !Task.isCancelled else { return }
            await work.writeCover(jpeg)
        }
        cover = (signature, task)
    }
}

extension StoredPost {
    /// Whether there is anything in it an author would miss.
    var holdsSomething: Bool {
        !(items ?? []).isEmpty || !(take?.clips ?? []).isEmpty || caption != nil || title != nil
    }

    /// The same post, wherever its author stood in the flow.
    func isTheSamePost(as other: StoredPost) -> Bool {
        var one = self, two = other
        one.step = nil
        two.step = nil
        return one == two
    }
}
