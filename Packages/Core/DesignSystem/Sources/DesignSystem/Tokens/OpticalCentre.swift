import ObjectiveC
import UIKit

/// THE ONE TABLE of what each glyph needs to look centred when it is ALONE in
/// a container (#3165, the owner 2026-12-24): a bar's bubble, a round button,
/// a badge, a selector's cell. Never a nudge on a screen: the shared
/// containers read it (`BarItems.glyph`, `AppIconButton`'s bubble,
/// `IconSelectorBar`, `IconActionBar`, `UIImageView.centreAlone`), and so does
/// `ShareBubbleGlyph`, which was this rule for one glyph (#2581).
///
/// Two offsets are taken off, the first for every glyph, the second from the
/// table:
/// - **The system's own.** A container centres an image's ALIGNMENT
///   rectangle, and a symbol's is its cap height: the owner's glyphs, as SF's,
///   stand about 0.03 of their point size under it (0.6 pt in a bar).
/// - **The weight.** A glyph that opens to one side ("‹"), carries its ink at
///   one end (Share's point) or stands on a foot (the lock's body) has its
///   visual centre off its outline's middle. The visual centre is measured as
///   the mean of the ink's centre of mass and of its overall shape's (its
///   convex hull's); `OpticalCentreTests` holds the table to it.
///
/// ⚠️ THE MEASURE PROPOSES, THE EYE DECIDED (the sheets in
/// `dev/symbols/family/previews/optical-centre-*.png`). A pointed glyph and a
/// ring with an arrow's tip take the whole measure; the others about half: at
/// the whole of it their outline visibly leaves the middle. Closed shapes take
/// none (`settled`).
///
/// ⚠️ NOT BESIDE A WORD, NOR AT A ROW'S END: there a glyph keeps its edge.
/// `AppSymbol.image` is untouched, and only a container that holds the glyph
/// alone asks for the move.
///
/// Not in the symbol files: a symbol image is as tall as its ink, so a lower
/// glyph in the template only moves its baseline, and the side margins are the
/// set's (#2581).
public enum OpticalCentre {
    /// Where the glyph's visual centre stands off its outline's middle, per
    /// point of size: right (+x) and down (+y). The container moves the glyph
    /// back by as much. Keyed by the outline: a fill takes its outline's, so
    /// turning on never makes the glyph jump. A glyph that points the other
    /// way in a right-to-left layout is another glyph, its lean mirrored.
    static let leans: [AppSymbol: UIOffset] = {
        var table: [AppSymbol: UIOffset] = [
            // Pointed, or open to one side: the whole measure.
            .send: lean(0.058, -0.058),
            .chevronLeft: lean(0.040, 0),
            .chevronRight: lean(-0.040, 0),
            .chevronUp: lean(0, 0.045),
            .chevronDown: lean(0, -0.045),
            // A ring with an arrow's tip over it: the ring stands in the middle.
            .refreshArrow: lean(-0.022, 0.060),
            .activity: lean(0.018, 0.038),
            .historyClear: lean(0.014, 0.040),
        ]
        // The rest: about half.
        table.merge([
            // Arrows, doors, trays.
            .login: lean(0.045, 0),
            .logout: lean(-0.040, 0),
            .sendArrow: lean(0, -0.030),
            .replyArrow: lean(-0.015, 0.015),
            .returnKey: lean(0.020, 0.030),
            .rotate: lean(-0.015, 0.025),
            .arrowUpLeft: lean(-0.035, -0.030),
            .backspace: lean(0.030, 0),
            .download: lean(0, 0.055),
            .export: lean(0, 0.045),
            .draftScheduled: lean(0, 0.055),
            // Heavy at one end, or on a foot.
            .like: lean(0, -0.025),
            .save: lean(0, 0.020),
            .lock: lean(0, 0.035),
            .lockOpen: lean(0, 0.035),
            .trash: lean(0, 0.020),
            .crown: lean(0, 0.025),
            .trophy: lean(0, -0.035),
            .alertTriangle: lean(0, 0.045),
            .filterCircles: lean(0, 0.035),
            .filterLines: lean(0, -0.040),
            .flame: lean(0, 0.035),
            .saturationDrop: lean(0, 0.040),
            .lightbulb: lean(0, -0.025),
            .wallet: lean(0, 0.035),
            .street: lean(0, 0.030),
            .city: lean(-0.020, 0.025),
            .mappinGround: lean(0, 0.025),
            .forkKnife: lean(0, -0.030),
            .scissors: lean(0, 0.030),
            .thumbsDown: lean(0, -0.045),
            .bug: lean(0, 0.025),
            // The three signals take one move: they swap in place.
            .wifi: lean(0, -0.030),
            .wifiSlash: lean(0, -0.030),
            .wifiAlert: lean(0, -0.030),
            .antenna: lean(0, -0.045),
            .textSlash: lean(0.010, -0.030),
            // Along a diagonal, or to one side.
            .edit: lean(0.060, 0.050),
            .reportFlag: lean(-0.060, -0.050),
            .key: lean(-0.035, 0.020),
            .moon: lean(-0.030, 0.030),
            .phoneHandset: lean(-0.030, 0.030),
            .megaphone: lean(0.020, 0.015),
            .leaf: lean(0.015, -0.015),
            .tag: lean(-0.020, -0.015),
            .sparkles: lean(0.020, 0.025),
            .party: lean(-0.025, 0.020),
            .wand: lean(0, -0.020),
            .handWave: lean(-0.020, 0.010),
            .motionWalker: lean(0.025, 0),
            .playback: lean(-0.025, 0),
            .temperature: lean(-0.025, 0),
            .family: lean(-0.015, 0.035),
            // The note and its struck one take one move: they swap in place.
            .musicNote: lean(-0.015, 0.020),
            .musicNoteSlash: lean(-0.015, 0.020),
            // Letters: they stand on their line, heavier at the foot.
            .textFormat: lean(-0.020, 0.050),
            .textAbc: lean(0, 0.065),
            .textSize: lean(0.020, 0.045),
            .letter: lean(0, 0.020),
        ]) { _, new in new }
        return table
    }()

