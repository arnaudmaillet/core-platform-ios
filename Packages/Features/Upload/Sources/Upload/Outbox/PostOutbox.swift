import CoreModels
import CoreNetworking
import CoreStorage
import Foundation
import MediaPlayback
import UploadInterface

/// Publishes posts behind the app (#3107): "Post" closes the flow, and the
/// stored copy goes out from here, with no screen.
///
/// ⚠️ ONE AT A TIME, in the order they were posted: an export and an upload
/// already take what the phone can give, and two posts of the same author keep
/// their order.
///
/// ⚠️ A POST GOES OUT AS THE PROFILE IT WAS MADE UNDER (`MediaDraftWork.owner`),
/// and is only shown to it. A change of profile, or a sign-out, neither posts
/// under the wrong name nor tells the next viewer about it.
///
/// ⚠️ NOTHING IS LOST ON THE WAY. A post that fails, or is taken back, is a
/// draft again, with its files, its place and its keys. One whose process died
/// goes on at the next launch (`MediaDraftStore.interruptedPublishes`).
///
/// ⚠️ CUT SHORT IS NOT REFUSED. Without a network a post waits, and one that
/// broke because the network went, or the app was left, is sent again when
/// they are back, under the same keys: what the server already has is
/// answered, never made twice.
@MainActor
public final class PostOutbox: OutgoingPostsHandling {
    private let publisher: PostPublisher
    let drafts: MediaDraftStore
    private let makeLibrary: @MainActor () -> any MediaLibraryRecalling
    private let surroundings: any OutboxSurroundings
    /// In the order they were posted; the first is the one going out.
    private var jobs: [OutboxJob] = []
    /// Drafts being taken up again by `retry`, not jobs yet, and how far each
    /// had come.
    private var retrying: [String: Double] = [:]
    /// The interrupted publishes already taken up, once a launch each.
    private var settled: Set<String> = []
    /// How many of those are being read back, not jobs yet.
    private var resuming = 0
    /// Whether the post that lands is its author's first (#3108).
    private let firstPosts: FirstPosts
    /// Waiting for the network, or for the app to come back.
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let changes = StoreChanges<Void>()
    private let outcomes = StoreChanges<OutgoingPostOutcome>()
    /// Says the posts that landed, at once or when the viewer is back.
    private let landings: PublishedWhileAway
    private var draftsObservation: StoreObservation?

