#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import MediaCore
import UIKit

/// What the marker store asks of its canvas.
@MainActor
protocol MapboxMarkerStoreHost: AnyObject {
    /// What the feature dresses `marker` in.
    func dress(for marker: any MapMarker) -> MapMarkerDress
    /// Whether `id`'s marker has the featured view on it (its card is grown or
    /// folding: not a picture of the marker at rest).
    func isFeaturing(_ id: String) -> Bool
    /// `markers` are drawn on the layer for the first time.
    func didFirstDraw(_ markers: [any MapMarker])
}

/// The Mapbox engine's markers (#2612): one entry per marker on the map, each
/// with the view its bitmap is drawn from, and the layer they are drawn on.
///
/// ## A marker's picture is its MapKit view's
/// Each marker keeps a MODEL VIEW: the very view MapKit draws it with
/// (`MapAnnotationView`, `MapClusterAnnotationView`), used as a plain view
/// off screen and configured the same way, from the feature's model and dress.
/// So the layer's still is the MapKit marker's twin by construction — its
/// card (`PinCardView`), cover or preview-sheet frame, author, icon, dress,
/// voice and channel marks — and the hero, the reveal and the featured view
/// read the same card (`markerCard(for:)`). The featured view IS that model
/// view, lent to a view annotation (`MapboxFeaturedHost`).
///
/// ## Drawn when it has something to show, a few per frame
/// - A marker joins the layer once it is dressed (`MapMarkerDressing`): a
///   media marker with a picture, as MapKit holds a bare one back.
/// - Its picture is watched (`Fingerprint`) for a while after each
///   configure: a cover, an author or a preview frame landing draws it again.
/// - Every draw waits its turn in `MapMarkerRedrawQueue`: ≤ 3 per frame.
@MainActor
final class MapboxMarkerStore {
    /// One marker on the map.
    final class Entry {
        let id: String
        let marker: any MapMarker
        let view: any MapMotionMarker
        /// Whether its feature is in the source (it has been drawn once).
        var inSource = false
        /// The coordinate its feature carries.
        var drawnCoordinate: CLLocationCoordinate2D?
        var drawnSortKey: Double?
        /// What its picture was at the last look.
        var fingerprint: Fingerprint?
        /// Watched until then.
        var watchUntil: CFTimeInterval = 0

        init(id: String, marker: any MapMarker, view: any MapMotionMarker) {
            self.id = id
            self.marker = marker
            self.view = view
        }
    }

    /// What a marker's picture is made of, compared by identity: a change
    /// means a redraw.
    struct Fingerprint: Equatable {
        let cover: ObjectIdentifier?
        let avatar: ObjectIdentifier?
        let hasIcon: Bool
        let hasPreview: Bool
        let isDressed: Bool
        let dress: MapMarkerDress
    }

    /// How long a marker's picture is watched after a configure.
    static let watchSeconds: CFTimeInterval = 12
    /// Room round the card for its shadow, in the bitmap.
    static let shadowPad: CGFloat = 8

    weak var host: (any MapboxMarkerStoreHost)?
    /// The symbol layer, or the packed faces (`-map-packed-markers`, #2628).
    private let layer: any MapboxMarkerSurface
    private let imagePipeline: ImagePipeline
    private let iconCatalog: (any AnimatedIconProviding)?
    private let previewCatalog: AnimatedIconCatalog?
    /// The markers, in the order they arrived.
    private(set) var order: [String] = []
    private var entries: [String: Entry] = [:]
    private var idsByObject: [ObjectIdentifier: String] = [:]
    private var nextID = 0
    private var queue = MapMarkerRedrawQueue()
    private var ticker: CADisplayLink?
    private var tick = 0
    private var newlyDrawn: [any MapMarker] = []

    init(
        layer: any MapboxMarkerSurface, imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?, previewCatalog: AnimatedIconCatalog?
    ) {
        self.layer = layer
        self.imagePipeline = imagePipeline
        self.iconCatalog = iconCatalog
        self.previewCatalog = previewCatalog
    }

    // MARK: - Lookup

    var markers: [any MapMarker] { order.compactMap { entries[$0]?.marker } }
    /// The markers whose feature is in the layer's source.
    var drawnCount: Int { entries.values.count { $0.inSource } }
    func id(of marker: any MapMarker) -> String? { idsByObject[ObjectIdentifier(marker)] }
    func entry(_ id: String) -> Entry? { entries[id] }
    func entry(for marker: any MapMarker) -> Entry? { id(of: marker).flatMap { entries[$0] } }

    // MARK: - Arrivals, changes, departures

