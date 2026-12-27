import CoreLocation
import CoreModels
@preconcurrency import MapboxMaps
import MediaCore
import UIKit

/// What the marker store asks of its canvas.
@MainActor
protocol MapboxMarkerStoreHost: AnyObject {
    /// What the feature dresses `marker` in.
    func dress(for marker: any MapMarker) -> MapMarkerDress
    /// `markers` are drawn on the layer for the first time.
    func didFirstDraw(_ markers: [any MapMarker])
}

/// The Mapbox engine's markers (#2612): one entry per marker on the map, each
/// with the view its bitmap is drawn from, and the layer they are drawn on.
///
/// ## A marker's picture is its model view's
/// Each marker keeps a MODEL VIEW (`MapMarkerView`), off screen, configured
/// from the feature's model and dress: its card (`PinCardView`), cover or
/// preview-sheet frame, author, icon, dress, voice and channel marks. The
/// face drawn on the map is that view's picture, and the hero, the reveal and
/// the top three read the same card (`markerCard(for:)`).
///
/// ## Drawn when it has something to show, a few per frame
/// - A marker joins the layer once it is dressed (`MapMarkerDressing`): a
///   media marker with a picture; a bare one is held back.
/// - Its picture is watched (`Fingerprint`) for a while after each
///   configure: a cover, an author or a preview frame landing draws it again.
///   One that lands later still is told by the view (`onPictureChange`,
///   #3149), so no loop runs while the map waits for it.
/// - Every draw waits its turn in `MapMarkerRedrawQueue`: ≤ 3 per frame.
///
/// ## Whole pictures for the faces drawn
/// A marker whose face is not drawn keeps a small still of its picture
/// (#3166, `MapWholePictures`): the decoded images held follow the faces
/// drawn, not the posts received.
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
        /// What its picture was at the last look; nil asks for a look, whether
        /// the marker is still watched or not.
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
        /// The view's count of the covers it was given (`coverVersion`): a
        /// cover reduced to its still, or whole again, is the same picture.
        let cover: Int?
        let avatar: ObjectIdentifier?
        let hasIcon: Bool
        let isDressed: Bool
        let dress: MapMarkerDress
    }

    /// How long a marker's picture is watched after a configure.
    static let watchSeconds: CFTimeInterval = 12
    /// Room round the card for its shadow, in the bitmap.
    static let shadowPad: CGFloat = 8

    weak var host: (any MapboxMarkerStoreHost)?
    /// Where the markers are drawn: the packed faces (#2628), the only
    /// markers since #2676.
    let layer: MapFacesScene
    private let imagePipeline: ImagePipeline
    private let iconCatalog: (any AnimatedIconProviding)?
    let previewCatalog: AnimatedIconCatalog?
    /// Which markers hold their pictures whole (#3166).
    var pictures = MapWholePictures()
    /// The markers, in the order they arrived.
    private(set) var order: [String] = []
    private var entries: [String: Entry] = [:]
    private var idsByObject: [ObjectIdentifier: String] = [:]
    private var nextID = 0
    private var queue = MapMarkerRedrawQueue()
    private var ticker: CADisplayLink?
    private var tick = 0
    private var newlyDrawn: [any MapMarker] = []
    private var landed: Set<PostID> = []

    init(
        faces layer: MapFacesScene, imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?, previewCatalog: AnimatedIconCatalog?
    ) {
        self.layer = layer
        self.imagePipeline = imagePipeline
        self.iconCatalog = iconCatalog
        self.previewCatalog = previewCatalog
        layer.onFacesLaid = { [weak self] in self?.facesLaid($0) }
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
            (view as? any MapMarkerDressing)?.onPictureChange = { [weak self, id = entry.id] in self?.pictureChanged(id) }
            (view as? MapMarkerView)?.onWholePicture = { [weak self, id = entry.id] in self?.wholePictureLanded(on: id) }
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
        var gone: Set<String> = []
        for marker in markers {
            guard let id = id(of: marker), let entry = entries.removeValue(forKey: id) else { continue }
            idsByObject[ObjectIdentifier(marker)] = nil
            gone.insert(id)
            if entry.inSource { drawn.append(id) }
        }
        order.removeAll { gone.contains($0) }
        queue.remove(gone)
        pictures.remove(gone)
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

    // MARK: - Pictures

    #if DEBUG || LOAD_SUITE
    /// What the store holds alive (#3128): an entry and its model view a
    /// marker, the queue, the loop that watches their pictures.
    var heldCounts: [String: Int] {
        [
            "markers.entries": entries.count, "markers.order": order.count, "markers.byObject": idsByObject.count,
            "markers.queued": queue.pending.count, "markers.link": ticker == nil ? 0 : 1,
            "markers.sheets": heldSheets.count, "markers.sheetKB": heldSheets.kilobytes,
            "markers.covers": heldCovers.count, "markers.coverKB": heldCovers.kilobytes,
        ]
    }
    #endif

    /// The bitmap `entry`'s marker shows: its model view drawn, shadow and
    /// all, centred on the coordinate (the pad is even on every side).
    func picture(of entry: Entry) -> UIImage {
        Self.render(entry.view)
    }

    private func configure(_ entry: Entry) {
        let dress = host?.dress(for: entry.marker) ?? .neutral
        if let single = entry.marker as? MapAnnotation, let view = entry.view as? MapMarkerView {
            view.configure(
                with: single.pin, dress: dress, imagePipeline: imagePipeline,
                iconCatalog: iconCatalog, previewCatalog: previewCatalog
            )
        }
        entry.watchUntil = CACurrentMediaTime() + Self.watchSeconds
        // Drawn again whatever the fingerprint says: the dress or the face can
        // change under the same pictures.
        entry.fingerprint = nil
    }

    /// A picture landed on marker `id`: it is looked at again, once, however
    /// long after its watch (#3149). One that left the map draws nothing.
    private func pictureChanged(_ id: String) {
        guard let entry = entries[id] else { return }
        entry.fingerprint = nil
        startTicking()
    }

    private func feature(of entry: Entry) -> Feature {
        let coordinate = entry.marker.coordinate
        let sortKey = Self.sortKey(of: entry)
        entry.drawnCoordinate = coordinate
        entry.drawnSortKey = sortKey
        return MapboxMarkerFeature.feature(id: entry.id, coordinate: coordinate, sortKey: sortKey)
    }

    private static func sortKey(of entry: Entry) -> Double {
        let pin = (entry.marker as? MapAnnotation)?.pin
        return MapboxMarkerFeature.sortKey(
            isLocked: entry.view.card.dress.isLocked, likes: Int(clamping: pin?.likeCount ?? 0),
            published: pin?.publishedRank
        )
    }

    private static func fingerprint(of entry: Entry) -> Fingerprint {
        let card = entry.view.card
        return Fingerprint(
            cover: (entry.view as? MapMarkerView)?.coverVersion,
            avatar: card.textAvatar.map(ObjectIdentifier.init),
            hasIcon: card.wornIcon != nil,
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

    func step(at now: CFTimeInterval) {
        tick += 1
        // Every few frames, the watched markers whose picture changed queue.
        if tick % 4 == 0 { look(now: now) }
        for id in queue.nextBatch() { draw(id) }
        flushFirstDraws()
        let watching = entries.values.contains { $0.watchUntil > now || $0.fingerprint == nil }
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
        do {
            try layer.setPicture(of: entry) { picture(of: entry) }
        } catch {
            print("[mapbox] marker picture not taken: \(error)")
            return
        }
        if !entry.inSource {
            entry.inSource = true
            layer.add([feature(of: entry)], landing: lands(entry))
            newlyDrawn.append(entry.marker)
        } else if entry.drawnSortKey != Self.sortKey(of: entry) {
            layer.update([feature(of: entry)])
        }
    }

    /// Whether `entry`'s face lands (#3108): a post just published, the first
    /// time it is drawn. Panned away and back to, it is a face like another.
    private func lands(_ entry: Entry) -> Bool {
        guard let pin = (entry.marker as? MapAnnotation)?.pin, pin.isJustPublished else { return false }
        return landed.insert(pin.postID).inserted
    }

    private func flushFirstDraws() {
        guard !newlyDrawn.isEmpty else { return }
        let drawn = newlyDrawn
        newlyDrawn.removeAll()
        host?.didFirstDraw(drawn)
    }

    // MARK: - Model views and their bitmaps

    /// The view a marker is drawn from: a lone pin's `MapMarkerView`.
    static func makeView(for marker: any MapMarker) -> (any MapMotionMarker)? {
        marker is MapAnnotation ? MapMarkerView() : nil
    }

    /// `view` drawn to a bitmap: its subviews (the card, its furniture) at
    /// rest, under the shadow its own layer wears, with `pad` of room on every
    /// side.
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
