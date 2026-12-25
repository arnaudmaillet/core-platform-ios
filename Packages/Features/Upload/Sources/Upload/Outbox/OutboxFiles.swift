import CoreNetworking
import CoreStorage
import Foundation
import MediaPlayback

/// What a post in the outbox remembers of its files (#3158): in its keys, and
/// beside them in its stored copy, so it goes with the post wherever that goes.
@MainActor
final class OutboxFiles: PostFileMemory {
    private let keys: PublishKeyring
    private let work: MediaDraftWork
    private let surroundings: any OutboxSurroundings
    /// Puts the keys on the disk.
    private let write: @MainActor (Data) async -> Void
    private var writing: Task<Void, Never>?

    init(
        keys: PublishKeyring, work: MediaDraftWork, surroundings: any OutboxSurroundings,
        write: @escaping @MainActor (Data) async -> Void
    ) {
        self.keys = keys
        self.work = work
        self.surroundings = surroundings
        self.write = write
    }

    /// Writes the keys down, as they are now or later.
    ///
    /// ⚠️ ONE AFTER THE OTHER, AND READ WHEN THEIR TURN COMES. Two files arrive
    /// together, and each write leaves the main thread: the older of the two
    /// could land last, and the other file's arrival was lost.
    func save() async {
        let before = writing
        let mine = Task {
            await before?.value
            if let data = keys.data { await write(data) }
        }
        writing = mine
        await mine.value
    }

    func sentFile(for key: String) -> SentFile? { keys.sentFile(for: key) }

    func keep(_ file: SentFile, for key: String) async {
        keys.keep(file, for: key)
        await save()
    }

    func forgetSentFile(for key: String) async {
        keys.forgetSentFile(for: key)
        await save()
    }

    func keepSizes(_ sizes: [String: UInt64]) async {
        keys.keepSizes(sizes)
        await save()
    }

    // MARK: - The videos made ready

    private static func name(for key: String) -> String { key + ".mp4" }

    func film(for key: String) -> ExportedVideo? {
        keys.film(for: key).flatMap { ExportedVideo($0, keptAt: work.folder.prepared(named: Self.name(for: key))) }
    }

    /// ⚠️ NOT ON A PHONE NEARLY FULL: a three-minute video takes near 200 MB, for
    /// as long as its post waits. It then lasts what the try does, and another
    /// makes it again.
    func keep(_ film: ExportedVideo, for key: String) async -> ExportedVideo {
        guard await surroundings.hasRoom(),
              let file = await work.keepPrepared(film.fileURL, as: Self.name(for: key)),
              let kept = ExportedVideo(film.facts, keptAt: file)
        else { return film }
        keys.keep(film.facts, for: key)
        await save()
        PublishTrace.note("video kept while its post waits")
        return kept
    }

    /// Lets go of the videos the post no longer has, or has changed.
    func tidy() async { await work.keepOnlyPrepared(Set(keys.filmKeys.map(Self.name))) }

    /// The post failed, and waits for its author: not at the price of the last
    /// room on the phone.
    static func giveBackRoom(of work: MediaDraftWork, on surroundings: any OutboxSurroundings) async {
        if await !surroundings.hasRoom() { await work.keepOnlyPrepared([]) }
    }
}
