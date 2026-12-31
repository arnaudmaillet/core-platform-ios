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
        mvp.placeAsk += 1
        let ask = mvp.placeAsk
        let asks = mvp.placeTitle.rest(at: centre, level: level) {
            CountryAtlas.shared.country(owning: $0)?.name
        }
        showPlaceTitle()
        guard asks, let level else { return }
        guard let namer = mvp.areaNamer else { return named(nil, at: centre, level: level) }
        Task { [weak self] in
            let area = await namer.area(at: centre)
            guard let self, ask == mvp.placeAsk else { return }
            mvp.placeAnswered = ask
            named(area, at: centre, level: level)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + MapPlaceTitle.patience) { [weak self] in
            guard let self, ask == mvp.placeAsk, mvp.placeAnswered != ask else { return }
            named(nil, at: centre, level: level)
        }
    }

    private func named(_ area: MapArea?, at place: CLLocationCoordinate2D, level: MapPlaceTitle.Level) {
        if mvp.placeTitle.answer(area, at: place, level: level) { usageSeam() }
        showPlaceTitle()
    }

    /// The camera's zoom, as Mapbox counts it.
    private var restZoom: Double {
        let scale = canvas.visibleRect.width / max(canvas.view.bounds.width, 1)
        return scale > 0 ? log2(WebMercator.worldSide / (512 * scale)) : 0
    }

    /// The name as the bar shows it now. What is already right is not written
    /// again.
    func showPlaceTitle() {
        let name = mvp.placeTitle.text, outlined = Self.outlinesPlaceTitle
        if navigationItem.title != name { navigationItem.title = name }
        let drawn = navigationItem.titleView as? OutlinedLabel
        if (outlined ? name : nil) != drawn?.text {
            navigationItem.titleView = outlined ? name.map(Self.outlinedTitle) : nil
        }
        if outlined {
            mvp.barEdge?.remove()
            mvp.barEdge = nil
        } else if mvp.barEdge == nil {
            mvp.barEdge = SoftBarEdgeView.install(in: self, below: barsStack)
        }
    }

    /// The danmaku's text (#3240), at a bar title's size and weight. The title
    /// is VoiceOver's: the picture of it says nothing.
    private static func outlinedTitle(_ name: String) -> UIView {
        let label = OutlinedLabel()
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.text = name
        label.accessibilityTraits = .header
        return label
    }
}
