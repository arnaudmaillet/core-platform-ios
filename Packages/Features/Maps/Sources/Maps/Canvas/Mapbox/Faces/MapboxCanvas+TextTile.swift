import CoreLocation
import LaunchArguments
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

    /// What VoiceOver reads of the tile with the post (#2925's reading):
    /// the lines it shows.
    func shownTileWords(for marker: any MapMarker) -> String? {
        textTile(for: marker).map(\.shownWords).flatMap { $0.isEmpty ? nil : $0 }
    }

    #if DEBUG
    /// `-map-heard-text [delay]` (#2952): `delay` s after the map loads (8
    /// by default), the text post nearest the focus spot is heard — its
    /// tile for the captures, where no touch can be injected.
    /// `-map-heard-text-pick short|truncated|marked`: the nearest short
    /// post, the nearest whose last line is cut with "…", or the nearest
    /// wearing its author's mark (someone the viewer knows). `shown` gets
    /// the face once its tile shows.
    func startHeardTextIfAsked(
        isText: @escaping @MainActor (String) -> Bool, shown: @escaping @MainActor (String) -> Void
    ) {
        guard LaunchArgument.mapHeardText.isPassed() else { return }
        let delay = LaunchArgument.mapHeardText.doubleValue() ?? 8
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self else { return }
            let spot = focusSpot
            let pick = LaunchArgument.mapHeardTextPick.value()
            let texts = focusCandidates().filter { candidate in
                guard isText(candidate.id), candidate.id != faces.topIDs.first,
                      let tile = faces.textTiles.tiles[candidate.id] else { return false }
                switch pick {
                case "short": return tile.isShort
                case "fade", "truncated": return tile.isTruncated
                case "marked": return faces.authors.marks[candidate.id] != nil
                default: return true
                }
            }
            guard let target = texts.min(by: { Self.distance($0.centre, spot) < Self.distance($1.centre, spot) }) else {
                return print("MAPFACES heard-text none")
            }
            print("MAPFACES heard-text target=\(target.id)")
            focusNav.hear(target.id)
            try? await Task.sleep(for: .seconds(2))
            let tile = faces.textTiles.tiles[target.id]
            let size = tile.map { String(format: "%.0fx%.0f", $0.width, $0.height) } ?? "-"
            print("MAPFACES heard-text shown=\(faces.topIDs.first ?? "-") tile=\(size) lines=\(tile?.lines.count ?? 0)"
                + " truncated=\(tile?.isTruncated ?? false) short=\(tile?.isShort ?? false)")
            shown(target.id)
        }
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
}