    /// The glyphs whose measure passes `limit` and that stay on their
    /// outline's middle all the same, and why. A new glyph past the limit in
    /// neither list fails `OpticalCentreTests`.
    static let settled: [AppSymbol: String] = {
        let balanced = "a person with a badge, balanced by the owner's own centre (`centreX`, #3057)"
        let frame = "a closed frame: the eye reads its outline, not the ink inside"
        var list: [AppSymbol: String] = [:]
        for symbol in [AppSymbol.signup, .unfollow, .profileCheck, .profileQuestion, .profileRemove, .profileClock, .profileShield] {
            list[symbol] = balanced
        }
        for symbol in [AppSymbol.battery, .contrastCircle, .inbox, .briefcase, .folder, .paste, .camera, .cameraFlip, .home, .documentSearch,
                       .messageCheck, .shop] {
            list[symbol] = frame
        }
        list[.qrcode] = "a square of four: moved, its rows leave the middle"
        list[.mirror] = "two halves about an axis, which stands in the middle"
        list[.alignLeft] = "a block of lines: left, centre and right take turns in one place"
        list[.alignRight] = "a block of lines: left, centre and right take turns in one place"
        list[.homeBadge] = "stands where the house does, so a badge never moves it"
        list[.tabMessageBadge] = "stands where the bubble does, so a badge never moves it"
        list[.bellBadge] = "stands where the bell does, so a notification never moves it"
        list[.mappin] = "its point says where: it stays under the head, in the middle"
        list[.mappinSlash] = "stands where the pin does, so its slash never moves it"
        list[.handRaised] = "a closed hand: moved for its thumb, the palm leaves the middle"
        list[.cartMinus] = "the cart and its badge balance each other"
        return list
    }()

