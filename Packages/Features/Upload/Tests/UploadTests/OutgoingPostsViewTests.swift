import CoreModels
import Foundation
import Testing
import UIKit
import UploadInterface
@testable import Upload

/// The card at the top of the author's posts (#3107).
@MainActor
struct OutgoingPostsViewTests {
    private final class Outbox: OutgoingPostsHandling {
        var posts: [OutgoingPost] = [] { didSet { onChange?() } }
        private var onChange: (@MainActor () -> Void)?

        func observePosts(_ onChange: @escaping @MainActor () -> Void) -> AnyObject {
            self.onChange = onChange
            return self
        }
        func observeOutcomes(_ onOutcome: @escaping @MainActor (OutgoingPostOutcome) -> Void) -> AnyObject { self }
        func retry(_ id: String) {}
        func cancel(_ id: String) {}
    }

    private func post(
        _ phase: OutgoingPost.Phase, id: String = "one", canCancel: Bool = true, canRetry: Bool = true
    ) -> OutgoingPost {
        OutgoingPost(
            id: id, itemsText: "3 photos", text: "Sunday", coverURL: URL(fileURLWithPath: "/nowhere/\(id).jpg"),
            phase: phase, canCancel: canCancel, canRetry: canRetry
        )
    }

    private func card(_ outbox: Outbox, done: @escaping (String) -> Void = { _ in }) -> OutgoingPostsView {
        OutgoingPostsView(outgoing: outbox, actions: OutgoingPostActions(
            cancel: { done("cancel \($0)") }, retry: { done("retry \($0)") },
            edit: { id, _ in done("edit \(id)") }, delete: { id, _ in done("delete \(id)") }
        ))
    }

    private func titles(_ row: OutgoingPostRow) -> [String] {
        row.makeMenu().flatMap { ($0 as? UIMenu)?.children ?? [$0] }.map(\.title)
    }

    @Test func withNothingOnItsWayTheCardTakesNoRoom() {
        let outbox = Outbox()
        let card = card(outbox)
        #expect(card.height(forWidth: 320) == 0)
        var changes = 0
        card.onHeightChange = { changes += 1 }

        outbox.posts = [post(.posting(0.1))]
        #expect(changes == 1)
        let one = card.height(forWidth: 320)
        #expect(one > 44)
        outbox.posts = [post(.posting(0.2)), post(.posting(0), id: "two")]
        #expect(card.height(forWidth: 320) > one)
        outbox.posts = []
        #expect(card.height(forWidth: 320) == 0)
        #expect(changes == 3)
    }

    /// A percent more moves the bar of the row that is there.
    @Test func progressKeepsTheRow() throws {
        let outbox = Outbox()
        outbox.posts = [post(.posting(0.4))]
        let card = card(outbox)
        let row = try #require(card.debugRows.first)
        var changes = 0
        card.onHeightChange = { changes += 1 }

        outbox.posts = [post(.posting(0.41))]

        #expect(card.debugRows.first === row, "an open menu would close at every percent")
        #expect(changes == 0)
        #expect(OutgoingPostRow.title(posting: 0.4) == "Posting\u{2026} 40%")
    }

    @Test func theMenuFollowsWhereThePostIs() throws {
        let outbox = Outbox()
        outbox.posts = [post(.posting(0.4))]
        let card = card(outbox)
        let row = try #require(card.debugRows.first)
        #expect(titles(row) == ["Cancel Post"])

        outbox.posts = [post(.waiting(0.4))]
        #expect(titles(row) == ["Cancel Post"])
        outbox.posts = [post(.posting(0.9), canCancel: false)]
        let last = (row.makeMenu().first as? UIMenu)?.children.first as? UIAction
        #expect(last?.attributes.contains(.disabled) == true, "a post almost out was offered back")

        outbox.posts = [post(.failed("You're offline"))]
        #expect(titles(row) == ["Retry", "Edit", "Delete"])
        #expect((row.makeMenu().first as? UIMenu)?.title == "You're offline")
        outbox.posts = [post(.failed("Too many"), canRetry: false)]
        #expect(titles(row) == ["Edit", "Delete"], "a Retry that can't help was offered")
    }

    /// Words at the largest sizes, on the narrowest iPhone, are never cut.
    @Test func aLongReasonGrowsTheCard() {
        let outbox = Outbox()
        outbox.posts = [post(.failed("Offline"))]
        let card = card(outbox)
        let short = card.height(forWidth: 320)

        outbox.posts = [post(.failed(String(repeating: "A long reason. ", count: 12)))]

        #expect(card.height(forWidth: 320) > short + 20)
    }
}
