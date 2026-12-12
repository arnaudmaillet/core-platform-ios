import CoreModels
import DesignSystem
import EmoteKit
import MediaCore
import MediaCoreFixtures
import MediaUI
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// The shortcut wheel's geometry contract: a full-height rail whose resting
/// window shows exactly three bubbles docked at the bottom, with the rest
/// scroll-discoverable, detent-snapped releases, a per-post deterministic
/// payload of our own animated emotes (the flight-replica identity
/// requirement), drawn on no bubble and playing only while the wheel moves.
@MainActor
struct SnapShortcutRailViewTests {
    /// A rail frame comfortably taller than the resting window, as on device
    /// (ticker top → nav bar bottom).
    private static let railHeight: CGFloat = 520

    private static func emotes(_ count: Int) -> [Emote] {
        Array(SnapShortcutRailView.reactionPool().prefix(count))
    }

    private func makeRail(symbolCount: Int = 9) -> SnapShortcutRailView {
        let rail = SnapShortcutRailView(
            frame: CGRect(x: 0, y: 0, width: 44, height: Self.railHeight)
        )
        rail.setEmotes(Self.emotes(symbolCount))
        rail.layoutIfNeeded()
        return rail
    }

    @Test func restingWindowShowsExactlyThreeIcons() {
        let rail = makeRail()
        // The top inset pads the scroll range down to the resting window,
        // docked one fade band clear of the rail's soft bottom edge…
        #expect(rail.contentInset.top
            == Self.railHeight - SnapShortcutRailView.restingWindowHeight - SnapShortcutRailView.edgeFadeLength)
        // …and the rail rests parked against it.
        #expect(rail.contentOffset.y == -rail.contentInset.top)
        #expect(rail.visibleIconCount == SnapShortcutRailView.restingIconCount)
    }

    @Test func scrollingUpRevealsTheFullColumn() {
        let rail = makeRail()
        let maxOffset = rail.contentSize.height - rail.bounds.height + rail.contentInset.bottom
        // Nine bubbles fit inside the 520pt rail, so the top clamp reveals
        // them all, bottom-aligned above the fade band.
        rail.contentOffset = CGPoint(x: 0, y: maxOffset)
        #expect(rail.visibleIconCount == 9)
    }

    @Test func sizeChurnPreservesRevealProgress() {
        let rail = makeRail()
        // The user has revealed two detents…
        let revealed = -rail.contentInset.top + 2 * SnapShortcutRailView.step
        rail.contentOffset = CGPoint(x: 0, y: revealed)
        // …then the rail's height ticks (safe-area churn, rotation). The
        // rebuild must carry the reveal progress, not stomp back to rest —
        // the stomp is the "icons abruptly vanish mid-scroll" bug.
        rail.frame.size.height = Self.railHeight - 40
        rail.layoutIfNeeded()
        #expect(rail.contentOffset.y == -rail.contentInset.top + 2 * SnapShortcutRailView.step)
        // A fresh payload, by contrast, parks back at rest.
        rail.setEmotes(Self.emotes(9))
        rail.layoutIfNeeded()
        #expect(rail.contentOffset.y == -rail.contentInset.top)
    }

    @Test func hiddenIconsAreScrollDiscoverable() {
        let rail = makeRail()
        // contentSize covers the whole column, clipped bubbles included…
        let step = SnapShortcutRailView.step
        #expect(rail.contentSize.height == 9 * SnapShortcutRailView.iconDiameter + 8 * SnapShortcutRailView.iconSpacing)
        // …and the scrollable range (rest → top clamp) is exactly the six
        // hidden bubbles' worth of travel. A zero or negative range here is
        // the "wheel is frozen" regression.
        let maxOffset = rail.contentSize.height - rail.bounds.height + rail.contentInset.bottom
        let travel = maxOffset - (-rail.contentInset.top)
        #expect(travel == 6 * step)
        // The wheel always rubber-bands, even below the scrollability line.
        #expect(rail.alwaysBounceVertical)
    }

    @Test func payloadOutnumbersTheRestingWindow() {
        // The wheel ships more shortcuts than the resting window shows —
        // otherwise there is nothing to discover and the rail reads dead.
        let pool = SnapShortcutRailView.reactionPool()
        #expect(pool.count >= 9)
        #expect(pool.count > SnapShortcutRailView.restingIconCount)
    }

    /// The shortcuts are OUR animated emotes — every id resolves in the
    /// catalogue — not SF Symbols. Noto only (#2099): the house laugh, blush
    /// and LMAO sticker gave their slots to 😆 😳 🤣.
    @Test func payloadIsOurAnimatedReactions() {
        let pool = SnapShortcutRailView.reactionPool()
        #expect(pool.map(\.id) == SnapShortcutRailView.reactionIDs, "every reaction ships in the catalogue")
        #expect(Array(pool.prefix(3).map(\.id)) == ["noto:1f606", "noto:1f633", "noto:1f923"])
        for emote in pool {
            guard case .noto = emote.source else {
                Issue.record("\(emote.id) is not a Noto emote")
                continue
            }
            #expect(emote.section != .house, "\(emote.id) is a house emote")
        }
        let rail = makeRail()
        let icons = rail.subviews.compactMap { $0 as? UIButton }
        #expect(icons.count == 9)
        #expect(icons.allSatisfy { $0.configuration?.image == nil }, "no symbol")
        // Custom, not configured (#2126): a configuration builds a background
        // the shortcut never shows, in the opening tap's turn.
        #expect(icons.allSatisfy { $0.configuration == nil && $0.buttonType == .custom })
        #expect(icons.allSatisfy { $0.subviews.contains { $0 is EmoteTileView } })
        // The emote is exactly the shortcut's box, not grown past it.
        for icon in icons {
            let tile = icon.subviews.compactMap { $0 as? EmoteTileView }.first
            #expect(tile?.frame == icon.bounds)
            #expect(icon.bounds.size == CGSize(width: SnapShortcutRailView.iconDiameter,
                                               height: SnapShortcutRailView.iconDiameter))
        }
    }

    /// ⚠️ 28pt SHORTCUTS (asked 2026-10-02: smaller than the 36pt bar bubble
    /// they were), every one of them, and the flight replica — another rail
    /// built from the same post — lays them out on exactly the same frames.
    @Test func shortcutsAre28ptAndTheReplicaMatches() {
        #expect(SnapShortcutRailView.iconDiameter == 28)
        #expect(SnapShortcutRailView.step == 28 + SnapShortcutRailView.iconSpacing)
        let id = PostID("p-rail")
        func rail() -> SnapShortcutRailView {
            let rail = SnapShortcutRailView(frame: CGRect(x: 0, y: 0, width: 44, height: Self.railHeight))
            rail.setEmotes(SnapShortcutRailView.payload(for: id))
            rail.layoutIfNeeded()
            return rail
        }
        let live = rail()
        let replica = rail()
        let liveIcons = live.subviews.compactMap { $0 as? UIButton }
        #expect(liveIcons.count == SnapShortcutRailView.reactionIDs.count)
        for icon in liveIcons {
            #expect(icon.bounds.size == CGSize(width: 28, height: 28))
            // Centred on the rail's width (the like bubble's), as before.
            #expect(abs(icon.center.x - live.bounds.midX) < 0.5)
        }
        #expect(liveIcons.map(\.frame) == replica.subviews.compactMap { $0 as? UIButton }.map(\.frame))
        #expect(live.contentInset == replica.contentInset)
        #expect(live.contentOffset == replica.contentOffset)
    }

    /// No bubble: nothing is painted behind an emote.
    @Test func shortcutsHaveNoBackground() {
        let rail = makeRail()
        for icon in rail.subviews.compactMap({ $0 as? UIButton }) {
            #expect(icon.layer.backgroundColor == nil || icon.layer.backgroundColor?.alpha == 0)
            #expect(icon.backgroundColor == nil || icon.backgroundColor == .clear)
            #expect((icon.configuration?.background.backgroundColor ?? .clear).cgColor.alpha == 0)
            #expect(icon.configuration?.background.visualEffect == nil)
            let tile = icon.subviews.compactMap { $0 as? EmoteTileView }.first
            #expect(tile?.backgroundColor == .clear)
        }
    }

    /// On screen, only the shortcuts inside the window are dressed — still at
    /// rest; they play from a drag's start to the end of its glide, and a
    /// stop stills them again. Off screen, nothing is dressed.
    @Test func shownShortcutsPlayOnlyWhileTheWheelScrolls() throws {
        let rail = makeRail()
        #expect(rail.displayedTiles.isEmpty, "off a window, nothing asks for art")

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: Self.railHeight))
        window.isHidden = false
        window.addSubview(rail)
        defer {
            rail.reset()
            rail.removeFromSuperview()
            window.isHidden = true
        }
        rail.layoutIfNeeded()
        let resting = rail.displayedTiles
        try #require(!resting.isEmpty)
        #expect(resting.count <= SnapShortcutRailView.restingIconCount + 1,
                "\(resting.count): the resting window (and the one dissolving below it), not the payload")
        #expect(resting.allSatisfy { $0.emote != nil && !$0.isPlaying }, "at rest, still")

        rail.scrollViewWillBeginDragging(rail)
        #expect(rail.isScrolling)
        #expect(rail.displayedTiles.allSatisfy { $0.isPlaying }, "the drag starts every shown shortcut")
        // Revealing the column brings the rest in, playing.
        rail.contentOffset = CGPoint(x: 0, y: rail.contentSize.height - rail.bounds.height + rail.contentInset.bottom)
        rail.layoutIfNeeded()
        #expect(rail.displayedTiles.count > resting.count)
        #expect(rail.displayedTiles.allSatisfy { $0.isPlaying })

        rail.scrollViewDidEndDragging(rail, willDecelerate: true)
        #expect(rail.displayedTiles.allSatisfy { $0.isPlaying }, "the glide still plays")
        rail.scrollViewDidEndDecelerating(rail)
        #expect(!rail.isScrolling)
        #expect(rail.displayedTiles.allSatisfy { !$0.isPlaying }, "stopped, nothing plays")

        rail.removeFromSuperview()
        #expect(rail.displayedTiles.isEmpty, "taken off screen, the art goes")
    }

    @Test func emptyPayloadHidesTheRail() {
        let rail = makeRail()
        #expect(rail.isHidden == false)
        rail.reset()
        #expect(rail.isHidden == true)
        #expect(rail.visibleIconCount == 0)
    }

    @Test func releasesSnapToTheStepGrid() {
        let step = SnapShortcutRailView.step
        let rest: CGFloat = -388 // arbitrary rest offset
        let max: CGFloat = -100

        // In-range proposals round to the nearest detent…
        #expect(SnapShortcutRailView.snappedTarget(
            proposed: rest + 1.4 * step, restOffset: rest, step: step, maxOffset: max
        ) == rest + step)
        #expect(SnapShortcutRailView.snappedTarget(
            proposed: rest + 1.6 * step, restOffset: rest, step: step, maxOffset: max
        ) == rest + 2 * step)
        // …and rounding can never escape the scrollable range.
        #expect(SnapShortcutRailView.snappedTarget(
            proposed: rest - step, restOffset: rest, step: step, maxOffset: max
        ) == rest)
        #expect(SnapShortcutRailView.snappedTarget(
            proposed: 0, restOffset: rest, step: step, maxOffset: max
        ) == max)
    }

    @Test func edgeFlicksAreLeftToTheNativeSpring() {
        let rail = makeRail()
        #expect(rail.bounces)
        #expect(rail.alwaysBounceVertical)
        #expect(rail.decelerationRate == .fast)

        let restOffset = -rail.contentInset.top
        let maxOffset = rail.contentSize.height - rail.bounds.height + rail.contentInset.bottom

        // A proposal past either boundary is an edge flick: the delegate
        // must not touch it — handing UIKit a boundary-clamped target kills
        // the overshoot spring and the edge reads as a hard wall.
        var pastTop = CGPoint(x: 0, y: maxOffset + 120)
        rail.scrollViewWillEndDragging(rail, withVelocity: CGPoint(x: 0, y: 2), targetContentOffset: &pastTop)
        #expect(pastTop.y == maxOffset + 120)
        var pastRest = CGPoint(x: 0, y: restOffset - 80)
        rail.scrollViewWillEndDragging(rail, withVelocity: CGPoint(x: 0, y: -2), targetContentOffset: &pastRest)
        #expect(pastRest.y == restOffset - 80)

        // In-range releases still settle on the detent grid.
        var inRange = CGPoint(x: 0, y: restOffset + 1.4 * SnapShortcutRailView.step)
        rail.scrollViewWillEndDragging(rail, withVelocity: .zero, targetContentOffset: &inRange)
        #expect(inRange.y == restOffset + SnapShortcutRailView.step)
    }

    @Test func railGestureSuspendsAncestorScrollingUntilSettle() {
        let rail = makeRail()
        let pager = UIScrollView()
        pager.addSubview(rail)

        // Gesture arbitration can't stop UIKit's overscroll chaining (it
        // writes the ancestor's offset directly, no recognizer involved) —
        // the pager is suspended for the gesture's whole span instead.
        rail.scrollViewWillBeginDragging(rail)
        #expect(pager.isScrollEnabled == false)
        // Release into deceleration: still the rail's gesture — stay locked.
        rail.scrollViewDidEndDragging(rail, willDecelerate: true)
        #expect(pager.isScrollEnabled == false)
        rail.scrollViewDidEndDecelerating(rail)
        #expect(pager.isScrollEnabled == true)

        // A dead-stop release thaws immediately.
        rail.scrollViewWillBeginDragging(rail)
        rail.scrollViewDidEndDragging(rail, willDecelerate: false)
        #expect(pager.isScrollEnabled == true)

        // Teardown mid-gesture (cell recycle) can never strand the feed.
        rail.scrollViewWillBeginDragging(rail)
        #expect(pager.isScrollEnabled == false)
        rail.reset()
        #expect(pager.isScrollEnabled == true)
    }

    @Test func swipesWinOverBubblePressStates() {
        let rail = makeRail()
        // Un-delayed content touches (`delaysContentTouches = false`) need
        // both cancellation halves, or a finger landing on a bubble locks
        // the wheel for the whole press: the rail may cancel content
        // touches, and specifically may cancel a UIControl's.
        #expect(rail.canCancelContentTouches)
        #expect(rail.touchesShouldCancel(in: UIButton()) == true)
    }

    @Test func pagerDeclinesTouchesBornInTheRail() {
        // The geometric divorce: anything hit-tested inside touch-owning
        // territory (a rail bubble, a gap between bubbles, the rail itself,
        // the engaged comments container's rows) claims the touch — the
        // feed's recognizers must decline it. Anything else (media,
        // caption, chrome) is the pager's.
        let rail = makeRail()
        let bubble = UIButton()
        rail.addSubview(bubble)
        #expect(SnapFeedCollectionView.claimsTouches(rail) == true)
        #expect(SnapFeedCollectionView.claimsTouches(bubble) == true)
        // The fixed compose "+" is rail territory too (chrome sibling, so
        // the walk-up can't find the rail — its class is the marker).
        #expect(SnapFeedCollectionView.claimsTouches(SnapRailBoostButton()) == true)
        // The comments container is the engagement's scroll territory: the
        // list's drags stay inner (edge bounces rubber-band, never page) —
        // EXCEPT the composer band, which forwards its drags to the pager
        // (the swipe exit) even though it descends from the container.
        let comments = SnapCommentsContainerView()
        let innerRow = UIView()
        comments.addSubview(innerRow)
        let inputBar = CommentsInputBar()
        comments.addSubview(inputBar)
        let insideInput = UIView()
        inputBar.addSubview(insideInput)
        #expect(SnapFeedCollectionView.claimsTouches(comments) == true)
        #expect(SnapFeedCollectionView.claimsTouches(innerRow) == true)
        #expect(SnapFeedCollectionView.claimsTouches(inputBar) == false)
        #expect(SnapFeedCollectionView.claimsTouches(insideInput) == false)
        let caption = UILabel()
        #expect(SnapFeedCollectionView.claimsTouches(caption) == false)
        // A page showing only its stand-in (#2855): no list, no drive — the
        // pager's, or a swipe on it is nobody's.
        let standingIn = SnapCommentsContainerView()
        standingIn.addSubview(RestingCommentsPlaceholderView(
            model: FeedItemDisplayModel(
                id: PostID("t"), authorID: ProfileID("a"), authorName: "Ava", metaText: "", avatarURL: nil,
                caption: "Text", mediaURL: nil, mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 0
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), safeAreaTop: 59
        ))
        #expect(SnapFeedCollectionView.claimsTouches(standingIn) == false, "a stand-in's container took the swipe")
    }

    /// ONE order on every post (#2004, the owner 2026-11-01): it was
    /// shuffled per post id since #47. The live cell and its flight replica
    /// agree by construction.
    @Test func thePayloadIsTheSameOrderOnEveryPost() {
        let one = SnapShortcutRailView.payload(for: PostID("0198c5f2-1111-7000-8000-000000000001"))
        let other = SnapShortcutRailView.payload(for: PostID("post-0042"))
        #expect(one.map(\.id) == other.map(\.id))
        #expect(one.map(\.id) == SnapShortcutRailView.reactionPool().map(\.id), "not the pool's own order")
        #expect(Set(one.map(\.id)).count == SnapShortcutRailView.reactionPool().count)
    }

    /// The chrome-level contract this feature is really about: the rail owns
    /// the trailing column (ticker top → nav bar) and the subtitle zone's
    /// slot stops short of it instead of running the full width.
    @Test func chromeReservesTheTrailingColumnForTheRail() throws {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("post-1"),
            authorID: ProfileID("profile-1"),
            authorName: "Ana",
            metaText: "@ana · 3m",
            avatarURL: nil,
            caption: "caption",
            mediaURL: URL(string: "mock://media/1"),
            mediaKind: .image,
            thumbnailURL: nil,
            audioText: nil
        ))
        chrome.layoutIfNeeded()

        let rail = chrome.debugShortcutRail
        let subtitle = try #require(chrome.subviews.compactMap { $0 as? SnapSubtitleView }.first)
        let ticker = try #require(chrome.subviews.compactMap { $0 as? SnapCommentTickerView }.first)

        // Trailing column: as wide as the ticker band is TALL (the square
        // contract), Spacing.md off the margin, where it always stood (the
        // owner, 2026-10-22) (no window → zero safe area → margins guide ==
        // bounds).
        #expect(rail.frame.width == ticker.frame.height)
        #expect(rail.frame.maxX == 390 - Spacing.md)
        // Vertical span: under the nav bar down THROUGH the ticker band —
        // the wheel's bubbles overlap the band on the glass pedestal. The
        // top sits at base clearance PLUS the sub-step excess the chrome
        // absorbs to grid-align the headroom (always less than one step).
        #expect(rail.frame.minY >= Spacing.sm)
        #expect(rail.frame.minY - Spacing.sm < SnapShortcutRailView.step)
        // …to the band's SEAT (2026-10-16), the like pill's square: the band
        // itself rides the stream.
        #expect(abs(rail.frame.maxY - (chrome.debugFrame(of: chrome.debugBoostButton).minY + ticker.frame.height)) < 0.5)
        // The subtitle zone stops short of the rail — the width reduction.
        #expect(subtitle.frame.maxX == rail.frame.minX - Spacing.md)
        // A media post shows its wheel.
        #expect(rail.isHidden == false)

        // The fixed "+" anchor is the overlap zone's ONLY layer (the old
        // frosted chip is gone): a Liquid Glass circle whose box fills
        // 100% of the square — width == height == the band's height —
        // sitting ABOVE the rail (a chrome sibling; it never scrolls).
        let compose = try #require((chrome.debugBoostButton as? SnapRailBoostButton))
        // No bare effect view in the overlap zone — the frosted chip that used
        // to sit there is gone and must not come back.
        //
        // ⚠️ The exclusion this used to carry is gone with its subject: the
        // page indicator was a `UIVisualEffectView` subclass floating above the
        // ticker, and it is a plain strip under the caption now
        // (`SnapMediaPageBarView`). So the assertion is the flat one again —
        // NO effect view in the chrome at all — which is stronger than the
        // filtered version it replaces.
        #expect(chrome.subviews.compactMap { $0 as? UIVisualEffectView }.isEmpty)
        // The like PILL (#669): the band's width, its top on the band's, as
        // tall as the column above the sound bubble lets it be.
        #expect(abs(compose.frame.height - SnapActionColumn.likePillHeight) < 0.34, "a pixel of snapping at most")
        #expect(abs(chrome.debugFrame(of: compose).maxX - rail.frame.maxX) < 0.01)
        #expect(abs(compose.frame.width - ticker.frame.height) < 0.01)
        #expect(compose.configuration?.cornerStyle == .capsule)
        let order = chrome.subviews
        // The anchor is the action column's, in its own layer ABOVE every
        // part of the chrome (#695) — inside the column's glass (#1872).
        let column = try #require(
            sequence(first: compose as UIView, next: \.superview).first { $0 is SnapActionColumnLayer && $0.superview === chrome }
        )
        #expect(try #require(order.firstIndex(of: ticker)) < #require(order.firstIndex(of: column)))
        // The wheel rides that layer, ABOVE the column's glass (#1872): its
        // emotes pass over the capsule, which is the glass's.
        let layers = column.subviews
        #expect(try #require(layers.firstIndex { $0 === chrome.debugGlassColumn })
            < #require(layers.firstIndex { rail.isDescendant(of: $0) }))
        #expect(rail.bottomReservedInset == ticker.frame.height)

        // The band stops md short of the rail, like the stream, and its
        // trailing end FADES rather than being cut round (2026-10-16): there
        // is no glass beside it to nest in. Leading stays full-bleed.
        #expect(abs(ticker.frame.maxX - (rail.frame.minX - Spacing.md)) < 0.01)
        #expect(ticker.frame.minX == 0)
        #expect(ticker.clipsToBounds)
        #expect(ticker.layer.cornerRadius == 0)
        #expect(ticker.layer.mask is CAGradientLayer)

        // Grid-aligned headroom: the chrome absorbs sub-step excess into
        // the rail's top constant so `contentInset.top` is a whole number
        // of detents — the invariant that makes settled top-exits pure
        // (tolerance: frames pixel-align to the 3x grid).
        let remainder = rail.contentInset.top.truncatingRemainder(dividingBy: SnapShortcutRailView.step)
        #expect(remainder < 0.34 || remainder > SnapShortcutRailView.step - 0.34)
    }

    /// STRUCTURAL SYMMETRY: the reactions rail and its "+" sit at the EXACT
    /// same coordinates whether the post carries media or is text-only. The
    /// caption floor reserves the two-line box on every format, so the
    /// engagement corner never depends on the caption's (collapsed, on text)
    /// height — and the "+" is lifted clear of the caption box, never sinking
    /// into the input bar below it.
    @Test func railAndComposeAreFormatAgnostic() throws {
        func corner(mediaURL: URL?) throws -> (rail: CGRect, compose: CGRect, sound: CGRect) {
            let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 34, right: 0))
            chrome.configure(with: FeedItemDisplayModel(
                id: PostID("post-1"), authorID: ProfileID("profile-1"),
                authorName: "Ana", metaText: "@ana · 3m", avatarURL: nil,
                caption: "A caption long enough to fill both of its lines beside the reserved floor.",
                mediaURL: mediaURL, mediaKind: .image, thumbnailURL: nil, audioText: nil
            ))
            chrome.layoutIfNeeded()
            let rail = chrome.debugShortcutRail
            let compose = try #require((chrome.debugBoostButton as? SnapRailBoostButton))
            // The sound's STATION: a page with no sound face stands no
            // bubble there (#1872), and the pill clears the station either way.
            return (rail.frame, chrome.debugFrame(of: compose), chrome.debugSoundStationFrame)
        }
        let media = try corner(mediaURL: URL(string: "mock://media/1"))
        let text = try corner(mediaURL: nil)

        // One unified anchor across formats, a media page's standing the
        // column's lift higher at rest, on the caption's line (#2326): the
        // same "+", the rail's bottom on it.
        let lift = SnapChromeGeometry.columnLineLift()
        #expect(SnapActionColumnLayoutTests.same(media.compose.offsetBy(dx: 0, dy: lift), text.compose))
        #expect(media.rail.minX == text.rail.minX && media.rail.width == text.rail.width)
        #expect(abs(text.rail.maxY - media.rail.maxY - lift) < 0.5)

        // Collision guard: the pill's bottom stands one gap over the sound
        // bubble's station (#680), on every format, so it never reaches the
        // input bar docked below a text page.
        for corner in [media, text] {
            #expect(abs(corner.sound.minY - corner.compose.maxY - SnapActionColumn.gap) < 0.5)
        }
    }

    @Test func topExitInterpolationIsPureOnTheDetentGrid() {
        // A rail whose headroom IS grid-aligned (the chrome's invariant):
        // the resting window + the fade + 6 detents of headroom.
        let height = SnapShortcutRailView.restingWindowHeight + SnapShortcutRailView.edgeFadeLength
            + 6 * SnapShortcutRailView.step
        let rail = SnapShortcutRailView(frame: CGRect(x: 0, y: 0, width: 44, height: height))
        rail.setEmotes(Self.emotes(9))
        rail.layoutIfNeeded()
        let icons = rail.subviews.compactMap { $0 as? UIButton }.sorted { $0.center.y < $1.center.y }

        // At rest: every emote is full-size and fully opaque.
        #expect(icons.allSatisfy { $0.alpha == 1 })
        #expect(icons.allSatisfy { $0.transform == .identity })

        // Fully revealed (the top clamp, a settled detent): the exiting
        // emote is COMPLETELY collapsed, its successor perfectly at rest —
        // no half state can survive a settle.
        rail.contentOffset = CGPoint(x: 0, y: rail.contentSize.height - rail.bounds.height + rail.contentInset.bottom)
        rail.layoutIfNeeded()
        #expect(icons[0].alpha == 0)
        #expect(icons[1].alpha == 1)
        #expect(icons[1].transform == .identity)

        // Mid-drag between detents: smooth interpolation (half a step in
        // the exit zone = half faded, scale halfway to the floor).
        rail.contentOffset.y -= SnapShortcutRailView.step / 2
        rail.layoutIfNeeded()
        #expect(abs(icons[0].alpha - 0.5) < 0.01)
        let expectedScale = SnapShortcutRailView.exitScaleFloor + (1 - SnapShortcutRailView.exitScaleFloor) * 0.5
        #expect(abs(icons[0].transform.a - expectedScale) < 0.01)
    }

    @Test func edgeMaskCoversTheVisibleWindowFromTheFirstLayout() throws {
        let rail = makeRail()
        rail.bottomReservedInset = 45
        rail.layoutIfNeeded()
        // The fade mask must frame the VISIBLE window — bounds at the rest
        // offset — on the FIRST layout, not content-zero. A stale origin
        // maps the reserved "+" strip onto the wrong content slice, and
        // the overflow bubble renders opaque on the button until the first
        // scroll re-lays the mask ("icons above the + on first frame").
        let mask = try #require(rail.layer.mask as? CAGradientLayer)
        #expect(mask.frame.origin.y == rail.contentOffset.y)
        #expect(mask.frame.height == rail.bounds.height)
        // And the strip is fully masked out at the bottom: the last color
        // stop (clear) sits one reserved-strip above the bottom edge.
        let lastStop = try #require(mask.locations?.last).doubleValue
        #expect(abs(lastStop - (1 - 45 / Self.railHeight)) < 0.001)
    }

    @Test func reservedBottomStripKeepsSettlesClearOfTheComposeSquare() {
        let rail = makeRail()
        rail.bottomReservedInset = 45
        rail.layoutIfNeeded()
        // The resting window rises by the reserved strip…
        #expect(rail.contentInset.top
            == Self.railHeight - SnapShortcutRailView.restingWindowHeight - SnapShortcutRailView.edgeFadeLength - 45)
        #expect(rail.contentOffset.y == -rail.contentInset.top)
        #expect(rail.visibleIconCount == SnapShortcutRailView.restingIconCount)
        // …and the top clamp's bottom alignment clears it too.
        let maxOffset = rail.contentSize.height - rail.bounds.height + rail.contentInset.bottom
        #expect(rail.contentInset.bottom == 45 + SnapShortcutRailView.edgeFadeLength)
        // Travel stays exactly the hidden bubbles' worth — the strip
        // shifts both endpoints, never the range.
        #expect(maxOffset - (-rail.contentInset.top) == 6 * SnapShortcutRailView.step)
    }

    @Test func bandHeightIsAuthoritativeOverTheAnchor() throws {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("post-4"),
            authorID: ProfileID("profile-1"),
            authorName: "Ana",
            metaText: "@ana · 3m",
            avatarURL: nil,
            caption: "caption",
            mediaURL: URL(string: "mock://media/4"),
            mediaKind: .image,
            thumbnailURL: nil,
            audioText: nil
        ))
        chrome.layoutIfNeeded()
        let ticker = try #require(chrome.subviews.compactMap { $0 as? SnapCommentTickerView }.first)
        let compose = try #require((chrome.debugBoostButton as? SnapRailBoostButton))

        // One-directional height authority: the band resolves to exactly
        // its intrinsic (type-metric) height — the anchor pinned to its
        // edges can neither squeeze nor stretch it — and the system is
        // UNAMBIGUOUS (two competing 750-priority intrinsic sizes joined
        // by equality constraints once resolved either way per pass: the
        // height jitter).
        #expect(ticker.frame.height == ticker.intrinsicContentSize.height)
        #expect(ticker.hasAmbiguousLayout == false)
        #expect(compose.hasAmbiguousLayout == false)
        #expect(ticker.contentHuggingPriority(for: .vertical) == .required)
        #expect(ticker.contentCompressionResistancePriority(for: .vertical) == .required)
        #expect(compose.contentHuggingPriority(for: .vertical) == UILayoutPriority(1))
        #expect(compose.contentCompressionResistancePriority(for: .vertical) == UILayoutPriority(1))
    }

    /// The "+" is FORMAT-scoped, not stream-scoped: every media page owns it
    /// from `configure`, before any stream exists and whatever the stream
    /// later turns out to hold. It used to mirror the ticker's hidden state,
    /// which took the anchor away on exactly the pages that needed it most —
    /// zero-comment posts, the sparse seed, and every page under Reduce
    /// Motion.
    @Test func composeAnchorIsPresentOnEveryMediaPageRegardlessOfStream() throws {
        func chrome(mediaURL: URL?) -> SnapChromeView {
            let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            chrome.configure(with: FeedItemDisplayModel(
                id: PostID("post-3"),
                authorID: ProfileID("profile-1"),
                authorName: "Ana",
                metaText: "@ana · 3m",
                avatarURL: nil,
                caption: "caption",
                mediaURL: mediaURL,
                mediaKind: .image,
                thumbnailURL: nil,
                audioText: nil
            ))
            return chrome
        }
        func anchor(in chrome: SnapChromeView) throws -> SnapRailBoostButton {
            try #require((chrome.debugBoostButton as? SnapRailBoostButton))
        }

        // Configured, nothing loaded: the anchor is already there.
        let media = chrome(mediaURL: URL(string: "mock://media/3"))
        let compose = try anchor(in: media)
        #expect(compose.isHidden == false)

        // Every stream shape a media page can reach keeps it: unloaded,
        // known-zero, gated-but-nonzero (no band), and a full band.
        for streams: FeedViewModel.CommentStreams in [
            .empty,
            FeedViewModel.CommentStreams(reactions: [], subtitles: [], commentCount: 0),
            FeedViewModel.CommentStreams(reactions: [], subtitles: [], commentCount: 2),
            FeedViewModel.CommentStreams(
                reactions: (0..<8).map { TickerCommentModel(id: "c\($0)", text: "fire \($0)") },
                subtitles: [],
                commentCount: 8
            ),
        ] {
            media.updateCommentStreams(streams)
            #expect(compose.isHidden == false)
        }

        // Text-only pages wear it too (#695): their composer only reserves
        // the column's room, so the page's anchor is the one drawn.
        let text = chrome(mediaURL: nil)
        #expect(try anchor(in: text).isHidden == false)

        // Reuse hands the next post a clean slate; configure re-establishes.
        media.reset()
        #expect(compose.isHidden == true)
    }

    @Test func railTopTracksSettledMarginsButFreezesThroughFlightChurn() throws {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let rail = chrome.debugShortcutRail

        // A settled top margin (status bar + nav bar) flows into the rail's
        // cell-relative top (plus the sub-step grid-alignment excess)…
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 34, right: 0))
        chrome.layoutIfNeeded()
        let settledMinY = rail.frame.minY
        #expect(settledMinY >= 103 + Spacing.sm)
        #expect(settledMinY - (103 + Spacing.sm) < SnapShortcutRailView.step)

        // …but mid-flight safe-area churn (insets far past any real nav
        // clearance, re-propagated while the cell rides a transition) is
        // rejected: the rail's frame holds still so icons ride the page
        // instead of drifting toward the screen's safe boundary.
        chrome.setFixedInsets(UIEdgeInsets(top: 420, left: 0, bottom: 34, right: 0))
        chrome.layoutIfNeeded()
        #expect(rail.frame.minY == settledMinY)
    }

    @Test func cellFreezesChromeToPushedBarThresholds() throws {
        let cell = SnapFeedCell(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        // The feed VC pushes the SCREEN's header/footer thresholds (its own
        // safe-area insets); the cell freezes its chrome to them, ending
        // ambient safe-area tracking — a moving cell's ambient insets
        // re-derive every transition frame and must not bound the zone.
        cell.applyChromeInsets(UIEdgeInsets(top: 116, left: 0, bottom: 83, right: 0))
        let chrome = try #require(Optional(cell.debugChrome))
        #expect(chrome.layoutMargins.top == 116)
        // The screen's footer, plus the breath every feed stands on (#1722).
        #expect(chrome.layoutMargins.bottom == 83 + SnapActionColumn.bottomBreath)
        #expect(chrome.insetsLayoutMarginsFromSafeArea == false)
    }

    /// The reactions rail is FORMAT-AGNOSTIC chrome — it is seeded on a
    /// text-only post exactly as on media. The media danmaku surfaces
    /// (ticker, subtitle) drop for text; the rail stays.
    ///
    /// What it is NOT is state-agnostic: see
    /// `commentsEngagementFadesTheRailAndItsAnchor` below.
    @Test func textOnlyPostsKeepTheReactionsRail() throws {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("post-2"),
            authorID: ProfileID("profile-1"),
            authorName: "Ana",
            metaText: "@ana · 3m",
            avatarURL: nil,
            caption: "text-only thought",
            mediaURL: nil,
            mediaKind: .image,
            thumbnailURL: nil,
            audioText: nil
        ))
        chrome.layoutIfNeeded()
        let rail = chrome.debugShortcutRail
        #expect(rail.isHidden == false)
    }

    /// The comments layout owns the FULL width: engaging fades the rail and
    /// its "+" anchor out with the rest of the page chrome, and disengaging
    /// brings them back. The rail used to be the one survivor, floating over
    /// the comment list in a column the stream had to inset around.
    @Test func commentsEngagementFadesTheRailAndItsAnchor() throws {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("post-1"),
            authorID: ProfileID("profile-1"),
            authorName: "Ana",
            metaText: "@ana · 3m",
            avatarURL: nil,
            caption: "a photo",
            mediaURL: URL(string: "https://example.com/a.jpg"),
            mediaKind: .image,
            thumbnailURL: nil,
            audioText: nil
        ))
        chrome.layoutIfNeeded()
        let rail = chrome.debugShortcutRail
        let anchor = try #require((chrome.debugBoostButton as? SnapRailBoostButton))

        // ONE FADED LAYER: the chrome's own alpha carries every surface it
        // owns, so the rail keeps alpha 1 and inherits. The anchor is the
        // action column's (#695): its own alpha never moves — a chrome that
        // is not mounted in a cell carries the column with it, one that is
        // leaves it on screen (`SnapSharedColumnTests`).
        chrome.setCommentsEngaged(true)
        #expect(chrome.alpha == 0)
        #expect(rail.alpha == 1)
        #expect(anchor.alpha == 1)

        chrome.setCommentsEngaged(false)
        #expect(chrome.alpha == 1)
        #expect(rail.alpha == 1)
        #expect(anchor.alpha == 1)
    }

    /// The interactive pull-down brings the column back UNDER THE FINGER,
    /// in step with everything else the progress drives — not in a jump at
    /// the end of the gesture.
    @Test func railFadesProportionallyWithPullDownProgress() throws {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.layoutIfNeeded()
        let rail = chrome.debugShortcutRail

        chrome.setCommentsEngagedProgress(0.5)
        #expect(abs(chrome.alpha - 0.5) < 0.001)
    }
}