    /// How far a glyph's visual centre may stand off its outline's middle
    /// before the glyph needs a line above, per point of size: 1.5 units of
    /// the owner's 64 grid, 0.6 pt in a bar.
    static let limit: CGFloat = 0.035

    /// The lean of `symbol`, outline or fill, per point of size.
    static func lean(of symbol: AppSymbol) -> UIOffset {
        leans[symbol.outline] ?? .zero
    }

    private static func lean(_ x: CGFloat, _ y: CGFloat) -> UIOffset { UIOffset(horizontal: x, vertical: y) }
}

// MARK: - A glyph alone in its container

public extension UIImage {
    /// This glyph as a container that holds it ALONE draws it: its visual
    /// centre where the container centres its image (`OpticalCentre`).
    ///
    /// The move is in the image's ALIGNMENT rectangle, as `BackIndicatorStyle`'s
    /// is: the rectangle keeps its size and its centre goes on the glyph's
    /// visual centre. A bar and Auto Layout centre that rectangle, so the
    /// native controls stay UIKit's and nothing is drawn again. A configured
    /// button applies about half of it (`UIButton.Configuration.setGlyphAlone`),
    /// and a view that places the image by its own centre
    /// (`UIImageView.contentMode = .center`) none (`centreAlone(in:)`).
    ///
    /// ⚠️ THE RECTANGLE IS IN POINTS, AND STAYS SO (probed, iOS 27): a
    /// container that draws the symbol at a size of its own, as a bar does,
    /// scales the glyph and not the insets. `configuration` is that size;
    /// without one, the image is drawn as it is.
    ///
    /// ⚠️ NOT WITH `imageFlippedForRightToLeftLayoutDirection()`: UIKit drops
    /// the rectangle's height and mirrors none of its width. A chevron alone
    /// in a bubble takes the glyph of its direction (`AppSymbol.back(in:)`),
    /// whose lean is the mirrored one.
    ///
    /// Asked twice, it answers the same. An image that is not one of
    /// `AppSymbol`'s comes back as it is.
    func standingAlone(drawnAt configuration: UIImage.SymbolConfiguration? = nil) -> UIImage {
        guard let symbol = appSymbol else { return self }
        let drawn = configuration.flatMap { applyingSymbolConfiguration($0) } ?? self
        let lean = OpticalCentre.lean(of: symbol), points = OpticalCentre.drawnPointSize(of: drawn, symbol)
        let insets = drawn.alignmentRectInsets
        // Half of what is left around the rectangle, then the lean.
        let across = (insets.left + insets.right) / 2, down = (insets.top + insets.bottom) / 2
        let x = lean.horizontal * points, y = lean.vertical * points
        return withAlignmentRectInsets(
            UIEdgeInsets(top: down + y, left: across + x, bottom: down - y, right: across - x)
        ).carrying(symbol)
    }

    /// The `AppSymbol` this image draws, when `AppSymbol.image` made it (or a
    /// token that tints one: `SaveStar`, `LikesSymbol`).
    internal var appSymbol: AppSymbol? {
        (objc_getAssociatedObject(self, &appSymbolKey) as? String).flatMap(AppSymbol.init)
    }

    /// Notes which glyph this image draws, for `standingAlone()`: UIKit's own
    /// copies (a tint, a rendering mode, new insets) forget it.
    @discardableResult
    internal func carrying(_ symbol: AppSymbol) -> UIImage {
        objc_setAssociatedObject(self, &appSymbolKey, symbol.rawValue, .OBJC_ASSOCIATION_COPY)
        return self
    }
}

/// The key's address is all that is read.
private nonisolated(unsafe) var appSymbolKey: UInt8 = 0

public extension AppSymbol {
    /// The chevron that points back in `direction`.
    static func back(in direction: UIUserInterfaceLayoutDirection) -> AppSymbol {
        direction == .rightToLeft ? .chevronRight : .chevronLeft
    }
}

