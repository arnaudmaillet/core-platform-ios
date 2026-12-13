import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// The embed card's layout (#2892): its content never moves with where the
/// card sits on screen — the safe area plays no part inside it — and the
/// card hugs its content (12 pt margins, 8 pt between rows, no slack), at
/// every size and in every state.
@MainActor
struct PostEmbedViewLayoutTests {
    // MARK: - The cases

    /// One drawing of the card: a size and a state.
    struct Case: CustomStringConvertible, Sendable {
        let size: PostEmbeds.Size
        let channel: ChannelEmbed
        let name: String
        var description: String { "\(size) \(name)" }
    }

    private nonisolated static func channel(
        _ state: ChannelEmbed.ViewerState, visibility: ChannelEmbed.Visibility = .public,
        availability: ChannelEmbed.Availability = .available, description: String = "Boats in, boats out, every tide.",
        lastMessage: String? = "The ferry's late again"
    ) -> ChannelEmbed {
        // A fresh id each: no other suite's answer for a channel applies.
        ChannelEmbed(
            conversationID: ConversationID("layout-\(UUID().uuidString)"), name: "Print room", description: description,
            subscriberCount: 340, visibility: visibility, viewerState: state, availability: availability,
            lastMessagePreview: lastMessage
        )
    }

    /// Every size, in every state the card draws: each action, none (a
    /// banned viewer), each unavailable drawing, with and without a
    /// description and the last message.
    nonisolated static var cases: [Case] {
        let states: [(String, ChannelEmbed)] = [
            ("join", channel(.none)),
            ("request to join", channel(.none, visibility: .onRequest)),
            ("requested", channel(.requested, visibility: .onRequest)),
            ("open", channel(.subscriber)),
            ("banned", channel(.banned)),
            ("no description", channel(.none, description: "")),
            ("no last message", channel(.none, lastMessage: nil)),
            ("neither", channel(.none, description: "", lastMessage: nil)),
            ("deleted", channel(.none, availability: .deleted)),
            ("private", channel(.none, availability: .private)),
            ("blocked", channel(.none, availability: .blocked)),
        ]
        return [PostEmbeds.Size.full, .compact, .mark].flatMap { size in
            states.map { Case(size: size, channel: $0.1, name: $0.0) }
        }
    }

    // MARK: - Helpers

    private nonisolated static let width: CGFloat = 370

    private func card(_ shown: Case) -> PostEmbedView {
        let view = PostEmbedView()
        view.show(.channel(shown.channel), size: shown.size, pipeline: nil)
        return view
    }

    /// The card's height at `width`, as a host sizing it asks.
    private func fittingHeight(of card: PostEmbedView, width: CGFloat = PostEmbedViewLayoutTests.width) -> CGFloat {
        card.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
    }