    func add(_ markers: [any MapMarker]) {
        for marker in markers where id(of: marker) == nil {
            guard let view = Self.makeView(for: marker) else { continue }
            nextID += 1
            let entry = Entry(id: "m\(nextID)", marker: marker, view: view)
            entries[entry.id] = entry
            idsByObject[ObjectIdentifier(marker)] = entry.id
            order.append(entry.id)
            configure(entry)
        }
        startTicking()
    }

    /// Draws `marker` again from its model and dress, its feature moved if
    /// its coordinate did.
    func refresh(_ marker: any MapMarker) {
        guard let entry = entry(for: marker) else { return }
        configure(entry)
        if entry.inSource { layer.update([feature(of: entry)]) }
        startTicking()
    }

    /// The markers leave: their features and pictures go at once — Mapbox's
    /// own leaving, no fade (the owner).
    func remove(_ markers: [any MapMarker]) {
        var drawn: [String] = []
        for marker in markers {
            guard let id = id(of: marker), let entry = entries.removeValue(forKey: id) else { continue }
            idsByObject[ObjectIdentifier(marker)] = nil
            order.removeAll { $0 == id }
            queue.remove(id)
            if entry.inSource { drawn.append(id) }
        }
        layer.remove(drawn)
    }

    /// The layer was (re)installed: every drawn marker goes back in it.
    func reinstall() {
        for entry in entries.values {
            entry.inSource = false
            entry.fingerprint = nil
            queue.enqueue(entry.id)
        }
        startTicking()
    }

    /// `id`'s featured view folded and left: its marker is drawn at rest again.
    func featuringEnded(_ id: String) {
        guard entries[id] != nil else { return }
        queue.enqueue(id)
        startTicking()
    }

    /// `id`'s featured view has folded back to the marker's look: its bitmap
    /// is drawn now, before the marker shows again — a marker featured before
    /// its first draw was drawn from the grown card.
    func redrawAtRest(_ id: String) {
        guard let entry = entries[id], entry.inSource, layer.isInstalled else { return }
        try? layer.setPicture(of: entry) { picture(of: entry) }
    }

    // MARK: - Pictures

    /// The bitmap `entry`'s marker shows: its model view drawn, shadow and
    /// all, centred on the coordinate (the pad is even on every side).
    func picture(of entry: Entry) -> UIImage {
        Self.render(entry.view)
    }

    private func configure(_ entry: Entry) {
        let dress = host?.dress(for: entry.marker) ?? .neutral
        if let single = entry.marker as? MapAnnotation, let view = entry.view as? MapAnnotationView {
            view.configure(
                with: single.pin, dress: dress, imagePipeline: imagePipeline,
                iconCatalog: iconCatalog, previewCatalog: previewCatalog
            )
        } else if let group = entry.marker as? MapComputedCluster, let view = entry.view as? MapClusterAnnotationView {
            view.configure(
                with: group, dress: dress, imagePipeline: imagePipeline,
                iconCatalog: iconCatalog, previewCatalog: previewCatalog
            )
        }
        entry.watchUntil = CACurrentMediaTime() + Self.watchSeconds
        // Drawn again whatever the fingerprint says: the dress or the face can
        // change under the same pictures.
        entry.fingerprint = nil
    }

    private func feature(of entry: Entry) -> Feature {
        let coordinate = entry.marker.coordinate
        let sortKey = Self.sortKey(of: entry)
        entry.drawnCoordinate = coordinate
        entry.drawnSortKey = sortKey
        return MapboxMarkerLayerSpec.feature(id: entry.id, coordinate: coordinate, sortKey: sortKey)
    }

    private static func sortKey(of entry: Entry) -> Double {
        let pin = (entry.marker as? MapAnnotation)?.pin ?? (entry.marker as? MapComputedCluster)?.representative
        return MapboxMarkerLayerSpec.sortKey(
            isLocked: entry.view.card.dress.isLocked, likes: Int(clamping: pin?.likeCount ?? 0)
        )
    }

    private static func fingerprint(of entry: Entry) -> Fingerprint {
        let card = entry.view.card
        return Fingerprint(
            cover: card.imageView.image.map(ObjectIdentifier.init),
            avatar: card.textAvatar.map(ObjectIdentifier.init),
            hasIcon: card.wornIcon != nil,
            hasPreview: card.wornPreview != nil,
            isDressed: (entry.view as? any MapMarkerDressing)?.isDressed ?? true,
            dress: card.dress
        )
    }

    // MARK: - The frame loop

