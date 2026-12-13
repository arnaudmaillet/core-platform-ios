import UIKit

/// The screen's side of the dark reader (#2879, `-snap-dark-reader`): the
/// theme its bars are lent, its pages drawn in, and what it opens dressed in.
extension SnapFeedViewController {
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
}

extension SnapChromeTheme {
    /// A page's theme on its content view. A dark reader's TEXT page also
    /// stands on the elevated dark greys, not on black (the owner,
    /// 2026-12-13): the system's own softer level, so the ground, its cards
    /// and every semantic colour move up together.
    static func dress(_ page: UIView, hasMedia: Bool, device: UIUserInterfaceStyle, reader: SnapReaderTheme) {
        page.overrideUserInterfaceStyle = style(hasMedia: hasMedia, device: device, reader: reader)
        if reader == .dark, !hasMedia {
            page.traitOverrides.userInterfaceLevel = .elevated
        } else if page.traitOverrides.contains(UITraitUserInterfaceLevel.self) {
            page.traitOverrides.remove(UITraitUserInterfaceLevel.self)
        }
    }
}