/// ⚠️ THE SHORTCUTS SIT OUT A FLIGHT (the owner, 2026-10-15, on a device):
/// the page's wheel grew in from its corner under the zoom and showed twice.
@MainActor
struct SnapShortcutRailFlightTests {
    private func hostedRail() -> (SnapShortcutRailView, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.isHidden = false
        let rail = SnapShortcutRailView(frame: CGRect(x: 340, y: 100, width: 44, height: 520))
        rail.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)))
        window.addSubview(rail)
        rail.layoutIfNeeded()
        return (rail, window)
    }

    /// The same page configured again with the same shortcuts changes
    /// nothing: its tiles — and a loop being finished — stay (#2004). A new
    /// set replaces them.
    @Test func anIdenticalPayloadKeepsTheTiles() {
        let (rail, window) = hostedRail()
        defer { window.isHidden = true }
        let before = rail.displayedTiles
        #expect(!before.isEmpty)
        rail.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)), keepingIfUnchanged: true)
        #expect(rail.displayedTiles.elementsEqual(before, by: ===), "the same shortcuts were rebuilt")
        rail.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)))
        rail.layoutIfNeeded()
        #expect(!rail.displayedTiles.elementsEqual(before, by: ===), "a new post kept the old tiles")
    }

    /// Every shortcut's loop finishes, however long (#2004): the rail's
    /// tiles carry no finish cap; a tile anywhere else keeps it.
    @Test func theRailsTilesFinishEveryLoop() {
        let (rail, window) = hostedRail()
        defer { window.isHidden = true }
        #expect(rail.displayedTiles.allSatisfy { $0.finishWait == nil })
        #expect(EmoteTileView().finishWait == AnimatedIconView.maxFinishWait)
    }

    @Test func aFlightInItsWindowHidesTheShortcutsUntilItLands() {
        let (rail, window) = hostedRail()
        defer { window.isHidden = true }
        #expect(!rail.debugConcealedForFlight)

        let elsewhere = FlightActivity.begin(in: UIWindow(frame: window.frame))
        #expect(!rail.debugConcealedForFlight, "another window's flight hid this wheel")
        elsewhere.release()

        let flight = FlightActivity.begin(in: window)
        #expect(rail.debugConcealedForFlight, "the shortcuts flew with the page")
        flight.release()
        #expect(!rail.debugConcealedForFlight, "the shortcuts did not come back at the landing")
    }

    /// Arriving, the top shortcut waits longest; leaving, it goes first
    /// (the owner, 2026-10-15).
    @Test func theStaggerRunsBottomUpInAndTopDownOut() {
        let step = SnapShortcutRailView.staggerStep
        #expect(SnapShortcutRailView.staggerDelays(count: 3, entering: true) == [2 * step, step, 0])
        #expect(SnapShortcutRailView.staggerDelays(count: 3, entering: false) == [0, step, 2 * step])
        #expect(SnapShortcutRailView.staggerDelays(count: 0, entering: true).isEmpty)
    }

    /// A grab over a shown wheel sends the shortcuts out, animated (#1236);
    /// the landing brings them back AT ONCE, with no bounce (#2004): the
    /// replica showed them still all through the flight.
    @Test func aFlightSendsTheShownShortcutsOutAndTheLandingBringsThemBackAtOnce() {
        let (rail, window) = hostedRail()
        defer { window.isHidden = true }
        let layers = rail.debugDressedTileLayers
        #expect(!layers.isEmpty, "precondition: the resting window shows shortcuts")

        let flight = FlightActivity.begin(in: window)
        #expect(rail.debugTileAlphas.allSatisfy { $0 == 0 }, "a shortcut stayed on through the flight")
        #expect(layers.allSatisfy { !($0.animationKeys() ?? []).isEmpty }, "a shortcut left without its bounce out")

        flight.release()
        #expect(rail.debugTileAlphas.allSatisfy { $0 == 1 }, "a shortcut did not come back")
        #expect(rail.debugDressedTileLayers.allSatisfy { ($0.animationKeys() ?? []).isEmpty },
                "a shortcut bounced in at the landing")
    }

    /// A wheel off screen — the For You pager's Shots page beside the list
    /// a post opens from — hides for the flight without its bounce: nobody
    /// sees it, and the animation was the opening's first frame (#2126).
    @Test func aWheelOffScreenHidesForTheFlightWithoutItsBounce() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.isHidden = false
        defer { window.isHidden = true }
        let rail = SnapShortcutRailView(frame: CGRect(x: 740, y: 100, width: 44, height: 520))
        rail.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)))
        window.addSubview(rail)
        rail.layoutIfNeeded()
        let layers = rail.debugDressedTileLayers
        #expect(!layers.isEmpty, "precondition: the wheel shows shortcuts")

        let flight = FlightActivity.begin(in: window)
        defer { flight.release() }
        #expect(rail.debugConcealedForFlight)
        #expect(rail.debugTileAlphas.allSatisfy { $0 == 0 })
        #expect(layers.allSatisfy { ($0.animationKeys() ?? []).isEmpty }, "an off-screen shortcut bounced out")
    }

    /// The flight REPLICA's rail shows its shortcuts during the flight —
    /// still, dressed — where the live page's sits it out (#2004).
    @Test func theReplicasRailShowsItsShortcutsInTheFlight() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.isHidden = false
        defer { window.isHidden = true }
        let flight = FlightActivity.begin(in: window)
        defer { flight.release() }
        let replica = SnapShortcutRailView(frame: CGRect(x: 340, y: 100, width: 44, height: 520))
        replica.isFlightReplica = true
        replica.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)))
        window.addSubview(replica)
        replica.layoutIfNeeded()
        #expect(!replica.debugConcealedForFlight)
        #expect(!replica.displayedTiles.isEmpty, "the replica's shortcuts are not dressed")
        #expect(replica.debugTileAlphas.allSatisfy { $0 == 1 })
        #expect(!replica.isScrolling, "the replica's shortcuts play")
    }

    /// A page staged under a zoom joins the window mid-flight: hidden from
    /// its first frame there.
    @Test func aWheelJoiningAWindowMidFlightArrivesHidden() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.isHidden = false
        defer { window.isHidden = true }
        let flight = FlightActivity.begin(in: window)
        let rail = SnapShortcutRailView(frame: CGRect(x: 340, y: 100, width: 44, height: 520))
        rail.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)))
        window.addSubview(rail)
        #expect(rail.debugConcealedForFlight)
        flight.release()
        #expect(!rail.debugConcealedForFlight)
    }

    /// Laid out inside an animation block — as a flight lays its page out —
    /// the shortcuts are placed, never animated in from the rail's corner.
    @Test func aWheelLaidOutInsideAnAnimationDoesNotFlyIn() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.isHidden = false
        defer { window.isHidden = true }
        let rail = SnapShortcutRailView(frame: CGRect(x: 340, y: 100, width: 44, height: 520))
        window.addSubview(rail)
        UIView.animate(withDuration: 1) {
            rail.setEmotes(Array(SnapShortcutRailView.reactionPool().prefix(5)))
            rail.layoutIfNeeded()
        }
        let icon = try #require(rail.subviews.first { $0 is UIButton })
        #expect(icon.layer.animation(forKey: "position") == nil, "a shortcut animates into place")
        #expect(icon.layer.animation(forKey: "bounds") == nil)
    }
}
