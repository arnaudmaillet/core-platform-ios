import CoreModels
import CoreNavigation
import DesignSystem
import EmoteKit
import MediaCore
import ThreadKit
import UIKit

/// What the quick comment asks of its screen (#2760): the page's comments,
/// the sheet at rest, a post's count, and a view controller to gate and
/// toast from.
@MainActor
protocol SnapQuickCommentHost: UIViewController {
    var viewModel: FeedViewModel { get }
    /// The post's comments sheet; `composing`: the keyboard in it.
    func presentComments(for id: PostID, composing: Bool)
    /// How many comments the post has, as the page knows.
    func commentCount(for id: PostID) -> Int
    /// The reader's theme: a dark reader's composer is dark (#2879).
    var readerTheme: SnapReaderTheme { get }
    /// Where the composer's avatar draws the viewer's face from (#2913).
    var imagePipeline: ImagePipeline { get }
    /// A tap on the composer's rail: the emote given to the post, as the
    /// footer's emotes give it (#2913).
    func react(_ text: String, to id: PostID)
}

/// The toolbar's field over a media page (#2760, #3090): a quick comment, no
/// sheet — the shared composer (`QuickComposer`, ThreadKit) docked on the keys over the
/// post, the clip playing on at full brightness (no veil, #3040). Reading is
/// the sheet's, opened at rest from the stream or the danmaku (#2759), or
/// from "View comments".
///
/// - **Guests** get the member gate before any keyboard.
/// - **Send:** the comment joins the post's comments at once (the surface on
///   show plays it next, #2759), and "Comment posted · View" says so — its
///   View opens the sheet. A failure keeps the words in the composer.
/// - **Voice:** where the source takes a voice comment, the composer's
///   hold records one (#2309), and so does the toolbar's field held
///   (`holdVoice`, #3090), as on a text page (`PostDetailTextPage`).
@MainActor
final class SnapQuickComment {
    private unowned let host: any SnapQuickCommentHost
    let composer = QuickComposer()
    /// The recorder on the composer's field, for the post it is up for.
    private var voice: VoiceComposer?

    init(host: any SnapQuickCommentHost) {
        self.host = host
        composer.send = { [weak self] text, id in
            guard let self else { return }
            try await host.viewModel.postComment(text, to: PostID(id))
            posted(on: PostID(id))
        }
        composer.onViewComments = { [weak self] id in
            self?.host.presentComments(for: PostID(id), composing: false)
        }
        // The rail reacts (#2913, reverses #2783's insert): the page's own
        // reaction, the footer emotes' (`FeedViewModel.react`).
        composer.onReact = { [weak self] emote, id in
            self?.host.react(emote.insertionText, to: PostID(id))
        }
    }

    /// The composer up for `id`, behind the member gate, with the post's
    /// emotes on its rail and the viewer's face leading it (#2913) — grown
    /// out of `field`, the toolbar's, when that is what was tapped.
    func open(for id: PostID, from field: UIView? = nil) {
        MemberGates.perform(.comment, from: host) { [weak self] in
            self?.present(for: id, from: field)
        }
    }

    private func present(for id: PostID, from field: UIView? = nil, raisesKeys: Bool = true) {
        guard let window = host.view.window, !composer.isPresented else { return }
        attachVoice(for: id)
        showViewer()
        composer.setEmotes(Self.emotes(for: id))
        // Hosted in the window, which the reader's style does not reach.
        composer.surface.overrideUserInterfaceStyle = host.readerTheme.presentedStyle
        composer.present(
            for: id.rawValue, commentCount: host.commentCount(for: id), in: window, from: field, raisesKeys: raisesKeys
        )
    }

