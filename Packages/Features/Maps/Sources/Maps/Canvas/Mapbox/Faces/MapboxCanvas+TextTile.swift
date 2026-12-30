import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// A heard text post's tile on the canvas (#2952): the words reach the faces
// (`MapFacesScene+TextTile`), and the tile is read back for VoiceOver.

extension MapboxCanvas {
    /// `marker`'s words (nil: none known, or a media post).
    func setTextTile(_ source: MapTextTileSource?, for marker: any MapMarker) {
        guard let id = store.id(of: marker) else { return }
        faces.setTextTile(source, for: id)
    }

    /// The tile `marker`'s face shows now, as the face the map focuses —
    /// nil when it shows none (a media, a bubble, its words not known).
    func textTile(for marker: any MapMarker) -> MapTextTile? {
        guard let id = store.id(of: marker) else { return nil }
        return faces.textTile(of: id)
    }

    /// The picture a text post's face shows — its bubble (#2925), or its tile
    /// while it is heard (#2952) — for a hero's twin of it (#3229). Nil for a
    /// media post's.
    ///
    /// ⚠️ WITH THE ROOM ITS BADGE TAKES (#3071): the face draws its icon smaller
    /// and higher over an author's mark, so a twin wearing the icon whole
    /// jumped as the face took over (the owner's device, 2026-12-30).
    func wordsPicture(for marker: any MapMarker) -> UIImage? {
        guard (marker as? MapAnnotation)?.pin.isText == true, let card = markerCard(for: marker) else { return nil }
        if let id = store.id(of: marker), let tile = faces.textTilePicture(of: id) { return tile }
        guard let mark = MapFacePicture.bubble(card: card).draw() else { return nil }
        let ground = faceRimColor.cgColor
        let room = store.id(of: marker).flatMap { faces.model.records[$0] }
            .map(faces.model.iconRoom(of:)) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        return MapFacePicture.square(side: mark.width) { context, rect in
            context.setFillColor(ground)
            context.fill(rect)
            // Up is up here: `room` counts from the top.
            context.draw(mark, in: CGRect(
                x: rect.width * room.minX, y: rect.height * (1 - room.maxY),
                width: rect.width * room.width, height: rect.height * room.height
            ))
        }.map { UIImage(cgImage: $0) }
    }

    /// What VoiceOver reads of the tile with the post (#2925's reading):
    /// the lines it shows.
    func shownTileWords(for marker: any MapMarker) -> String? {
        textTile(for: marker).map(\.shownWords).flatMap { $0.isEmpty ? nil : $0 }
    }

    #if DEBUG
    /// `-map-heard-text [delay]` (#2952): `delay` s after the map loads (8
    /// by default), the text post nearest the focus spot is heard — its
    /// tile for the captures, where no touch can be injected.
    /// `-map-heard-text-pick short|truncated|marked|voice`: the nearest short
    /// post, the nearest whose last line is cut with "…", the nearest
    /// wearing its author's mark (someone the viewer knows), or the nearest
    /// with a sound (a voice post, #3070). With `-map-heard-text-aim`
    /// (#3073), the camera first brings it onto the reticle, as a pan let go
    /// there would; `-map-heard-text-then <seconds>` hears the next nearest
    /// post that much later, where it stands. `shown` gets the face once
    /// its tile shows.
    func startHeardTextIfAsked(
        isText: @escaping @MainActor (String) -> Bool, shown: @escaping @MainActor (String) -> Void
    ) {
        guard LaunchArgument.mapHeardText.isPassed() else { return }
        let delay = LaunchArgument.mapHeardText.doubleValue() ?? 8
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            let aims = LaunchArgument.mapHeardTextAim.isPassed()
            guard let self, let target = debugHearText(
                isText: isText, pick: LaunchArgument.mapHeardTextPick.value(), aims: aims
            ) else { return }
            try? await Task.sleep(for: .seconds(2))
            let tile = faces.textTiles.tiles[target]
            let size = tile.map { String(format: "%.0fx%.0f", $0.width, $0.height) } ?? "-"
            print("MAPFACES heard-text shown=\(faces.topIDs.first ?? "-") tile=\(size) lines=\(tile?.lines.count ?? 0)"
                + " truncated=\(tile?.isTruncated ?? false) short=\(tile?.isShort ?? false)")
            shown(target)
            guard let then = LaunchArgument.mapHeardTextThen.doubleValue() else { return }
            try? await Task.sleep(for: .seconds(max(then - 2, 0)))
            // Any face of the next nearest post, a media's too, where it
            // stands: the first shrinks back on the screen.
            _ = debugHearText(isText: { _ in true }, pick: nil, aims: false)
        }
    }

    /// The text post nearest the focus spot that `pick` asks for, other
    /// than the face heard, heard now — brought onto the reticle first with
    /// `-map-heard-text-aim`. Its id; nil: none.
    private func debugHearText(isText: (String) -> Bool, pick: String?, aims: Bool) -> String? {
        let spot = focusSpot
        let texts = focusCandidates().filter { candidate in
            guard isText(candidate.id), candidate.id != faces.topIDs.first else { return false }
            let tile = faces.textTiles.tiles[candidate.id]
            switch pick {
            case "short": return tile?.isShort == true
            case "fade", "truncated": return tile?.isTruncated == true
            case "marked": return faces.authors.marks[candidate.id] != nil
            case "voice": return faces.soundOf?(candidate.id) == true
            default: return true
            }
        }
        guard let target = texts.min(by: { Self.distance($0.centre, spot) < Self.distance($1.centre, spot) }) else {
            print("MAPFACES heard-text none")
            return nil
        }
        print("MAPFACES heard-text target=\(target.id)")
        if aims, let shift = MapPressedFaceGlide.shift(bringing: target.centre, onto: spot) {
            let centre = map.point(for: map.cameraState.center)
            let aimed = map.coordinate(for: CGPoint(x: centre.x + shift.dx, y: centre.y + shift.dy))
            move(to: CameraOptions(center: aimed), motion: .instant)
        }
        focusNav.hear(target.id)
        return target.id
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }
    #endif
}

extension LaunchArgument {
    /// `-map-heard-text [delay]` (#2952, DEBUG): the text post nearest the
    /// focus spot is heard, for captures.
    static let mapHeardText = LaunchArgument("-map-heard-text")
    /// With `-map-heard-text`: `short`, `truncated` or `marked`, which text
    /// post.
    static let mapHeardTextPick = LaunchArgument("-map-heard-text-pick")
    /// With `-map-heard-text`: `<seconds>` after the tile shows, it is opened
    /// as a tap opens it (the native push, #3019); `-text-swipe-demo` closes it.
    static let mapHeardTextOpen = LaunchArgument("-map-heard-text-open")
    /// With `-map-heard-text` (#3073): the post is brought onto the reticle
    /// before it is heard.
    static let mapHeardTextAim = LaunchArgument("-map-heard-text-aim")
    /// With `-map-heard-text`: `<seconds>` after the first, the next nearest
    /// post is heard where it stands (#3070: the first shrinks back).
    static let mapHeardTextThen = LaunchArgument("-map-heard-text-then")
}
