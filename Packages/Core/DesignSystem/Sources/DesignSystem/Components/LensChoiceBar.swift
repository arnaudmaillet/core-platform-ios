import UIKit

/// A few pictures to choose from under a finger ALREADY DOWN somewhere else: a
/// capsule of glass that comes up beside a held control, with the tab bar's own
/// lens (`SelectorLiquidLens`) on the choice the finger is on. The repeats of a
/// held emote are its first user (#3216).
///
/// **What it is not.** `PagedTabBar` and `IconSelectorBar` are controls that
/// stay and take their own touches. This takes none: its host follows the press
/// (`choose(_:pulledTo:)`), gives what is chosen and puts it away.
///
/// - **The lens is held for as long as the bar is up**, as under a finger on a
///   tab: lifted glass, on the tabs' own spring. It goes from choice to choice
///   rather than under the finger, which is not on the bar. Reduce Motion: the
///   flat fill on the choice.
/// - **The pictures are bitmaps** (`UIImage`, always original): the lens draws
///   them a second time, through its glass.
/// - ⚠️ **The glass is never scaled nor faded**: it materialises, its effect set
///   inside an animation, once in a window.
@MainActor
public final class LensChoiceBar: UIView {
    /// The capsule's clearance round a choice.
    public nonisolated static let padding: CGFloat = 4

    private let capsule = UIVisualEffectView(effect: nil)
    /// The lens and the pictures, in one space.
    private let strip = UIView()
    private let row = UIView()
    private let pictures: [UIImageView]
    /// Each choice's frame, in this view's space.
    private let cells: [CGRect]
    /// What shows of a picture that is not chosen, as a tab's title greys: on a
    /// dark ground the lens alone hardly tells which one is.
    private static let restAlpha: CGFloat = 0.5
    /// Where the lens is asked to be.
    private var model: CGRect
    public private(set) var choice: Int? { didSet { if choice != oldValue { showChoice() } } }

    private lazy var lens: SelectorLiquidLens = {
        let lens = SelectorLiquidLens(tint: Self.fill) { [weak self] in self?.model ?? .zero }
        lens.space = strip
        lens.titles = row
        lens.anchor = self
        lens.capsuleView = capsule
        // ⚠️ `lens` weakly too: the closure is stored ON it.
        lens.capsuleFrame = { [weak self, weak lens] in
            guard let self, let lens else { return .zero }
            return capsule.convert(capsule.bounds, to: lens.glass)
        }
        return lens
    }()

    /// The tabs' own fill (`PagedTabBar.lensTint`).
    private static let fill = UIColor.secondarySystemFill

    /// `choices` at `cells`, in the bar's own space, `chosen` the one it comes up
    /// with.
    public init(_ choices: [UIImage], cells: [CGRect], chosen: Int) {
        self.cells = cells
        pictures = choices.map { UIImageView(image: $0.withRenderingMode(.alwaysOriginal)) }
        model = cells.indices.contains(chosen) ? cells[chosen] : .zero
        choice = cells.indices.contains(chosen) ? chosen : nil
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        capsule.cornerConfiguration = .capsule()
        addSubview(capsule)
        capsule.contentView.addSubview(strip)
        strip.addSubview(lens.body)
        strip.addSubview(row)
        for picture in pictures {
            picture.contentMode = .center
            row.addSubview(picture)
        }
        strip.alpha = 0
        showChoice()
    }

    /// The chosen picture whole, the others back.
    private func showChoice() {
        for (index, picture) in pictures.enumerated() { picture.alpha = index == choice ? 1 : Self.restAlpha }
        lens.titlesChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        for view in [capsule, strip, row] { view.frame = bounds }
        for (picture, cell) in zip(pictures, cells) { picture.frame = cell }
        if case .following = lens.mode { lens.snap() }
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { lens.cancel() }
    }

    /// Comes up at `frame` in `host`, the lens already lifted on its choice.
    public func arrive(in host: UIView, at frame: CGRect) {
        self.frame = frame
        host.addSubview(self)
        layoutIfNeeded()
        lens.beginHold()
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, .arriving), delay: 0,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.capsule.effect = UIGlassEffect(style: .regular)
            self.strip.alpha = 1
        }
    }

    /// How far the lens leans towards the finger, as a share of the way: enough
    /// to feel held. Under the finger itself it stops between two pictures and
    /// its rim bends the one it is on.
    private static let lean: CGFloat = 0.1

    /// The finger is on `choice`, `centre` where it is across (this view's
    /// space): the lens springs to that choice. Nil: on none, and the lens
    /// settles into nothing.
    public func choose(_ choice: Int?, pulledTo centre: CGFloat) {
        let was = self.choice
        self.choice = choice
        guard let choice, cells.indices.contains(choice) else {
            guard was != nil else { return }
            lens.tint = .clear
            lens.endHold()
            if MotionPreference.reducesMotion { lens.snap() }
            return
        }
        let cell = cells[choice]
        let reach = min(max(centre, cell.minX), cell.maxX) - cell.midX
        model = cell.offsetBy(dx: Self.lean * reach, dy: 0)
        if was == nil {
            lens.tint = Self.fill
            lens.snap()
            lens.beginHold()
        }
        lens.modelMoved()
    }

    /// Put away: the glass goes as it came, the lens with it.
    public func leave(animated: Bool) {
        guard animated, window != nil else { return removeFromSuperview() }
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, .leaving), delay: 0,
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
        ) {
            self.capsule.effect = nil
            self.strip.alpha = 0
            self.lens.glass.alpha = 0
        } completion: { _ in
            self.removeFromSuperview()
        }
    }

    #if DEBUG
    /// The lens as drawn, in this view's space, and whether it is lifted. Tests.
    public var debugLens: (frame: CGRect, isLifted: Bool) { (lens.lensFrame, lens.isLifted) }
    public func debugSettleLens() { _ = lens.runToRest() }
    public var debugPictureAlphas: [CGFloat] { pictures.map(\.alpha) }
    public var debugPictures: [UIImage] { pictures.compactMap(\.image) }
    #endif
}
