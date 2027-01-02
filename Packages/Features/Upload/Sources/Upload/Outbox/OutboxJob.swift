import CoreModels
import CoreStorage
import Foundation

/// One post in the outbox (#3107).
@MainActor
final class OutboxJob {
    let work: MediaDraftWork
    let summary: MediaDraftSummary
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

    init(work: MediaDraftWork, summary: MediaDraftSummary) {
        self.work = work
        self.summary = summary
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