public extension OpticalCentre {
    /// The move from a container's centre to the glyph's IMAGE centre that
    /// puts its visual centre on the container's, for a view that places the
    /// image by its own centre. Of the image as drawn (its size counts).
    static func offset(for image: UIImage?) -> UIOffset {
        guard let image, let symbol = image.appSymbol else { return .zero }
        let lean = lean(of: symbol), points = drawnPointSize(of: image, symbol)
        return UIOffset(horizontal: -lean.horizontal * points, vertical: -lean.vertical * points)
    }

    /// The size `image` draws `symbol` at, in points of the default scale: a
    /// symbol grows with its scale (`.large` in a bar) as well as its point
    /// size, and only its drawn height says both.
    internal static func drawnPointSize(of image: UIImage, _ symbol: AppSymbol) -> CGFloat {
        guard let reference = symbol.image(AppSymbol.fixed(referenceSize)), reference.size.height > 0 else { return 0 }
        return image.size.height / reference.size.height * referenceSize
    }

    private static let referenceSize: CGFloat = 100
}

@MainActor
public extension UIButton.Configuration {
    /// Sets the one glyph of a round button, its visual centre on the
    /// button's (`OpticalCentre`), at the size the configuration draws it.
    ///
    /// ⚠️ BY THE CONTENT INSETS, NOT THE ALIGNMENT RECTANGLE: a configured
    /// button moved its image by half of the rectangle's shift, now up, now
    /// down (0.7 pt off at 22 pt, measured). An image with no insets of its
    /// own, and content insets grown on one side, land within a device pixel
    /// (`OpticalCentreTests`).
    ///
    /// Set `preferredSymbolConfigurationForImage` first. `insets` are the
    /// button's own content insets: they are replaced, so a toggled glyph can
    /// be set again and again.
    mutating func setGlyphAlone(
        _ glyph: UIImage?, insets: NSDirectionalEdgeInsets = .zero, in direction: UIUserInterfaceLayoutDirection? = nil
    ) {
        guard let glyph, let symbol = glyph.appSymbol else {
            image = glyph
            contentInsets = insets
            return
        }
        // A button draws a symbol that names no scale at `.large`.
        let size = preferredSymbolConfigurationForImage ?? UIImage.SymbolConfiguration(scale: .large)
        let move = OpticalCentre.offset(for: (glyph.applyingSymbolConfiguration(size) ?? glyph).carrying(symbol))
        let direction = direction ?? UIView.userInterfaceLayoutDirection(for: .unspecified)
        let onward = direction == .rightToLeft ? -move.horizontal : move.horizontal
        image = glyph.withAlignmentRectInsets(.zero).carrying(symbol)
        contentInsets = NSDirectionalEdgeInsets(
            top: insets.top + max(0, 2 * move.vertical), leading: insets.leading + max(0, 2 * onward),
            bottom: insets.bottom + max(0, -2 * move.vertical), trailing: insets.trailing + max(0, -2 * onward)
        )
    }
}

public extension UIImageView {
    /// Lays this view over `bounds` for the glyph it draws ALONE there
    /// (`contentMode = .center`): the glyph's visual centre on theirs. For a
    /// container laid out by frames; Auto Layout takes
    /// `UIImage.standingAlone()`.
    ///
    /// The view's anchor is what stands on the glyph's visual centre, so a
    /// glyph that turns or pops (the pull's chevron, the hold's ring) does it
    /// about the container's middle. Call it again when the glyph changes.
    func centreAlone(in bounds: CGRect) {
        let drawn = preferredSymbolConfiguration.flatMap { image?.applyingSymbolConfiguration($0) } ?? image
        if let symbol = image?.appSymbol { drawn?.carrying(symbol) }
        let move = OpticalCentre.offset(for: drawn)
        self.bounds = CGRect(origin: .zero, size: bounds.size)
        layer.anchorPoint = CGPoint(
            x: 0.5 - (bounds.width > 0 ? move.horizontal / bounds.width : 0),
            y: 0.5 - (bounds.height > 0 ? move.vertical / bounds.height : 0)
        )
        center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}
