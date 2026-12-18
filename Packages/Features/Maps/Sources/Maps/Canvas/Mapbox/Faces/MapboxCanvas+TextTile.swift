import CoreLocation
import LaunchArguments
import UIKit

// A heard text post's tile on the canvas (#2952): the words reach the faces
// (`MapFacesScene+TextTile`), and the tile is read back for the hero's card
// and VoiceOver.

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

    /// The tile's picture, for the hero's card (#2952): the face's twin.
    func textTilePicture(for marker: any MapMarker) -> UIImage? {
        guard let id = store.id(of: marker) else { return nil }
        return faces.textTilePicture(of: id)
    }

    /// The tile's ground now (the text posts' look, #2243, #2901): white on
    /// the light map, the elevated grey on the dark one.
    var textTileGround: UIColor {
        let ground = (faces.isDarkMap ? MapTextTileArt.Inks.dark : .light).ground.map { CGFloat($0) }
        return UIColor(cgColor: CGColor(srgbRed: ground[0], green: ground[1], blue: ground[2], alpha: 1))
    }

    /// What VoiceOver reads of the tile with the post (#2925's reading):
    /// the lines it shows.
    func shownTileWords(for marker: any MapMarker) -> String? {
        textTile(for: marker).map(\.shownWords).flatMap { $0.isEmpty ? nil : $0 }
    }

    #if DEBUG
    /// `-map-heard-text [delay]` (#2952): `delay` s after the map loads (8
    /// by default), the map steps to the text post nearest the focus — its
    /// tile for the captures, where no touch can be injected. With
    /// `-map-heard-text-scrub`, the step is scrubbed first: the bubble
    /// grows into the tile with a slide held over `seconds`, then commits.
    /// `-map-heard-text-pick short|truncated|marked`: the nearest short
    /// post, the nearest whose last line is cut with "…", or the nearest
    /// wearing its author's mark (someone the viewer knows). With
    /// `-map-heard-text-leave <seconds>`, 2 s after its tile shows the map
    /// scrubs away from it to the nearest other face over `seconds`, then
    /// commits: the heard tile shrinks back with the finger (its mark's
    /// return, #2952). `shown` gets the face once its tile shows.
    func startHeardTextIfAsked(
        isText: @escaping @MainActor (String) -> Bool, shown: @escaping @MainActor (String) -> Void
    ) {
        guard LaunchArgument.mapHeardText.isPassed() else { return }
        let delay = LaunchArgument.mapHeardText.doubleValue() ?? 8
        let scrub = LaunchArgument.mapHeardTextScrub.doubleValue()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self else { return }
            let spot = snappedFocusSpot
            let pick = LaunchArgument.mapHeardTextPick.value()
            let texts = snappedCandidates().filter { candidate in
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
            print("MAPFACES heard-text target=\(target.id) scrub=\(scrub ?? 0)")
            if let scrub, scrub > 0 { await scrubHeardText(to: target.id, over: scrub) }
            snappedNav.focusByRotor(target.id)
            try? await Task.sleep(for: .seconds(2))
            let tile = faces.textTiles.tiles[target.id]
            let size = tile.map { String(format: "%.0fx%.0f", $0.width, $0.height) } ?? "-"
            print("MAPFACES heard-text shown=\(faces.topIDs.first ?? "-") tile=\(size) lines=\(tile?.lines.count ?? 0)"
                + " truncated=\(tile?.isTruncated ?? false) short=\(tile?.isShort ?? false)")
            shown(target.id)
            guard let leave = LaunchArgument.mapHeardTextLeave.doubleValue(), leave > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            let next = snappedCandidates().filter { $0.id != target.id }
                .min { Self.distance($0.centre, spot) < Self.distance($1.centre, spot) }
            guard let next else { return print("MAPFACES heard-text leave none") }
            print("MAPFACES heard-text leave=\(next.id) from=\(target.id)")
            await scrubHeardText(to: next.id, over: leave)
            snappedNav.focusByRotor(next.id)
        }
    }

    /// The step toward `id` scrubbed with a slide held over `seconds`, then
    /// committed, as a finger would.
    private func scrubHeardText(to id: String, over seconds: Double) async {
        let steps = 24
        for step in 0...steps {
            faces.setScrub(target: id, onScreen: true, progress: Double(step) / Double(steps))
            print("MAPFACES heard-text scrub=\(step)/\(steps)")
            try? await Task.sleep(for: .seconds(seconds / Double(steps)))
        }
        try? await Task.sleep(for: .seconds(1))
        faces.endScrub(commits: true)
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }
    #endif
}

extension LaunchArgument {
    /// `-map-heard-text [delay]` (#2952, DEBUG): the map steps to the text
    /// post nearest the focus, for captures.
    static let mapHeardText = LaunchArgument("-map-heard-text")
    /// With `-map-heard-text`: `<seconds>`, the step is scrubbed over that
    /// long first.
    static let mapHeardTextScrub = LaunchArgument("-map-heard-text-scrub")
    /// With `-map-heard-text`: `short`, `truncated` or `marked`, which text
    /// post.
    static let mapHeardTextPick = LaunchArgument("-map-heard-text-pick")
    /// With `-map-heard-text`: `<seconds>` after the tile shows, it is opened
    /// as a tap opens it (the native push, #3019); `-text-swipe-demo` closes it.
    static let mapHeardTextOpen = LaunchArgument("-map-heard-text-open")
    /// With `-map-heard-text`: `<seconds>` — 2 s after the tile shows, the
    /// map scrubs away from it over that long and steps on.
    static let mapHeardTextLeave = LaunchArgument("-map-heard-text-leave")
}
