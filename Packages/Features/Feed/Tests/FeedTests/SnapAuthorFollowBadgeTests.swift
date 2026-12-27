import CoreModels
import DesignSystem
import PostGrid
@testable import PostSurfaces
import Testing
import UIKit
@testable import Feed

/// FOLLOW ON THE AUTHOR'S FACE (#3151): a "+" on the media page's face while
/// there is someone to follow, the face cut round it, and a name that never
/// moves for it.
@MainActor
struct SnapAuthorFollowBadgeTests {
    private static func model(name: String = "Ava Moreau") -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("ava"), authorName: name,
            metaText: "@ava · 2h", avatarURL: nil, caption: "Tried the new ramen place. Worth the queue.",
            mediaURL: URL(string: "https://example.test/p1.mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 309,
            cardMetrics: PostCardMetrics(reactions: 3, comments: 2), authorHandle: "ava"
        )
    }

    /// A media page under the default layout, in a window, its line drawn for
    /// `offer`.
    private static func page(
        _ offer: AuthorFollowOffer = .follow, width: CGFloat = 393, name: String = "Ava Moreau",
        textSize: UIContentSizeCategory = .large
    ) -> (UIWindow, SnapChromeView, SnapAuthorLineView) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        window.traitOverrides.preferredContentSizeCategory = textSize
        window.isHidden = false
        let chrome = SnapChromeView(frame: window.bounds)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.standColumn(forMedia: true)
        let model = model(name: name)
        chrome.configure(with: model)
        let line = chrome.actionColumn.authorLine
        line.setAuthor(model, pipeline: nil)
        chrome.setActionsOnAuthorLine(true)
        chrome.actionColumn.setLineActions(SnapAuthorLineActions())
        line.drawAuthorFollow(offer, animated: false)
        window.addSubview(chrome)
        chrome.layoutIfNeeded()
        return (window, chrome, line)
    }

    private static func frame(of view: UIView, in line: SnapAuthorLineView) -> CGRect {
        view.convert(view.bounds, to: line)
    }

    // MARK: - The badge

    /// 18 pt across, its centre on the face's circle, bottom right, the face
    /// cut round it with 2 pt between the two.
    @Test func theBadgeStandsOnTheFacesCircleInItsCut() throws {
        let (window, _, line) = Self.page()
        defer { window.isHidden = true }
        let face = Self.frame(of: line.face, in: line), badge = Self.frame(of: line.followBadge, in: line)
        #expect(badge.size == CGSize(width: 18, height: 18))
        let away = CGPoint(x: badge.midX - face.midX, y: badge.midY - face.midY)
        #expect(abs(hypot(away.x, away.y) - 18) < 0.5 && abs(away.x - away.y) < 0.01 && away.x > 0, "\(away)")
        let cut = try #require((line.avatarView.layer.mask as? CAShapeLayer)?.path, "the face is whole under the badge")
        let centre = CGPoint(x: badge.midX - face.minX, y: badge.midY - face.minY)
        // On the diagonal to the face's centre: 10.5 pt from the badge's
        // centre is still the gap, 12 is the face.
        func toward(_ distance: CGFloat) -> CGPoint {
            CGPoint(x: centre.x - distance * cos(.pi / 4), y: centre.y - distance * cos(.pi / 4))
        }
        #expect(!cut.contains(toward(10.5)) && cut.contains(toward(12)), "the gap is not 2 pt")
        #expect(line.followBadge.configuration?.baseBackgroundColor == Palette.primaryFill)
    }

    /// No badge for an author followed or asked, nor on the viewer's own
    /// post: the face is whole, with no mask left on it.
    @Test(arguments: [AuthorFollowOffer.following, .requested, .none])
    func noBadgeAndAWholeFaceWithNoOneToFollow(_ offer: AuthorFollowOffer) {
        let (window, _, line) = Self.page(offer)
        defer { window.isHidden = true }
        #expect(!line.face.showsBadge && line.followBadge.isHidden)
        #expect(line.avatarView.layer.mask == nil, "a face with no badge is masked")
    }

    /// The badge goes the moment the follow lands, and nothing on the line
    /// moves: during the change, after it, or on a page that never had one.
    @Test(arguments: [CGFloat(375), 440])
    func theNameStartsAtTheSamePlaceWithAndWithoutTheBadge(_ width: CGFloat) {
        let (window, chrome, line) = Self.page(width: width)
        defer { window.isHidden = true }
        func places() -> [CGRect] {
            ([line.avatarView, line.nameLabel, line.contextLine] + (line.actions?.subviews ?? []))
                .map { Self.frame(of: $0, in: line) }
        }
        let before = places()
        #expect(abs(before[1].minX - (before[0].maxX + 12)) < 0.5, "the name is not 12 pt from the face")
        line.drawAuthorFollow(.following, animated: true)
        #expect(!line.face.showsBadge && line.followBadge.alpha == 0, "the badge did not go at once")
        chrome.layoutIfNeeded()
        #expect(places() == before, "the line moved with the follow")

        let (other, _, never) = Self.page(.following, width: width)
        defer { other.isHidden = true }
        #expect(Self.frame(of: never.nameLabel, in: never) == before[1], "the name stands elsewhere on a followed author's post")
    }

    // MARK: - Touches

    /// What a touch at `point` of the line reaches on the page.
    private static func hit(_ point: CGPoint, of line: SnapAuthorLineView, on chrome: SnapChromeView) -> UIView? {
        chrome.hitTest(line.convert(point, to: chrome), with: nil)
    }

    /// Follow's limits (the owner, 2026-12-24): 40 × 39 pt round the "+", the
    /// same at the largest text size, never over the name, the line under it
    /// or the caption.
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
    func followsAreaHasOneSizeAndCoversNoText(_ textSize: UIContentSizeCategory) {
        let (window, chrome, line) = Self.page(textSize: textSize)
        defer { window.isHidden = true }
        let area = line.followTouchFrame, badge = Self.frame(of: line.followBadge, in: line)
        #expect(abs(area.width - 40) < 0.5 && abs(area.height - 39) < 0.5, "\(area)")
        #expect(area.contains(badge.insetBy(dx: -3, dy: -3)), "the area is not round the badge: \(area), \(badge)")
        let caption = line.convert(chrome.debugCaptionFrame, from: chrome)
        #expect(!area.intersects(caption.insetBy(dx: 0, dy: 0.5)), "Follow covers the caption: \(area), \(caption)")
        for view in [line.nameLabel, line.contextLine] as [UIView] {
            let words = Self.frame(of: view, in: line)
            #expect(!area.intersects(words.insetBy(dx: 0.5, dy: 0)), "Follow covers \(type(of: view))")
            #expect(Self.hit(CGPoint(x: words.minX + 1, y: words.midY), of: line, on: chrome) !== line.followBadge)
        }
    }

    /// On the badge and just outside it on every side, Follow; on the face's
    /// upper left, the profile.
    @Test func theTouchIsFollowsRoundTheBadgeAndTheProfilesAtTheUpperLeft() {
        let (window, chrome, line) = Self.page()
        defer { window.isHidden = true }
        let face = Self.frame(of: line.face, in: line), spot = Self.frame(of: line.followBadge, in: line)
        for point in [
            CGPoint(x: spot.midX, y: spot.midY), CGPoint(x: spot.minX - 3, y: spot.midY),
            CGPoint(x: spot.midX, y: spot.minY - 3), CGPoint(x: spot.maxX + 6, y: spot.midY),
            CGPoint(x: spot.midX, y: spot.maxY + 3),
        ] {
            #expect(Self.hit(point, of: line, on: chrome) === line.followBadge, "\(point) is not Follow's")
        }
        for point in [
            CGPoint(x: face.minX + 9, y: face.minY + 9), CGPoint(x: face.minX + 6, y: face.midY),
            CGPoint(x: face.midX, y: face.minY + 5),
        ] {
            #expect(Self.hit(point, of: line, on: chrome)?.isDescendant(of: line.avatarView) == true, "\(point) is not the profile's")
        }
    }

    /// ⚠️ THE MIDDLE OF THE FACE IS THE PROFILE'S, though Follow's limits hold
    /// it: on the face, each touch goes to the nearer of the two centres.
    @Test func onTheFaceTheNearerTargetTakesTheTouch() {
        let (window, chrome, line) = Self.page()
        defer { window.isHidden = true }
        let face = Self.frame(of: line.face, in: line), spot = Self.frame(of: line.followBadge, in: line)
        #expect(line.followTouchFrame.contains(CGPoint(x: face.midX, y: face.midY)), "the premise")
        /// From the face's centre, 0, to the badge's, 1.
        func between(_ share: CGFloat) -> CGPoint {
            CGPoint(x: face.midX + (spot.midX - face.midX) * share, y: face.midY + (spot.midY - face.midY) * share)
        }
        for share in [CGFloat(0), 0.45] {
            let reached = Self.hit(between(share), of: line, on: chrome)
            #expect(reached?.isDescendant(of: line.avatarView) == true, "at \(share) the profile did not open")
        }
        for share in [CGFloat(0.55), 1] {
            #expect(Self.hit(between(share), of: line, on: chrome) === line.followBadge, "at \(share) nothing followed")
        }
    }

    /// With no badge — as it goes, on a followed author's post, on the
    /// viewer's own — the whole face opens the profile.
    @Test(arguments: [AuthorFollowOffer.following, .requested, .none])
    func aFaceWithNoBadgeOpensTheProfileWhole(_ offer: AuthorFollowOffer) {
        let (window, chrome, line) = Self.page()
        defer { window.isHidden = true }
        let face = Self.frame(of: line.face, in: line), spot = Self.frame(of: line.followBadge, in: line)
        line.drawAuthorFollow(offer, animated: true)
        for point in [
            CGPoint(x: face.midX, y: face.midY), CGPoint(x: spot.midX - 2, y: spot.midY - 2),
            CGPoint(x: face.minX + 9, y: face.minY + 9),
        ] {
            #expect(Self.hit(point, of: line, on: chrome)?.isDescendant(of: line.avatarView) == true, "\(point) is not the profile's")
        }
    }

    /// The badge's tap follows; it never opens the profile, which the face's
    /// and the name's do.
    @Test func theBadgesTapFollowsAndOpensNothing() {
        let (window, _, line) = Self.page()
        defer { window.isHidden = true }
        var followed = 0, opened = 0
        line.followBadge.onFollow = { followed += 1 }
        line.onAuthorTapped = { opened += 1 }
        line.followBadge.sendActions(for: .primaryActionTriggered)
        #expect(followed == 1 && opened == 0)
        #expect(!line.followBadge.isDescendant(of: line.avatarView), "the face's tap would run with the badge's")
    }

    // MARK: - VoiceOver

    /// Follow keeps a button of its own, named, for as long as it is there.
    @Test func voiceOverKeepsAFollowButton() {
        let (window, _, line) = Self.page()
        defer { window.isHidden = true }
        // A `UIButton`, so "button" is UIKit's to say. Its traits are not read
        // here: UIKit may leave them empty with no accessibility client running.
        let follow: UIButton = line.followBadge
        #expect(follow.accessibilityLabel == "Follow Ava Moreau")
        #expect((line.accessibilityElements ?? []).contains { $0 as? UIView === line.followBadge })
        line.drawAuthorFollow(.following, animated: true)
        #expect(!(line.accessibilityElements ?? []).contains { $0 as? UIView === line.followBadge }, "Follow is read after it went")
    }
}
