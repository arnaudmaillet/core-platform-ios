import Foundation

/// What a list shows of a media draft without opening it (#3106).
public struct MediaDraftSummary: Codable, Equatable, Sendable, Identifiable {
    /// The draft's folder name.
    public internal(set) var id: String
    /// The caption, or the title without one; empty when nothing was written.
    public let text: String
    public let photoCount: Int
    public let videoCount: Int
    public let updatedAtMS: Int64
    /// What the draft's own files take on the device: its captures, its songs
    /// and its cover. A picture kept by reference takes nothing here.
    public internal(set) var byteCount: Int64
    /// The saved draft a safety copy was opened from, so saving it again
    /// replaces that one. Nil on a saved draft.
    public internal(set) var openedFrom: String?
    /// On its way to the server (#3107): not work to continue, not a draft to
    /// open. Left behind by a dead process, it is a publish cut short.
    public internal(set) var isPublishing: Bool?
    /// Why its publish failed, in words for its author; nil on a draft nobody
    /// tried to post, or that was changed since.
    public internal(set) var publishFailure: String?
    /// The same post would fail the same way again: only its author's changes
    /// can send it.
    public internal(set) var publishNeedsEdit: Bool?
    /// How many times this publish was begun, a launch each: one that takes
    /// the app down with it is not begun for ever.
    public internal(set) var publishRuns: Int?
    /// A post with no media at all, whose publish did not go; nil is one with
    /// photos or videos.
    public let words: Words?

    /// What a post with no media is made of. Its name is stored.
    public enum Words: String, Codable, Sendable { case text, voice }

    public var itemCount: Int { photoCount + videoCount }

    /// "3 items", or what a single one is: "1 photo", "1 video".
    public var itemsText: String {
        switch words {
        case .text: return "Text post"
        case .voice: return "Voice post"
        case nil: break
        }
        guard itemCount == 1 else { return itemCount == 0 ? "Nothing chosen" : "\(itemCount) items" }
        return photoCount == 1 ? "1 photo" : "1 video"
    }

    public init(
        id: String, text: String, photoCount: Int, videoCount: Int, updatedAtMS: Int64,
        byteCount: Int64 = 0, openedFrom: String? = nil, words: Words? = nil
    ) {
        self.id = id
        self.text = text
        self.photoCount = photoCount
        self.videoCount = videoCount
        self.updatedAtMS = updatedAtMS
        self.byteCount = byteCount
        self.openedFrom = openedFrom
        self.words = words
    }
}

/// One state of a post in the making, as it is written to a folder.
public struct MediaDraftPage: Sendable {
    /// A file the draft must own, and the name it is kept under.
    public struct File: Equatable, Sendable {
        public let source: URL
        public let name: String

        public init(source: URL, name: String) {
            self.source = source
            self.name = name
        }
    }

    /// The post itself, in its owner's format: this store never reads it.
    public var content: Data
    /// Every file `content` names. One already kept is not copied again.
    public var files: [File]
    public var text: String
    public var photoCount: Int
    public var videoCount: Int
    /// The list's picture, as a JPEG; nil leaves the one already kept.
    public var cover: Data?
    /// What the post is made of when it has no media.
    public var words: MediaDraftSummary.Words?

    public init(
        content: Data, files: [File] = [], text: String = "", photoCount: Int = 0, videoCount: Int = 0,
        cover: Data? = nil, words: MediaDraftSummary.Words? = nil
    ) {
        self.content = content
        self.files = files
        self.text = text
        self.photoCount = photoCount
        self.videoCount = videoCount
        self.cover = cover
        self.words = words
    }
}

/// The folder one media draft lives in (#3106):
///
/// ```
/// <id>/summary.json   what a list shows; written LAST
///      post.json      the post, in the Upload feature's versioned format
///      publish.json   the idempotency keys of a publish under way (#3107)
///      cover.jpg
///      media/         the captures and the songs, copied out of tmp
///      prepared/      the videos a publish has made ready, while it waits (#3158)
/// ```
///
/// ⚠️ A FOLDER WITH NO SUMMARY IS NOT A DRAFT. Its writer died before it was
/// whole, or it was published: nothing lists it, and the next launch's sweep
/// removes it.
///
/// Plain file work on a value, so a publish that runs from the stored copy
/// (#3107) needs no store, no screen and no main actor to read one.
public struct MediaDraftFolder: Equatable, Sendable {
    public let url: URL

    init(url: URL) { self.url = url }

    public var id: String { url.lastPathComponent }
    public var coverURL: URL { url.appending(path: "cover.jpg", directoryHint: .notDirectory) }
    private var mediaURL: URL { url.appending(path: "media", directoryHint: .isDirectory) }
    private var preparedURL: URL { url.appending(path: "prepared", directoryHint: .isDirectory) }
    private var contentURL: URL { url.appending(path: "post.json", directoryHint: .notDirectory) }
    private var publishURL: URL { url.appending(path: "publish.json", directoryHint: .notDirectory) }
    private var summaryURL: URL { url.appending(path: "summary.json", directoryHint: .notDirectory) }

    /// Where the file kept as `name` is, whether or not it is still there.
    public func file(named name: String) -> URL {
        mediaURL.appending(path: name, directoryHint: .notDirectory)
    }

    /// Where the video made ready as `name` is, whether or not it is there.
    public func prepared(named name: String) -> URL {
        preparedURL.appending(path: name, directoryHint: .notDirectory)
    }

    /// The name `file` is kept under, when it is one of this draft's own.
    public func name(of file: URL) -> String? {
        let parent = file.deletingLastPathComponent().standardizedFileURL.path
        return parent == mediaURL.standardizedFileURL.path ? file.lastPathComponent : nil
    }

