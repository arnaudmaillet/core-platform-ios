import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// THE DARK READER (#2879, `-snap-dark-reader`, the owner 2026-12-12): the
/// whole full-screen reader is dark. A text post sits on a dark ground like
/// the media around it, the bars are dark on every post, and what opens from
/// the reader is dark too, so nothing flips between a photograph and a text
/// post. Following the page (the flag off), everything is as before.
@MainActor
struct SnapDarkReaderTests {
    static let frame = CGRect(x: 0, y: 0, width: 390, height: 844)

    // MARK: - The rule

    /// A dark reader pins both kinds of page dark, whatever the device; a
    /// reader that follows the page keeps today's rule.
    @Test func aDarkReaderPinsBothKindsOfPageDark() {
        for media in [true, false] {
            for device in [UIUserInterfaceStyle.light, .dark] {
                #expect(SnapChromeTheme.style(hasMedia: media, device: device, reader: .dark) == .dark)
            }
            #expect(SnapChromeTheme.style(hasMedia: media, reader: .dark) == .dark)
        }
        #expect(SnapChromeTheme.style(hasMedia: true, reader: .followsPage) == .dark)
        #expect(SnapChromeTheme.style(hasMedia: false, reader: .followsPage) == .unspecified)
        #expect(SnapChromeTheme.style(hasMedia: false, device: .light, reader: .followsPage) == .light)
    }

    // MARK: - The bars

    /// THE BARS NEVER CHANGE: a photograph, then a text post, then a
    /// photograph, and both bars stay `.dark`, pushed down to their glass at
    /// once (#2655). Following the page, the text post lends them nothing
    /// (`.unspecified`, the device's), as before.
    @Test(arguments: [SnapReaderTheme.dark, .followsPage])
    func theBarsStayDarkAcrossPageKindsOnlyInADarkReader(_ reader: SnapReaderTheme) {
        let stack = Stack(reader: reader)
        for media in [true, false, true] {
            stack.lender.applyChromeTheme(hasMedia: media)
            let lent: UIUserInterfaceStyle = media || reader == .dark ? .dark : .unspecified
            let page = media ? "media" : "text"
            #expect(stack.nav.navigationBar.overrideUserInterfaceStyle == lent, "the top bar over a \(page) page")
            #expect(stack.nav.toolbar.overrideUserInterfaceStyle == lent, "the toolbar over a \(page) page")
            #expect(stack.host.overrideUserInterfaceStyle == lent)
            guard lent == .dark else { continue }
            #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .dark)
            #expect(stack.nav.toolbar.traitCollection.userInterfaceStyle == .dark)
        }
    }

    /// The screen lends what its reader is: the flag reaches the bars from
    /// the screen (`readerTheme`, the lender's), and a settled text page
    /// keeps them dark.
    @Test func aDarkReadersSettledTextPageKeepsTheBarsDark() throws {
        let screen = Self.screen(reader: .dark)
        let feed = screen.feed
        feed.seedProjection([Self.model(id: "m1", media: true), Self.model(id: "t1", media: false)])
        let nav = try #require(feed.navigationController)
        feed.settledPageChrome.updateBarChrome(at: 0)
        #expect(nav.navigationBar.overrideUserInterfaceStyle == .dark)
        feed.settledPageChrome.updateBarChrome(at: 1)
        #expect(nav.navigationBar.overrideUserInterfaceStyle == .dark, "the top bar turned at a text page")
        #expect(nav.toolbar.overrideUserInterfaceStyle == .dark, "the toolbar turned at a text page")
        #expect(feed.overrideUserInterfaceStyle == .dark)
        withExtendedLifetime(screen.window) {}
    }

    // MARK: - The page

