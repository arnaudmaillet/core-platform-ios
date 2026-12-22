import DesignSystem
import UIKit

/// How far a chip's action is, for one that takes a while and stays on the
/// sheet (#3111, "Save to Photos"). The screen says it; the chip shows it.
@MainActor
public final class ShareActionProgress {
    public enum State: Equatable {
        case idle
        /// 0 to 1.
        case running(Double)
        case done
    }

    public var state: State = .idle {
        didSet { if state != oldValue { onChange?(state) } }
    }
    /// What a touch on the chip does while the action runs.
    public var onStop: (@MainActor () -> Void)?
    /// The chip's.
    var onChange: (@MainActor (State) -> Void)?

    public init() {}

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    func stop() { onStop?() }
}

/// The ring round a chip's circle while its action runs: a quiet track, and
/// the tint's arc over it.
final class ShareActionRing: UIView {
    private static let width: CGFloat = 3
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private(set) var fraction: CGFloat?

    init(around circle: UIView) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for ring in [track, arc] {
            ring.fillColor = nil
            ring.lineWidth = Self.width
            ring.lineCap = .round
            layer.addSublayer(ring)
        }
        arc.strokeEnd = 0
        isHidden = true
        pin(to: circle)
        applyColours()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in
            self.applyColours()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Nil takes the ring away.
    func setFraction(_ value: Double?) {
        fraction = value.map { CGFloat(min(max($0, 0), 1)) }
        isHidden = fraction == nil
        // A sliver from the start: an empty ring reads as nothing happening.
        arc.strokeEnd = fraction.map { max($0, 0.03) } ?? 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: (bounds.width - Self.width) / 2,
            startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true
        ).cgPath
        for ring in [track, arc] {
            ring.frame = bounds
            ring.path = path
        }
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        applyColours()
    }

    private func applyColours() {
        track.strokeColor = UIColor.tertiarySystemFill.resolvedColor(with: traitCollection).cgColor
        arc.strokeColor = tintColor.resolvedColor(with: traitCollection).cgColor
    }
}
