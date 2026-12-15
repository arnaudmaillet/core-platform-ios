import CoreGraphics

// The faces of people the viewer knows show their author (#2925,
// `-map-mvp`): the scene keeps each face's mark and asks the atlas for each
// author's avatar once — a cell per author, shared by every face of theirs
// (`MapFaceAuthorMark`).

extension MapFacesScene {
    /// Whether the faces wear their known authors and text posts their
    /// bubbles (#2925): the map's MVP, read once.
    nonisolated static let marksAuthors = MapFlags.mvp

    /// `id`'s author mark, its avatar `picture` (nil: one already given for
    /// its key); nil mark: none.
    func setAuthorMark(_ mark: MapFaceAuthorMark?, picture: CGImage?, for id: String) {
        guard Self.marksAuthors else { return }
        if let mark, let picture, authors.pictures[mark.key] == nil {
            authors.pictures[mark.key] = SendableImage(image: picture)
            authorCellLanded(mark.key)
        }
        guard authors.marks[id] != mark else { return }
        authors.marks[id] = mark
        if mark == nil { setAuthorFlag(MapFaceInstance.noCell, for: id) }
        requestAuthor(id)
        setNeedsFrame()
    }

    /// Asks the atlas for `id`'s author's avatar, if it is placed as a face;
    /// shows it once it is on the GPU.
    func requestAuthor(_ id: String) {
        guard let mark = authors.marks[id], let record = model.records[id], record.tier?.isFace == true,
              !record.isLeaving else { return }
        let atlas = renderer.atlas
        if atlas.existingCell(for: mark.key) == nil {
            guard let picture = authors.pictures[mark.key] else { return }
            _ = atlas.cell(for: mark.key, frame: frameCount) { picture.image }
        }
        guard let cell = atlas.existingCell(for: mark.key), atlas.ready.contains(cell) else { return }
        if record.authorCell != UInt32(cell) {
            setAuthorFlag(UInt32(cell), for: id)
            setNeedsFrame()
        }
    }

    /// An avatar's cell reached the GPU: every face of its author wears it.
    func authorCellLanded(_ key: String) {
        for (id, mark) in authors.marks where mark.key == key { requestAuthor(id) }
    }

    /// An avatar's cell went to a newer picture: its faces lose the mark
    /// until it is drawn again.
    func authorEvicted(_ key: String) {
        for (id, mark) in authors.marks where mark.key == key {
            setAuthorFlag(MapFaceInstance.noCell, for: id)
        }
    }
}

extension MapFaceAuthorMark {
    /// The avatars' atlas keys begin so.
    static let keyPrefix = "author:"
}
