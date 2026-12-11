import CoreModels
import Foundation
import Testing
@testable import Maps

/// The map's warm of text pages' openings (#2855, the owner 2026-12-11): the
/// text markers among the top three and the visible ones, the top three
/// first; a media marker keeps the first comments every marker warms.
@MainActor
struct MapTextOpeningsTests {
    private func pin(_ id: String, _ kind: MapPin.Kind) -> MapPin {
        MapPin(postID: PostID(id), latitude: 0, longitude: 0, thumbnailURL: nil, kind: kind)
    }

    private var pins: [PostID: MapPin] {
        let all = [pin("top-text", .text), pin("top-video", .video), pin("text", .text), pin("photo", .photo),
                   pin("locked-text", .text)]
        return Dictionary(uniqueKeysWithValues: all.map { ($0.postID, $0) })
    }

    /// The sweep's order is kept — the top three first — and only text posts
    /// that can open are warmed.
    @Test func onlyTheTextMarkersThatOpenWarmTheirOpening() {
        let names: [String] = ["top-text", "top-video", "photo", "text", "locked-text", "unknown"]
        let sweep: [PostID] = names.map { PostID($0) }
        let locked = PostID("locked-text")
        let openings = MapsViewController.textOpenings(among: sweep, pins: pins) { $0.postID != locked }
        let expected: [PostID] = [PostID("top-text"), PostID("text")]
        #expect(openings == expected)
    }

    /// A sweep of media markers warms no opening at all.
    @Test func aSweepOfMediaWarmsNoOpening() {
        let sweep: [PostID] = [PostID("top-video"), PostID("photo")]
        let openings = MapsViewController.textOpenings(among: sweep, pins: pins) { _ in true }
        #expect(openings.isEmpty)
    }
}
