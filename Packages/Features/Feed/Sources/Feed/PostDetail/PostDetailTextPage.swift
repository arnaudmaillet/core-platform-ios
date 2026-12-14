import CoreModels
import CoreNavigation
import DesignSystem
import ThreadKit
import UIKit

/// What a text page's toolbar and composer ask of their panel (#2844): the
/// post and its count, the stream on screen, the voice the comments take,
/// and the threads a reply expands.
///
/// A view controller: the member gate, the hint's toast and the microphone
/// alert are presented from it, and the composer stands over its window.
@MainActor
protocol PostDetailTextPageHost: UIViewController {
    var viewModel: PostDetailViewModel { get }
    var stream: CommentStream { get }
    var streams: [CommentStream] { get }
    var feedPage: PostDetailViewController.FeedPage? { get }
    var postCommentCount: Int64? { get }
    var commentsVoice: ComposerConfiguration.Voice { get }
    var expandedReplyParents: Set<String> { get set }
    /// The page's own composer bar: the viewer the quick composer writes as
    /// (#2913: the avatar leads every host).
    var composeBar: CommentsInputBar { get }
}

/// A text page's toolbar and composer, out of `PostDetailViewController`
/// (#2844, the owner 2026-12-11). The page is a page of the feed first: its
/// composer bar went, and the screen's toolbar stands in its place,
/// `[↑↓] [══ load more comments ══] [💬]` (`SnapTextPageToolbar` draws it):
///
/// - **The toolbar's state** is the stream's (`CommentStream.toolbarState`),
///   told to the screen on a change only (`onToolbarChange`).
/// - **💬** opens the media page's quick composer (#2760, #2783) over the
///   page — the app's one way to write — and a comment's Reply opens the
///   same, its placeholder naming who it answers. Its accessory slot holds
///   the reaction rail alone (#2913): the comments are the page.
/// - **💬 held** records a voice comment (#2204), as the field's "Hold for
///   voice" did: the composer comes up without the keys and the finger's
///   travel is the field's hold (`holdVoice`).
/// - **A send** is the panel's own (`PostDetailViewModel.submitComment`), so
///   the comment lands in the stream where the reader sees it (#921).
@MainActor
final class PostDetailTextPage {
    private unowned let host: any PostDetailTextPageHost

    init(host: any PostDetailTextPageHost) {
        self.host = host
    }

    // MARK: - The lock (#2844, the owner 2026-12-11)

    /// Whether the comments hold still (`TextPageScrollLock`): locked at
    /// every arrival, until the reader asks for more.
    private(set) var lock = TextPageScrollLock()

    /// Whether the list holds still for the reader now: a page in its feed,
    /// locked, and VoiceOver not reading it (`TextPageScrollLock.holdsList`).
    var holdsList: Bool {
        host.feedPage != nil && lock.holdsList(voiceOverRunning: UIAccessibility.isVoiceOverRunning)
    }

    /// The reader arrived on the post: locked again, at the top of each
    /// stream as it opens, the post folded and the threads the toolbar
    /// appended let go.
    func arrive() {
        lock.arrive()
        host.streams.forEach { $0.returnToOpening() }
        syncToolbar()
    }

    /// The reader asked for more than the page shows: the list scrolls.
    func unlock(_ reason: TextPageScrollLock.Unlock) {
        guard host.feedPage != nil else { return }
        let wasLocked = lock.isLocked
        lock.unlock(reason)
        guard wasLocked else { return }
        // Ahead of the reader again, now that they read on (`followToolbarApply`).
        host.stream.followToolbarApply()
    }

    // MARK: - The toolbar

    /// The toolbar changed: the screen dresses its items in place.
    var onToolbarChange: ((TextPageToolbarState) -> Void)?
    /// The toolbar as last told.
    private(set) var toolbarState = TextPageToolbarState.resting

    /// After each apply of the stream on screen (`syncToolbar`): a stand-in
    /// still over the panel goes once its rows land (#2855).
    var onStreamApplied: (() -> Void)?

    /// Reads the stream on screen again, and tells a change.
    func syncToolbar() {
        onStreamApplied?()
        let state = host.stream.toolbarState
        guard state != toolbarState else { return }
        toolbarState = state
        onToolbarChange?(state)
    }

    /// The arrow: to either end of what is loaded.
    func jump() {
        host.stream.jumpFromToolbar()
    }

    /// The centre: the next comments, in the same list — the list unlocked
    /// first, so a page that held more than it showed lands on it.
    func loadMore() {
        let wasLocked = holdsList
        unlock(.moreComments)
        host.stream.loadMoreFromToolbar(unlocking: wasLocked)
        syncToolbar()
    }

    // MARK: - The composer

    /// The media page's quick composer, the page's own instance.
    private(set) lazy var composer: QuickComposer = {
        let composer = QuickComposer()
        composer.accessory = .rail
        // A page, not a moving picture: its keys follow its appearance.
        composer.standsOverMedia = false
        composer.send = { [weak self] text, _ in
            guard let self else { return }
            try await send(text)
        }
        // The rail reacts (#2913): the emote posted to the post as the
        // viewer's own, landing in the stream like any comment.
        composer.onReact = { [weak self] emote, _ in
            self?.host.viewModel.submitComment(emote.insertionText)
        }
        composer.onPresentedChange = { [weak self, weak composer] presented in
            guard let self, !presented else { return }
            reply = nil
            heldFromToolbar = false
            composer?.bar.setReplyPlaceholder(name: nil)
        }
        return composer
    }()

