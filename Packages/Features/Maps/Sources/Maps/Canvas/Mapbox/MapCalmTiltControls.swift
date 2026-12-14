import DesignSystem
@preconcurrency import MapboxMaps
import UIKit

/// Tilt only on request (#2923, the MVP's `-map-mvp`): the zoom no longer
/// tilts the map. A small glass 2D/3D button near the locate button tilts
/// it (and raises the 3D objects, #2747's pick); two fingers still tilt it;
/// a compass shows while the map is turned or tilted, and puts it back north
/// and flat. Under Reduce Motion: no tilt and no 3D at all — the 3D button
/// is gone and two fingers do not tilt.
@MainActor
final class MapCalmTiltControls: UIView {
    static let side: CGFloat = 44
    static let gap: CGFloat = 8
    /// The tilt the 3D button asks for, and the one past which the map counts
    /// as tilted (the compass shows, the 3D objects rise).
    static let tiltedPitch: CGFloat = 45
    nonisolated static let tiltedAbove: CGFloat = 1
    /// The button's and the compass's camera moves: short, on the user's tap.
    static let moveDuration: TimeInterval = 0.45

    let threeD = UIButton(configuration: .glass())
    let compass = UIButton(configuration: .glass())
    var onThreeD: (() -> Void)?
    var onCompass: (() -> Void)?
    /// Reduce Motion: the 3D button never shows.
    var allowsTilt = true {
        didSet { setNeedsLayout() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        for button in [threeD, compass] {
            button.configuration?.cornerStyle = .capsule
            addSubview(button)
        }
        threeD.accessibilityIdentifier = "map.tilt"
        compass.accessibilityIdentifier = "map.compass"
        compass.accessibilityLabel = "Reset to north"
        compass.configuration?.image = UIImage.symbol(named: "location.north.line.fill")
        compass.isHidden = true
        threeD.addAction(UIAction { [weak self] _ in self?.onThreeD?() }, for: .primaryActionTriggered)
        compass.addAction(UIAction { [weak self] _ in self?.onCompass?() }, for: .primaryActionTriggered)
        apply(bearing: 0, pitch: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The camera now: the 3D button's state, and the compass shown while
    /// the map is turned or tilted, its needle pointing north.
    /// Every camera step calls it: what changed only.
    func apply(bearing: Double, pitch: CGFloat) {
        let tilted = pitch > Self.tiltedAbove
        if tilted != shownTilted {
            shownTilted = tilted
            // A glyph, not a title: "3D" wrapped in the 44-point glass.
            threeD.configuration?.image = UIImage.symbol(named: tilted ? "view.2d" : "view.3d")
            threeD.accessibilityLabel = tilted ? "Flat map" : "Tilt the map"
        }
        if threeD.isHidden == allowsTilt { threeD.isHidden = !allowsTilt }
        let showsCompass = Self.showsCompass(bearing: bearing, pitch: pitch)
        if compass.isHidden == showsCompass {
            compass.isHidden = !showsCompass
            setNeedsLayout()
        }
        if showsCompass {
            compass.imageView?.transform = CGAffineTransform(rotationAngle: CGFloat(-bearing * .pi / 180))
        }
    }

    private var shownTilted: Bool?

    /// Whether the compass shows: the map turned or tilted. Pure.
    nonisolated static func showsCompass(bearing: Double, pitch: CGFloat) -> Bool {
        let turn = abs(bearing.truncatingRemainder(dividingBy: 360))
        return min(turn, 360 - turn) > 0.5 || pitch > tiltedAbove
    }

    /// The buttons stacked upwards from the bottom: the 3D button, then the
    /// compass above it; hidden ones take no room.
    override func layoutSubviews() {
        super.layoutSubviews()
        var y = bounds.maxY
        for button in [threeD, compass] where !button.isHidden {
            y -= Self.side
            button.frame = CGRect(x: bounds.maxX - Self.side, y: y, width: Self.side, height: Self.side)
            y -= Self.gap
        }
    }

    /// The frames shown, in `view`'s points: the faces keep clear of them.
    func shownFrames(in view: UIView) -> [CGRect] {
        guard !isHidden, window != nil else { return [] }
        return [threeD, compass].filter { !$0.isHidden }.map { $0.convert($0.bounds, to: view) }
    }

    /// Only the buttons take touches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit !== self else { return nil }
        return hit
    }
}

extension MapboxCanvas {
    /// The MVP's tilt (#2923): the 3D button and the compass, two fingers
    /// tilting unless Reduce Motion, Mapbox's own compass gone.
    func installCalmTilt() {
        let controls = MapCalmTiltControls()
        let reduces = UIAccessibility.isReduceMotionEnabled
        controls.allowsTilt = !reduces
        mapView.gestures.options.pitchEnabled = !reduces
        mapView.ornaments.options.compass.visibility = .hidden
        controls.onThreeD = { [weak self] in self?.toggleCalmTilt() }
        controls.onCompass = { [weak self] in self?.resetCalmOrientation() }
        container.addSubview(controls)
        calmTilt = controls
        map.onCameraChanged.observe { [weak self] change in
            self?.calmCameraChanged(change.cameraState)
        }.store(in: &cancelables)
    }

    /// Lays the controls above the locate button, its trailing edge's.
    func layOutCalmTilt(above locate: CGRect?) {
        guard let controls = calmTilt else { return }
        let side = MapCalmTiltControls.side, gap = MapCalmTiltControls.gap
        let anchor = locate ?? CGRect(
            x: container.bounds.maxX - 16 - side, y: container.bounds.maxY - container.safeAreaInsets.bottom - 120,
            width: side, height: side
        )
        let height = 2 * side + gap
        controls.frame = CGRect(x: anchor.maxX - side, y: anchor.minY - gap - height, width: side, height: height)
    }

    /// The 3D button: tilted to `tiltedPitch`, or flat again — about the
    /// screen's centre, on the viewer's tap.
    func toggleCalmTilt() {
        let tilted = map.cameraState.pitch > MapCalmTiltControls.tiltedAbove
        mapView.camera.ease(
            to: CameraOptions(pitch: tilted ? 0 : MapCalmTiltControls.tiltedPitch),
            duration: MapCalmTiltControls.moveDuration, curve: .easeInOut
        )
    }

    /// The compass: north up and flat again.
    func resetCalmOrientation() {
        mapView.camera.ease(
            to: CameraOptions(bearing: 0, pitch: 0), duration: MapCalmTiltControls.moveDuration, curve: .easeInOut
        )
    }

    /// Every camera step: the controls follow; the 3D objects rise with the
    /// tilt and go once flat (never under Reduce Motion).
    private func calmCameraChanged(_ state: CameraState) {
        calmTilt?.apply(bearing: state.bearing, pitch: state.pitch)
        let raised = !UIAccessibility.isReduceMotionEnabled && state.pitch > MapCalmTiltControls.tiltedAbove
        guard raised != calmObjectsRaised else { return }
        calmObjectsRaised = raised
        setTiltObjects(raised)
    }
}
