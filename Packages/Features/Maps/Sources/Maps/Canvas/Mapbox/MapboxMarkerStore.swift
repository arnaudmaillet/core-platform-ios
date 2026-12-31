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
    /// Where the map is looking: the arrivals nearest it are built first.
    var arrivalsCentre: MapPoint { get }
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
/// ## Built a few per frame
/// A marker is an entry from the turn it arrives in; its view is built within
/// a time per frame, the nearest the middle first (`MapMarkerArrivals`,
/// #3238), or at once for whoever asks for it (`Entry.view`).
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
    @MainActor
    final class Entry {
        let id: String
        let marker: any MapMarker
        /// Its view, once built. What only looks at the markers reads this
        /// one: `view` builds it.
        private(set) var builtView: (any MapMotionMarker)?
        private let whenBuilt: @MainActor (Entry, MapMarkerView) -> Void
        /// Its view, built now if it was still to be (#3238).
        var view: any MapMotionMarker {
            if let builtView { return builtView }
            let view = MapMarkerView()
            builtView = view
            whenBuilt(self, view)
            return view
        }
        /// The post and the dress its picture was last made from.
        var shown: Shown?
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

        init(
            id: String, marker: any MapMarker, whenBuilt: @escaping @MainActor (Entry, MapMarkerView) -> Void
        ) {
            self.id = id
            self.marker = marker
            self.whenBuilt = whenBuilt
        }
    }

    /// What a marker was configured from: the same again, there is nothing to
    /// draw again.
    struct Shown: Equatable {
        let pin: MapPin
        let dress: MapMarkerDress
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
    /// The posts' stills, their markers' or not on the map any more (#3238).
    var stills = MapMarkerStills()
    let stillMaker = MapStillMaker()
    /// The stills being made, by marker: one that leaves waits for none.
    var stillTasks: [String: Task<Void, Never>] = [:]
    /// The markers, in the order they arrived.
    private(set) var order: [String] = []
    private(set) var entries: [String: Entry] = [:]
    private var idsByObject: [ObjectIdentifier: String] = [:]
    private var nextID = 0
    private var queue = MapMarkerRedrawQueue()
    /// The markers whose view is still to be built.
    private(set) var arrivals = MapMarkerArrivals()
    /// The views of the markers that left, let go a few per frame as they came
    /// (#3238): a viewful at once costs a frame too. A tenth of them when they
    /// come faster than that: they hold their pictures, and never pile up.
    private var leaving: [any MapMotionMarker] = []
    private var letGoNow: Int { min(leaving.count, max(6, leaving.count / 10)) }
    /// The time a frame's work is counted in (a test's own).
    var clock: () -> CFTimeInterval = CACurrentMediaTime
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
            guard marker is MapAnnotation else { continue }
            nextID += 1
            let entry = Entry(id: "m\(nextID)", marker: marker) { [weak self] in self?.viewBuilt($1, of: $0) }
            entries[entry.id] = entry
            idsByObject[ObjectIdentifier(marker)] = entry.id
            order.append(entry.id)
            arrivals.add(entry.id, at: MapPoint(marker.coordinate))
            #if DEBUG || LOAD_SUITE
            MapLoadBlock.came += 1
            #endif
        }
        startTicking()
    }

    /// `entry`'s view is there: dressed, and drawn once it has a picture.
    private func viewBuilt(_ view: MapMarkerView, of entry: Entry) {
        // Asked for before its turn: it has none any more.
        arrivals.remove([entry.id])
        view.onPictureChange = { [weak self, id = entry.id] in self?.pictureChanged(id) }
        view.onWholePicture = { [weak self, id = entry.id] in self?.wholePictureLanded(on: id) }
        configure(entry)
        startTicking()
    }

    /// Draws `marker` again from its model and dress, its feature moved if
    /// its coordinate did. One drawn already, and the same, is left alone
    /// (#3238): every answer from the server refreshes every marker it kept.
    /// One whose view is still to be built is built from its model as it is.
    func refresh(_ marker: any MapMarker) {
        guard let entry = entry(for: marker), entry.builtView != nil, !isAsDrawn(entry) else { return }
        configure(entry)
        if entry.inSource { layer.update([feature(of: entry)]) }
        startTicking()
    }

    #if DEBUG
    /// Every face again, its post unchanged: the icons' motion was forced
    /// (`MapIconDebugHUD`), which `refresh` cannot see.
    func redraw() {
        for entry in entries.values where entry.builtView != nil {
            entry.fingerprint = nil
            queue.enqueue(entry.id)
        }
        startTicking()
    }
    #endif

    /// Whether `entry`'s face is drawn from this very post and dress. A
    /// channel's subscribers are read again each time: they change with no
    /// change to its post.
    private func isAsDrawn(_ entry: Entry) -> Bool {
        guard entry.inSource, let pin = (entry.marker as? MapAnnotation)?.pin, pin.embed?.channel == nil,
              let shown = entry.shown else { return false }
        return shown == Shown(pin: pin, dress: dress(of: entry))
    }

    /// The markers leave: their features and pictures go at once — Mapbox's
    /// own leaving, no fade (the owner). ⚠️ THE ONES NEVER DRAWN TOO (#3238):
    /// the screen hands the faces their words and their author's mark whether
    /// they are drawn or not, and those of the posts that left while waiting
    /// stayed for as long as the app ran.
    func remove(_ markers: [any MapMarker]) {
        var gone: Set<String> = []
        for marker in markers {
            guard let id = id(of: marker), let entry = entries.removeValue(forKey: id) else { continue }
            if let view = entry.builtView { leaving.append(view) }
            idsByObject[ObjectIdentifier(marker)] = nil
            gone.insert(id)
        }
        order.removeAll { gone.contains($0) }
        queue.remove(gone)
        arrivals.remove(gone)
        pictures.remove(gone)
        for id in gone { stillTasks.removeValue(forKey: id)?.cancel() }
        layer.remove(Array(gone))
        if !leaving.isEmpty { startTicking() }
    }

    /// The layer was (re)installed: every drawn marker goes back in it.
    func reinstall() {
        for entry in entries.values where entry.builtView != nil {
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
            "markers.queued": queue.pending.count, "markers.arriving": arrivals.count,
            "markers.leaving": leaving.count, "markers.link": ticker == nil ? 0 : 1,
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

    private func dress(of entry: Entry) -> MapMarkerDress { host?.dress(for: entry.marker) ?? .neutral }

    /// Whether `entry`'s marker is a locked country's, its view built or not.
    func isLocked(_ entry: Entry) -> Bool { (entry.builtView?.card.dress ?? dress(of: entry)).isLocked }

    private func configure(_ entry: Entry) {
        let dress = self.dress(of: entry)
        if let single = entry.marker as? MapAnnotation, let view = entry.view as? MapMarkerView {
            view.configure(
                with: single.pin, dress: dress, imagePipeline: imagePipeline,
                iconCatalog: iconCatalog, previewCatalog: previewCatalog, still: stills.still(of: single.pin)
            )
            entry.shown = Shown(pin: single.pin, dress: dress)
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
        let sortKey = self.sortKey(of: entry)
        entry.drawnCoordinate = coordinate
        entry.drawnSortKey = sortKey
        return MapboxMarkerFeature.feature(id: entry.id, coordinate: coordinate, sortKey: sortKey)
    }

    func sortKey(of entry: Entry) -> Double {
        let pin = (entry.marker as? MapAnnotation)?.pin
        return MapboxMarkerFeature.sortKey(
            isLocked: isLocked(entry), likes: Int(clamping: pin?.likeCount ?? 0),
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
        #if DEBUG || LOAD_SUITE
        MapLoadBlock.measure { frame(at: now) }
        #else
        frame(at: now)
        #endif
    }

    private func frame(at now: CFTimeInterval) {
        tick += 1
        leaving.removeLast(letGoNow)
        let hasBuilt = buildArrivals()
        // Every few frames, the watched markers whose picture changed queue.
        if tick % 4 == 0 { look(now: now) }
        for id in queue.nextBatch(most: hasBuilt ? MapMarkerArrivals.drawsBeside : nil) { draw(id) }
        flushFirstDraws()
        let watching = entries.values.contains { $0.watchUntil > now || $0.fingerprint == nil }
        if arrivals.isEmpty, leaving.isEmpty, queue.isEmpty, !watching {
            ticker?.invalidate()
            ticker = nil
        }
    }

    /// This frame's cards: one at least, no other once their time is spent.
    /// Returns whether it built any.
    private func buildArrivals() -> Bool {
        guard !arrivals.isEmpty else { return false }
        let started = clock(), centre = host?.arrivalsCentre
        repeat {
            guard let id = arrivals.next(near: centre) else { break }
            _ = entries[id]?.view
        } while clock() - started < MapMarkerArrivals.buildSeconds
        return true
    }

    private func look(now: CFTimeInterval) {
        for id in order {
            guard let entry = entries[id], entry.builtView != nil,
                  entry.watchUntil > now || entry.fingerprint == nil else { continue }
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
        } else if entry.drawnSortKey != sortKey(of: entry) {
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
