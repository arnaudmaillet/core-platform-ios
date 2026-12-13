import DesignSystem
import MediaCore
import Testing
import UIKit
@testable import HeroPage

/// The header's edges on a band card (#2914, the owner 2026-12-13, variant
/// C): the bar's margin line carries the avatar's leading edge and the
/// trailing corner's round control, which stands CONCENTRIC with the
/// banner's bottom-right corner — its inset from the right and bottom edges
/// is the corner's radius less its own, the corner's radius following the
/// margin. The name and the @handle are centred on it and kept clear of it,
/// read by VoiceOver right after them. An empty corner changes nothing.
/// 440 pt: the owner's iPhone 17 Pro Max; 402 pt: an iPhone 17 Pro.
@MainActor
struct HeroHeaderCornerSlotTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private static let side: CGFloat = 44
    nonisolated static let widths: [CGFloat] = [402, 440]
    nonisolated static let banner = URL(string: "https://example.com/banner.jpg")
    private static let longName = "Maximilian Alexander Christopher Montgomery-Wellington the Third"

    private func makeHeader(
        banner: URL? = HeroHeaderCornerSlotTests.banner, title: String = "Demo Viewer"
    ) -> HeroHeaderView {
        let header = HeroHeaderView(
            imagePipeline: ImagePipeline(fetcher: SilentFetcher()), counters: ["Followers", "Following", "Likes"]
        )
        header.chromeTopInset = 103
        header.configure(with: HeroHeaderContent(
            title: title, subtitle: "@you", counterValues: ["41", "12", "3.5K"], bannerImageURL: banner
        ))
        return header
    }

    /// Lays `header` out in a window, at the width of an iPhone.
    private func host(_ header: HeroHeaderView, width: CGFloat = 393) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        window.isHidden = false
        window.addSubview(header)
        header.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        header.setNeedsLayout()
        header.layoutIfNeeded()
        return window
    }

    private func frame(of view: UIView, in header: HeroHeaderView) -> CGRect {
        view.convert(view.bounds, to: header)
    }

    /// The corner's radius follows the bar's margin — the card's inset from
    /// the margin line plus a bar bubble's radius: 30 on the 440 pt phone,
    /// 26 on the 402 pt one — and the inset is that radius less the
    /// accessory's, so a 44 pt bubble's right edge lands on the margin line.
    @Test(arguments: widths)
    func theCornerFollowsTheBarsMargin(width: CGFloat) {
        let margin = BarSelectorBudget.margin(forBarWidth: width)
        #expect(HeroHeaderView.marginLine(forWidth: width) == margin)
        let radius = HeroHeaderView.bandFootCornerRadius(forWidth: width)
        #expect(radius == margin - HeroHeaderView.Metrics.bandCardInset + HeroTray.bubbleSize / 2)
        #expect(radius == (width >= 414 ? 30 : 26), "the owner's numbers: \(radius) at \(width)")
        let inset = HeroHeaderView.concentricCornerInset(side: Self.side, width: width)
        #expect(inset == radius - Self.side / 2)
        #expect(HeroHeaderView.Metrics.bandCardInset + inset == margin, "a bubble's right edge is off the line")
        #expect(HeroHeaderView.concentricCornerInset(side: 30, width: width) == radius - 15)
        // Rounder than the corner: on the edges, never outside them.
        #expect(HeroHeaderView.concentricCornerInset(side: 200, width: width) == 0)
    }

    /// On a band card the accessory's right edge is on the bar's margin line,
    /// concentric with the banner's bottom-right corner; the avatar's left
    /// edge is on the same line; the name block follows the avatar and is
    /// centred on the accessory.
    @Test(arguments: widths)
    func onABandItIsConcentricWithTheBannersCorner(width: CGFloat) throws {
        let header = makeHeader()
        let corner = UIButton()
        header.setTrailingCornerAccessory(corner, side: Self.side)
        let window = host(header, width: width)
        defer { window.isHidden = true }
        try #require(header.bannerFormat == .band)

        let margin = BarSelectorBudget.margin(forBarWidth: width)
        let banner = header.debugBannerFrame
        let accessory = frame(of: corner, in: header)
        let inset = HeroHeaderView.concentricCornerInset(side: Self.side, width: width)
        #expect(abs(accessory.width - Self.side) < 0.5 && abs(accessory.height - Self.side) < 0.5, "\(accessory)")
        #expect(abs(accessory.maxX - (width - margin)) < 0.5, "off the bar's margin: \(accessory) at \(width)")
        #expect(abs(accessory.maxX - (banner.maxX - inset)) < 0.5, "right: \(accessory) in \(banner)")
        #expect(abs(accessory.maxY - (banner.maxY - inset)) < 0.5, "bottom: \(accessory) in \(banner)")
        let avatar = header.debugAvatarFrame
        #expect(abs(avatar.minX - margin) < 0.5, "the avatar is off the margin line: \(avatar) at \(width)")
        let names = frame(of: header.nameBlock, in: header)
        #expect(abs(names.minX - (avatar.maxX + Spacing.md)) < 0.5, "the name does not follow the avatar: \(names)")
        #expect(abs(names.midY - accessory.midY) < 0.5, "the name block \(names) is not centred on \(accessory)")
        #expect(names.maxX <= accessory.minX - HeroHeaderCornerSlot.nameGap + 0.5, "no room kept: \(names)")
        #expect(header.trailingCornerAccessory === corner)
    }

    /// A long name ends in "…" before the accessory, never under it.
    @Test func aLongNameIsCutBeforeTheAccessory() {
        let header = makeHeader(title: Self.longName)
        let corner = UIButton()
        header.setTrailingCornerAccessory(corner, side: Self.side)
        let window = host(header)
        defer { window.isHidden = true }
        let accessory = frame(of: corner, in: header)
        #expect(header.debugNameIsTruncated, "the long name was not cut")
        #expect(header.debugNameFrame.maxX <= accessory.minX - HeroHeaderCornerSlot.nameGap + 0.5,
                "the name \(header.debugNameFrame) runs under \(accessory)")
        #expect(header.debugHandleFrame.maxX <= accessory.minX + 0.5)
    }

    /// With no picture the accessory stands where the card's corner would,
    /// level with the name block, which keeps its place.
    @Test func withNoPictureItStandsLevelWithTheName() throws {
        let bare = makeHeader(banner: nil)
        let bareWindow = host(bare)
        defer { bareWindow.isHidden = true }
        let header = makeHeader(banner: nil)
        let corner = UIButton()
        header.setTrailingCornerAccessory(corner, side: Self.side)
        let window = host(header)
        defer { window.isHidden = true }
        try #require(header.bannerFormat == HeroBannerFormat.none)

        let accessory = frame(of: corner, in: header)
        let margin = BarSelectorBudget.margin(forBarWidth: header.bounds.width)
        #expect(abs(accessory.maxX - (header.bounds.width - margin)) < 0.5, "\(accessory)")
        let names = frame(of: header.nameBlock, in: header)
        #expect(abs(names.midY - accessory.midY) < 0.5, "not level with the name: \(names) \(accessory)")
        #expect(abs(names.minY - frame(of: bare.nameBlock, in: bare).minY) < 0.5, "the name moved")
    }

    /// An empty corner is today's header: the name where it always stood,
    /// VoiceOver's own order; a cleared corner gives both back.
    @Test(arguments: [HeroHeaderCornerSlotTests.banner, nil])
    func anEmptyCornerChangesNothing(banner: URL?) {
        let untouched = makeHeader(banner: banner)
        let untouchedWindow = host(untouched)
        defer { untouchedWindow.isHidden = true }
        let cleared = makeHeader(banner: banner)
        cleared.setTrailingCornerAccessory(UIButton(), side: Self.side)
        cleared.setTrailingCornerAccessory(nil, side: Self.side)
        let window = host(cleared)
        defer { window.isHidden = true }

        #expect(untouched.trailingCornerAccessory == nil && cleared.trailingCornerAccessory == nil)
        #expect(untouched.accessibilityElements == nil && cleared.accessibilityElements == nil)
        #expect(untouched.debugNameFrame == cleared.debugNameFrame,
                "\(untouched.debugNameFrame) → \(cleared.debugNameFrame)")
        #expect(untouched.debugHandleFrame == cleared.debugHandleFrame)
        #expect(untouched.debugBannerFrame == cleared.debugBannerFrame)
    }

    /// VoiceOver reads the accessory right after the name and the @handle,
    /// before the counters.
    @Test func voiceOverReadsItRightAfterTheName() throws {
        let header = makeHeader()
        let corner = UIButton()
        header.setTrailingCornerAccessory(corner, side: Self.side)
        let elements = try #require(header.accessibilityElements as? [NSObject])
        let name = try #require(elements.firstIndex { $0 === header.nameBlock })
        #expect(elements.indices.contains(name + 1) && elements[name + 1] === corner, "\(elements)")
        let counters = try #require(elements.firstIndex { $0 === header.statsRow })
        #expect(counters == name + 2)
    }

    /// On the hero page the accessory rides the banner: it holds the corner
    /// at rest, scrolled and pulled down (the picture stretching above), and
    /// takes the tap through the header's pass-through host.
    @Test func itHoldsTheCornerAsThePageScrollsAndStretches() throws {
        let header = makeHeader()
        let corner = UIButton()
        header.setTrailingCornerAccessory(corner, side: Self.side)
        let page = StubPage()
        let screen = HeroPageViewController<Int>(
            header: header, pager: HeroPagePager(tabs: [0], pages: [page]),
            selectorBar: PagedTabBar(titles: ["Posts"], style: .navigationTitle), selectorPlacement: .toolbar
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.layoutIfNeeded()
        }
        let onPage = try #require(page.onVerticalScroll)
        let inset = HeroHeaderView.concentricCornerInset(side: Self.side, width: screen.view.bounds.width)
        let restingHeight = screen.heroHeader.bannerView.bounds.height
        for travelled: CGFloat in [0, 60, -80] {
            onPage(travelled)
            screen.view.layoutIfNeeded()
            let banner = screen.heroHeader.bannerView.convert(screen.heroHeader.bannerView.bounds, to: screen.view)
            let accessory = corner.convert(corner.bounds, to: screen.view)
            #expect(abs(accessory.maxX - (banner.maxX - inset)) < 0.5, "\(travelled): \(accessory) in \(banner)")
            #expect(abs(accessory.maxY - (banner.maxY - inset)) < 0.5, "\(travelled): \(accessory) in \(banner)")
            let centre = CGPoint(x: accessory.midX, y: accessory.midY)
            let tapped = screen.headerHost.hitTest(screen.headerHost.convert(centre, from: screen.view), with: nil)
            #expect(tapped === corner, "\(travelled): the tap misses the accessory")
        }
        // The last pull stretched the picture above, the foot staying put.
        let stretched = screen.heroHeader.bannerView.bounds.height
        #expect(stretched > restingHeight + 60, "no stretch on the pull: \(restingHeight) → \(stretched)")
    }
}