    /// The comment a reply answers: its thread's parent, and the name the
    /// placeholder says.
    private(set) var reply: (parentID: String, name: String)?
    /// The recorder on the composer's field.
    private var voice: VoiceComposer?
    /// The composer came up for a hold on the toolbar's 💬, without the keys:
    /// it goes when the take does.
    private var heldFromToolbar = false
    /// A send on its way, answered when the panel's send ends.
    private var pendingSend: CheckedContinuation<Void, Error>?

    /// 💬, or a comment's Reply: the composer over the page, behind the
    /// member gate.
    func openComposer(replyingTo model: CommentDisplayModel? = nil) {
        MemberGates.perform(.comment, from: host) { [weak self] in
            self?.present(replyingTo: model, raisesKeys: true)
        }
    }

    private func present(replyingTo model: CommentDisplayModel?, raisesKeys: Bool) {
        guard let postID = host.viewModel.postID, let window = host.view.window, !composer.isPresented else { return }
        reply = model.map { (parentID: $0.parentID ?? $0.id, name: $0.authorName) }
        composer.bar.setReplyPlaceholder(name: reply?.name)
        composer.bar.adoptViewer(of: host.composeBar)
        attachVoice(for: postID)
        composer.setEmotes(SnapQuickComment.emotes(for: postID))
        // Hosted in the window, which the reader's style does not reach (#2879).
        composer.surface.overrideUserInterfaceStyle = host.feedPage?.presentedStyle ?? .unspecified
        composer.present(
            for: postID.rawValue, commentCount: Int(host.postCommentCount ?? 0), in: window, raisesKeys: raisesKeys
        )
    }

    /// 💬 held (#2844): a voice comment, recorded as the field's hold records
    /// one — slide to cancel, up to lock, let go to send. A guest gets the
    /// member gate; a source that takes no voice, nothing.
    func holdVoice(_ event: CommentsInputBar.VoiceHoldEvent) {
        if event == .began {
            guard host.commentsVoice.records, !composer.isPresented else { return }
            guard !MemberGates.isGuest(host) else { return MemberGates.perform(.comment, from: host) {} }
            present(replyingTo: nil, raisesKeys: false)
            heldFromToolbar = composer.isPresented
        }
        guard heldFromToolbar else { return }
        composer.relayVoiceHold(event)
    }

    /// The field records a voice comment where the source takes one (#2309).
    private func attachVoice(for postID: PostID) {
        guard host.commentsVoice.records else {
            composer.bar.configuration.voice = .none
            voice = nil
            return
        }
        composer.bar.configuration.voice = .comment
        guard voice == nil else { return }
        let recorder = VoiceComposer(for: .comment, draftKey: "comment-voice-\(postID.rawValue)")
        recorder.onSend = { [weak self] take in
            self?.sendVoice(CommentVoiceTake(fileURL: take.fileURL, duration: take.duration, waveform: take.waveform))
        }
        recorder.onHint = { [weak self] hint in
            guard let self else { return }
            Feedback.info(hint, symbol: AppSymbol.mic.rawValue, from: host)
        }
        recorder.onPhaseChange = { [weak self] phase in
            // A take held from the toolbar ends with its composer.
            guard let self, phase == .idle, heldFromToolbar else { return }
            composer.dismiss()
        }
        recorder.offersMicrophoneSettings(from: host, message: "Allow microphone access to record voice comments.")
        recorder.attach(to: composer.bar, host: composer.surface)
        voice = recorder
    }

    private func sendVoice(_ take: CommentVoiceTake) {
        let parentID = reply?.parentID
        if let parentID { host.expandedReplyParents.insert(parentID) }
        let text = composer.bar.draftText
        host.viewModel.submitVoiceComment(take, text: text, parentID: parentID)
        composer.bar.draftText = ""
        composer.dismiss()
    }

    /// ⚠️ THE PANEL'S SEND, AWAITED: `submitComment` answers through the
    /// panel's callbacks, not to its caller. A send that never started (a
    /// send already out, a post no one may comment on) is refused at once;
    /// one that started ends with the composing state (`composingEnded`),
    /// and a failure is told in the same turn, before it (`sendFailed`).
    private func send(_ text: String) async throws {
        guard pendingSend == nil else { throw TextPageSendRefused() }
        let parentID = reply?.parentID
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingSend = continuation
            // A reply must be visible where it lands, as the field's was.
            if let parentID { host.expandedReplyParents.insert(parentID) }
            host.viewModel.submitComment(text, parentID: parentID)
            guard !host.viewModel.isComposing else { return }
            pendingSend = nil
            continuation.resume(throwing: TextPageSendRefused())
        }
    }

    /// The panel's send failed: the composer keeps the words. True when the
    /// send was this composer's.
    func sendFailed() -> Bool {
        guard let pending = pendingSend else { return false }
        pendingSend = nil
        pending.resume(throwing: TextPageSendRefused())
        return true
    }

    /// The panel's send ended. A failure says so in this same turn
    /// (`sendFailed`), so what is still pending a turn later went out.
    func composingEnded() {
        guard pendingSend != nil else { return }
        Task { @MainActor [weak self] in
            guard let self, let pending = pendingSend else { return }
            pendingSend = nil
            pending.resume()
        }
    }

    #if DEBUG
    /// The reply the composer is up for. Tests.
    var debugReplyName: String? { reply?.name }
    #endif
}

/// A send the panel did not take, or that failed.
private struct TextPageSendRefused: Error {}

extension PostDetailViewController: PostDetailTextPageHost {}
