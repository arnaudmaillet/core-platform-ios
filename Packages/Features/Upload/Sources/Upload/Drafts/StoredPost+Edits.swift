import CoreGraphics
import Foundation
import MediaPlayback

extension StoredPost {
    /// `MediaEdits`, as stored: only what the author touched is written.
    ///
    /// Stickers are named, never drawn: their pictures are baked again from
    /// the catalogue, when the post is.
    struct Edits: Codable, Equatable, Sendable {
        /// Shown whole rather than filling its frame.
        var showsWhole: Bool?
        var filter: String?
        /// The dials away from rest, by `LookAdjustments.Key`.
        var adjustments: [String: Double]?
        var effect: Effect?
        var crop: Crop?
        var pieces: [Piece]?
        var overlays: [Overlay]?
        var song: Song?
    }

    struct Effect: Codable, Equatable, Sendable {
        var kind: String
        var intensity: Double
    }

    struct Crop: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var angle: Double?
        var isMirrored: Bool?
    }

    struct Piece: Codable, Equatable, Sendable {
        var start: Double
        var end: Double
        var speed: Double?
        var transition: String?
        var transitionSeconds: Double?
        var filter: String?
    }

    /// One of `text`, `emoji` and `sticker`.
    struct Overlay: Codable, Equatable, Sendable {
        var id: String
        var text: Text?
        var emoji: String?
        var sticker: String?
        var x: Double
        var y: Double
        var scale: Double?
        var rotation: Double?
    }

    struct Text: Codable, Equatable, Sendable {
        var words: String
        var font: String?
        /// Red, green, blue and alpha, 0 to 1.
        var colour: [Double]?
        var background: String?
        var alignment: String?
    }

    /// What a stored post held and this one could not take back.
    enum Loss: Hashable, Sendable {
        /// A look, a transition, a typeface… this version does not have.
        case unknownEdit
        /// The song's file is gone.
        case song
        /// The recording's file is gone.
        case voice
    }
}

// MARK: - From the editor

extension StoredPost.Song {
    init(_ song: VideoSoundtrack, name: (URL) -> String) {
        self.init(
            file: name(song.fileURL), title: song.title, startSeconds: song.startSeconds,
            musicVolume: song.musicVolume, originalVolume: song.originalVolume, link: song.link
        )
    }

    /// Nil when its file is not there any more.
    func soundtrack(in file: (String) -> URL) -> VideoSoundtrack? {
        let url = file(self.file)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return VideoSoundtrack(
            fileURL: url, title: title ?? "Your sound", startSeconds: startSeconds ?? 0,
            musicVolume: musicVolume ?? 1, originalVolume: originalVolume ?? 1, link: link
        )
    }
}

extension StoredPost.Edits {
    /// `name` gives the name each file is kept under.
    init(_ edits: MediaEdits, name: (URL) -> String) {
        if edits.fit == .fit { showsWhole = true }
        if edits.filter != .original { filter = edits.filter.rawValue }
        var dials: [String: Double] = [:]
        for key in LookAdjustments.Key.allCases where edits.adjustments[key] != 0 {
            dials[key.rawValue] = edits.adjustments[key]
        }
        if !dials.isEmpty { adjustments = dials }
        effect = edits.effect.map { StoredPost.Effect(kind: $0.kind.rawValue, intensity: $0.intensity) }
        if !edits.crop.isUntouched { crop = StoredPost.Crop(edits.crop) }
        if !edits.timeline.isWhole { pieces = edits.timeline.segments.map(StoredPost.Piece.init) }
        if !edits.overlays.isEmpty { overlays = edits.overlays.map(StoredPost.Overlay.init) }
        song = edits.soundtrack.map { StoredPost.Song($0, name: name) }
    }

    /// The edits again, and what could not be taken back. A part this version
    /// does not know is left out; the rest of the edit stands.
    func edits(in file: (String) -> URL) -> (edits: MediaEdits, losses: Set<StoredPost.Loss>) {
        var losses: Set<StoredPost.Loss> = []
        var edits = MediaEdits()
        if showsWhole == true { edits.fit = .fit }
        edits.filter = known(filter, or: .original, &losses)
        for (name, value) in adjustments ?? [:] {
            guard let key = LookAdjustments.Key(rawValue: name) else {
                losses.insert(.unknownEdit)
                continue
            }
            edits.adjustments[key] = value
        }
        if let effect {
            if let kind = LookEffectKind(rawValue: effect.kind) {
                edits.effect = LookEffect(kind: kind, intensity: effect.intensity)
            } else {
                losses.insert(.unknownEdit)
            }
        }
        if let crop { edits.crop = crop.crop }
        if let pieces { edits.timeline = MediaTimeline(segments: pieces.map { $0.segment(&losses) }) }
        edits.overlays = (overlays ?? []).compactMap { $0.overlay(&losses) }
        if let song {
            edits.soundtrack = song.soundtrack(in: file)
            if edits.soundtrack == nil { losses.insert(.song) }
        }
        return (edits, losses)
    }
}

