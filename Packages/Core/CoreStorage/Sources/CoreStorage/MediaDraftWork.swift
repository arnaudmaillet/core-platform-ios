import Foundation
import Synchronization

/// The working copies a live flow holds, by folder name: the store never
/// offers one back, nor sweeps it, while it is in here.
final class MediaDraftLiveWork: Sendable {
    private let names = Mutex<Set<String>>([])

    var all: Set<String> { names.withLock { $0 } }
    func hold(_ name: String) { names.withLock { _ = $0.insert(name) } }
    func release(_ name: String) { names.withLock { _ = $0.remove(name) } }
}

/// The working copy of ONE post being made (#3106): written silently as the
/// author goes, then saved as a draft, thrown away, or published.
///
/// ⚠️ IT BELONGS TO THE PROFILE IT WAS BEGUN UNDER. The folder is fixed here,
/// so a write that lands after the viewer changed profile still lands with the
/// first one, never in the second one's list.
///
/// ⚠️ LETTING GO OF IT IS NOT LOSING IT. A flow closed by something other than
/// its author (a route that dismisses it, a crash) leaves a whole copy behind:
/// it becomes the store's `unfinished` post. A copy that was never whole, or
/// that was published, goes with this object, and only then: a publish and
/// the screens read its files to the end.
public final class MediaDraftWork: Sendable {
    public let folder: MediaDraftFolder
    /// The saved draft this copy was opened from, which saving replaces.
    public let openedFrom: String?
    /// The viewer it is made under: who the post is by, whoever the app's
    /// viewer has become by the time it goes out.
    public let owner: StorageScope.Owner

    private let shelf: MediaDraftShelf
    private let disk: DispatchQueue
    private let live: MediaDraftLiveWork
    /// Tells the store its lists have changed.
    private let changed: @Sendable () -> Void
    private enum State { case open, saved, closed }
    /// `closed` is thrown away or published. Out of `open`, writes are ignored.
    private let state = Mutex(State.open)

    init(
        folder: MediaDraftFolder, openedFrom: String?, owner: StorageScope.Owner, shelf: MediaDraftShelf,
        disk: DispatchQueue, live: MediaDraftLiveWork, changed: @escaping @Sendable () -> Void
    ) {
        self.folder = folder
        self.openedFrom = openedFrom
        self.owner = owner
        self.shelf = shelf
        self.disk = disk
        self.live = live
        self.changed = changed
        live.hold(folder.id)
    }

    deinit {
        let folder = folder, live = live, changed = changed
        disk.async {
            if folder.summary() == nil { try? FileManager.default.removeItem(at: folder.url) }
            live.release(folder.id)
            changed()
        }
    }

    /// Writes the post as it is now, in the order the calls were made.
    public func write(_ page: MediaDraftPage, now: Date = Date()) async throws {
        try await onDisk { work in
            guard work.isOpen else { return }
            try work.folder.write(page, openedFrom: work.openedFrom, now: now)
        }
    }

    /// The keys a publish of this post is using, beside it (#3107): a retry,
    /// after a relaunch included, sends the same ones.
    public func writePublishKeys(_ data: Data) async {
        try? await onDisk { work in
            guard work.isOpen else { return }
            work.folder.writePublishKeys(data)
        }
    }

    /// Takes a video made ready for the publish, so a try after this one, in
    /// this process or the next, need not make it again (#3158). It goes with
    /// the post: published, deleted, or a draft like any other again (`save`).
    /// Nil when it could not be kept: `file` is then still where it was.
    public func keepPrepared(_ file: URL, as name: String) async -> URL? {
        try? await onDisk { work in
            guard work.isOpen else { throw MediaDraftError.gone }
            return try work.folder.keepPrepared(file, as: name)
        }
    }

    /// Lets go of every video made ready but `names`.
    public func keepOnlyPrepared(_ names: Set<String>) async {
        try? await onDisk { work in
            guard work.isOpen else { return }
            work.folder.keepOnlyPrepared(names)
        }
    }

