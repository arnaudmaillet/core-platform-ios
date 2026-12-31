import DesignSystem
import UIKit

/// The screen's side of the dark reader (#2879, `-snap-dark-reader`): the
/// theme its bars are lent, its pages drawn in, and what it opens dressed in.
extension SnapFeedViewController {
    /// The bars' lender, the page's toolbar told of every look it lends. It
    /// says the status bar's ink under an opening flight (#3154).
    func makeChromeThemeLender() -> SnapChromeThemeLender {
        let lender = SnapChromeThemeLender(host: self)
        lender.onLend = { [weak self] hasMedia in self?.pageToolbar.stand(on: hasMedia ? .media : .page) }
        lender.ownBar = toolbarComposer.readerBar
        lender.isFlyingIn = { [weak self] in self?.flight.isAwaitingZoomPresentation == true }
        return lender
    }

    /// The reader's theme (`SnapReaderTheme`), the lender's, since the bars
    /// are where it is decided first. A test sets it before the screen
    /// appears.
    var readerTheme: SnapReaderTheme {
        get { chromeThemeLender.readerTheme }
        set { chromeThemeLender.readerTheme = newValue }
    }

    /// The style a TEXT page is drawn in: the device's, or dark in a dark
    /// reader. What a page built ahead wears until it mounts, so it never
    /// turns over in front of the viewer (`makeRestingPanel`,
    /// `SnapDeviceAppearanceWatch`).
    var textPageInterfaceStyle: UIUserInterfaceStyle {
        SnapChromeTheme.style(hasMedia: false, device: deviceInterfaceStyle, reader: readerTheme)
    }

    /// The floor behind a TEXT page (`resolvedGround`): the page's own ground
    /// at the page's own level, so a bounce or a gap between two pages shows
    /// no black seam under an elevated text page (#2901).
    var textPageFloor: UIColor {
        readerTheme.groundRule.color(.systemBackground, on: .content)
    }
}

// MARK: - What it stands on (#2901)

/// The reader is a media screen: pure black. Its pages dress themselves, a
/// text page `.content`, a media page `.media` (`SnapChromeTheme.dress`).
extension SnapFeedViewController: GroundedScreen {
    var ground: ScreenGround { .media }
}

extension SnapReaderTheme {
    /// The ground rule the reader's pages go through: the app's
    /// (content elevated in Dark Mode, #2901), and content elevated anyway in a dark
    /// reader, whose text page has stood on the elevated greys since #2879.
    var groundRule: ScreenGroundRule {
        ScreenGroundRule(elevatesContent: ScreenGroundRule.current.elevatesContent || self == .dark)
    }
}

extension SnapChromeTheme {
    /// A page's theme on its content view, and its ground through the app's
    /// one rule (`ScreenGroundRule`, #2901): a TEXT page is `.content`, a
    /// media page `.media`. So a dark reader's text page stands on the
    /// elevated dark greys, not on black (the owner, 2026-12-13), and on the
    /// same grey as every content screen (#2901).
    @MainActor
    static func dress(_ page: UIView, hasMedia: Bool, device: UIUserInterfaceStyle, reader: SnapReaderTheme) {
        page.overrideUserInterfaceStyle = style(hasMedia: hasMedia, device: device, reader: reader)
        reader.groundRule.dress(page, as: hasMedia ? .media : .content)
    }
}
