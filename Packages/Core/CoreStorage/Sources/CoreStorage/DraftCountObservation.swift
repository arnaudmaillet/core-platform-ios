import CoreModels
import Foundation

/// Keeps "Drafts (3)" true while a screen that makes a post is up.
@MainActor
public final class DraftCountObservation {
    private let text = NotificationTokens()
    private var media: StoreObservation?

    public init(_ store: PostDraftStore, onChange: @escaping @MainActor (Int) -> Void) {
        let tell: @MainActor @Sendable () -> Void = { [weak store] in
            guard let store else { return }
            onChange(store.count)
        }
        text.replace(with: [
            NotificationCenter.default.addObserver(
                forName: PostDraftStore.didChangeNotification, object: store, queue: .main
            ) { _ in MainActor.assumeIsolated { tell() } },
        ])
        media = store.media.changes.observeOnMain { tell() }
        tell()
    }
}
