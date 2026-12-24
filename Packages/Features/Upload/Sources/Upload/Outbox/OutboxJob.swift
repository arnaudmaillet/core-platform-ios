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
    var fraction = 0.0
    /// Every picture is up: the post is being created.
    var isLanding = false
    var isCancelled = false
    var task: Task<Void, Never>?
    /// How many times it failed with the network there, and how many times it
    /// was cut short.
    var tries = 0
    var interruptedTries = 0

    init(work: MediaDraftWork, summary: MediaDraftSummary, page: OutgoingTextPage?) {
        self.work = work
        self.summary = summary
        self.page = page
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
