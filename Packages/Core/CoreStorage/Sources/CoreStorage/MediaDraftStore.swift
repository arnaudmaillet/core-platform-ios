import Foundation

/// The viewer's drafts of posts with media, on this device (#3106): what they
/// saved, and the safety copies of what they are making.
///
/// It keeps files and what a list shows; the post itself is written and read
/// by the Upload feature (`StoredPost`), and stays opaque here. That is what
/// lets the one Drafts list (Feed's) and the shell's "+" menu speak of a media
/// draft without knowing what an edit is.
///
/// ⚠️ ONE FOLDER PER PROFILE (`StorageScope.profileKey`), re-read when the
/// viewer changes: a draft never shows, nor is counted, under another profile.
/// ⚠️ OUT OF THE BACKUP. The list promises "Drafts stay on this iPhone", and
/// minutes of takes have no place in someone's iCloud.
///
/// Reached through `PostDraftStore.media`: the text drafts and these are one
/// list for the author.
@MainActor
public final class MediaDraftStore {
    /// Sent after `drafts` or `unfinished` changed.
    public let changes = StoreChanges<Void>()
    /// The saved drafts, newest first. One being published is not among them:
    /// opened or posted meanwhile, it would go out twice.
    public private(set) var drafts: [MediaDraftSummary] = []
    /// The newest post a crash, a kill or a route left unfinished: work nobody
    /// is on any more, and its author never saved nor threw away.
    public private(set) var unfinished: MediaDraftSummary?

    /// The publishes a dead process left half done, oldest first (#3107).
    public private(set) var interruptedPublishes: [MediaDraftSummary] = []
    /// Whose drafts these are now.
    public var owner: StorageScope.Owner { scope.owner }

    private let root: URL
    private let scope: StorageScope
    private var shelf: MediaDraftShelf
    private let live = MediaDraftLiveWork()
    /// Every copy, move and removal, one at a time and in the order asked.
    private let disk = DispatchQueue(label: "CoreStorage.MediaDraftStore", qos: .userInitiated)
    private var scopeObservation: StoreObservation?

    /// `name` keeps a test's drafts apart from the app's.
    public init(name: String, scope: StorageScope) {
        self.scope = scope
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        root = base.appending(path: "MediaDrafts/\(name)", directoryHint: .isDirectory)
        shelf = Self.shelf(in: root, scope: scope)
        sweep()
        refresh()
        scopeObservation = scope.ownerChanges.observeOnMain { [weak self] in self?.ownerChanged() }
    }

    private static func shelf(in root: URL, scope: StorageScope) -> MediaDraftShelf {
        shelf(in: root, key: scope.profileKey("drafts"))
    }

    private static func shelf(in root: URL, key: String) -> MediaDraftShelf {
        let name = key.replacingOccurrences(of: "[:/]", with: "_", options: .regularExpression)
        return MediaDraftShelf(url: root.appending(path: name, directoryHint: .isDirectory))
    }

    /// ⚠️ A FLOW CAN OPEN BEFORE THE ACTIVE PROFILE IS KNOWN: right after the
    /// launch, or offline. What was made then is on the ACCOUNT's shelf
    /// (`StorageScope.profileKey`), which nobody reads once a profile is
    /// active, so it moves to the first profile that is. Moved, not listed
    /// from both: another profile of the account must never see it. A copy
    /// still being written stays put until its flow lets go of it.
    private func adopt() {
        guard case .member(_, _?) = scope.owner else { return }
        let account = Self.shelf(in: root, key: scope.accountKey("drafts"))
        guard FileManager.default.fileExists(atPath: account.url.path) else { return }
        let held = live.all
        for draft in account.allSaved() {
            try? MediaDraftShelf.move(account.saved(draft.id), to: shelf.saved(draft.id))
        }
        for draft in account.allWorking() where !held.contains(draft.id) {
            try? MediaDraftShelf.move(account.working(draft.id), to: shelf.working(draft.id))
        }
    }

    private func ownerChanged() {
        shelf = Self.shelf(in: root, scope: scope)
        refresh()
        changes.send()
    }

    private func refresh() {
        adopt()
        let held = live.all
        let working = shelf.allWorking()
        let publishing = Set(working.filter { $0.isPublishing == true }.compactMap(\.openedFrom))
        drafts = shelf.allSaved().filter { !publishing.contains($0.id) }
        unfinished = working.first { !held.contains($0.id) && $0.isPublishing != true }
        interruptedPublishes = working.filter { !held.contains($0.id) && $0.isPublishing == true }.reversed()
    }

    private func changed() {
        refresh()
        changes.send()
    }

    /// What the saved drafts take on the device.
    public var byteCount: Int64 { drafts.reduce(0) { $0 + $1.byteCount } }

    /// The folder of a saved draft: its cover, for the list.
    public func folder(of id: String) -> MediaDraftFolder { shelf.saved(id) }

    // MARK: - Work

    /// Begins a new post. An unfinished one nobody came back to joins the
    /// drafts: it was offered, the author chose to start another, and nothing
    /// is thrown away for them.
    public func begin() -> MediaDraftWork {
        while unfinished != nil { keepUnfinished() }
        prepareRoot()
        return work(on: shelf.working(UUID().uuidString), openedFrom: nil)
    }

