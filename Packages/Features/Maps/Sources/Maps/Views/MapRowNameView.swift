import DesignSystem
import UIKit

/// A first name under the row's bubble (#2934), in two inks (#3137): the
/// appearance's over the map, white over space.
///
/// The white sweeps the name as the globe's edge passes it, each letter when
/// the edge reaches it, and leaves the same way. Each part has the ink of
/// what is behind it all along: one colour blended over the whole name would
/// stop on a grey nobody reads, wherever the fingers stop.
final class MapRowNameView: UIView {
    /// How wide the blend is between the two inks, in points.
    static let softness: CGFloat = 4
    /// How long the white takes to join the globe's edge: the fingers lead
    /// it, and a fast pinch still shows it sweep.
    static let followDuration: TimeInterval = 0.3
    /// Reduce Motion's plain fade.
    static let fadeDuration: TimeInterval = 0.2

    private let inkLabel = UILabel()
    private let spaceLabel = UILabel()
    /// The white's mask, on it only while the edge is on the name. A square,
    /// so its axis is the edge's true direction.
    private let sweep = CAGradientLayer()
    private var textWidth: CGFloat = 0
    /// The last change: an older one's end says nothing.
    private var change = 0

    /// Where the globe's edge was last told to be. Nil: not told yet, read
    /// as the map.
    private(set) var edge: MapSpace.Edge?
    /// The edge as the name shows it, kept within its reach.
    private var shown = MapSpace.Edge.onMap

    var text: String? {
        get { inkLabel.text }
        set {
            guard newValue != inkLabel.text else { return }
            inkLabel.text = newValue
            spaceLabel.text = newValue
            textWidth = inkLabel.intrinsicContentSize.width
            setNeedsLayout()
        }
    }

