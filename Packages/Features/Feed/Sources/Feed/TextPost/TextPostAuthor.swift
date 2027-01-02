import CoreModels
import ProfileInterface
import ThreadKit
import UIKit

/// Who a text post is by: the profile shown at the top of its page, which the
/// author can change there, and under which it goes out (#2034).
@MainActor
final class TextPostAuthor {
    private let provider: (any CommentsProviding)?
    private let switcher: (any ProfileSwitcherPresenting)?
    private let viewerEvents: ViewerEvents?
    private let activeProfile: @MainActor () -> ProfileID?
    private var subscriptions: [ViewerEventSubscription] = []

    private(set) var shown: ViewerIdentity?
    /// Another face, or another way to change it.
    var onChange: (() -> Void)?
    /// Whether the face opens the switcher.
    private(set) var canSwitch = false

    init(
        provider: (any CommentsProviding)?, switcher: (any ProfileSwitcherPresenting)?, viewerEvents: ViewerEvents?,
        activeProfile: @escaping @MainActor () -> ProfileID?
    ) {
        self.provider = provider
        self.switcher = switcher
        self.viewerEvents = viewerEvents
        self.activeProfile = activeProfile
        // Known already this session: the page opens on the face.
        shown = provider?.cachedViewerIdentity()
    }

    func start() {
        subscriptions = [
            // Wherever it was changed from, this page's own switcher included.
            viewerEvents?.onActiveProfileChange { [weak self] id in self?.adopt(id) },
            viewerEvents?.onViewerChange { [weak self] in
                self?.read()
                self?.readSwitcher()
            }
        ].compactMap { $0 }
        read()
        readSwitcher()
    }

    /// Who a post kept on the phone is by: the face on the page, or the active
    /// profile while none came.
    ///
    /// ⚠️ NEVER ASKED OF THE SERVER: without network the page would wait for
    /// the answer, then refuse a post the outbox sends later. That one needs
    /// the profile's ID alone.
    var known: AuthorSummary? {
        shown?.author ?? activeProfile().flatMap { ViewerIdentity(name: "", avatarURL: nil, profileID: $0).author }
    }

    /// The face on the page, asked for only when none came yet.
    ///
    /// ⚠️ NIL IS "NOBODY", AND NOTHING IS POSTED: a post with no author goes out
    /// as the account's first profile, which the page never named.
    func current() async -> AuthorSummary? {
        if let author = shown?.author { return author }
        return await provider?.viewerIdentity()?.author
    }

    func openSwitcher(from source: UIView, over host: UIViewController) {
        // Switch-only: this page has no way to the screen that adds a profile.
        switcher?.present(
            from: .view(source), over: host, includesAddProfile: false,
            onSwitch: { [weak self] in self?.readSwitcher() }, onAddProfile: {}
        )
    }

    private func read() {
        guard let provider else { return }
        Task { [weak self] in
            guard let identity = await provider.viewerIdentity() else { return }
            self?.show(identity)
        }
    }

    /// The comments' source first, then the face read through it: what is shown
    /// is who it will be by.
    private func adopt(_ id: ProfileID) {
        guard let provider else { return }
        Task { [weak self] in
            await provider.setActiveViewer(id)
            guard let identity = await provider.viewerIdentity() else { return }
            self?.show(identity)
        }
    }

    private func show(_ identity: ViewerIdentity) {
        guard identity != shown else { return }
        shown = identity
        onChange?()
    }

    /// The switcher opens on rows read beforehand.
    private func readSwitcher() {
        guard let switcher else { return }
        Task { [weak self] in
            await switcher.reload()
            guard let self, !canSwitch else { return }
            canSwitch = true
            onChange?()
        }
    }
}
