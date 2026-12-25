import CoreModels
import CoreStorage
import Foundation

/// One post in the outbox (#3107).
@MainActor
final class OutboxJob {
    let work: MediaDraftWork
    let summary: MediaDraftSummary
    /// A text post's own page.
    let page: OutgoingTextPage?
    /// ⚠️ FROM WHAT HAS ARRIVED, NOT FROM 0 (#3158): a post taken up again, in
    /// this process or the next, stands where its files do.
    var fraction: Double
    /// Every picture is up: the post is being created.
    var isLanding = false
    var isCancelled = false
    var task: Task<Void, Never>?
    /// How many times it failed with the network there, and how many times it
    /// was cut short.
    var tries = 0
    var interruptedTries = 0
    /// How many times it began again for files the server had lost.
    var renewals = 0

    init(work: MediaDraftWork, summary: MediaDraftSummary, page: OutgoingTextPage?) {
        self.work = work
        self.summary = summary
        self.page = page
        fraction = work.folder.arrivedShare
    }
}

extension MediaDraftFolder {
    /// How far this post's publish got, by what the server has of it.
    @MainActor var arrivedShare: Double {
        guard let data = publishKeys() else { return 0 }
        let keys = PublishKeyring()
        keys.restore(data)
        return PostPublisher.share(ofMedia: keys.mediaShare)
    }
}

/// A Text Post page and its post, from Send until it lands: the page becomes
/// the post, or takes its words back. Closed meanwhile, it leaves the post to
/// the outbox.
@MainActor
final class OutgoingTextPage {
    /// One for all the page's tries: the same post again goes out under the
    /// same keys.
    let keys = PublishKeyring()
    private(set) var isOpen = true
    var onClose: (() -> Void)?
    private var waiting: CheckedContinuation<FeedEntry, any Error>?

    func close() {
        guard isOpen else { return }
        isOpen = false
        onClose?()
    }

    func entry(after start: () -> Void) async throws -> FeedEntry {
        try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            start()
        }
    }

    func answer(_ result: Result<FeedEntry, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }
}
