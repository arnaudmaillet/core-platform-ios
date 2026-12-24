import CoreModels
import CoreNetworking
import EmoteKit
import Foundation

/// The edit sheet's state (#3109): the words as they are and as they were,
/// whether they can be saved, and the save.
@MainActor
final class EditPostViewModel {
    enum Phase: Equatable {
        /// Nothing held of the post yet: the server is asked.
        case loading
        /// The server did not answer, and there is nothing to edit.
        case failed(message: String)
        case editing
        case saving
    }

    /// The room left from which the sheet says it.
    static let remainingShownFrom = 100

    var onChange: (() -> Void)?

    private(set) var phase: Phase = .loading { didSet { if phase != oldValue { onChange?() } } }
    private(set) var face: EditedPostFace?
    /// The words in the field, as a caption is sent: whom they mention, by
    /// link (#3134).
    private(set) var caption = ""

    /// Whose post it is; nil until the server said.
    var authorID: ProfileID? { post?.authorID }

    private let id: PostID
    private let editor: any PostCaptionEditing
    /// The post as the server gave it; nil until it answers.
    private var post: EditablePost?
    private var load: Task<Void, Never>?

    init(id: PostID, editor: any PostCaptionEditing) {
        self.id = id
        self.editor = editor
    }

    // MARK: - Loading

    /// The held copy at once, when there is one, then the server's: an edit
    /// sends back the media the server holds, so the server is always asked.
    func start() {
        if let held = editor.heldFace(of: id) {
            face = held
            caption = held.caption
            phase = .editing
        }
        reload()
    }

    func reload() {
        guard load == nil, post == nil else { return }
        if face == nil { phase = .loading }
        load = Task { [weak self, editor, id] in
            let answer: Result<EditablePost, any Error>
            do { answer = .success(try await editor.post(id)) } catch { answer = .failure(error) }
            self?.landed(answer)
        }
    }

    private func landed(_ answer: Result<EditablePost, any Error>) {
        load = nil
        switch answer {
        case .success(let loaded):
            // The author may have typed over the held copy while the server
            // answered: their words stay, measured against the server's.
            let untouched = !hasChanges
            post = loaded
            face = loaded.face
            // The held copy reads `@handle` and names nobody: words typed over
            // it take the server's people.
            caption = untouched
                ? loaded.face.caption : MentionDraft(caption: loaded.face.caption).caption(for: caption)
            if phase == .editing { onChange?() } else if phase != .saving { phase = .editing }
        case .failure(let error):
            // Over a held copy, the save asks again and says why it can't.
            guard face == nil else { return }
            phase = .failed(message: FailureCopy.message(for: error, fallback: "Couldn't load this post."))
        }
    }

    // MARK: - Editing

    func type(_ text: String) {
        guard text != caption else { return }
        caption = text
        onChange?()
    }

    var hasChanges: Bool {
        guard let face else { return false }
        // As it reads, and by whom it names: the same words can come back
        // linked otherwise.
        return Self.trimmed(MentionText.shown(caption)) != Self.trimmed(MentionText.shown(face.caption))
            || Set(MentionText.people(in: caption)) != Set(MentionText.people(in: face.caption))
    }

    var canSave: Bool {
        guard phase == .editing, hasChanges, let face, remaining >= 0 else { return false }
        return face.allowsEmptyCaption || !Self.trimmed(caption).isEmpty
    }

    var isEmpty: Bool { Self.trimmed(caption).isEmpty }

    /// The room left in the caption, counted as the server counts it; negative
    /// past its ceiling.
    var remaining: Int { PostLimits.captionScalars - Self.trimmed(caption).unicodeScalars.count }

    // MARK: - Saving

    /// Nil once saved; else why not. A failure keeps the words, and Save.
    func save() async -> (any Error)? {
        guard canSave else { return nil }
        phase = .saving
        let words = Self.trimmed(caption)
        do {
            let target = if let post { post } else { try await editor.post(id) }
            post = target
            try await editor.save(words, of: target)
            return nil
        } catch {
            phase = .editing
            return error
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