    /// A visible window whose screen has a top bar's and a tab bar's safe
    /// area, taken down within the test (TEST_TRAPS: a window released
    /// visible crashes another suite).
    private func hosting(_ body: (UIView) throws -> Void) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let root = UIViewController()
        root.additionalSafeAreaInsets = UIEdgeInsets(top: 44, left: 0, bottom: 49, right: 0)
        window.rootViewController = root
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try body(root.view)
    }

    private func expectSame(_ lhs: [String: CGRect], _ rhs: [String: CGRect], _ comment: String) {
        #expect(Set(lhs.keys) == Set(rhs.keys), "\(comment): different parts shown")
        for (name, frame) in lhs {
            guard let other = rhs[name] else { continue }
            let apart = max(
                abs(frame.minX - other.minX), abs(frame.minY - other.minY),
                abs(frame.width - other.width), abs(frame.height - other.height)
            )
            #expect(apart < 0.5, "\(comment): \(name) at \(other), \(frame) mid-screen")
        }
    }

    // MARK: - The safe area plays no part

    /// The owner's recording: the card passing under the tab bar (or the top
    /// bar) moved its photo, name and description inside it. Measured where
    /// it is — as a list measures a cell coming in at the screen's foot — it
    /// came out taller, and kept that slack at rest.
    @Test(arguments: cases)
    func theContentSitsTheSameWhereverTheCardIsOnScreen(_ shown: Case) {
        let reference = card(shown)
        let width = shown.size == .mark ? fittingWidth(of: reference) : Self.width
        let height = fittingHeight(of: reference, width: width)
        reference.frame = CGRect(x: 0, y: 0, width: width, height: height)
        let alone = reference.debugPartFrames

        hosting { screen in
            let bounds = screen.bounds
            let safe = screen.safeAreaInsets
            #expect(safe.top > 0 && safe.bottom > 0, "no safe area to cross")
            let places: [(String, CGFloat)] = [
                ("mid-screen", (bounds.height - height) / 2),
                ("half under the tab bar", bounds.height - safe.bottom - height / 2),
                ("half under the top bar", safe.top - height / 2),
            ]
            for (place, y) in places {
                let view = card(shown)
                screen.addSubview(view)
                // Measured where it sits, as a self-sizing host measures it.
                view.frame = CGRect(x: 16, y: y, width: width, height: height)
                view.layoutIfNeeded()
                #expect(abs(fittingHeight(of: view, width: width) - height) < 0.5,
                        "\(shown) \(place): measured \(fittingHeight(of: view, width: width)), \(height) off screen")
                expectSame(view.debugPartFrames, alone, "\(shown) \(place)")
                view.removeFromSuperview()
            }
        }
    }

    // MARK: - The card hugs its content

    /// 12 pt above the first row and under the last (none on a mark, which
    /// has no ground), 8 pt between rows, every row at its own height: no
    /// slack anywhere for the header to stretch into.
    @Test(arguments: cases)
    func theCardIsItsMarginsRowsAndGaps(_ shown: Case) {
        let view = card(shown)
        let width = shown.size == .mark ? fittingWidth(of: view) : Self.width
        let height = fittingHeight(of: view, width: width)
        view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        view.layoutIfNeeded()
        expectHugged(view, shown: shown, width: width, comment: "\(shown)")
    }

    /// A host that gives the card more room than it needs (a stale size)
    /// gets its content centred, every row still at its own height — the
    /// header never takes the extra.
    @Test(arguments: cases.filter { $0.size != .mark })
    func extraRoomCentresTheContentAndStretchesNoRow(_ shown: Case) throws {
        let view = card(shown)
        let height = fittingHeight(of: view)
        view.frame = CGRect(x: 0, y: 0, width: Self.width, height: height + 30)
        view.layoutIfNeeded()
        let rows = view.debugRows
        let firstRow = try #require(rows.first)
        let lastRow = try #require(rows.last)
        let first = firstRow.convert(firstRow.bounds, to: view)
        let last = lastRow.convert(lastRow.bounds, to: view)
        #expect(abs(first.minY - (PostEmbedView.Metrics.margin + 15)) < 0.5, "\(shown): first row at \(first.minY)")
        #expect(abs((height + 30 - last.maxY) - (PostEmbedView.Metrics.margin + 15)) < 0.5,
                "\(shown): last row ends \(height + 30 - last.maxY) above the foot")
        let inner = Self.width - 2 * PostEmbedView.Metrics.margin
        for row in rows {
            #expect(abs(row.frame.height - naturalHeight(of: row, width: inner)) < 0.5,
                    "\(shown): \(type(of: row)) stretched to \(row.frame.height)")
        }
    }

    private func expectHugged(_ view: PostEmbedView, shown: Case, width: CGFloat, comment: String) {
        let margin: CGFloat = shown.size == .mark ? 0 : PostEmbedView.Metrics.margin
        let rows = view.debugRows
        let frames = rows.map { $0.convert($0.bounds, to: view) }
        guard let first = frames.first, let last = frames.last else {
            Issue.record("\(comment): no row shown")
            return
        }
        #expect(abs(first.minY - margin) < 0.5, "\(comment): \(first.minY) above the first row")
        #expect(abs(view.bounds.height - last.maxY - margin) < 0.5,
                "\(comment): \(view.bounds.height - last.maxY) under the last row")
        for (above, below) in zip(frames, frames.dropFirst()) {
            #expect(abs(below.minY - above.maxY - PostEmbedView.Metrics.rowSpacing) < 0.5,
                    "\(comment): \(below.minY - above.maxY) between rows")
        }
        for row in rows {
            let needed = naturalHeight(of: row, width: width - 2 * margin)
            #expect(abs(row.frame.height - needed) < 0.5,
                    "\(comment): \(type(of: row)) is \(row.frame.height), needs \(needed)")
        }
        // The photo and the words beside it, centred together.
        if shown.channel.availability == .available {
            let header = view.debugHeaderParts
            #expect(abs(header.photo.midY - header.titles.midY) < 0.5,
                    "\(comment): photo and words not centred together")
        }
    }

    /// A row's own height at `width`: what it needs, nothing more.
    private func naturalHeight(of row: UIView, width: CGFloat) -> CGFloat {
        row.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
    }

    /// A mark's own width: the tile centres it at its content's.
    private func fittingWidth(of card: PostEmbedView) -> CGFloat {
        ceil(card.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width)
    }

    // MARK: - The list's card (the owner's recording)

    /// A list card sized while it comes in under the tab bar, then at rest
    /// mid-screen: its embed card is as tall as its content, the slack the
    /// owner measured (23 pt above the photo, 19 under the header) gone.
    @Test func aListCardSizedUnderTheTabBarHasNoSlackAtRest() throws {
        var post = GalleryPost(
            id: PostID("p-showcase-layout"), kind: .text, isRepost: false, thumbnailURL: nil,
            caption: "The print room has a channel now.", publishedAtMS: 1_800_000_000_000,
            authorID: ProfileID("a1"), authorName: "Ava Moreau", authorHandle: "ava", reactionCount: 12
        )
        post.embed = .channel(Self.channel(.none, visibility: .onRequest))
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        try hosting { screen in
            let width = screen.bounds.width
            let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 320))
            cell.configure(with: post, imagePipeline: pipeline, captionLines: nil, showsVoice: true, showsEmbed: true)
            screen.addSubview(cell)
            defer { cell.removeFromSuperview() }
            // Coming in at the screen's foot: its lower half under the bar.
            cell.frame.origin.y = screen.bounds.height - screen.safeAreaInsets.bottom - 160
            cell.layoutIfNeeded()
            let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
            attributes.frame = cell.frame
            let sized = cell.preferredLayoutAttributesFitting(attributes).frame.height
            // At rest, mid-screen, at the height it was given.
            cell.frame = CGRect(x: 0, y: 300, width: width, height: sized)
            cell.layoutIfNeeded()
            let card = try #require(cell.debugEmbedCard)
            let needed = fittingHeight(of: PostEmbedViewLayoutTests.loneCard(post), width: card.bounds.width)
            #expect(abs(card.bounds.height - needed) < 0.5,
                    "the card is \(card.bounds.height), its content needs \(needed)")
            let header = try #require(card.debugRows.first)
            let top = header.convert(header.bounds, to: card).minY
            #expect(abs(top - PostEmbedView.Metrics.margin) < 0.5, "\(top) above the photo at rest")
        }
    }

    private static func loneCard(_ post: GalleryPost) -> PostEmbedView {
        let card = PostEmbedView()
        if let embed = post.embed { card.show(embed, size: .full, pipeline: nil) }
        return card
    }
}
