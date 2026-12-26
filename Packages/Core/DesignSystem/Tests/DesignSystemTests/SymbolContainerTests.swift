import Testing
import UIKit
@testable import DesignSystem

/// Every custom glyph is drawn whole in the containers the app puts it in
/// (#2877): a bar button item, a list row (`UIListContentConfiguration`, the
/// public row a menu's is shaped like: UIKit lays menus out privately, the
/// Icon lab shows the real one; also the Invite People row) and a tab bar
/// item. Beside a title (the profile's website) is
/// `InlineLinkConfigurationTests`, drawn from the button's layers.
///
/// Each container is laid out by UIKit in a window. The view that shows the
/// glyph is found, and the glyph's ink, where that view draws it, must lie
/// inside the view and inside every ancestor that clips, rounded corners
/// included.
@MainActor
struct SymbolContainerTests {
    private func hosting(_ category: UIContentSizeCategory = .large, _ body: (UIWindow) throws -> Void) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.overrideUserInterfaceStyle = .light
        window.traitOverrides.preferredContentSizeCategory = category
        window.isHidden = false
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try body(window)
    }

    private func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }

    /// The image views of `root` that show a symbol image.
    private func glyphViews(in root: UIView) -> [UIImageView] {
        all(root).compactMap { $0 as? UIImageView }.filter { $0.image?.isSymbolImage == true && !$0.isHidden && $0.alpha > 0.01 }
    }

    /// The glyph's ink, in `view`'s space, as the view lays out its image:
    /// the centres of the pixels of its image at 3× that are half inked or
    /// more.
    private func inkPoints(of view: UIImageView) -> [CGPoint] {
        guard var image = view.image else { return [] }
        // The image as the view resolves it: its symbol configuration (a
        // text style) at the view's text size.
        if let configuration = view.preferredSymbolConfiguration,
           let resolved = image.applyingSymbolConfiguration(configuration.withTraitCollection(view.traitCollection)) {
            image = resolved
        }
        let scale: CGFloat = 3
        let width = Int((image.size.width * scale).rounded(.up)), height = Int((image.size.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return [] }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: .zero)
        UIGraphicsPopContext()
        guard let data = context.data else { return [] }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        // Where the view puts the image's box, by its content mode.
        let bounds = view.bounds
        var frame = CGRect(origin: .zero, size: image.size)
        switch view.contentMode {
        case .scaleToFill, .redraw:
            frame = bounds
        case .scaleAspectFit, .scaleAspectFill:
            let ratioX = bounds.width / image.size.width, ratioY = bounds.height / image.size.height
            let fit = view.contentMode == .scaleAspectFit ? min(ratioX, ratioY) : max(ratioX, ratioY)
            frame.size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
            frame.origin = CGPoint(x: (bounds.width - frame.width) / 2, y: (bounds.height - frame.height) / 2)
        default:
            frame.origin = CGPoint(x: (bounds.width - image.size.width) / 2, y: (bounds.height - image.size.height) / 2)
        }
        let sx = frame.width / image.size.width, sy = frame.height / image.size.height
        var points: [CGPoint] = []
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] >= 128 {
                points.append(CGPoint(
                    x: frame.minX + (CGFloat(x) + 0.5) / scale * sx,
                    y: frame.minY + (CGFloat(y) + 0.5) / scale * sy
                ))
            }
        }
        return points
    }

    /// Where the glyph's ink is cut: by its own view, or by an ancestor that
    /// clips (up to `root`), to its bounds rounded by its layer's corner
    /// radius. Empty when it is whole.
    ///
    /// ⚠️ A ROUNDED CORNER CUTS TOO (#2876): the glyph must also stay out
    /// of a clipping ancestor's corner curve.
    private func cuts(of view: UIImageView, upTo root: UIView) -> [String] {
        let ink = inkPoints(of: view)
        guard !ink.isEmpty else { return ["no ink"] }
        // Half a pixel at 3×: layout rounds frames to the pixel grid.
        let slack: CGFloat = 1 / 6
        var found: [String] = []
        var current: UIView? = view
        while let ancestor = current {
            if ancestor === view || ancestor.clipsToBounds || ancestor.layer.masksToBounds {
                let radius = ancestor === view ? 0 : min(ancestor.layer.cornerRadius, min(ancestor.bounds.width, ancestor.bounds.height) / 2)
                let shape = ancestor.bounds.insetBy(dx: -slack, dy: -slack)
                let path = radius > 0
                    ? (ancestor.layer.cornerCurve == .continuous
                        ? UIBezierPath(roundedRect: shape, cornerRadius: radius + slack).cgPath
                        : CGPath(roundedRect: shape, cornerWidth: radius + slack, cornerHeight: radius + slack, transform: nil))
                    : CGPath(rect: shape, transform: nil)
                let outside = ink.filter { !path.contains(view.convert($0, to: ancestor)) }
                if !outside.isEmpty {
                    let box = outside.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
                    found.append("\(type(of: ancestor)) \(ancestor.bounds.size), corner \(radius), cuts \(outside.count) ink pixels around \(box)")
                }
            }
            if ancestor === root { break }
            current = ancestor.superview
        }
        return found
    }

    // MARK: - A bar button item, a list row, a tab bar item

    /// As the app sets it: centred for the eye (`BarItems.glyph`, #3165).
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
    func everyGlyphIsWholeInABarButtonItem(_ category: UIContentSizeCategory) throws {
        try hosting(category) { window in
            let bar = UINavigationBar(frame: CGRect(x: 0, y: 60, width: 402, height: 54))
            window.addSubview(bar)
            let item = UINavigationItem(title: "Title")
            bar.setItems([item], animated: false)
            var cut: [String] = []
            for symbol in AppSymbol.allCases {
                item.rightBarButtonItem = UIBarButtonItem(image: BarItems.glyph(symbol.image()), style: .plain, target: nil, action: nil)
                bar.layoutIfNeeded()
                let glyph = try #require(glyphViews(in: bar).first, "\(symbol.rawValue): no image view in the bar")
                let found = cuts(of: glyph, upTo: bar)
                if !found.isEmpty { cut.append("\(symbol.rawValue): \(found)") }
            }
            #expect(cut.isEmpty, "a glyph in a bar button item is cut: \(cut)")
        }
    }

    /// And in a round button, moved in its bubble, up to the app's text size
    /// ceiling (past it, its 44 pt circle is smaller than the glyph).
    @Test(arguments: [UIContentSizeCategory.large, TextSizeCeiling.maximum])
    func everyGlyphIsWholeInARoundButton(_ category: UIContentSizeCategory) throws {
        try hosting(category) { window in
            var cut: [String] = []
            for symbol in AppSymbol.allCases {
                let button = AppIconButton(style: .bubble(.quiet), content: .symbol(symbol.rawValue))
                button.frame = CGRect(x: 100, y: 300, width: 44, height: 44)
                window.addSubview(button)
                button.layoutIfNeeded()
                let glyph = try #require(glyphViews(in: button).first, "\(symbol.rawValue): no image view in the button")
                let found = cuts(of: glyph, upTo: button)
                if !found.isEmpty { cut.append("\(symbol.rawValue): \(found)") }
                button.removeFromSuperview()
            }
            #expect(cut.isEmpty, "a glyph in a round button is cut: \(cut)")
        }
    }

    @Test func everyGlyphIsWholeInAListRow() throws {
        try hosting { window in
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.frame = CGRect(x: 0, y: 100, width: 402, height: 52)
            window.addSubview(cell)
            var cut: [String] = []
            for symbol in AppSymbol.allCases {
                var content = UIListContentConfiguration.cell()
                content.image = symbol.image()
                content.text = "Copy Link"
                cell.contentConfiguration = content
                cell.layoutIfNeeded()
                let glyph = try #require(glyphViews(in: cell).first, "\(symbol.rawValue): no image view in the row")
                let found = cuts(of: glyph, upTo: cell)
                if !found.isEmpty { cut.append("\(symbol.rawValue): \(found)") }
            }
            #expect(cut.isEmpty, "a glyph in a list row is cut: \(cut)")
        }
    }

    @Test func everyGlyphIsWholeInATabBarItem() throws {
        try hosting { window in
            let tabBar = UITabBar(frame: CGRect(x: 0, y: 780, width: 402, height: 83))
            window.addSubview(tabBar)
            var cut: [String] = []
            for symbol in AppSymbol.allCases {
                let item = UITabBarItem(title: "Tab", image: symbol.image(role: .control, isOn: false), selectedImage: symbol.image(role: .control, isOn: true))
                tabBar.setItems([item, UITabBarItem(title: "Other", image: AppSymbol.home.image(), tag: 1)], animated: false)
                tabBar.selectedItem = item
                tabBar.layoutIfNeeded()
                let glyphs = glyphViews(in: tabBar)
                try #require(!glyphs.isEmpty, "\(symbol.rawValue): no image view in the tab bar")
                for glyph in glyphs {
                    let found = cuts(of: glyph, upTo: tabBar)
                    if !found.isEmpty { cut.append("\(symbol.rawValue): \(found)") }
                }
            }
            #expect(cut.isEmpty, "a glyph in a tab bar item is cut: \(cut)")
        }
    }
}
