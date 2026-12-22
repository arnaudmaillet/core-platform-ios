import CoreModels
import CoreNavigation
import DesignSystem
import MediaPlayback
import UIKit

/// One save under way: how far it is, and a way to stop it.
@MainActor
public final class PostSaveRun {
    public enum State: Equatable {
        /// 0 to 1.
        case running(Double)
        case saved
        /// Stopped by the viewer, refused or failed: nothing was added.
        case ended
    }

    public private(set) var state: State = .running(0)
    /// Hears every change after the start.
    public var onChange: (@MainActor (State) -> Void)?
    fileprivate var task: Task<Void, Never>?

    init() {}

    /// Stops it. Nothing has gone into the library yet: that is the last step.
    public func cancel() { task?.cancel() }

    /// Waits for its end. Tests.
    func finished() async { await task?.value }

    /// ⚠️ **NEVER BACKWARDS, NEVER AFTER THE END.** The saver says how far it is
    /// from its own threads, and each word crosses to here in a task of its own.
    fileprivate func advance(to fraction: Double) {
        guard case .running(let now) = state, fraction > now else { return }
        state = .running(min(fraction, 1))
        onChange?(state)
    }

    fileprivate func end(_ last: State) {
        guard case .running = state else { return }
        state = last
        onChange?(last)
    }
}

/// "Save to Photos" on a post (#3111), for every surface that offers it: the
/// permission, the post read again, the files, and what the viewer is told.
///
/// The app builds ONE and sets it on its window as a trait
/// (`PostMediaSavesTrait`, ADR 0016): it is read when a menu is opened or a
/// chip is touched. Where nobody set it, no surface offers a save.
@MainActor
public final class PostMediaSaves {
    /// Where the viewer sees how far a save is.
    public enum Progress {
        /// On the control itself, through `PostSaveRun.onChange`.
        case onControl
        /// In a toast, with a Cancel: a menu's row is gone once touched.
        case inToast
    }

    private struct Job: Hashable {
        let post: PostID
        let choice: PostSaveChoice
    }

    private let saver: any MediaSaving
    private let read: @MainActor (PostID) async throws -> FeedEntry
    private let viewer: @MainActor () -> ProfileID?
    private var runs: [Job: PostSaveRun] = [:]

    #if DEBUG
    /// The last toast's words. Tests.
    private(set) var debugLastMessage: String?
    #endif

    /// - Parameters:
    ///   - read: the post as the server gives it NOW: the author may have
    ///     changed their mind since the page was drawn, a signed URL expires,
    ///     and a tile holds a thumbnail where the save wants the picture.
    ///   - viewer: the profile reading, whose own posts carry no credit.
    public init(
        saver: any MediaSaving,
        read: @escaping @MainActor (PostID) async throws -> FeedEntry,
        viewer: @escaping @MainActor () -> ProfileID?
    ) {
        self.saver = saver
        self.read = read
        self.viewer = viewer
    }

    /// Saves `choice` of `post`. Asked again while it runs, answers the run
    /// already under way.
    ///
    /// ⚠️ Behind the member gate at the call (`MemberGates.perform(.save…)`),
    /// which holds the control the viewer touched.
    @discardableResult
    public func save(
        _ choice: PostSaveChoice, of post: PostID, from screen: UIViewController, progress: Progress
    ) -> PostSaveRun {
        let job = Job(post: post, choice: choice)
        if let current = runs[job] { return current }
        let run = PostSaveRun()
        runs[job] = run
        run.task = Task { [weak self, weak screen] in
            await self?.perform(job, run: run, screen: screen, progress: progress)
            self?.runs[job] = nil
        }
        return run
    }

    /// The save of `choice` under way, if any: a surface shown again picks its
    /// progress up.
    public func run(of choice: PostSaveChoice, for post: PostID) -> PostSaveRun? {
        runs[Job(post: post, choice: choice)]
    }

    private func perform(_ job: Job, run: PostSaveRun, screen: UIViewController?, progress: Progress) async {
        guard await saver.requestAccess() else {
            run.end(.ended)
            if let screen { Self.offerSettings(from: screen) }
            return
        }
        let toast = progress == .inToast ? screen.map { screen in
            PendingFeedback(
                "Saving to Photos…", from: screen, action: ToastView.Action("Cancel") { [weak run] in run?.cancel() }
            )
        } : nil
        do {
            let entry = try await read(job.post)
            let order = try PostSaveOrder.make(job.choice, of: entry, isOwn: entry.author.id == viewer())
            let receipt = try await saver.save(order) { [weak run] fraction in
                Task { @MainActor [weak run] in run?.advance(to: fraction) }
            }
            run.end(.saved)
            say(Self.words(for: receipt), .success, over: toast, from: screen)
        } catch where Task.isCancelled || error is CancellationError {
            run.end(.ended)
            toast?.end()
        } catch {
            run.end(.ended)
            say(Self.words(for: error), .failure, over: toast, from: screen)
        }
    }

    private func say(
        _ words: String, _ kind: Feedback.Kind, over toast: PendingFeedback?, from screen: UIViewController?
    ) {
        #if DEBUG
        debugLastMessage = words
        #endif
        let symbol = AppSymbol.download.name(role: .mark)
        switch (kind, toast) {
        case (.success, let toast?): toast.succeed(words, symbol: symbol)
        case (.success, nil): if let screen { Feedback.success(words, symbol: symbol, from: screen) }
        case (_, let toast?): toast.fail(words)
        case (_, nil): if let screen { Feedback.failure(words, from: screen) }
        }
    }

    /// "Saved to Photos", "5 saved to Photos", and that the sound stayed
    /// behind when it did.
    static func words(for receipt: MediaSaveReceipt) -> String {
        let saved = receipt.count == 1 ? "Saved to Photos" : "\(receipt.count) saved to Photos"
        return receipt.leftSoundOut ? saved + ", without the sound" : saved
    }

    static func words(for error: any Error) -> String {
        switch error {
        case PostSaveOrder.Refusal.notAllowed: "This post can't be saved"
        case MediaSaveError.streamOnly: "This video can't be saved"
        default: "Couldn't save to Photos"
        }
    }

    /// Photos access refused: how to turn it on.
    private static func offerSettings(from screen: UIViewController) {
        Feedback.host(for: screen).present(accessAlert(), animated: true)
    }

    static func accessAlert() -> UIAlertController {
        PhotoLibrarySaver.accessOffAlert(
            message: "To save posts, open Settings, tap Photos and allow adding photos."
        )
    }
}

extension PostMediaSaves: Equatable {
    /// The same one, by identity: the trait system compares values to tell a
    /// change.
    public nonisolated static func == (lhs: PostMediaSaves, rhs: PostMediaSaves) -> Bool { lhs === rhs }
}

/// The app's saves as a trait (#3111, ADR 0016), set once on its window. Nil
/// (the default): nobody set any, and no surface offers a save.
public struct PostMediaSavesTrait: UITraitDefinition {
    public static var defaultValue: PostMediaSaves? { nil }
    public static var name: String { "PostMediaSaves" }
}

extension UITraitCollection {
    public var postMediaSaves: PostMediaSaves? { self[PostMediaSavesTrait.self] }
}

extension UIMutableTraits {
    /// `window.traitOverrides.postMediaSaves = …`
    public var postMediaSaves: PostMediaSaves? {
        get { self[PostMediaSavesTrait.self] }
        set { self[PostMediaSavesTrait.self] = newValue }
    }
}
