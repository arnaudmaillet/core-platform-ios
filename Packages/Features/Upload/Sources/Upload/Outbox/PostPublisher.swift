// `AVURLAsset` — the trim is resolved against the FILE's length, not the item's
// declared one. See the note in `prepare(_:)`.
import AVFoundation
import CoreModels
import CoreNetworking
import MediaPlayback
import StickerKit
import UIKit

/// Turns one post in the making into a published one (#3107): every picture
/// baked and every clip planned, in carousel order, then the composer's upload
/// and creation. No screen: `PostOutbox` runs it over a stored copy.
///
/// The title and the six settings are NOT sent: no contract field (§21, §22).
@MainActor
struct PostPublisher {
    let composer: any PostComposing
    /// Where a copy of what is published goes, when the author asks for one.
    let photoLibrary: any PhotoLibrarySaving

    struct Published {
        let entry: FeedEntry
        /// The post is up, but the copy its author asked for is not in Photos.
        let copyFailed: Bool
    }

    /// The share of the publish spent reading the media from the stored copy.
    ///
    /// Small, for the little it takes: the bytes make the rest, and the card
    /// follows them (`PostMediaSender`).
    nonisolated static let preparationShare = 0.05

    /// Of the composer's progress, the share past which only the post's
    /// creation is left: too late to take it back.
    nonisolated static let landingShare = 0.95

    /// The share of the publish done when `media` of its files are, as they
    /// have arrived: what the card shows of a post taken up again (#3158).
    nonisolated static func share(ofMedia media: Double) -> Double {
        guard media > 0 else { return 0 }
        return preparationShare + (1 - preparationShare) * min(media, 0.99) * landingShare
    }

    /// The size a full-bleed thumbnail is asked for. Generous, because the
    /// published image comes from this same seam.
    private static let publishPixels = CGSize(width: 1080, height: 1080)

