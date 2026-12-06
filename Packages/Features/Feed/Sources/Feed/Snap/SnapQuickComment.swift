import CoreModels
import CoreNavigation
import DesignSystem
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
}

/// The footer's "Add a comment…" (#2760): a quick comment, no sheet — the
/// shared composer (`QuickComposer`, ThreadKit) docked on the keys over the
/// post, the clip playing on under its dim. Reading is the sheet's, opened
/// at rest from the stream or the danmaku (#2759), or from "View comments".
///
/// - **Guests** get the member gate before any keyboard.
/// - **Send:** the comment joins the post's comments at once (the surface on
///   show plays it next, #2759), and "Comment posted · View" says so — its
///   View opens the sheet. A failure keeps the words in the composer.
/// - **Voice:** where the source takes a voice comment, the field's hold
///   records one (#2309), sent the same way.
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
    }

    /// The composer up for `id`, behind the member gate, grown out of
    /// `field` (the footer's "Add a comment…").
    func open(for id: PostID, from field: UIView? = nil) {
        MemberGates.perform(.comment, from: host) { [weak self] in
            guard let self, let window = host.view.window else { return }
            attachVoice(for: id)
            composer.present(for: id.rawValue, commentCount: host.commentCount(for: id), in: window, from: field)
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
                composer.bar.draftText = ""
                composer.dismiss()
                posted(on: id)
            } catch {
                Feedback.failure(QuickComposer.failureText, from: host)
            }
        }
    }
}