    private func startTicking() {
        guard ticker == nil else { return }
        let link = CADisplayLink(target: MapboxMarkerTicker(self), selector: #selector(MapboxMarkerTicker.tick(_:)))
        link.add(to: .main, forMode: .common)
        ticker = link
    }

    fileprivate func step(at now: CFTimeInterval) {
        tick += 1
        // Every few frames, the watched markers whose picture changed queue.
        if tick % 4 == 0 { look(now: now) }
        for id in queue.nextBatch() { draw(id) }
        flushFirstDraws()
        let watching = entries.values.contains { $0.watchUntil > now }
        if queue.isEmpty, !watching {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func look(now: CFTimeInterval) {
        for id in order {
            guard let entry = entries[id], entry.watchUntil > now || entry.fingerprint == nil else { continue }
            let print = Self.fingerprint(of: entry)
            guard print != entry.fingerprint else { continue }
            entry.fingerprint = print
            guard print.isDressed else { continue }
            queue.enqueue(id)
        }
    }

    private func draw(_ id: String) {
        // Before the style has loaded there is no layer: every marker is
        // queued again once it is (`reinstall`).
        guard let entry = entries[id], layer.isInstalled else { return }
        // A featured card is grown or folding: drawn again once it is back at
        // rest. ⚠️ BUT A MARKER FEATURED BEFORE ITS FIRST DRAW STILL JOINS THE
        // LAYER (hidden under its view): featured at once on a restored map,
        // it was never on the layer and never reported shown — and a tap or
        // a QA opener could not find it.
        let featuring = host?.isFeaturing(id) == true
        guard !featuring || !entry.inSource else { return }
        do {
            try layer.setPicture(of: entry) { picture(of: entry) }
        } catch {
            print("[mapbox] marker picture not taken: \(error)")
            return
        }
        if !entry.inSource {
            entry.inSource = true
            layer.add([feature(of: entry)])
            // Its state was set before it existed: set again, so the layer
            // never draws it under its own featured view.
            if featuring { layer.setState(MapboxMarkerLayerSpec.featuredKey, true, for: id, applied: nil) }
            newlyDrawn.append(entry.marker)
        } else if entry.drawnSortKey != Self.sortKey(of: entry) {
            layer.update([feature(of: entry)])
        }
    }

    private func flushFirstDraws() {
        guard !newlyDrawn.isEmpty else { return }
        let drawn = newlyDrawn
        newlyDrawn.removeAll()
        host?.didFirstDraw(drawn)
    }

    // MARK: - Model views and their bitmaps

    /// The view a marker is drawn from: MapKit's own marker view.
    static func makeView(for marker: any MapMarker) -> (any MapMotionMarker)? {
        switch marker {
        case is MapAnnotation: return MapAnnotationView(annotation: nil, reuseIdentifier: nil)
        case is MapComputedCluster: return MapClusterAnnotationView(annotation: nil, reuseIdentifier: nil)
        default: return nil
        }
    }

    /// `view` drawn to a bitmap: its subviews (the card, its furniture) at
    /// rest, under the shadow its own layer wears, with `pad` of room on every
    /// side (a country's flag disc too, `MapboxCountryFlags`).
    ///
    /// ⚠️ THE SHADOW IS THE VIEW'S, NOT THE CARD'S — and `render(in:)` does not
    /// draw a layer's shadow. It is drawn round the whole picture, from the
    /// layer's own values (none under an icon with its art).
    static func render(_ view: UIView, pad: CGFloat = shadowPad) -> UIImage {
        view.layoutIfNeeded()
        let size = CGSize(width: view.bounds.width + 2 * pad, height: view.bounds.height + 2 * pad)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let shadow = view.layer
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            if shadow.shadowOpacity > 0, let color = shadow.shadowColor {
                cg.setShadow(
                    offset: shadow.shadowOffset, blur: shadow.shadowRadius * 2,
                    color: color.copy(alpha: CGFloat(shadow.shadowOpacity))
                )
            }
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            cg.translateBy(x: pad, y: pad)
            for subview in view.subviews where !subview.isHidden && subview.alpha > 0 {
                cg.saveGState()
                cg.translateBy(x: subview.frame.minX, y: subview.frame.minY)
                subview.layer.render(in: cg)
                cg.restoreGState()
            }
            cg.endTransparencyLayer()
        }
    }
}

/// The store's frame loop, holding it weakly (a display link retains its
/// target).
private final class MapboxMarkerTicker: NSObject {
    weak var store: MapboxMarkerStore?
    init(_ store: MapboxMarkerStore) { self.store = store }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let store else { return link.invalidate() }
        store.step(at: link.timestamp)
    }
}
#endif