    /// Opens a saved draft: a working copy of it, so nothing done now touches
    /// the draft until it is saved again.
    public func open(_ id: String) async throws -> MediaDraftWork {
        let source = shelf.saved(id)
        guard source.summary() != nil else { throw MediaDraftError.gone }
        prepareRoot()
        let work = work(on: shelf.working(UUID().uuidString), openedFrom: id)
        let copy = work.folder
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            disk.async {
                continuation.resume(with: Result {
                    let manager = FileManager.default
                    try manager.createDirectory(
                        at: copy.url.deletingLastPathComponent(), withIntermediateDirectories: true
                    )
                    try manager.copyItem(at: source.url, to: copy.url)
                    // Not work of its own until something changes.
                    copy.removeSummary()
                })
            }
        }
        return work
    }

    /// Takes the unfinished post up again, where it is.
    public func continueUnfinished() -> MediaDraftWork? {
        unfinished.map(takeUp)
    }

    /// Takes a publish cut short up again, with the files and the keys it had.
    public func continuePublish(_ summary: MediaDraftSummary) -> MediaDraftWork { takeUp(summary) }

    private func takeUp(_ summary: MediaDraftSummary) -> MediaDraftWork {
        let work = work(on: shelf.working(summary.id), openedFrom: summary.openedFrom)
        changed()
        return work
    }

    /// Puts the unfinished post with the drafts, as one of its own: the draft
    /// it was opened from is not replaced without its author saying so.
    public func keepUnfinished() {
        guard var summary = unfinished else { return }
        let folder = shelf.working(summary.id)
        summary.openedFrom = nil
        // A post that failed, then opened to be changed: a draft now.
        folder.keepOnlyPrepared([])
        summary.byteCount = folder.byteCount()
        do {
            try folder.write(summary)
            try MediaDraftShelf.move(folder, to: shelf.saved(summary.id))
        } catch {
            // It could not be moved: it is not offered again this session.
            live.hold(summary.id)
        }
        changed()
    }

    private func work(on folder: MediaDraftFolder, openedFrom: String?) -> MediaDraftWork {
        MediaDraftWork(
            folder: folder, openedFrom: openedFrom, owner: owner, shelf: shelf, disk: disk, live: live
        ) { [weak self] in
            Task { @MainActor in self?.changed() }
        }
    }

    // MARK: - Deleting

    /// Takes drafts off the list. Their files go on `commit()`, and everything
    /// comes back on `undo()`; a launch without either frees them.
    public func remove(_ ids: [String]) -> MediaDraftRemoval {
        takeOff(ids.map { (from: shelf.saved($0), to: shelf.removed($0)) })
    }

    /// The unfinished post, thrown away without being opened.
    public func removeUnfinished() -> MediaDraftRemoval {
        takeOff(unfinished.map { [(from: shelf.working($0.id), to: shelf.removed($0.id))] } ?? [])
    }

    private func takeOff(_ moves: [(from: MediaDraftFolder, to: MediaDraftFolder)]) -> MediaDraftRemoval {
        let done = moves.filter { move in
            (try? MediaDraftShelf.move(move.from, to: move.to)) != nil
        }
        changed()
        return MediaDraftRemoval(moves: done, disk: disk) { [weak self] in self?.changed() }
    }

    // MARK: - Housekeeping

    private func prepareRoot() {
        var folder = root
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    /// What a dead process left: deletions nobody took back, and copies that
    /// never became whole. Every profile's, once per launch.
    ///
    /// ⚠️ LISTED BEFORE THE LIVE NAMES ARE READ (`CaptureFolder.sweepOrphans`'
    /// order), so a copy begun during the sweep is never taken for an orphan.
    private func sweep() {
        let root = root, live = live
        disk.async {
            let manager = FileManager.default
            let shelves = (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for shelf in shelves.map(MediaDraftShelf.init(url:)) {
                shelf.emptyRemoved()
                let found = shelf.workingIDs()
                let held = live.all
                for id in found where !held.contains(id) && shelf.working(id).summary() == nil {
                    try? manager.removeItem(at: shelf.working(id).url)
                }
            }
        }
    }

    #if DEBUG
    /// The working copies on disk, live ones included. Tests only.
    public var debugWorking: [MediaDraftSummary] { shelf.allWorking() }
    #endif

    /// Waits until every write and removal asked so far is done. Tests only.
    public func waitForDisk() async {
        await withCheckedContinuation { continuation in disk.async { continuation.resume() } }
    }
}

/// Drafts just deleted, for as long as "Undo" is on offer.
@MainActor
public final class MediaDraftRemoval {
    private var moves: [(from: MediaDraftFolder, to: MediaDraftFolder)]
    private let disk: DispatchQueue
    private let changed: () -> Void

    init(
        moves: [(from: MediaDraftFolder, to: MediaDraftFolder)], disk: DispatchQueue, changed: @escaping () -> Void
    ) {
        self.moves = moves
        self.disk = disk
        self.changed = changed
    }

    /// Puts them back where they were, the profile's they belong to included.
    public func undo() {
        for move in moves { try? MediaDraftShelf.move(move.to, to: move.from) }
        moves = []
        changed()
    }

    /// Frees their files.
    public func commit() {
        let doomed = moves.map(\.to.url)
        moves = []
        disk.async { doomed.forEach { try? FileManager.default.removeItem(at: $0) } }
    }
}