    /// A TEXT PAGE IN THE READER'S THEME: dark in a dark reader, on a light
    /// device or a dark one (the same reader either way); the device's
    /// otherwise. Set before the configure (the screen's dequeue) or after
    /// it, the page follows. Its hosted panel inherits it, and reuse hands
    /// the cell back as a media page.
    @Test(arguments: [
        (SnapReaderTheme.dark, UIUserInterfaceStyle.light), (.dark, .dark),
        (.followsPage, .light), (.followsPage, .dark),
    ])
    func aTextPageIsDrawnInTheReadersTheme(_ reader: SnapReaderTheme, device: UIUserInterfaceStyle) {
        let window = UIWindow(frame: Self.frame)
        window.overrideUserInterfaceStyle = device
        window.isHidden = false
        let expected = reader == .dark ? UIUserInterfaceStyle.dark : device
        for setFirst in [true, false] {
            let cell = SnapFeedCell(frame: Self.frame)
            cell.applyChromeInsets(UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0))
            if setFirst { cell.readerTheme = reader }
            cell.configure(
                with: Self.model(id: "t1", media: false),
                pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), videoPlayback: nil
            )
            window.addSubview(cell)
            if !setFirst { cell.readerTheme = reader }
            #expect(cell.contentView.overrideUserInterfaceStyle == expected)
            let hosted = UIView()
            cell.installComments(hosted)
            cell.layoutIfNeeded()
            #expect(hosted.traitCollection.userInterfaceStyle == expected)
            cell.prepareForReuse()
            #expect(cell.contentView.overrideUserInterfaceStyle == .dark)
            cell.removeFromSuperview()
        }
    }

    /// A text page BUILT AHEAD wears the reader's theme before it mounts:
    /// a light one mounted into a dark reader would turn over in front of
    /// the viewer, the flash this removes.
    @Test(arguments: [SnapReaderTheme.dark, .followsPage])
    func aTextPageBuiltAheadWearsTheReadersTheme(_ reader: SnapReaderTheme) {
        let screen = Self.screen(reader: reader)
        #expect(screen.feed.textPageInterfaceStyle == (reader == .dark ? .dark : .light))
        withExtendedLifetime(screen.window) {}
    }

    /// CONTRAST ON THE DARK TEXT PAGE: the body, the secondary text, the
    /// brand pink and the links' grey read at WCAG AA (4.5:1) on the page's
    /// ground and on the raised grey of a card or a grouped surface, in the
    /// style the page is drawn in, Increased Contrast included.
    @Test func aDarkTextPageReadsAtAA() {
        let cell = SnapFeedCell(frame: Self.frame)
        cell.applyChromeInsets(UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0))
        cell.readerTheme = .dark
        cell.configure(
            with: Self.model(id: "t1", media: false),
            pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), videoPlayback: nil
        )
        let page = cell.contentView.overrideUserInterfaceStyle
        #expect(page == .dark)
        let inks: [(String, UIColor)] = [
            ("label", .label), ("secondaryLabel", .secondaryLabel),
            ("brandText", Palette.brandText), ("entityInk", Palette.entityInk),
        ]
        for contrast in [UIAccessibilityContrast.normal, .high] {
            let traits = UITraitCollection { $0.userInterfaceStyle = page; $0.accessibilityContrast = contrast }
            for (name, ink) in inks {
                for ground in [UIColor.systemBackground, .secondarySystemBackground] {
                    let ratio = Self.contrast(ink, on: ground, traits)
                    #expect(ratio >= 4.5, "\(name) is \(ratio):1 on the dark page")
                }
            }
        }
    }

    // MARK: - What the reader opens

    /// A sheet, the composer over the keys: dark from a dark reader; their
    /// own (`.unspecified`) otherwise, as before.
    @Test func whatTheReaderOpensWearsItsTheme() {
        #expect(SnapReaderTheme.dark.presentedStyle == .dark)
        #expect(SnapReaderTheme.followsPage.presentedStyle == .unspecified)
        let dark = UIViewController()
        SnapReaderTheme.dark.dress(dark)
        #expect(dark.overrideUserInterfaceStyle == .dark)
        let plain = UIViewController()
        SnapReaderTheme.followsPage.dress(plain)
        #expect(plain.overrideUserInterfaceStyle == .unspecified)
    }

    // MARK: - Fixtures

    private struct Screen {
        let feed: SnapFeedViewController
        let window: UIWindow
    }

    /// The reader on a light device, its theme set before it appears.
    private static func screen(reader: SnapReaderTheme) -> Screen {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: DarkReaderProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        feed.readerTheme = reader
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        let window = UIWindow(frame: frame)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = nav
        window.isHidden = false
        window.layoutIfNeeded()
        feed.loadViewIfNeeded()
        return Screen(feed: feed, window: window)
    }

    private static func model(id: String, media: Bool) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("ana"), authorName: "Ana", metaText: "@ana · 3m",
            avatarURL: nil, caption: "a caption", mediaURL: media ? URL(string: "mock://media/1") : nil,
            mediaKind: .image, thumbnailURL: nil, audioText: nil
        )
    }

    /// WCAG 2.x contrast of `ink` over `ground`, a translucent ink laid over
    /// its ground first (`secondaryLabel` is 60% white in the dark).
    private static func contrast(_ ink: UIColor, on ground: UIColor, _ traits: UITraitCollection) -> CGFloat {
        var (ir, ig, ib, ia) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        var (gr, gg, gb, ga) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        ink.resolvedColor(with: traits).getRed(&ir, green: &ig, blue: &ib, alpha: &ia)
        ground.resolvedColor(with: traits).getRed(&gr, green: &gg, blue: &gb, alpha: &ga)
        let inkLuminance = HeroInk.luminance(
            red: ir * ia + gr * (1 - ia), green: ig * ia + gg * (1 - ia), blue: ib * ia + gb * (1 - ia)
        )
        let groundLuminance = HeroInk.luminance(red: gr, green: gg, blue: gb)
        return HeroInk.contrast(inkLuminance, groundLuminance)
    }

    /// A navigation stack on a light device, its screen lending through a
    /// lender set to `reader`.
    @MainActor
    private final class Stack {
        let window = UIWindow(frame: SnapDarkReaderTests.frame)
        let nav: UINavigationController
        let host = Host()
        let lender: SnapChromeThemeLender

        init(reader: SnapReaderTheme) {
            window.overrideUserInterfaceStyle = .light
            nav = UINavigationController(rootViewController: UIViewController())
            nav.setToolbarHidden(false, animated: false)
            window.rootViewController = nav
            window.isHidden = false
            nav.pushViewController(host, animated: false)
            window.layoutIfNeeded()
            lender = SnapChromeThemeLender(host: host)
            lender.readerTheme = reader
        }
    }

    /// The screen lending its page's style, at rest.
    private final class Host: UIViewController, SnapChromeThemeLenderHost {
        var canAnimateBarItems: Bool { false }
    }
}

/// No pages: the tests seed them.
private final class DarkReaderProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw URLError(.fileDoesNotExist) }
}
