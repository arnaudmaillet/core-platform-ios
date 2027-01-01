import CoreLocation
import DesignSystem
import LaunchArguments
import UIKit

// The place's name in the top bar (#3240, `MapPlaceTitle`): the navigation
// item's own title over UIKit's soft top edge. Behind `-map-place-outlined`,
// the same name in the danmaku's outlined text, no edge of its own: the two
// are compared on the owner's iPhone, then one goes.

extension MapsViewController {
    static var outlinesPlaceTitle: Bool { DebugFlags.isOn("-map-place-outlined") }

    /// The map rests (`canvasDidRest`): where its centre is, named.
    func placeTitleRested() {
        let centre = canvas.centerCoordinate
        let level = MapPlaceTitle.level(zoom: restZoom, naming: mvp.places.scale.naming)
        mvp.isPlaceMoving = false
        mvp.placeAsk += 1
        let ask = mvp.placeAsk
        let asks = mvp.placeTitle.rest(at: centre, level: level) {
            CountryAtlas.shared.country(owning: $0)?.name
        }
        showPlaceTitle()
        guard asks else { return }
        guard let namer = mvp.areaNamer else { return named(nil, at: centre) }
        Task { [weak self] in
            let area = await namer.area(at: centre)
            guard let self, ask == mvp.placeAsk else { return }
            mvp.placeAnswered = ask
            named(area, at: centre)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + MapPlaceTitle.patience) { [weak self] in
            guard let self, ask == mvp.placeAsk, mvp.placeAnswered != ask else { return }
            named(nil, at: centre)
        }
    }

    /// A frame of a drag, a pinch or a glide: the name follows, ten times a
    /// second at most. One question on its way at a time, and none sooner
    /// than `placeAskInterval` after the last: each is a request.
    func placeTitleMoves(now: TimeInterval = CACurrentMediaTime()) {
        guard now - mvp.placeMovedAt >= 0.1 else { return }
        mvp.placeMovedAt = now
        // What was asked at the last rest is not where the map is any more.
        if !mvp.isPlaceMoving {
            mvp.isPlaceMoving = true
            mvp.placeAsk += 1
        }
        let centre = canvas.centerCoordinate
        let level = MapPlaceTitle.level(zoom: restZoom, naming: mvp.places.scale.naming)
        var title = mvp.placeTitle
        let asks = title.move(at: centre, level: level) { CountryAtlas.shared.country(owning: $0)?.name }
        let waits = mvp.isAskingOnTheMove || now - mvp.placeAskedAt < Self.placeAskInterval
        // Not asked now: asked a moment later, from the same step.
        if asks, waits { title.forgetAsk(from: mvp.placeTitle) }
        mvp.placeTitle = title
        showPlaceTitle()
        guard asks, !waits, let namer = mvp.areaNamer else { return }
        mvp.isAskingOnTheMove = true
        mvp.placeAskedAt = now
        let ask = mvp.placeAsk
        Task { [weak self] in
            let area = await namer.area(at: centre)
            guard let self else { return }
            mvp.isAskingOnTheMove = false
            guard ask == mvp.placeAsk else { return }
            mvp.placeTitle.answer(area, at: centre, atRest: false)
            showPlaceTitle()
        }
    }

    static let placeAskInterval: TimeInterval = 0.4

    private func named(_ area: MapArea?, at place: CLLocationCoordinate2D) {
        if mvp.placeTitle.answer(area, at: place) { usageSeam() }
        showPlaceTitle()
    }

    /// The camera's zoom, as Mapbox counts it.
    private var restZoom: Double {
        let scale = canvas.visibleRect.width / max(canvas.view.bounds.width, 1)
        return scale > 0 ? log2(WebMercator.worldSide / (512 * scale)) : 0
    }

    /// The name leads the bar, as a screen's title does (the owner,
    /// 2027-01-01): UIKit's own leading title, in a larger font.
    func installPlaceTitle() {
        navigationItem.style = .browser
        // The bar's second line lifts the name: Mapbox's marks stand there (#3268).
        navigationItem.subtitleView = MapMarksLine { [weak self] in
            (self?.canvas as? MapboxCanvas)?.openInfo()
        }
        showPlaceTitle()
    }