    /// The toolbar's field held over `id`'s page (#3090): a voice comment —
    /// slide to cancel, up to lock, let go to send. A guest gets the member
    /// gate; a source that takes no voice, nothing.
    func holdVoice(_ event: CommentsInputBar.VoiceHoldEvent, for id: PostID, on field: UIView) {
        if event == .began {
            guard host.viewModel.acceptsVoiceComments, !composer.isPresented else { return }
            guard !MemberGates.isGuest(host) else { return MemberGates.perform(.comment, from: host) {} }
            present(for: id, from: field, raisesKeys: false)
        }
        composer.relayVoiceHold(event)
    }

    /// The rail's emotes (#2783, #2913): the post's emotes, most counted
    /// first, no ❤️ (the page's ♥ is the like). The first is the folded
    /// bubble's face.
    static func emotes(for id: PostID) -> [Emote] {
        let offered = SnapShortcutRailView.payload(for: id).filter { $0.id != heartID }
        return ordered(offered) { FakeEmoteCounts.count(for: $0, on: id) }
    }

    /// The like's emote, the wheel's ❤️ (`SnapShortcutRailView.reactionIDs`):
    /// left out, the like is the page's ♥.
    static let heartID = "noto:2764_fe0f"

    /// `emotes` by count, the most counted first; ties (the zeros included)
    /// keep the wheel's order — a stable sort.
    static func ordered(_ emotes: [Emote], by count: (Emote) -> Int) -> [Emote] {
        emotes.enumerated()
            .map { (index: $0.offset, emote: $0.element, count: count($0.element)) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.index < $1.index }
            .map(\.emote)
    }

    /// The viewer's face on the composer's avatar (#2913): the one already
    /// resolved this session at once, then the provider's answer.
    private func showViewer() {
        guard let provider = host.viewModel.commentsProvider else { return }
        let pipeline = host.imagePipeline
        if let cached = provider.cachedViewerIdentity() {
            composer.bar.setViewerIdentity(cached, imagePipeline: pipeline)
        }
        Task { [weak self] in
            guard let identity = await provider.viewerIdentity() else { return }
            self?.composer.bar.setViewerIdentity(identity, imagePipeline: pipeline)
        }
    }

    /// "Comment posted · View", the sheet behind its View.
    private func posted(on id: PostID) {
        Feedback.success("Comment posted", from: host, action: ToastView.Action("View") { [weak self] in
            self?.host.presentComments(for: id, composing: false)
        })
    }

    /// The field records a voice comment where the source takes one.
    private func attachVoice(for id: PostID) {
        voice = nil
        guard host.viewModel.acceptsVoiceComments else {
            composer.bar.configuration.voice = .none
            return
        }
        composer.bar.configuration.voice = .comment
        let recorder = VoiceComposer(for: .comment, draftKey: "comment-voice-\(id.rawValue)")
        recorder.onSend = { [weak self] take in
            self?.sendVoice(CommentVoiceTake(fileURL: take.fileURL, duration: take.duration, waveform: take.waveform),
                            to: id)
        }
        recorder.onHint = { [weak self] hint in
            guard let self else { return }
            Feedback.info(hint, symbol: AppSymbol.mic.rawValue, from: host)
        }
        // A take held from the toolbar ends with its composer.
        recorder.onPhaseChange = { [weak self] phase in
            if phase == .idle { self?.composer.voiceTakeEnded() }
        }
        recorder.offersMicrophoneSettings(from: host, message: "Allow microphone access to record voice comments.")
        recorder.attach(to: composer.bar, host: composer.surface)
        voice = recorder
    }

    private func sendVoice(_ take: CommentVoiceTake, to id: PostID) {
        let text = composer.bar.draftText
        Task { [weak self] in
            guard let self else { return }
            do {
                try await host.viewModel.postVoiceComment(take, text: text, to: id)
                // Held from the bar, the composer went with its take; one up now
                // is another hold.
                if !composer.isUpForHold {
                    composer.bar.draftText = ""
                    composer.dismiss()
                }
                posted(on: id)
            } catch {
                Feedback.failure(QuickComposer.failureText, from: host)
            }
        }
    }
}