/// `raw` as one of `Value`'s cases: `fallback` when there is none, and when
/// this version has no such case, which is a loss.
private func known<Value: RawRepresentable>(
    _ raw: String?, or fallback: Value, _ losses: inout Set<StoredPost.Loss>
) -> Value where Value.RawValue == String {
    guard let raw else { return fallback }
    guard let value = Value(rawValue: raw) else {
        losses.insert(.unknownEdit)
        return fallback
    }
    return value
}

private extension StoredPost.Crop {
    init(_ crop: MediaCrop) {
        self.init(
            x: crop.rect.minX, y: crop.rect.minY, width: crop.rect.width, height: crop.rect.height,
            angle: crop.angle == 0 ? nil : crop.angle, isMirrored: crop.isMirrored ? true : nil
        )
    }

    var crop: MediaCrop {
        MediaCrop(
            rect: CGRect(x: x, y: y, width: width, height: height),
            angle: angle ?? 0, isMirrored: isMirrored ?? false
        )
    }
}

private extension StoredPost.Piece {
    init(_ segment: MediaSegment) {
        self.init(
            start: segment.start, end: segment.end, speed: segment.speed == 1 ? nil : segment.speed,
            transition: segment.transitionOut?.rawValue, transitionSeconds: segment.transitionSeconds,
            filter: segment.filter?.rawValue
        )
    }

    func segment(_ losses: inout Set<StoredPost.Loss>) -> MediaSegment {
        let kind = transition.flatMap(VideoTransitionKind.init(rawValue:))
        if transition != nil, kind == nil { losses.insert(.unknownEdit) }
        return MediaSegment(
            start: start, end: end, speed: speed ?? 1, transitionOut: kind,
            transitionSeconds: transitionSeconds, filter: known(filter, or: .original, &losses)
        )
    }
}

private extension StoredPost.Overlay {
    init(_ overlay: FrameOverlay) {
        let place = overlay.placement
        self.init(
            id: overlay.id, x: place.centre.x, y: place.centre.y,
            scale: place.scale == 1 ? nil : place.scale, rotation: place.rotation == 0 ? nil : place.rotation
        )
        switch overlay.content {
        case .text(let words): text = StoredPost.Text(words)
        case .emoji(let emoji): self.emoji = emoji
        case .sticker(let id): sticker = id
        }
    }

    func overlay(_ losses: inout Set<StoredPost.Loss>) -> FrameOverlay? {
        let content: FrameOverlay.Content
        if let text {
            content = .text(text.overlay(&losses))
        } else if let emoji {
            content = .emoji(emoji)
        } else if let sticker {
            content = .sticker(id: sticker)
        } else {
            losses.insert(.unknownEdit)
            return nil
        }
        return FrameOverlay(id: id, content: content, placement: OverlayPlacement(
            centre: CGPoint(x: x, y: y), scale: scale ?? 1, rotation: rotation ?? 0
        ))
    }
}

private extension StoredPost.Text {
    init(_ text: TextOverlay) {
        self.init(
            words: text.text, font: text.font.rawValue,
            colour: [text.colour.r, text.colour.g, text.colour.b, text.colour.a],
            background: text.background.rawValue, alignment: text.alignment.rawValue
        )
    }

    func overlay(_ losses: inout Set<StoredPost.Loss>) -> TextOverlay {
        var ink = OverlayColour.white
        if let colour, colour.count == 4 {
            ink = OverlayColour(r: colour[0], g: colour[1], b: colour[2], a: colour[3])
        }
        return TextOverlay(
            text: words, font: known(font, or: .classic, &losses), colour: ink,
            background: known(background, or: TextBackground.none, &losses),
            alignment: known(alignment, or: .centre, &losses)
        )
    }
}

// MARK: - The post's settings

extension StoredPost.Settings {
    init(_ settings: NewPostViewController.Settings) {
        self.init(
            comments: settings.comments.rawValue, showsLikes: settings.showsLikes,
            showsReposts: settings.showsReposts, showsBookmarks: settings.showsBookmarks,
            allowsDownloads: settings.allowsDownloads, disclosesAI: settings.disclosesAI,
            savesToPhotos: settings.savesToPhotos
        )
    }

    var settings: NewPostViewController.Settings {
        var settings = NewPostViewController.Settings()
        settings.comments = comments.flatMap(NewPostViewController.Settings.Comments.init) ?? settings.comments
        settings.showsLikes = showsLikes ?? settings.showsLikes
        settings.showsReposts = showsReposts ?? settings.showsReposts
        settings.showsBookmarks = showsBookmarks ?? settings.showsBookmarks
        settings.allowsDownloads = allowsDownloads ?? settings.allowsDownloads
        settings.disclosesAI = disclosesAI ?? settings.disclosesAI
        settings.savesToPhotos = savesToPhotos ?? settings.savesToPhotos
        return settings
    }
}