    /// The app's one outbox, over the app's one store of drafts.
    public convenience init(
        composer: any PostComposing, drafts: PostDraftStore, justPublished: JustPublishedPosts,
        fakeLibraryClips: FakeLibraryClips?, connectivity: ConnectivityMonitor
    ) {
        self.init(
            publisher: PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver()), drafts: drafts.media,
            makeLibrary: { UploadLibrary.make(fakeClips: fakeLibraryClips) },
            surroundings: AppSurroundings(connectivity: connectivity), defaults: .standard,
            isStillThere: { justPublished.contains($0) }
        )
    }

    init(
        publisher: PostPublisher, drafts: MediaDraftStore,
        makeLibrary: @escaping @MainActor () -> any MediaLibraryRecalling, surroundings: any OutboxSurroundings,
        defaults: UserDefaults, isStillThere: @escaping (PostID) -> Bool = { _ in true }
    ) {
        self.publisher = publisher
        firstPosts = FirstPosts(defaults: defaults) { [composer = publisher.composer] in
            await composer.earlierPosts(of: $0)
        }
        self.drafts = drafts
        self.makeLibrary = makeLibrary
        self.surroundings = surroundings
        landings = PublishedWhileAway(surroundings: surroundings, isStillThere: isStillThere) { [outcomes] in
            outcomes.send(.published($0))
        }
        surroundings.onChange = { [weak self] in self?.surroundingsChanged() }
        draftsObservation = drafts.changes.observeOnMain { [weak self] in self?.draftsChanged() }
        resumeInterrupted()
    }

    private func draftsChanged() {
        resumeInterrupted()
        changes.send()
    }

    private func surroundingsChanged() {
        changes.send()
        wake()
        landings.sayWhenBack()
    }

    /// The uploads ended while the app was away: the time iOS took back is asked
    /// for again, to create the post. For one the last process left too, still
    /// being read back.
    public func wokeInBackground() {
        PublishTrace.note("woken for the uploads, \(jobs.count) on their way, \(resuming) read back")
        surroundings.holdBackgroundTime(!jobs.isEmpty || resuming > 0)
    }

    private func wake() {
        let waiting = waiters
        waiters = []
        waiting.forEach { $0.resume() }
    }

    // MARK: - Sending

    /// Takes a post whose copy is ready (`MediaDraftWork.beginPublishing`).
    /// `page`: a text post's, while it is still up.
    func publish(_ work: MediaDraftWork, for page: OutgoingTextPage? = nil) {
        guard let summary = work.summary else {
            page?.answer(.failure(MediaDraftError.gone))
            return
        }
        let job = OutboxJob(work: work, summary: summary, page: page)
        page?.onClose = { [weak self] in self?.changes.send() }
        jobs.append(job)
        changes.send()
        // Said over a text post's page too, which has no words for it.
        if !surroundings.isOnline, isViewers(job) { outcomes.send(.waiting(id: work.id)) }
        sendNext()
    }

    private func sendNext() {
        guard let job = jobs.first else { return surroundings.holdBackgroundTime(resuming > 0) }
        guard job.task == nil else { return }
        surroundings.holdBackgroundTime(true)
        job.task = Task { [weak self] in await self?.send(job) }
    }

    private func send(_ job: OutboxJob) async {
        do {
            let published = try await runToTheEnd(job)
            PublishTrace.note("done")
            await job.work.published()
            end(job, .success(published))
        } catch {
            PublishTrace.note("back in the drafts: \(Self.kind(of: error))")
            await putBack(job, error)
        }
    }

    /// An error's kind, for the trace: its own words may say more than that.
    private static func kind(of error: any Error) -> String {
        let network = NetworkFailure.of(error).map { ", \($0)" } ?? ""
        return "\((error as NSError).domain) \((error as NSError).code)\(network)"
    }

    /// Tries `job` until it is out, or refused, or taken back.
    private func runToTheEnd(_ job: OutboxJob) async throws -> PostPublisher.Published {
        while true {
            job.isLanding = false
            try await waitForTheNetwork(job)
            // Begun with the app away already (a second post, a process iOS
            // started for the uploads), an export stops as it does on leaving.
            let interruptions = surroundings.isInBackground ? nil : surroundings.interruptions
            PublishTrace.note("a try begins\(surroundings.isInBackground ? ", app away" : "")")
            do {
                return try await run(job)
            } catch {
                PublishTrace.note("the try broke: \(Self.kind(of: error))")
                guard !job.isCancelled, mayGoAgain(job, after: error, since: interruptions) else { throw error }
                try await waitBeforeAnotherTry(job)
            }
        }
    }

    private func waitForTheNetwork(_ job: OutboxJob) async throws {
        if !surroundings.isOnline { PublishTrace.note("waits for the network") }
        while !surroundings.isOnline, !job.isCancelled { await untilSomethingChanges() }
        if job.isCancelled { throw CancellationError() }
    }

    private func untilSomethingChanges() async {
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Whether `error` is a publish cut short rather than refused.
    private func mayGoAgain(_ job: OutboxJob, after error: any Error, since interruptions: Int?) -> Bool {
        // The server lost a file it had: all of them go again, unasked (#3158).
        if error is PostFilesGone {
            job.renewals += 1
            return job.renewals <= Self.renewalLimit
        }
        // The network went, or the app was left, while it ran: an export stops
        // in the background, an upload's address expires, a call is dropped.
        if surroundings.interruptions != interruptions {
            job.interruptedTries += 1
            return job.interruptedTries <= Self.interruptedTryLimit
        }
        switch NetworkFailure.of(error) {
        case .offline, .timeout: break
        // Not ours: a cancelled post never gets here.
        case .cancelled: break
        case .server, .refused, nil: return false
        }
        // The phone still says it has a network: a few tries, then its author's
        // word.
        job.tries += 1
        return job.tries <= Self.retryDelays.count
    }

    private static let interruptedTryLimit = 20
    private static let renewalLimit = 2
    static let retryDelays: [Duration] = [.seconds(2), .seconds(8), .seconds(20)]

    private func waitBeforeAnotherTry(_ job: OutboxJob) async throws {
        // What was cut short by leaving would be again: an export needs the app
        // in front.
        if surroundings.isInBackground {
            PublishTrace.note("waits for the app to be in front")
            surroundings.holdBackgroundTime(false)
            while surroundings.isInBackground, !job.isCancelled { await untilSomethingChanges() }
            surroundings.holdBackgroundTime(true)
        } else if surroundings.isOnline {
            let delay = Self.retryDelays[min(max(job.tries - 1, 0), Self.retryDelays.count - 1)]
            try await surroundings.pause(delay)
        }
    }

    private func run(_ job: OutboxJob) async throws -> PostPublisher.Published {
        let library = makeLibrary()
        let post = try await RestoredPost.read(job.work.folder, library: library, places: nil)
        // A shorter carousel, or a film without its song, is not what was posted.
        if let notice = post.notice { throw ComposeError.media(notice) }
        guard job.work.owner.isSameAccount(as: drafts.owner) else { throw ComposeError.notAuthenticated }
        let profile = post.draft.authorID ?? job.work.owner.profile
        let author = try await publisher.composer.author(profile: profile)
        if let author { firstPosts.prepare(author.id) }
        post.draft.voice = try post.draft.voice.map(Self.outOfTheCopy)
        // Past this share, only the post's creation is left.
        let share = PostPublisher.preparationShare
        let uploaded = share + (1 - share) * PostPublisher.landingShare - 0.001
        let keys = post.draft.keys
        // Words and a recording go in one step: from here on they may be out.
        if post.draft.items.isEmpty {
            job.isLanding = true
            changes.send()
        }
        let files = OutboxFiles(keys: keys, work: job.work, surroundings: surroundings) { data in
            job.page?.keys.restore(data)
            await job.work.writePublishKeys(data)
        }
        do {
            return try await publisher.publish(
                post.draft, from: post.source(library), as: author,
                files: files, keepKeys: { await files.save() },
                progress: { [weak self, weak job] fraction in
                    guard let job else { return }
                    self?.advance(job, to: fraction, uploaded: uploaded)
                }
            )
        } catch let error as PostFilesGone {
            keys.forgetSentFiles()
            await files.save()
            throw error
        }
    }

    /// The author's own voice plays from the recording once it is posted
    /// (`PostComposer.publishVoicePost`), and the stored copy goes with the
    /// publish: it plays from a file of its own, under the same name, which
    /// is part of the post's key.
    private static func outOfTheCopy(_ voice: TextPostVoice) throws -> TextPostVoice {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "voice-posts/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: voice.fileURL.lastPathComponent, directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: voice.fileURL, to: file)
        return TextPostVoice(fileURL: file, duration: voice.duration, waveform: voice.waveform)
    }

    /// Never backwards: an upload the system starts over, or a new try, holds
    /// the share already shown until it has caught up.
    private func advance(_ job: OutboxJob, to fraction: Double, uploaded: Double) {
        guard fraction > job.fraction else { return }
        // One change a percent: the bar redraws the tab's picture each time.
        let isNews = Int(fraction * 100) > Int(job.fraction * 100)
        job.fraction = fraction
        if fraction >= uploaded { job.isLanding = true }
        if isNews { changes.send() }
    }

    /// Back in the drafts: with the reason when it failed, plain when its author
    /// took it back. A text post whose page is still up goes back to the page
    /// instead, which says why itself.
    private func putBack(_ job: OutboxJob, _ error: any Error) async {
        if job.page?.isOpen == true {
            await job.work.discard()
        } else {
            let failure = job.isCancelled ? nil : PublishFailureText.words(for: error)
            if failure != nil { await OutboxFiles.giveBackRoom(of: job.work, on: surroundings) }
            // Not written: the copy stays where it is, and the next launch
            // finds it.
            _ = try? await job.work.save(failure: failure, needsEdit: !PublishFailureText.isRetryable(error))
        }
        end(job, .failure(error))
    }

    private func end(_ job: OutboxJob, _ result: Result<PostPublisher.Published, any Error>) {
        let isTold = isShown(job)
        let landed = (try? result.get()).map { published in
            PublishedPost(
                published.entry, copyFailed: published.copyFailed,
                isFirst: firstPosts.land(published.entry.post.id, by: published.entry.author.id)
            )
        }
        jobs.removeAll { $0 === job }
        changes.send()
        if isTold {
            if let landed {
                landings.landed(landed)
            } else {
                outcomes.send(job.isCancelled ? .cancelled(id: job.work.id) : .failed(id: job.work.id))
            }
        }
        job.page?.answer(result.map(\.entry))
        sendNext()
    }

    /// Whether the viewer is still the profile that posted `job`.
    private func isViewers(_ job: OutboxJob) -> Bool {
        let maker = job.work.owner
        // Made before the active profile was known: the first that is (as the
        // drafts do, `MediaDraftStore.adopt`).
        return maker.isSameAccount(as: drafts.owner)
            && (maker.profile == nil || maker.profile == drafts.owner.profile)
    }

    /// Whether the ring, the card and the toasts speak of `job`: not while a
    /// text post's own page is there to.
    private func isShown(_ job: OutboxJob) -> Bool { isViewers(job) && job.page?.isOpen != true }

    /// A publish the last process did not finish goes on, unasked, under the
    /// keys it had.
    ///
    /// ⚠️ NOT FOR EVER. One that took the app down each time would do it at
    /// every launch: past a few, it is a post that failed.
    private func resumeInterrupted() {
        while let summary = drafts.interruptedPublishes.first(where: { !settled.contains($0.id) }) {
            settled.insert(summary.id)
            let work = drafts.continuePublish(summary)
            resuming += 1
            Task {
                let isPost: Bool
                if (summary.publishRuns ?? 1) >= Self.runLimit {
                    _ = try? await work.save(failure: Self.interruptedMessage)
                    isPost = false
                } else {
                    isPost = (try? await work.beginPublishing()) != nil
                }
                PublishTrace.note("a post of the last process: \(isPost ? "goes on" : "left to its author")")
                resuming -= 1
                isPost ? publish(work) : sendNext()
            }
        }
    }

    static let runLimit = 3
    static let interruptedMessage = "Posting stopped when the app closed."

    // MARK: - What the app shows

    public var posts: [OutgoingPost] {
        let going = jobs.filter(isShown).map { job in
            OutgoingPost(
                id: job.work.id, kind: .init(job.summary.words), itemsText: job.summary.itemsText,
                text: job.summary.text, coverURL: job.work.folder.coverURL,
                phase: surroundings.isOnline ? .posting(job.fraction) : .waiting(job.fraction),
                canCancel: !job.isLanding
            )
        }
        let failed = drafts.drafts.compactMap { draft -> OutgoingPost? in
            guard let failure = draft.publishFailure else { return nil }
            return OutgoingPost(
                id: draft.id, kind: .init(draft.words), itemsText: draft.itemsText, text: draft.text,
                coverURL: drafts.folder(of: draft.id).coverURL,
                phase: retrying[draft.id].map { .posting($0) } ?? .failed(failure), canCancel: false,
                canRetry: draft.publishNeedsEdit != true
            )
        }
        return going + failed
    }

    public func observePosts(_ onChange: @escaping @MainActor () -> Void) -> AnyObject {
        changes.observeOnMain { onChange() }
    }

    public func observeOutcomes(_ onOutcome: @escaping @MainActor (OutgoingPostOutcome) -> Void) -> AnyObject {
        defer { landings.isHeard = true }
        return outcomes.observeOnMain { onOutcome($0) }
    }

    public func retry(_ id: String) {
        guard retrying[id] == nil, !jobs.contains(where: { $0.work.id == id }) else { return }
        retrying[id] = drafts.folder(of: id).arrivedShare
        changes.send()
        Task {
            defer {
                retrying[id] = nil
                changes.send()
            }
            // Gone meanwhile (deleted, or opened and saved): there is nothing
            // to send, and the card has gone with it.
            guard let work = try? await drafts.open(id), (try? await work.beginPublishing()) != nil else { return }
            publish(work)
        }
    }

    public func cancel(_ id: String) {
        guard let job = jobs.first(where: { $0.work.id == id }), !job.isLanding, !job.isCancelled else { return }
        job.isCancelled = true
        if let task = job.task {
            task.cancel()
            wake()
        } else {
            Task { await putBack(job, CancellationError()) }
        }
    }
}

private extension StorageScope.Owner {
    var profile: String? {
        if case .member(_, let profile) = self { profile } else { nil }
    }

    func isSameAccount(as other: Self) -> Bool {
        if case .member(let mine, _) = self, case .member(let theirs, _) = other { return mine == theirs }
        return self == other
    }
}

private extension PublishedPost {
    init(_ entry: FeedEntry, copyFailed: Bool, isFirst: Bool) {
        let cover = entry.post.attachments.first
        self.init(
            id: entry.post.id, coverURL: cover?.thumbnailURL ?? cover?.url, mapPoint: entry.post.mapPoint,
            isFirst: isFirst, copyFailed: copyFailed
        )
    }
}

private extension OutgoingPost.Kind {
    init(_ words: MediaDraftSummary.Words?) {
        self = switch words {
        case .text: .text
        case .voice: .voice
        case nil: .media
        }
    }
}