    /// Makes the copy a draft of its own, in place of the one it was opened
    /// from, holding no other file than `names`. Returns the draft's id.
    ///
    /// - Parameter failure: why its publish failed: the draft then says so,
    ///   and offers to try again (#3107), unless it `needsEdit` first. The
    ///   videos made ready for it wait with it; without one they go (#3158).
    @discardableResult
    public func save(
        keeping names: Set<String>? = nil, failure: String? = nil, needsEdit: Bool = false
    ) async throws -> String {
        let id = self.id
        try await onDisk { work in
            guard work.isOpen, var summary = work.folder.summary() else { throw MediaDraftError.gone }
            if let names { work.folder.keepOnly(names) }
            if failure == nil { work.folder.keepOnlyPrepared([]) }
            summary.isPublishing = nil
            summary.publishRuns = nil
            summary.publishFailure = failure
            summary.publishNeedsEdit = failure != nil && needsEdit ? true : nil
            summary.byteCount = work.folder.byteCount()
            summary.openedFrom = nil
            try work.folder.write(summary)
            try MediaDraftShelf.move(work.folder, to: work.shelf.home(of: id))
            work.state.withLock { $0 = .saved }
        }
        changed()
        return id
    }

    /// The post's name from here on, in the drafts included: the draft's it was
    /// opened from, or its own.
    public var id: String { openedFrom ?? folder.id }

    /// What a list would show of it now.
    public var summary: MediaDraftSummary? { folder.summary() }

    /// The author pressed Post (#3107): from now on this copy is what is sent.
    /// On disk before anything goes out, so a launch after a crash knows a
    /// publish was under way rather than offering an unfinished post.
    ///
    /// - Parameter names: the files the post uses, when some may have been
    ///   dropped since; nil keeps them all.
    public func beginPublishing(keeping names: Set<String>? = nil) async throws {
        try await onDisk { work in
            // Straight from the drafts, the copy has no summary of its own yet.
            let known = work.folder.summary() ?? work.openedFrom.flatMap { work.shelf.home(of: $0).summary() }
            guard work.isOpen, var summary = known else { throw MediaDraftError.gone }
            if let names { work.folder.keepOnly(names) }
            summary.id = work.folder.id
            summary.openedFrom = work.openedFrom
            summary.publishRuns = summary.isPublishing == true ? (summary.publishRuns ?? 1) + 1 : 1
            summary.isPublishing = true
            summary.publishFailure = nil
            summary.publishNeedsEdit = nil
            try work.folder.write(summary)
        }
        changed()
    }

    /// The author threw the work away. The draft it was opened from stays as
    /// it was.
    public func discard() async {
        try? await onDisk { work in
            work.state.withLock { $0 = .closed }
            work.folder.removeSummary()
        }
        changed()
    }

    /// The post is out: the draft it came from goes, and the copy with it.
    ///
    /// ⚠️ THE SUMMARY GOES NOW, THE FILES WITH THIS OBJECT. The screens on
    /// their way out may still read a clip; what must not outlive the publish
    /// by one instant is the offer to post it again.
    public func published() async {
        try? await onDisk { work in
            work.state.withLock { $0 = .closed }
            work.folder.removeSummary()
            if let origin = work.openedFrom {
                try? FileManager.default.removeItem(at: work.shelf.home(of: origin).url)
            }
        }
        changed()
    }

    /// The list's picture, when it lands after the save.
    public func writeCover(_ jpeg: Data) async {
        try? await onDisk { work in
            let home: MediaDraftFolder
            switch work.state.withLock({ $0 }) {
            case .open: home = work.folder
            case .saved: home = work.shelf.home(of: work.openedFrom ?? work.folder.id)
            case .closed: return
            }
            guard home.summary() != nil else { return }
            try? jpeg.write(to: home.coverURL, options: .atomic)
        }
        changed()
    }

    private var isOpen: Bool { state.withLock { $0 } == .open }

    private func onDisk<Answer: Sendable>(
        _ job: @escaping @Sendable (MediaDraftWork) throws -> Answer
    ) async throws -> Answer {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Answer, any Error>) in
            disk.async { continuation.resume(with: Result { try job(self) }) }
        }
    }
}

public enum MediaDraftError: Error, Equatable {
    /// The draft is not on this device any more.
    case gone
}