    /// - Parameters:
    ///   - keepKeys: run once the keys and the place are settled, before
    ///     anything goes out under them: a retry after a relaunch must be the
    ///     same post, so they are written down first (#795, #3106).
    ///   - files: what earlier tries did, for this one not to do again (#3158).
    ///   - progress: the share done, 0 to 1.
    func publish(
        _ draft: PostDraft, from library: any MediaLibraryReading, as author: AuthorSummary?,
        files: OutboxFiles? = nil, keepKeys: @escaping @MainActor @Sendable () async -> Void = {},
        progress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> Published {
        let order = draft.publishOrder
        // A draft from before the limit (#3134) is refused in words before its
        // pictures are read, not after.
        try PostRules.check(
            items: order.count, caption: draft.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        draft.keys.hold(draft.uploads)
        await files?.tidy()
        let media = try await prepare(order, of: draft, from: library) {
            progress(Self.preparationShare * $0)
        }
        // As "On the map" said it when it was posted (#3102), never read again.
        let place = draft.placeChoice ?? .offMap
        // ⚠️ THE POST'S SOUND, BY ITS OWN NAME (#3113): kept with the stored
        // edits, so a post taken up after a relaunch is still set to it.
        let sound = PostSoundtrack.sound(in: draft.edits, of: order)?.link
        let content = Self.postContent(
            caption: draft.caption, media: media, place: place, sound: sound, voice: draft.voice, author: draft.authorID
        )
        let key = draft.keys.postKey(for: content)
        await keepKeys()
        try Task.checkCancellation()
        if let voice = draft.voice {
            let entry = try await composer.publishVoicePost(
                caption: draft.caption, voice: voice, place: place, as: author, idempotencyKey: key,
                uploadKey: draft.keys.uploadKey(for: voice.uploadID, edits: .untouched), memory: files
            )
            draft.keys.settle()
            return Published(entry: entry, copyFailed: false)
        }
        let share = Self.preparationShare
        let entry = try await composer.publish(
            media: media, caption: draft.caption, sound: sound, as: author, place: place, idempotencyKey: key,
            memory: files,
            progress: { fraction in Task { @MainActor in progress(share + (1 - share) * fraction) } }
        )
        draft.keys.settle()
        // ⚠️ **AFTER THE POST IS UP, NEVER INSTEAD OF IT.** A copy that cannot be
        // kept costs the author the copy, not the post.
        guard draft.settings.savesToPhotos else { return Published(entry: entry, copyFailed: false) }
        return Published(entry: entry, copyFailed: !(await keepACopy(of: media, published: entry)))
    }

    // MARK: - The media

    /// ⚠️ **IN THE ORDER THEY WILL APPEAR.** The array's order is the carousel's
    /// order — `post.v1` has no per-attachment index — so the media are fetched
    /// one at a time rather than through a task group that would return them in
    /// whatever order the library answered. The cover leads
    /// (`PostDraft.publishOrder`).
    ///
    /// Photos and videos take different routes out of the library and meet again
    /// as `ComposeMedia`: a photo is read at publish size and baked with its
    /// edits here, a video is read as a file and handed over as the plan the
    /// exporter draws. Both consult the edits: a photograph takes the crop, the
    /// look and the overlays, a clip takes those and its pieces and its song as
    /// well. What differs is WHERE the pixels are made —
    /// `MediaEdits.applied(to:artwork:)` here for a picture, `VideoCompositor`
    /// inside the export for a clip.
    private func prepare(
        _ order: [MediaLibraryItem], of draft: PostDraft, from library: any MediaLibraryReading,
        progress: (Double) -> Void
    ) async throws -> [ComposeMedia] {
        var media: [ComposeMedia] = []
        for (index, item) in order.enumerated() {
            try Task.checkCancellation()
            let edits = draft.edits[item.id] ?? .untouched
            let key = draft.keys.uploadKey(for: item.id, edits: edits)
            if item.isVideo {
                var video = try await clip(
                    item, edits: edits, uploadKey: key, holdsSound: order.count == 1, from: library
                )
                video.isKeptByItsAuthor = draft.settings.savesToPhotos
                media.append(.video(video))
            } else {
                media.append(try await photograph(item, edits: edits, uploadKey: key, from: library))
            }
            progress(Double(index + 1) / Double(order.count))
        }
        return media
    }

    /// ⚠️ **WHAT CANNOT BE READ STOPS THE POST, A PHOTO AS WELL AS A VIDEO.** The
    /// usual reason is an iCloud download that did not finish. A photo used to be
    /// skipped, when the grid had drawn it a moment before; a post now goes out
    /// from a stored copy, maybe a launch later and with nobody looking (#3107),
    /// and a shorter carousel than the one assembled is not what was posted.
    ///
    /// `holdsSound`: a lone video carries the post's sound in its file; among
    /// several pieces the post names it instead (`PostSoundtrack`, #3113).
    private func clip(
        _ item: MediaLibraryItem, edits: MediaEdits, uploadKey: String, holdsSound: Bool,
        from library: any MediaLibraryReading
    ) async throws -> PickedVideo {
        guard let file = await library.videoFile(for: item.id) else {
            throw ComposeError.media("Couldn't read one of the videos. It may still be downloading from iCloud.")
        }
        // ⚠️ **AGAINST THE FILE'S OWN LENGTH, NOT THE ITEM'S DECLARED ONE.** The
        // declaration is whatever vended the item said, and it can disagree with
        // the bytes: resolved against it, a stored trim could hand the exporter a
        // range past the end and publish nothing. The editor's track asks the
        // same question of the same asset, so the two cannot drift apart.
        let declared: Double
        if case .video(let seconds) = item.kind { declared = seconds } else { declared = 0 }
        let real = (try? await AVURLAsset(url: file).load(.duration).seconds) ?? declared
        let length = real.isFinite && real > 0 ? real : declared
        // ⚠️ **THE WHOLE EDIT, NOT ONLY THE PIECES** — the one mapping the
        // editor's preview uses, overlays included here because the editor draws
        // them as views: what is published is what was watched.
        let art = await Self.stickerArt(for: edits, motion: .loop)
        let plan = edits.exportPlan(sourceURL: file, fileSeconds: length, artwork: art, includingOverlays: true)
        return PickedVideo(
            sourceURL: file, keptPieces: plan.segments, finish: plan.finish,
            soundtrack: holdsSound ? plan.soundtrack : nil, artwork: plan.artwork, uploadKey: uploadKey
        )
    }

    /// ⚠️ **BAKED ON THE FULL-RESOLUTION PICTURE**, and before `MediaEncoder`,
    /// which downscales and compresses. The order — cut, then dress — lives in
    /// `MediaEdits.applied(to:artwork:)`, which four render paths share, and so
    /// does the rule that a failed render publishes the original rather than
    /// nothing. Stickers are baked first, as stills: a photograph has no time.
    private func photograph(
        _ item: MediaLibraryItem, edits: MediaEdits, uploadKey: String, from library: any MediaLibraryReading
    ) async throws -> ComposeMedia {
        guard let image = await library.thumbnail(for: item.id, size: Self.publishPixels) else {
            throw ComposeError.media("Couldn't read one of the photos. It may still be downloading from iCloud.")
        }
        let stills = await Self.stickerArt(for: edits, motion: .still)
        // Off the main thread: the author is somewhere else in the app by now.
        let baked = await Task.detached(priority: .userInitiated) { edits.applied(to: image, artwork: stills) }.value
        return .image(PickedImage(baked, uploadKey: uploadKey))
    }

    /// The baked frames of the stickers an edit lays over its picture — nil
    /// when it lays none, so nothing is baked for a post without stickers.
    private static func stickerArt(
        for edits: MediaEdits, motion: StickerFrameBaker.Motion
    ) async -> (any OverlayArtwork)? {
        let ids = edits.overlays.compactMap { overlay -> String? in
            if case .sticker(let id) = overlay.content { return id }
            return nil
        }
        guard !ids.isEmpty else { return nil }
        return await StickerFrameBaker.shared.artwork(
            for: ids, side: StickerFrameBaker.exportSide, motion: motion
        )
    }

    /// What a publish sends, as far as its CreatePost key is concerned (see
    /// `PublishKeyring`): the caption, the place and the sound, and each media
    /// sent, by its upload key.
    ///
    /// ⚠️ **WHAT IS SENT, NOT WHAT WAS CHOSEN**: two attempts that send different
    /// carousels under one key would have the second answered with the first's
    /// post. The title and settings are not sent.
    static func postContent(
        caption: String, media: [ComposeMedia], place: PostPlaceChoice, sound: PostSoundLink? = nil,
        voice: TextPostVoice? = nil, author: String? = nil
    ) -> String {
        let pieces = media.map { piece in
            switch piece {
            case .image(let picked): picked.uploadKey
            case .video(let picked): picked.uploadKey
            }
        }
        let words = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        // By its name: the path moves with the stored copy. A text post's page
        // may change its author between two tries: another author, another post.
        let own = [voice?.fileURL.lastPathComponent, author].compactMap(\.self)
        return ([words, place.intentContent, sound?.reference.id ?? ""] + own + pieces).joined(separator: "\u{1F}")
    }

    // MARK: - A copy in Photos

    /// Adds what was just published to the library. False when nothing, or
    /// not everything, could be kept.
    private func keepACopy(of media: [ComposeMedia], published entry: FeedEntry) async -> Bool {
        let copies = await Task.detached(priority: .utility) {
            Self.libraryCopies(of: media, published: entry.post.attachments)
        }.value
        guard copies.count == media.count else { return false }
        do {
            try await photoLibrary.save(copies)
            return true
        } catch {
            return false
        }
    }

    /// What goes into the library for each piece of the post, in its order.
    ///
    /// ⚠️ **A CLIP'S COPY IS THE EXPORTED FILE, FOUND ON THE ENTRY.** The
    /// export happens inside the composer, and the entry it hands back plays a
    /// clip from that local file (`PostMediaSender`) — the one file
    /// with every edit burned in. An attachment that is not a local file has
    /// no copy to give, and is left out rather than replaced by the unedited
    /// original, so the count tells `keepACopy` that something was missed.
    nonisolated static func libraryCopies(
        of media: [ComposeMedia], published attachments: [MediaAttachment]
    ) -> [PhotoLibraryCopy] {
        media.enumerated().compactMap { index, piece in
            switch piece {
            case .image(let picked):
                return picked.image.jpegData(compressionQuality: 0.95).map(PhotoLibraryCopy.photo)
            case .video(let picked):
                guard attachments.indices.contains(index), let file = attachments[index].url, file.isFileURL
                else { return nil }
                return .clip(file, of: picked)
            }
        }
    }
}

/// What the author is told about a post that did not go out.
enum PublishFailureText {
    static func words(for error: any Error) -> String {
        if let compose = error as? ComposeError { return message(for: compose) }
        if error is PostFilesGone { return "A photo or video couldn't be uploaded." }
        if let opening = error as? DraftOpenError { return opening.localizedDescription }
        return "Something went wrong."
    }

    /// Whether the same post, sent again, can go. Signed out is not one of
    /// these: the post waits for its author, and goes once they are back.
    static func isRetryable(_ error: any Error) -> Bool {
        switch error as? ComposeError {
        case .emptyPost?, .videoRefused?, .soundRefused?, .overLimit?: false
        default: true
        }
    }

    static func message(for error: ComposeError) -> String {
        // A publish whose answer never came may have landed (#795): look
        // first, never "try again". Decided before the offline line below,
        // which a connection lost mid-request also reads as (#794).
        if case .unconfirmed = error { return ComposeError.unconfirmedMessage }
        // "You’re offline" when the request never left: the one cause the
        // author can fix (#794).
        // ⚠️ Offline only, not `FailureCopy.message`: its timeout line says
        // "Try again".
        if error.networkFailure == .offline { return FailureCopy.offline }
        return switch error {
        case .emptyPost: "Add a photo or write something first."
        case .notAuthenticated, .noViewerProfile: "Sign in again to post."
        case .media(let why, _), .videoRefused(let why), .overLimit(let why): why
        case .mentionRefused, .soundRefused: error.errorDescription ?? "Couldn't publish your post."
        case .transport(let why, _): why
        case .unconfirmed: ComposeError.unconfirmedMessage
        }
    }
}