    init(font: UIFont) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        for label in [inkLabel, spaceLabel] {
            label.font = font
            label.adjustsFontForContentSizeCategory = false
            label.textAlignment = .center
            label.numberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.isAccessibilityElement = false
            addSubview(label)
        }
        inkLabel.textColor = .label
        spaceLabel.textColor = .white
        spaceLabel.isHidden = true
        sweep.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MapRowNameView, _) in view.settle() }
    }

    /// The appearance turning under a name whose own traits say nothing of it
    /// (`isWhiteAlready`), watched on the window the name is in.
    private weak var watchedWindow: UIWindow?
    private var windowWatch: (any UITraitChangeRegistration)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let windowWatch { watchedWindow?.unregisterForTraitChanges(windowWatch) }
        watchedWindow = window
        windowWatch = window?.registerForTraitChanges(
            [UITraitUserInterfaceStyle.self]
        ) { [weak self] (_: UIWindow, _) in
            self?.settle()
        }
        if window != nil { settle() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let now = kept(edge ?? .onMap)
        guard inkLabel.frame != bounds || shown != now else { return }
        inkLabel.frame = bounds
        spaceLabel.frame = bounds
        shown = now
        change += 1
        settle()
    }

    /// The name takes the inks of what is behind it. Nothing is laid out nor
    /// drawn again: a mask moves over two labels already drawn.
    func setEdge(_ edge: MapSpace.Edge?, animated: Bool) {
        self.edge = edge
        let last = shown
        shown = kept(edge ?? .onMap)
        guard shown != last else { return }
        change += 1
        guard animated, window != nil, !isWhiteAlready else { return settle() }
        guard !MotionPreference.reducesMotion else {
            return UIView.transition(
                with: self, duration: Self.fadeDuration, options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: settle
            )
        }
        follow(from: last)
    }

    /// `edge` within the name's reach: past it on either side, the name is
    /// all in one ink. Under Reduce Motion it is on one side or the other,
    /// and keeps its side within the margin.
    private func kept(_ edge: MapSpace.Edge) -> MapSpace.Edge {
        if MotionPreference.reducesMotion, edge.past.isFinite {
            guard abs(edge.past) > MapSpace.margin else { return shown.past.isFinite ? .onMap : shown }
            return edge.past > 0 ? .onSpace : .onMap
        }
        let width = min(textWidth, bounds.width), height = bounds.height
        let reach = Double((abs(edge.outward.dx) * width + abs(edge.outward.dy) * height + Self.softness) / 2)
        return abs(edge.past) < reach ? edge : (edge.past > 0 ? .onSpace : .onMap)
    }

    private func follow(from last: MapSpace.Edge) {
        let change = change
        // An end off the name has no axis: the other's, or the edge's own.
        let axis = [shown, last].first { $0.past.isFinite } ?? edge ?? .onMap
        let reach = Double(side + Self.softness) / 2
        func locations(_ edge: MapSpace.Edge) -> [NSNumber] {
            self.locations(min(max(edge.past, -reach), reach))
        }
        let from = sweep.presentation()?.locations ?? locations(last)
        let to = locations(shown)
        let animation = CABasicAnimation(keyPath: "locations")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = Self.followDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.change == change else { return }
                self.settle()
            }
        }
        place(axis: axis.outward)
        inkLabel.isHidden = false
        spaceLabel.isHidden = false
        spaceLabel.layer.mask = sweep
        sweep.locations = to
        sweep.add(animation, forKey: "locations")
        CATransaction.commit()
    }

    /// The name at rest: one label where one ink is enough, both where the
    /// edge stands on it.
    private func settle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sweep.removeAnimation(forKey: "locations")
        inkLabel.textColor = isDarkApp ? .white : .label
        let isCrossed = shown.past.isFinite && !isWhiteAlready
        let isWhite = shown.past > 0 && !isWhiteAlready
        spaceLabel.isHidden = !isCrossed && !isWhite
        inkLabel.isHidden = !isCrossed && isWhite
        if isCrossed {
            place(axis: shown.outward)
            sweep.locations = locations(shown.past)
        }
        spaceLabel.layer.mask = isCrossed ? sweep : nil
        CATransaction.commit()
    }

    /// A dark appearance's name is white over the map too: one label.
    private var isWhiteAlready: Bool { traitCollection.userInterfaceStyle == .dark || isDarkApp }

    /// ⚠️ THE WINDOW'S APPEARANCE, NOT THE NAME'S (#3269). The row stands on
    /// UIKit's bottom scroll edge, which may turn what it carries light or dark
    /// by what is behind it: the globe under it turned the row light, and its
    /// names black, in a dark app (filmed on the iPhone, iOS 27.2). Only a dark
    /// app is held: in a light one the name keeps the ink its own traits give.
    private var isDarkApp: Bool { window?.traitCollection.userInterfaceStyle == .dark }

    /// The mask's side: the name whole, whichever way the edge comes.
    private var side: CGFloat { hypot(bounds.width, bounds.height) }

    private func place(axis: CGVector) {
        sweep.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        sweep.startPoint = CGPoint(x: 0.5 - axis.dx / 2, y: 0.5 - axis.dy / 2)
        sweep.endPoint = CGPoint(x: 0.5 + axis.dx / 2, y: 0.5 + axis.dy / 2)
    }

    /// Where the blend starts and ends along the axis, the edge being `past`
    /// points beyond the name's centre: white on space's side.
    private func locations(_ past: Double) -> [NSNumber] {
        let side = Double(max(side, 1)), soft = Double(Self.softness) / 2
        return [NSNumber(value: 0.5 + (-past - soft) / side), NSNumber(value: 0.5 + (-past + soft) / side)]
    }

    // MARK: - Tests

    enum DebugInk: Equatable { case appearance, white, both }
    var debugInk: DebugInk { spaceLabel.isHidden ? .appearance : inkLabel.isHidden ? .white : .both }
    /// The appearance's label, as set: `.label` in a light app, white in a dark one.
    var debugInkColor: UIColor { inkLabel.textColor }
    /// Whether the white is masked: only while the edge is on the name.
    var debugIsMasked: Bool { spaceLabel.layer.mask != nil }
}
