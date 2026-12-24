import CoreGraphics

// A face's ONE round badge (#3046, `MapFaceBadgeArt`): its author's avatar
// for people the viewer knows (#2925), its kind's glyph (#2756), or the glyph
// over the darkened avatar — one atlas cell per picture, shared by every face
// that shows it. The heard face's speaker seats in the same cut.

extension MapFacesScene {
    /// `id`'s author mark, its avatar `picture` (nil: one already given for
    /// its key); nil mark: none.
    func setAuthorMark(_ mark: MapFaceAuthorMark?, picture: CGImage?, for id: String) {
        if let mark, let picture, authors.pictures[mark.key] == nil {
            authors.pictures[mark.key] = SendableImage(image: picture)
            badgeCellLanded(mark.key)
        }
        guard authors.marks[id] != mark else { return }
        authors.marks[id] = mark
        refreshBadge(id)
    }

    /// What `id`'s badge shows: its kind, its author, both, or nothing.
    func badgeArt(of id: String) -> MapFaceBadgeArt? {
        MapFaceBadgeArt.of(kind: badges[id], author: authors.marks[id])
    }

    /// `id`'s badge changed: the placement counts it (or no longer does) in
    /// its footprint, and its picture is asked for.
    func refreshBadge(_ id: String) {
        let art = badgeArt(of: id)
        if model.setBadged(art != nil, for: id) {
            hold.touch([id])
            dataChanged()
            namesAreStale()
        }
        if art == nil { model.setBadge(MapFaceInstance.noCell, for: id) }
        requestBadge(id)
        setNeedsFrame()
    }

    /// A badge came or went under a face: the names keep clear of it — at
    /// once, even when the app's move holds the layout (#2863), where no pass
    /// follows. Once for all that change in the same turn.
    private func namesAreStale() {
        guard hold.isHeld, !authors.namesAreStale else { return }
        authors.namesAreStale = true
        Task { [weak self] in
            self?.authors.namesAreStale = false
            self?.levels.onNamesStale?()
        }
    }

    /// Asks the atlas for `id`'s badge picture, if it is placed as a face;
    /// shows it once it is on the GPU — the one it showed stays till then.
    func requestBadge(_ id: String) {
        guard let art = badgeArt(of: id), let record = model.records[id], record.tier?.isFace == true,
              !record.isLeaving else { return }
        let atlas = renderer.atlas
        if atlas.existingCell(for: art.key) == nil {
            guard let picture = badgePicture(art) else { return }
            _ = atlas.cell(for: art.key, frame: frameCount) { picture.image }
        }
        guard let cell = atlas.existingCell(for: art.key), atlas.ready.contains(cell) else { return }
        if record.badge != UInt32(cell) {
            model.setBadge(UInt32(cell), for: id)
            setNeedsFrame()
        }
    }

    /// `art`'s picture, square. Main thread: a kind's glyph is UIKit's.
    private func badgePicture(_ art: MapFaceBadgeArt) -> SendableImage? {
        switch art {
        case .kind(let kind):
            return kind.picture().map(SendableImage.init)
        case .author(let author):
            return authors.pictures[author.key]
        case .kindOverAuthor(let kind, let author):
            guard let avatar = authors.pictures[author.key]?.image else { return nil }
            return MapFaceBadgeArt.darkened(avatar, glyph: kind.glyph()).map(SendableImage.init)
        }
    }

    /// The faces that may wear a badge: a kind's, or an author's.
    private var badgedIDs: Set<String> { Set(badges.keys).union(authors.marks.keys) }

    /// A badge's picture (or an avatar one is made of) reached the GPU, or
    /// an avatar arrived: every face showing it asks again.
    func badgeCellLanded(_ key: String) {
        for id in badgedIDs {
            guard let art = badgeArt(of: id), art.key == key || art.author?.key == key else { continue }
            requestBadge(id)
        }
    }

    /// A badge's cell went to a newer picture: its faces lose the picture
    /// until it is drawn again.
    func badgeEvicted(_ key: String) {
        for id in badgedIDs where badgeArt(of: id)?.key == key {
            model.setBadge(MapFaceInstance.noCell, for: id)
        }
    }

    /// The heard face's speaker seats in the cut of the face heard, else the
    /// first of the three when its post has a sound (`soundOf`): the seat
    /// opens as it grows into the heard look, before the sound starts — the
    /// cut never jumps (#3046). A soundless face: no seat.
    func refreshSeat() {
        let first = topIDs.first.flatMap { soundOf?($0) == true ? $0 : nil }
        let changed = model.setSeat(heardID ?? first)
        guard !changed.isEmpty else { return }
        hold.touch(changed)
        dataChanged()
    }

    /// The speaker's glyph in the heard face's badge turns to `muted`
    /// (#3070): the shader draws it (`MapSpeakerGlyphs`), at once with no
    /// `animated`.
    func setSpeakerMuted(_ muted: Bool, animated: Bool = true) {
        guard muted != speakerMute.isMuted || !animated else { return }
        speakerMute.set(muted, animated: animated)
        setNeedsFrame()
    }
}

extension MapFaceAuthorMark {
    /// The avatars' atlas keys begin so.
    static let keyPrefix = "author:"
}
