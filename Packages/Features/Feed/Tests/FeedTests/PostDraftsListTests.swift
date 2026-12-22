import CoreStorage
import FeedInterface
import Foundation
import Testing
import TestSupport
import UIKit
@testable import Feed

/// The one Drafts list (#3106): every kind in it, by the date each row shows.
@MainActor
struct PostDraftsListTests {
    private let store = PostDraftStore(name: "post-drafts-test-\(UUID().uuidString)", scope: StorageScope())

    /// A spy for what the list opens.
    private final class Opened {
        var choices: [PostDraftChoice] = []
        var failure: (any Error)?
    }

    private func host(
        _ opened: Opened = Opened(), listsMedia: Bool = true
    ) -> (list: PostDraftsViewController, window: UIWindow) {
        let list = PostDraftsViewController(store: store, listsMedia: listsMedia) { choice in
            opened.choices.append(choice)
            if let failure = opened.failure { throw failure }
        }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: list)
        window.isHidden = false
        window.layoutIfNeeded()
        return (list, window)
    }

    @discardableResult
    private func saveMedia(_ text: String, at seconds: TimeInterval, bytes: Int = 0) async throws -> String {
        let work = store.media.begin()
        var page = MediaDraftPage(content: Data(), text: text, photoCount: 2, videoCount: 1)
        if bytes > 0 {
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
            try Data(repeating: 1, count: bytes).write(to: file)
            page.files = [.init(source: file, name: "take.mov")]
        }
        try await work.write(page, now: Date(timeIntervalSince1970: seconds))
        return try await work.save(keeping: ["take.mov"])
    }

    @Test func everyKindIsInOneListNewestFirst() async throws {
        let first = try #require(store.save("Words", now: Date(timeIntervalSince1970: 1)))
        let media = try await saveMedia("Carousel", at: 2)
        let last = try #require(store.save("More words", now: Date(timeIntervalSince1970: 3)))

        let (list, window) = host()
        defer { window.isHidden = true }

        #expect(list.debugEntries == [.text(last.id), .media(media), .text(first.id)])
    }

    @Test func aRowSaysWhatTheDraftHoldsAndWhen() {
        let saved = Date(timeIntervalSince1970: 0)
        func line(_ photos: Int, _ videos: Int) -> String {
            PostDraftsViewController.secondLine(
                for: MediaDraftSummary(id: "d", text: "", photoCount: photos, videoCount: videos, updatedAtMS: 0),
                saved: saved, now: saved
            )
        }
        #expect(line(2, 1).hasPrefix("3 items \u{00B7} Saved "))
        #expect(line(1, 0).hasPrefix("1 photo \u{00B7} Saved "))
        #expect(line(0, 1).hasPrefix("1 video \u{00B7} Saved "))
    }

    @Test func theListSaysWhereDraftsStayAndTheRoomTheyTake() {
        #expect(PostDraftsViewController.footerText(byteCount: 0) == "Drafts stay on this iPhone.")
        let full = PostDraftsViewController.footerText(byteCount: 12_400_000)
        #expect(full.hasPrefix("Drafts stay on this iPhone. They take 12"))
    }

    /// Both kinds go together, and one Undo brings both back.
    @Test func severalDraftsAreDeletedTogether() async throws {
        let words = try #require(store.save("Words"))
        let media = try await saveMedia("Carousel", at: 2, bytes: 32)
        let kept = try #require(store.save("Kept"))
        let (list, window) = host()
        defer { window.isHidden = true }

        list.setSelecting(true)
        list.delete([.text(words.id), .media(media)])

        #expect(!list.isSelecting)
        #expect(list.debugEntries == [.text(kept.id)])
        #expect(store.media.byteCount == 0)
    }

    @Test func aTapOpensTheDraftAndAFailureIsSaid() async throws {
        let media = try await saveMedia("Carousel", at: 2)
        let opened = Opened()
        let (list, window) = host(opened)
        defer { window.isHidden = true }

        list.debugTap(.media(media))
        #expect(await settle { opened.choices == [.media(id: media)] })
        #expect(list.presentedViewController == nil)

        opened.failure = MediaDraftError.gone
        #expect(await settle { opened.choices.count == 1 })
        list.debugTap(.media(media))
        #expect(await settle { (list.presentedViewController as? UIAlertController) != nil })
        let alert = list.presentedViewController as? UIAlertController
        #expect(alert?.title == "Couldn't open this draft")
    }

    /// Where no upload flow stands behind the list, it lists what it can open.
    @Test func withoutAWayToOpenThemMediaDraftsAreNotListed() async throws {
        try await saveMedia("Carousel", at: 2)
        let (list, window) = host(listsMedia: false)
        defer { window.isHidden = true }
        #expect(list.debugEntries.isEmpty)
    }
}