    /// The post, as its owner wrote it.
    public func content() throws -> Data { try Data(contentsOf: contentURL) }

    /// The keys an interrupted publish of this draft used, if there was one.
    public func publishKeys() -> Data? { try? Data(contentsOf: publishURL) }

    func summary() -> MediaDraftSummary? {
        guard let data = try? Data(contentsOf: summaryURL),
              var summary = try? JSONDecoder().decode(MediaDraftSummary.self, from: data) else { return nil }
        summary.id = id
        return summary
    }

    // MARK: - Writing (the store's disk queue only)

    func write(_ page: MediaDraftPage, openedFrom: String?, now: Date) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: mediaURL, withIntermediateDirectories: true)
        for file in page.files {
            let kept = self.file(named: file.name)
            guard !manager.fileExists(atPath: kept.path) else { continue }
            // ⚠️ A SOURCE THAT HAS GONE STOPS NOTHING: the rest of the post is
            // still worth keeping, and opening it says which file is missing.
            // Within the app's own volume the copy is a clone: a three-minute
            // take costs neither the time nor the room a second time.
            try? manager.copyItem(at: file.source, to: kept)
        }
        if let cover = page.cover { try? cover.write(to: coverURL, options: .atomic) }
        try page.content.write(to: contentURL, options: .atomic)
        try write(MediaDraftSummary(
            id: id, text: page.text, photoCount: page.photoCount, videoCount: page.videoCount,
            updatedAtMS: Int64(now.timeIntervalSince1970 * 1000), byteCount: byteCount(), openedFrom: openedFrom,
            words: page.words
        ))
    }

    func write(_ summary: MediaDraftSummary) throws {
        try JSONEncoder().encode(summary).write(to: summaryURL, options: .atomic)
    }

    func writePublishKeys(_ data: Data) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? data.write(to: publishURL, options: .atomic)
    }

    func removeSummary() { try? FileManager.default.removeItem(at: summaryURL) }

    /// Lets go of every file but `names`: a take recorded again, a song
    /// replaced by another.
    func keepOnly(_ names: Set<String>) {
        let manager = FileManager.default
        for name in (try? manager.contentsOfDirectory(atPath: mediaURL.path)) ?? [] where !names.contains(name) {
            try? manager.removeItem(at: file(named: name))
        }
    }

    /// Moves a video made ready for the publish in, under `name`.
    func keepPrepared(_ file: URL, as name: String) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: preparedURL, withIntermediateDirectories: true)
        let kept = prepared(named: name)
        if manager.fileExists(atPath: kept.path) { try manager.removeItem(at: kept) }
        try manager.moveItem(at: file, to: kept)
        return kept
    }

    /// Lets go of every video made ready but `names`.
    func keepOnlyPrepared(_ names: Set<String>) {
        let manager = FileManager.default
        guard !names.isEmpty else { return (try? manager.removeItem(at: preparedURL)) ?? () }
        for name in (try? manager.contentsOfDirectory(atPath: preparedURL.path)) ?? [] where !names.contains(name) {
            try? manager.removeItem(at: prepared(named: name))
        }
    }

    func byteCount() -> Int64 {
        let manager = FileManager.default
        let owned = [mediaURL, preparedURL].flatMap {
            (try? manager.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? []
        }
        return (owned + [coverURL]).reduce(0) { total, file in
            let size = (try? manager.attributesOfItem(atPath: file.path))?[.size] as? Int64
            return total + (size ?? 0)
        }
    }
}

/// One profile's drafts on disk: what was saved, what is being worked on, and
/// what was just deleted and can still come back.
struct MediaDraftShelf: Equatable, Sendable {
    let url: URL

    private func part(_ name: String) -> URL { url.appending(path: name, directoryHint: .isDirectory) }

    func saved(_ id: String) -> MediaDraftFolder { folder("saved", id) }
    func working(_ id: String) -> MediaDraftFolder { folder("working", id) }
    func removed(_ id: String) -> MediaDraftFolder { folder("removed", id) }

    private func folder(_ part: String, _ id: String) -> MediaDraftFolder {
        MediaDraftFolder(url: self.part(part).appending(path: id, directoryHint: .isDirectory))
    }

    /// Where the saved draft `id` is now: on this shelf, or on the one it moved
    /// to when its account's profile became known (`MediaDraftStore.adopt`).
    func home(of id: String) -> MediaDraftFolder {
        let root = url.deletingLastPathComponent()
        let shelves = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return shelves.map { MediaDraftShelf(url: $0).saved(id) }
            .first { FileManager.default.fileExists(atPath: $0.url.path) } ?? saved(id)
    }

    func allSaved() -> [MediaDraftSummary] { summaries(in: "saved") }
    func allWorking() -> [MediaDraftSummary] { summaries(in: "working") }
    func workingIDs() -> [String] { ids(in: "working") }

    private func ids(in part: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: self.part(part).path)) ?? []
    }

    /// Newest first.
    private func summaries(in part: String) -> [MediaDraftSummary] {
        ids(in: part)
            .compactMap { folder(part, $0).summary() }
            .sorted { ($0.updatedAtMS, $0.id) > ($1.updatedAtMS, $1.id) }
    }

    func emptyRemoved() { try? FileManager.default.removeItem(at: part("removed")) }

    /// Moves a draft from one part to another, in place of what stood there.
    static func move(_ folder: MediaDraftFolder, to destination: MediaDraftFolder) throws {
        let manager = FileManager.default
        try manager.createDirectory(
            at: destination.url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        if manager.fileExists(atPath: destination.url.path) { try manager.removeItem(at: destination.url) }
        try manager.moveItem(at: folder.url, to: destination.url)
    }
}
