import CoreLocation
import CoreModels
import CoreStorage
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

/// The map row's unseen ring and its folded selection (#2813).
@MainActor
struct MapRowFoldTests {
    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func person(
        _ id: String, name: String? = nil, friend: Bool = false, unseen: Bool = false, handle: String? = nil
    ) -> MapRowContent.Entry {
        .person(MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID(id), title: name ?? id.capitalized, handle: handle ?? id),
            isFriend: friend, isFavorite: false, hasUnseen: unseen
        ))
    }

    private func makeBar(_ entries: [MapRowContent.Entry]? = nil) -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 402, height: MapFilterBarView.barHeight)
        bar.setContent(MapRowContent(entries: entries ?? [
            Self.person("ada", unseen: true), .place(Self.paris), Self.person("bea", friend: true, unseen: true),
            Self.person("cy"), Self.person("dee"), Self.person("eve"), Self.person("fay"), Self.person("gus"),
        ]))
        bar.layoutIfNeeded()
        return bar
    }

    // MARK: - The ring

    /// Unseen: a map post newer than the last time their posts were seen;
    /// never seen counts as unseen; no map post, no ring.
    @Test func theRingRule() {
        let seen = Self.now
        #expect(!MapRowUnseen.hasUnseen(lastActive: nil, seenAt: nil))
        #expect(MapRowUnseen.hasUnseen(lastActive: seen, seenAt: nil))
        #expect(MapRowUnseen.hasUnseen(lastActive: seen.addingTimeInterval(60), seenAt: seen))
        #expect(!MapRowUnseen.hasUnseen(lastActive: seen.addingTimeInterval(-60), seenAt: seen))
        #expect(!MapRowUnseen.hasUnseen(lastActive: seen, seenAt: seen))
    }

    /// The local fallback: a person marked seen stays seen, per profile's
    /// list, and the oldest go past the cap.
    @Test func theSeenStoreRemembers() throws {
        let defaults = try #require(UserDefaults(suiteName: "maps-seen-tests-\(UUID().uuidString)"))
        let store = MapSeenPeopleStore(defaults: defaults, scope: StorageScope())
        let ada = ProfileID("ada")
        #expect(store.seenAt(ada) == nil)
        store.markSeen(ada, at: Self.now)
        #expect(store.seenAt(ada) == Self.now)
        #expect(MapSeenPeopleStore(defaults: defaults, scope: StorageScope()).seenAt(ada) == Self.now)
        for index in 0..<MapSeenPeopleStore.capacity {
            store.markSeen(ProfileID("p\(index)"), at: Self.now.addingTimeInterval(Double(index + 1)))
        }
        #expect(store.seenAt(ada) == nil, "the oldest seen went past the cap")
    }

    /// The ring shows on a person with an unseen post only, never on a
    /// place, fades with a change on show, and VoiceOver says so.
    @Test func theRingShowsOnUnseenPeopleOnly() throws {
        let bar = makeBar()
        let ada = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        let cy = try #require(bar.debugCell(of: .person(ProfileID("cy"))))
        let paris = try #require(bar.debugCell(of: .place(Self.paris.url)))
        let bea = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        #expect(ada.showsUnseenRing && bea.showsUnseenRing)
        #expect(!cy.showsUnseenRing && !paris.showsUnseenRing)
        #expect(ada.debugBubble.accessibilityLabel == "Ada, new posts")
        // No friend's oval in the row (#2922), nor its word: the fold and
        // the long-press menu say it.
        #expect(bea.debugBubble.accessibilityLabel == "Bea, new posts")
        #expect(cy.debugBubble.accessibilityLabel == "Cy")
        // Seen: the ring goes in place, the row's order unchanged.
        let order = bar.debugItems
        bar.setContent(MapRowContent(entries: bar.content.entries.map { entry in
            guard case .person(var person) = entry else { return entry }
            person.hasUnseen = false
            return .person(person)
        }))
        #expect(!ada.showsUnseenRing && bar.debugItems == order)
    }

    /// ⚠️ ALWAYS CLOSED (#2899, the owner 2026-12-13, reverses #2813's
    /// break): a friend with unseen posts wears a closed ring like anyone,
    /// passing the cut's gap under the friend's oval — and round the oval
    /// it embraces the face and the oval, filling the two wedges beside it
    /// (#2915), where anyone else's stays the plain closed ring. The fold's
    /// cell (`MapRowFoldView`): the row's bubbles wear no oval (#2922).
    @Test func aFriendsRingIsClosedAndFillsBesideTheOvalAnyoneElsesStaysPlain() throws {
        let bea = Self.foldCell("bea", friend: true)
        let ada = Self.foldCell("ada", friend: false)
        #expect(bea.showsFriendDome && !ada.showsFriendDome, "the friend keeps the oval")
        let friend = try #require(bea.debugRingPath)
        let other = try #require(ada.debugRingPath)
        // Anyone else: the plain closed ring, unchanged.
        let inset = (MapRowCell.side - MapRowCell.faceSide) / 2
        let toBubble = CGAffineTransform(translationX: inset, y: inset)
        let plain = AvatarMarkCut.ringPath(side: MapRowCell.faceSide, width: MapRowCell.ringWidth,
                                           ringGap: MapRowCell.ringGap)
        plain.apply(toBubble)
        #expect(other == plain.cgPath, "a ring without the oval changed")
        #expect(friend != other, "a friend's ring does not fill beside the oval")
        // Closed all round, like anyone's.
        let centre = MapRowCell.side / 2
        let middle = MapRowCell.faceSide / 2 + MapRowCell.ringGap + MapRowCell.ringWidth / 2
        let breaks = (0..<72).filter { step in
            let angle = CGFloat(step) * .pi / 36
            let point = CGPoint(x: centre + middle * cos(angle), y: centre + middle * sin(angle))
            return !friend.contains(point, using: .evenOdd)
        }
        #expect(breaks.isEmpty, "the friend's ring breaks at \(breaks.map { $0 * 5 })°")
        // Under the oval, in the bubble: the ring's middle line is filled,
        // the gap between the oval's bottom and the ring is not.
        let markBottom = centre + MapRowCell.faceSide / 2
        #expect(friend.contains(CGPoint(x: centre, y: markBottom + MapRowCell.ringGap + 1), using: .evenOdd))
        #expect(!friend.contains(CGPoint(x: centre, y: markBottom + MapRowCell.ringGap / 2), using: .evenOdd))
        #expect(!friend.contains(CGPoint(x: centre, y: centre), using: .evenOdd), "a ring, not a disc")
        #expect(MapRowCell.ringGap == AvatarMarkCut.gap * AvatarMarkCut.scale(side: MapRowCell.faceSide),
                "the ring clears the oval by the cut's own gap")
        // What the friend's ring adds: the two wedges beside the oval, and
        // the cut's gap under it — never above the oval's middle.
        let mark = AvatarMarkCut.markRect(side: MapRowCell.faceSide).offsetBy(dx: inset, dy: inset)
        let steps = 104
        var added: [CGPoint] = []
        for row in 0...steps {
            for column in 0...steps {
                let point = CGPoint(x: MapRowCell.side * CGFloat(column) / CGFloat(steps),
                                    y: MapRowCell.side * CGFloat(row) / CGFloat(steps))
                // Off the two circles both rings share: on them, two drawings
                // of one circle may disagree by a hair.
                let radius = hypot(point.x - centre, point.y - centre)
                let onACircle = [middle - MapRowCell.ringWidth / 2, middle + MapRowCell.ringWidth / 2]
                    .contains { abs(radius - $0) < 0.05 }
                if onACircle { continue }
                if friend.contains(point, using: .evenOdd), !other.contains(point, using: .evenOdd) {
                    added.append(point)
                }
            }
        }
        #expect(added.contains { $0.x < mark.minX } && added.contains { $0.x > mark.maxX }, "a wedge is still white")
        #expect(added.allSatisfy { $0.y > mark.midY },
                "the ring fills above the oval's middle at \(added.filter { $0.y <= mark.midY }.prefix(5))")
        #expect(friend.boundingBoxOfPath.width <= MapRowCell.side, "inside the bubble's rim")
    }

    /// ⚠️ THE FACE NEVER CHANGES (#2915, the owner on device): a ringed
    /// friend's face is exactly an un-ringed friend's, tips included — the
    /// ring only embraces it.
    @Test func aRingedFriendsFaceIsAnUnringedFriendsFace() throws {
        let bea = Self.foldCell("bea", friend: true)
        #expect(bea.showsUnseenRing && bea.isCutForFriendDome)
        let ringed = try #require(bea.debugFaceCutPath)
        #expect(ringed == MapRowCell.faceCut.cgPath, "the ring changed the face")
        bea.configure(.person(Self.favorite("bea"), isFriend: true), selected: false, unseen: false, pipeline: nil)
        bea.layoutIfNeeded()
        #expect(!bea.showsUnseenRing && bea.isCutForFriendDome)
        #expect(bea.debugFaceCutPath == ringed, "the face differs with and without the ring")
    }

    private static func favorite(_ id: String) -> MapFavorite {
        MapFavorite(profileID: ProfileID(id), title: id, handle: id)
    }

    /// A bubble as the fold draws it: a friend wears the oval there.
    private static func foldCell(_ id: String, friend: Bool) -> MapRowCell {
        let cell = MapRowCell(frame: CGRect(x: 0, y: 0, width: MapRowCell.side, height: MapRowCell.side))
        cell.configure(.person(favorite(id), isFriend: friend), selected: false, unseen: true, pipeline: nil)
        cell.layoutIfNeeded()
        return cell
    }

    // MARK: - The chips

    @Test func theChipsAreAllThenEachPlaceMostRecentFirst() {
        let lisbon = MapAuthorPost(latitude: 38.72, longitude: -9.14, publishedAt: Self.now)
        let paris1 = MapAuthorPost(latitude: 48.85, longitude: 2.35, publishedAt: Self.now.addingTimeInterval(-60))
        let paris2 = MapAuthorPost(latitude: 45.76, longitude: 4.83, publishedAt: Self.now.addingTimeInterval(-120))
        let sea = MapAuthorPost(latitude: 0, longitude: -30, publishedAt: Self.now)
        let place: (MapAuthorPost) -> (id: String, name: String)? = { post in
            switch post.longitude {
            case -9.14: ("PT", "Portugal")
            case 2.35, 4.83: ("FR", "France")
            default: nil
            }
        }
        let chips = MapRowChips.make([paris1, sea, lisbon, paris2], place: place)
        #expect(chips.map(\.label) == ["All · 4", "Portugal · 1", "France · 2"])
        #expect(chips.first?.id == MapRowChip.allID)
        #expect(MapRowChips.make([], place: place).isEmpty)
        // The bundled outlines place a post in its country.
        #expect(MapRowChips.country(of: paris1)?.id == "FR")
    }

    // MARK: - The folded row

    /// [avatar] [name over @username] [chips] [×]; the avatar opens the
    /// profile, a chip flies, the cross closes and the row comes back at its
    /// old scroll.
    @Test func theFoldedRowAndItsVerbs() throws {
        let bar = makeBar()
        var opened: [MapFavorite] = []
        var chipsTapped: [MapRowChip] = []
        var changes: [MapRowSelection?] = []
        bar.onOpenProfile = { opened.append($0) }
        bar.onChip = { chipsTapped.append($0) }
        bar.onSelectionChanged = { changes.append($0) }
        bar.debugScrollView.contentOffset = CGPoint(x: 60, y: 0)
        bar.tap(.person(ProfileID("bea")))
        let fold = bar.fold
        #expect(fold.debugNameBlock.accessibilityLabel == "Bea, @bea")
        // The danmaku's outlined letters (the owner, 2026-12-10).
        #expect(fold.debugNameBlock.subviews.allSatisfy { $0 is OutlinedLabel })
        #expect(fold.avatar.frame == fold.restingAvatarFrame)
        let posts = [MapAuthorPost(latitude: 48.85, longitude: 2.35, publishedAt: Self.now)]
        bar.setChips(MapRowChips.make(posts, place: MapRowChips.country(of:)), for: .person(ProfileID("bea")))
        #expect(fold.chips.map(\.label) == ["All · 1", "France · 1"])
        #expect(fold.lastAnnouncement == "Bea selected, 1 posts")
        fold.avatar.onTap?()
        #expect(opened.map(\.profileID) == [ProfileID("bea")])
        fold.onChip?(fold.chips[1])
        #expect(chipsTapped.map(\.id) == ["FR"])
        // VoiceOver's order: the avatar, the name, the chips, the cross.
        let elements = try #require(fold.accessibilityElements as? [NSObject])
        #expect(elements == [fold.avatar, fold.debugNameBlock, fold.debugChipsScroll, fold.debugCloseButton])
        #expect(fold.debugCloseButton.accessibilityLabel == "Close")
        bar.debugScrollView.contentOffset = .zero
        fold.onClose?()
        #expect(changes == [.person(ProfileID("bea")), nil])
        #expect(!fold.isOpen && bar.selection == nil)
        #expect(bar.debugScrollView.contentOffset.x == 60, "the row's scroll from before the fold")
    }

    /// The fold's avatar keeps the ring it wore in the row (the owner,
    /// 2026-12-09), while the selection marks them seen; it gives it back
    /// as it slides home, matching the row's bubble.
    @Test func theFoldKeepsTheRingTillItUnfolds() {
        let bar = makeBar()
        bar.tap(.person(ProfileID("ada")))
        #expect(bar.fold.avatar.showsUnseenRing)
        bar.setContent(MapRowContent(entries: bar.content.entries.map { entry in
            guard case .person(var person) = entry else { return entry }
            person.hasUnseen = false
            return .person(person)
        }))
        #expect(bar.fold.avatar.showsUnseenRing, "seen meanwhile: the fold keeps it")
        bar.fold.onClose?()
        #expect(!bar.fold.avatar.showsUnseenRing)
        bar.tap(.person(ProfileID("cy")))
        #expect(!bar.fold.avatar.showsUnseenRing, "no ring in the row, none folded")
    }

    /// A place folds the same way: [tile] [name] [Open place] [×].
    @Test func aPlaceFoldsTheSameWay() {
        let bar = makeBar()
        var places: [MapFavoritePlace] = []
        bar.onOpenPlace = { places.append($0) }
        bar.tap(.place(Self.paris.url))
        #expect(bar.fold.subject == .place(Self.paris))
        #expect(bar.fold.chips.map(\.title) == ["Open place"])
        bar.fold.onChip?(bar.fold.chips[0])
        bar.fold.avatar.onTap?()
        #expect(places == [Self.paris, Self.paris])
    }

    /// The name follows the chips leftward and fades behind the avatar; at
    /// the start's rubber band it stays glued to the avatar.
    @Test func theNameFollowsTheChipsLeftOnly() {
        #expect(MapRowFoldView.nameShift(chipsOffset: -30) == 0, "rubber band: the name stays")
        #expect(MapRowFoldView.nameShift(chipsOffset: 0) == 0)
        #expect(MapRowFoldView.nameShift(chipsOffset: 25) == 25)
        #expect(MapRowFoldView.nameAlpha(shift: 0, width: 100) == 1)
        #expect(MapRowFoldView.nameAlpha(shift: 50, width: 100) == 0.5)
        #expect(MapRowFoldView.nameAlpha(shift: 150, width: 100) == 0)
        let bar = makeBar()
        bar.tap(.person(ProfileID("ada")))
        bar.setChips(
            [MapRowChip(id: MapRowChip.allID, title: "All", posts: [])], for: .person(ProfileID("ada"))
        )
        let fold = bar.fold
        let rest = fold.debugNameBlock.frame.minX
        fold.debugChipsScroll.contentOffset = CGPoint(x: -20, y: 0)
        #expect(fold.debugNameBlock.frame.minX == rest)
        fold.debugChipsScroll.contentOffset = CGPoint(x: 20, y: 0)
        #expect(fold.debugNameBlock.frame.minX == rest - 20)
    }

    /// The first chip peeks at rest, however long the name.
    @Test func theFirstChipPeeksWhateverTheName() throws {
        let long = String(repeating: "Maximilienne ", count: 6)
        let bar = makeBar([Self.person("max", name: long, handle: "maximilienne.de.la.tour"), Self.person("ada")])
        bar.tap(.person(ProfileID("max")))
        bar.setChips(
            [MapRowChip(id: MapRowChip.allID, title: "All", posts: [])], for: .person(ProfileID("max"))
        )
        let fold = bar.fold
        let room = fold.debugChipsScroll.bounds.width
        #expect(fold.nameWidth <= room * MapRowFoldView.nameShare + 0.5)
        let first = try #require(fold.debugChipButtons.first)
        #expect(first.frame.minX < room, "the first chip shows at rest")
    }

    /// The owner's recording (2026-12-09): a grabbed chip's glass was cut at
    /// its top, a red cross stayed over the chips as the row unfolded, and
    /// the avatar showed twice during the close.
    @Test func theFoldsGlassIsNeverCutAndNothingLingers() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let bar = makeBar()
        bar.frame.origin.y = 700
        window.addSubview(bar)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        bar.layoutIfNeeded()
        let bea = ProfileID("bea")
        bar.tap(.person(bea))
        bar.setChips(
            [MapRowChip(id: MapRowChip.allID, title: "All", posts: [])], for: .person(bea)
        )
        let fold = bar.fold
        fold.layoutIfNeeded()
        // Room above and below the chips for their glass's stretch.
        let scroll = fold.debugChipsScroll.frame
        #expect(scroll.minY <= -MapRowFoldView.stretchRoom + 0.5 && scroll.maxY >= fold.bounds.height + 20)
        let chip = try #require(fold.debugChipButtons.first)
        #expect(abs(chip.frame.midY - fold.debugChipsScroll.bounds.midY) < 0.5, "the chips stay centred")
        // The close: no glyph left without its glass, and the selected cell
        // stays hidden while the fold's avatar slides back onto it.
        fold.onClose?()
        #expect(!fold.debugCloseShowsGlyph)
        #expect(fold.debugChipsHidden && fold.debugNameBlock.alpha == 0, "the name and the chips go at once")
        let cell = try #require(bar.debugCell(of: .person(bea)))
        #expect(cell.isHidden, "the row's own bubble waits for the fold's avatar")
        #expect(!fold.isHidden, "the fold's avatar is still sliding back")
    }

    // MARK: - The follower

    private struct Posts: MapAuthorPostLocating {
        var byAuthor: [ProfileID: [MapAuthorPost]] = [:]
        func posts(by author: ProfileID) async -> [MapAuthorPost] { byAuthor[author] ?? [] }
        func latestPosts(by authors: [ProfileID]) async -> [ProfileID: Date] { [:] }
    }

    /// A person's landing hands the posts over (the chips, the ring gone);
    /// a chip flies to its own posts.
    @Test func theLandingAndAChipsFlight() async {
        var landed: [(MapRowSelection, Int)] = []
        var moves: [MapRect] = []
        let ada = ProfileID("ada")
        let posts = [
            MapAuthorPost(latitude: 48.85, longitude: 2.35, publishedAt: Self.now),
            MapAuthorPost(latitude: 38.72, longitude: -9.14, publishedAt: Self.now),
        ]
        let follower = MapSelectionFollower(
            authorPosts: Posts(byAuthor: [ada: posts]),
            actions: .init(
                viewport: {
                    .init(visible: MapRect(x: 0, y: 100_000_000, width: 10_000, height: 20_000),
                          size: CGSize(width: 402, height: 874), insets: .zero)
                },
                camera: { MapCamera(centerCoordinate: .init(), centerCoordinateDistance: 1000, pitch: 0, heading: 0) },
                applyFilter: { _, _ in },
                move: { rect, _ in moves.append(rect) },
                restore: { _, _ in },
                flyToPlace: { _ in },
                revert: { _ in },
                toast: { _ in },
                landed: { landed.append(($0, $1.count)) }
            ),
            now: { Self.now }
        )
        await follower.follow(.person(ada))?.value
        #expect(landed.count == 1 && landed.first?.0 == .person(ada) && landed.first?.1 == 2)
        let before = moves.count
        follower.fly(to: [posts[1]])
        #expect(moves.count == before + 1)
        follower.fly(to: [])
        #expect(moves.count == before + 1, "no posts, no flight")
    }
}