    /// Mapbox's marks stand under it in the height of the bar's buttons (#3268).
    static let placeTitleSize: CGFloat = 20

    /// A long name is written smaller, down to a bar title's own size, before
    /// it is cut (`placeTitleCut`).
    static func placeTitleFont(_ name: String, width: CGFloat) -> UIFont {
        let full = UIFont.systemFont(ofSize: placeTitleSize, weight: .bold)
        let drawn = (name as NSString).size(withAttributes: [.font: full]).width
        guard drawn > width, drawn > 0 else { return full }
        return full.withSize(max((placeTitleSize * width / drawn).rounded(.down), 17))
    }

    /// `name` as it fits in `width`, its end cut when it must be. ⚠️ Not left
    /// to UIKit: short of room, it takes the whole title away ("United Kingdom"
    /// beside "Allow location" at 375 pt), and the bar is never empty.
    static func placeTitleCut(_ name: String, font: UIFont, width: CGFloat) -> String {
        let fits = { (text: String) in (text as NSString).size(withAttributes: [.font: font]).width <= width }
        guard !fits(name) else { return name }
        var kept = name
        while kept.count > 1 {
            kept.removeLast()
            let cut = kept.trimmingCharacters(in: .whitespaces) + "…"
            if fits(cut) { return cut }
        }
        return name
    }

    /// What the bar's buttons leave it: 44 pt bubbles 12 pt apart, 20 pt from
    /// the screen's edges; a guest's "Allow location" before it, as wide as
    /// its words (#1907).
    var placeTitleWidth: CGFloat {
        let bubbles = CGFloat(navigationItem.rightBarButtonItems?.count ?? 0)
        let bar = navigationController?.navigationBar.bounds.width ?? view.bounds.width
        return bar - placeTitleLeading - (bubbles * 56 + 20)
    }

    /// Where it starts: at the screen's edge, or after the leading buttons.
    var placeTitleLeading: CGFloat {
        let leading = (navigationItem.leftBarButtonItems ?? []).map { BarSelectorBudget.width(of: $0) + 12 }
        return 20 + leading.reduce(0, +)
    }

    /// The name as the bar shows it now. What is already right is not written
    /// again.
    func showPlaceTitle() {
        let name = mvp.placeTitle.text, outlined = Self.outlinesPlaceTitle
        let width = placeTitleWidth, font = Self.placeTitleFont(name, width: width)
        if navigationItem.title != name { navigationItem.title = name }
        let drawnTitle = AttributedString(Self.placeTitleCut(name, font: font, width: width), attributes: AttributeContainer([
            .font: font,
            .foregroundColor: mvp.titleSide == .space ? UIColor.white : .label
        ]))
        if navigationItem.attributedTitle != drawnTitle { navigationItem.attributedTitle = drawnTitle }
        let drawn = navigationItem.titleView as? OutlinedLabel
        if (outlined ? name : nil) != drawn?.text {
            navigationItem.titleView = outlined ? Self.outlinedTitle(name, font: font) : nil
        }
        if outlined {
            mvp.barEdge?.remove()
            mvp.barEdge = nil
        } else if mvp.barEdge == nil {
            // Mapbox's logo stands over the edge, never blurred by it (#3268).
            let logo = (canvas as? MapboxCanvas)?.mapView.ornaments.logoView
            mvp.barEdge = SoftBarEdgeView.install(in: self, below: logo ?? barsStack)
        }
    }

    /// Once the globe has left the corner, the name stands on space: white,
    /// as the row's names at the foot (#3137).
    func placeTitleFollows(_ world: MapSpace.World) {
        let corner = CGPoint(x: 40, y: max(view.safeAreaInsets.top - 27, 0))
        let side = MapSpace.side(at: corner, of: world, last: mvp.titleSide)
        guard side != mvp.titleSide else { return }
        mvp.titleSide = side
        showPlaceTitle()
    }

    /// The danmaku's text (#3240), in the title's own font. The title
    /// is VoiceOver's: the picture of it says nothing.
    private static func outlinedTitle(_ name: String, font: UIFont) -> UIView {
        let label = OutlinedLabel()
        label.font = font
        label.text = name
        label.accessibilityTraits = .header
        return label
    }
}
