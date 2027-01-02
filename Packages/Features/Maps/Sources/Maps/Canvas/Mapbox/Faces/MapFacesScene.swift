import CoreLocation
import CoreModels
import DesignSystem
@preconcurrency import MapboxMaps
import MediaCore
import UIKit
import VoiceKitUI

/// What the faces scene asks of its canvas.
@MainActor
protocol MapFacesSceneHost: AnyObject {
    /// The part of the world on screen (the placement's region).
    var facesVisibleRect: MapRect { get }
    /// Whether a gesture or a camera animation moves the map.
    var facesCameraIsMoving: Bool { get }
    /// Whether the top three's sheets may ask for frames (#2637): the map is
    /// on screen and the app active.
    var facesSheetsMayPlay: Bool { get }
    /// The pace frames are asked for at changed (#2637): at the sheets'
    /// pace, the map's own display link may slow to it.
    func facesPaceChanged(_ pace: MapFacesRepaintPace)
    /// A layout landed: what VoiceOver reads changed.
    func facesDidLayOut()
}

/// The packed faces on Mapbox (#2628, epic #2607 step 9): the map's only
/// markers since #2676, in Debug and Release, drawn in Metal by one custom
/// layer above the labels.
///
/// - **The markers** come from the store (`MapboxMarkerStore`): a feature
///   adds or moves a face, a picture fills its atlas cell, a state flag hides
///   it (a transition's twin). No featured view stands over the faces: the
///   top three stand in its place (#2637, #2645).
/// - **The placement** is #2627's engine, fed by THIS layer's projection of
///   the frame it draws (`MapFacesFrame`): the index rebuilt off the main
///   thread when the markers change, a pass off the main thread when the
///   schedule says (`PlacementSchedule`: data, zoom bands, rest, 10 Hz on a
///   turning globe — never a flat pan).
/// - **The springs** (`MapFacesModel`) are stepped in the frame, and the map
///   is asked for frames (`triggerRepaint`) only while something moves —
///   or at a sheet's frame rate while one of the top three (#2637) animates
///   its sprite sheet (`MapFacesScene+TopThree`).
/// - **The shapes** (#2648): a media post's face is a rounded square from
///   the start, placed as one; every other face and every dot stays a
///   circle. The only mode (#2676). One of the top three takes its media's
///   shape (#2785, `MapFaceAspect`): 4:5, 5:4 or square, at its square's
///   area, from the picture it shows.
@MainActor
final class MapFacesScene {
    static let layerID = "map-faces-layer"

    weak var host: (any MapFacesSceneHost)?
    let renderer = MapFacesRenderer()
    var model: MapFacesModel
    private(set) var isInstalled = false
    #if DEBUG || LOAD_SUITE
    /// The frames this scene asked the map for (#3128): on a still map, what
    /// keeps the GPU at work.
    private(set) var askedFrames = 0
    #endif
    private weak var map: MapboxMap?
    /// The last frame drawn: the projection the taps, VoiceOver and the hero
    /// read while it matches the camera.
    private(set) var lastFrame: MapFacesFrame?
    /// A frame of another camera is drawn (#3137): the world it shows.
    var onWorld: ((MapSpace.World) -> Void)?

    // Placement.
    var index = PlacementIndex.empty
    var dataVersion = 0
    var indexVersion = -1
    var isIndexing = false
    var lastRun: PlacementRun?
    /// The layout drawn: with the top three's discs (#2637).
    var lastLayout: PlacementLayout?
    /// The same layout without them: each pass's hysteresis, so the faces
    /// that made room go back to their slots once a face leaves the three
    /// (#2629's room chain).
    var restingLayout: PlacementLayout?
    /// What the three's pick reads (`PlacementRoomLayouts.pickable`): the
    /// last pass at rest's faces with no three. Nil after a pass on the move.
    var pickableLayout: PlacementLayout?
    /// The last pass's shown layout before the lens (#2863): what a hold
    /// keeps.
    var laidLayout: PlacementLayout?
    /// The layout held while the app moves the camera (#2863,
    /// `PlacementFreeze`): none, the schedule lays the faces as the camera
    /// goes.
    var hold = PlacementHold()
    /// The rings the last layout dropped (#2863), while they fade.
    var closingFlowers: [String: MapClosingFlower] = [:]
    /// The places the faces are drawn with (#3161, `MapFacesScene+Levels`).
    var levels = MapFacesLevels()
    /// How much of the faces shows while the map travels (#3278).
    var aside = MapFacesAside()
    /// The flowers' dots drawn in the last frame: a tap's targets (#2863).
    var flowerDots: [MapFlowerShadows.Dot] = []
    var isPlacing = false
    /// The map's bearing at the last pass.
    var layoutBearing = 0.0

    // Pictures.
    private(set) var pictures: [String: MapFacePicture] = [:]
    private(set) var pictureVersions: [String: Int] = [:]
    /// Each face's kind's badge (#2756); with its author (`authors`), its
    /// ONE round badge's picture (#3046, `MapFacesScene+Authors`).
    var badges: [String: MapFaceBadge] = [:]
    /// Each face's shape (#2648), from its marker's post: the store hands a
    /// marker here (`setPicture`) before it adds its feature (`add`).
    private var shapes: [String: MapFaceShape] = [:]
    /// The atlas key whose cell each face shows, and its newest picture's
    /// (the old one shows until the new one is on the GPU: no blink).
    private var shownKeys: [String: String] = [:]
    private var wantedKeys: [String: String] = [:]
    /// Each face picture's key, back to its face.
    private var owners: [String: String] = [:]
    /// Each face picture's key, the shape its cell is drawn at (#2785).
    private var keyAspects: [String: MapFaceAspect] = [:]
    /// The faces' authors (#2925, `MapFacesScene+Authors`).
    var authors = MapFaceAuthorsState()
    /// Whether voice posts are drawn (#3045): the switch every surface reads
    /// (`VoicePostDisplay.areDrawn`), never a flag of the map's own.
    var showsVoice = VoicePostDisplay.areDrawn
    /// The seats' opening or Reduce Motion's cross-fade still moves (#3046).
    private var marksMoving = false
    /// The heard face's speaker's glyph, sound on or muted (#3070).
    var speakerMute = MapSpeakerMute()
    /// Whether face `id`'s post has a sound (#3046): its heard face's
    /// speaker seats in its cut. The canvas's answer.
    var soundOf: ((String) -> Bool)?
    private var atlasEpoch = 0
    private(set) var frameCount = 0

    private var repaintLink: CADisplayLink?
    /// The pace the repaint link asks for frames at.
    private var repaintPace = MapFacesRepaintPace.none
    /// The sheets' frame the last sheet-paced tick asked for.
    private var lastSheetTick = -1
    /// While the sheets animate, a frame asked for from outside (a press, a
    /// flag, a rest) runs at the full pace until then: the map's own link
    /// is slowed to the sheets' (`MapFacesSceneHost.facesPaceChanged`).
    private var burstUntil: CFTimeInterval = 0
    static let burst: CFTimeInterval = 0.25

    // The top three (#2637, `MapFacesScene+TopThree`).
    /// The three most popular faces in view, by rank; empty until a pick.
    var topIDs: [String] = []
    /// The post a glide is ending on, if any (#3213): it keeps its face among
    /// the posts of its spot (`MapGlideSteering.chosen`).
    var glideChoice: () -> String? = { nil }
    /// The catalogue the sheets come from (the store's).
    var previewCatalog: AnimatedIconCatalog?
    /// Each video face's sheet and phase, read from its pin.
    var sheetSources: [String: (sheetID: String, phase: Int)] = [:]
    /// The sheets being fetched from the catalogue.
    var sheetLoads: Set<String> = []
    /// The frame rate the last frame's sheets animate at; 0: none.
    private(set) var sheetPace: Float = 0

    // The heard face (#2769, `MapFacesScene+Heard`).
    /// The face of the three that plays with its sound, if any.
    var heardID: String?
    /// The face the sharp cover is for (#2811): the halo's, a media.
    var stillID: String?
    /// The heard face's picture as another is heard (#2950): the leaving face's
    /// frozen still, the arriving one's cross-fade.
    var heardPicture = MapHeardPicture()
    /// The face wearing the halo (or the halo on its way to it): the
    /// largest of the three, whatever its post (the owner, 2026-12-07).
    var haloID: String?
    var heardHalo = MapFaceHalo()
    var heardHaloStep: CFTimeInterval = 0
    /// The halo's fade as its face lifts off and comes down (#2773).
    var haloFade = MapFaceHaloFade()
    var haloFadeStep: CFTimeInterval = 0
    /// Run once, by the next frame drawn.
    var onceDrawn: (() -> Void)?
    /// The face whose twin is flying home (`MapFaceReturn`).
    var landing: MapFaceReturn?
    /// The halo on its way to the next heard face, if it is (`MapHaloHandoff`).
    var haloHandoff: MapHaloHandoff?
    /// One meaning for the light (#2922): the halo breathes once then only
    /// turns slowly (the owner's device revision, 2026-12-15), and a change
    /// of heard face is a quiet cross-fade in place (`haloQuietFade`).
    ///
    /// The next change of the halo's face sends the drop of light. Nothing
    /// sets it since free navigation is the map's only one (#3037): the drop
    /// answered a step between faces.
    var haloTravelsNext = false
    /// The old halo fading where it stands, after a change the viewer did
    /// not make (#2922).
    var haloQuietFade: MapHaloHandoff?
    /// The halo goes out while the map is free (`MapFocusNavigator`).
    var haloSuppressed = false
    /// When the heard clip last had a frame: its pace lasts as long as they
    /// come (#3128, `stillRate`).
    var heardFrameAt: CFTimeInterval = -.infinity
    /// Where the halo's gradient is in its turn.
    var haloTurn = MapHaloTurn()
    /// Whether decoration rests: `MotionPreference`'s, unless a test says.
    var stillsDecoration: () -> Bool = { MotionPreference.stillsDecoration }
    private var tokens = NotificationTokens()
    /// Told after every frame's faces are placed: what follows a face on the
    /// screen moves then, and only then (the speaker's target, #3128).
    var onFrame: (() -> Void)?
    /// Told the posts drawn as faces after every layout (#3166): the markers
    /// that hold their pictures whole.
    var onFacesLaid: ((Set<String>) -> Void)?
    /// The heard face laid neutral while the map is free
    /// (`MapFacesScene+FreeNav`).
    var freeNavNeutral = false
    /// The reticle, at the focus spot (`MapFreeNavReticle`), and its ring's
    /// hand-over to the heard face (#3073); the light tap as it lands.
    var reticle: CGPoint?
    var reticleHandover = MapReticleHandover()
    var onReticleHandedOver: (() -> Void)?
    /// The width the media sizes were set for (#2811).
    var heardWidth: Double = 0
    /// The free map, in the view's points: what the heard face keeps a
    /// margin inside (#2811). Nil: no edge shift.
    var freeArea: CGRect?
    /// A finger is down with a face heard (#3249): it stays on its post, over
    /// neighbours that do not move. Off: it drifts, and they make room.
    var heardFloats = false {
        didSet { if heardFloats != oldValue { setNeedsFrame() } }
    }
    var floatLift = MapFloatLift()
    /// The screen's chrome, each frame grown by its margin (#2921):
    /// no face is laid on one (`PlacementProjection.keepOut`). Empty: none.
    var keepOut: [CGRect] = []
    /// A city's land for its ring (#2822, #3161): its country's outline, so
    /// its faces never cross a border or stand on the sea.
    nonisolated static let spreadLand: @Sendable (CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)? = {
        anchor in
        guard let country = CountryAtlas.shared.country(containing: anchor) else { return nil }
        return { country.contains($0) }
    }
    /// The text posts' tiles (#2952, `MapFacesScene+TextTile`).
    var textTiles = MapFacesTextTiles()
    /// Draws a voice's panel as a tile wears it (#2205): the screen's answer.
    var drawVoicePanel: ((PostVoice) -> CGImage?)?
    /// The places' names and the one count (#3103, `MapPlaceLabels`).
    var placeLabels = MapPlaceLabels()
    /// The size of the count under a face once heard: the canvas's answer.
    var heardLabelSize: ((String) -> CGSize?)?
    /// The text posts' faces: a post's picture is read before its record is
    /// made, which takes its bubble from here (`take`).
    private var bubbles: Set<String> = []
    #if DEBUG
    /// The debug overlay while it is on (#2981): told each layout and frame.
    weak var debugTap: (any MapFacesDebugTap)?
    #endif

    /// No map (tests, #3128): the scene runs on the frames it is handed.
    init(map: MapboxMap?, reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled) {
        self.map = map
        model = MapFacesModel(placement: .map, reduceMotion: reduceMotion)
        heardHalo.breath = .of(reducesMotion: reduceMotion)
        renderer.prepare = { [weak self] frame in self?.prepare(frame) ?? .empty }
        renderer.cellsLanded = { [weak self] cells in self?.cellsLanded(cells) }
        renderer.sheetLanded = { [weak self] _ in self?.refreshSheets() }
        renderer.atlas.onEvict = { [weak self] key in self?.evicted(key) }
        // Decoration rests or wakes: a still map draws nothing by itself, so
        // it is asked (#3128).
        tokens.add(NotificationCenter.default.addObserver(
            forName: .decorativeMotionDidChange, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.setNeedsFrame() } })
    }

    // MARK: - What the marker store calls

    /// The custom layer, ONCE: persistent, so a style reload keeps it, and
    /// with no position — the very top, over the place labels (the
    /// Standard style's `top` slot is still under them, #2624).
    func install() throws {
        guard let map, !isInstalled else { return }
        try map.addPersistentCustomLayer(withId: Self.layerID, layerHost: renderer, layerPosition: nil)
        isInstalled = true
    }

    func add(_ features: [Feature], landing: Bool = false) { take(features, landing: landing) }
    func update(_ features: [Feature]) { take(features) }

    /// `ids` left the map, drawn or not: everything kept under them goes, and
    /// the layout runs again if one of them had a face.
    func remove(_ ids: [String]) {
        let now = CACurrentMediaTime()
        let drawn = ids.filter { model.records[$0] != nil }
        hold.touch(drawn)
        for id in ids {
            model.remove(id, at: now)
            releasePictures(of: id)
            heardPicture.remove(id)
            pictures[id] = nil
            pictureVersions[id] = nil
            badges[id] = nil
            sheetSources[id] = nil
            shapes[id] = nil
            authors.marks[id] = nil
            textTiles.sources[id] = nil
            textTiles.tiles[id] = nil
            bubbles.remove(id)
        }
        if !drawn.isEmpty { dataChanged() }
    }

    func setPicture(of entry: MapboxMarkerStore.Entry, render: () -> UIImage) throws {
        let pin = (entry.marker as? MapAnnotation)?.pin
        let card = entry.view.card
        // The shape is the post's (#2648): a media post's square whether its
        // cover has arrived or not. A group whose representative changed
        // kind springs to its new one, and the placement takes its footprint.
        let shape = MapFaceShape.of(isText: pin?.isText)
        shapes[entry.id] = shape
        if model.setShape(shape, for: entry.id, at: CACurrentMediaTime()) {
            hold.touch([entry.id])
            dataChanged()
        }
        // A text post is a bubble (#2925): its icon or its words' glyph.
        let isBubble = pin?.isText == true
        pictures[entry.id] = isBubble
            ? MapFacePicture.bubble(card: card)
            : MapFacePicture.read(card: card, isText: pin?.isText ?? false, name: Self.name(of: entry))
        if isBubble { bubbles.insert(entry.id) } else { bubbles.remove(entry.id) }
        model.setBubble(isBubble, for: entry.id)
        badges[entry.id] = pin.flatMap { MapFaceBadge.of(dress: card.dress, pin: $0, showsVoice: showsVoice) }
        refreshBadge(entry.id)
        if let pin, pin.hasPreviewSheet, let sheetID = pin.previewSheetID {
            sheetSources[entry.id] = (sheetID, pin.iconPhase)
        } else {
            sheetSources[entry.id] = nil
        }
        pictureVersions[entry.id, default: 0] += 1
        _ = heardPicture.dress(entry.id, post: pin?.postID.rawValue)
        requestPicture(entry.id)
        setNeedsFrame()
    }

    func setState(_ key: String, _ on: Bool, for id: String, applied: (@MainActor () -> Void)?) {
        // A transition's twin only: no featured view stands over the faces
        // (#2645).
        if key == MapboxMarkerFeature.concealedKey {
            model.setConcealed(on, for: id)
            // Hidden again: whatever landing was under way is off.
            if on, isLanding(id) { landing = nil }
        }
        // The flag is in the model: the next drawn frame shows it, inside
        // Mapbox's own frame — as a feature state would (#2626's handover).
        setNeedsFrame()
        applied?()
    }

    // MARK: - Markers

    /// What a feature carries: its id, coordinate and order
    /// (`MapboxMarkerFeature.feature`).
    nonisolated static func marker(
        from feature: Feature
    ) -> (id: String, coordinate: CLLocationCoordinate2D, rank: Double)? {
        guard case .string(let id)? = feature.identifier, case .point(let point)? = feature.geometry else { return nil }
        var rank = 0.0
        if case .number(let value)?? = feature.properties?["rank"] { rank = value }
        return (id, point.coordinates, rank)
    }

    private func take(_ features: [Feature], landing: Bool = false) {
        var changed = false
        // Laid now, whatever layout an app's camera move held (#3108). Its
        // motion: the app's own switch too, read as it lands.
        if landing { releaseLayout() }
        let arrival: MapFaceLanding? = landing ? (MotionPreference.reducesMotion ? .fades : .falls) : nil
        for feature in features {
            guard let marker = Self.marker(from: feature) else { continue }
            // The layer's order (`MapboxMarkerFeature.sortKey`): open over
            // locked, then the most liked. `RadarPin` carries no friendship
            // or date yet (#2627's backend check): every pin ranks as `rest`.
            let isLocked = marker.rank < 1_000_000
            let isNew = model.upsert(
                id: marker.id, coordinate: marker.coordinate,
                priority: PlacementPriority(rank: .rest, score: marker.rank),
                isLocked: isLocked,
                shape: shapes[marker.id] ?? .circle, landing: arrival
            )
            if isNew {
                model.setBubble(bubbles.contains(marker.id), for: marker.id)
                placeNew(marker.id)
            }
            // Its words came first (#2952): its tile with it.
            if isNew, let tile = textTiles.tiles[marker.id] {
                model.setTile(tile.placement, for: marker.id, at: CACurrentMediaTime())
            }
            changed = true
        }
        if changed { dataChanged() }
    }

    /// The words a face with no picture shows: its place's name.
    private static func name(of entry: MapboxMarkerStore.Entry) -> String {
        switch entry.marker {
        case let single as MapAnnotation: single.pin.place?.name ?? "Post"
        default: "Post"
        }
    }

    /// One synthetic face (`-map-faces-synthetic`): no marker behind it, a
    /// swatch of its own for a picture.
    func addSynthetic(id: String, coordinate: CLLocationCoordinate2D, likes: Double, number: Int) {
        // Circles and squares (#2648), two by two — not by `number % 4`,
        // which `addSynthetic` spends on Paris or the world.
        let shape: MapFaceShape = (number / 2) % 2 == 1 ? .square : .circle
        let isNew = model.upsert(
            id: id, coordinate: coordinate, priority: PlacementPriority(rank: .rest, score: likes), isLocked: false,
            shape: shape
        )
        if isNew { placeNew(id) }
        pictures[id] = MapFacePicture(content: .swatch(hue: Double(number % 37) / 37, label: "\(number)"))
        pictureVersions[id] = 1
        dataChanged()
    }

    /// The ground an icon's disc leans to follows the appearance: white in
    /// light mode, near-black in dark mode.
    func setDark(_ dark: Bool) {
        let rim = MapFacesRenderer.rim(dark: dark)
        guard renderer.rimColor != rim else { return }
        renderer.rimColor = rim
        setNeedsFrame()
    }

    func setHighlighted(_ id: String?) {
        model.setHighlighted(id)
        setNeedsFrame()
    }

    /// `id` shows its live picture (#2769), if `live`; no other face does.
    func setLiveFlag(_ id: String?, _ live: Bool) {
        model.setLive(id, live)
    }

    /// `id` wears the halo (#2769); no other face does. Nil: none.
    func setHaloFlag(_ id: String?) {
        model.setHalo(id)
    }

    /// `id` animates the sheet `code` names (`MapFacesScene+TopThree`).
    func setSheet(_ code: UInt32, rate: Float, for id: String) {
        model.setSheet(code, rate: rate, for: id)
    }

    // MARK: - The frame

    /// One drawn frame (inside the custom layer's `render`, main thread):
    /// the placement's schedule, the springs, the instances.
    private func prepare(_ frame: MapFacesFrame) -> MapFacesDrawList {
        frameCount += 1
        lastFrame = frame
        onWorld?(frame.world)
        // The heard media large (#2811): the media sizes follow the screen's
        // width — a third of it for the first.
        if frame.width > 0, heardWidth != frame.width {
            heardWidth = frame.width
            model.placement.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: frame.width)
            refreshTextTiles()
        }
        #if DEBUG
        // The dashboard's k (#2949), until the owner picks one.
        let growth = MapFaceCornerPanel.growth() ?? MapFaceCornerRule.shipped.growth
        if model.placement.cornerRule.growth != growth { model.placement.cornerRule.growth = growth }
        #endif
        let now = CACurrentMediaTime()
        if atlasEpochChanged() { resetPictures() }
        stepFold(at: now)
        schedulePlacement(frame, now: now)
        // The heard face grows away from the screen's edge (#2811).
        model.setEdgeShift(heardEdgeShift(frame), at: now)
        model.step(at: now)
        let muteMoving = speakerMute.step(at: now)
        renderer.speakerMuted = Float(speakerMute.value)
        marksMoving = model.stepMarks(at: now) || muteMoving
        stepReticleHandover(frame, at: now)
        stepLanding(at: now)
        stepHalo(at: now)
        stepHeardPicture(at: now)
        stepTextTile(at: now)
        // ONE halo pass (#2792): the drop in flight, else the halo at rest.
        // A quiet change (#2922): the old halo fades where it stands.
        let heard = stepHandoff(frame, at: now) ?? restingHalo(frame)
        var halos = [heard, stepQuietFade(frame, at: now)].compactMap { $0 }
        // Its gradient turns on the frame's clock (#2831, #2922's device
        // revision): no frame of its own; never under Reduce Motion. It
        // rests with the app's decoration, and goes on from there.
        let rests = stillsDecoration()
        let axis = MapFaceHalo.axis(at: haloTurn.time(at: now, rests: rests), reducesMotion: model.reduceMotion)
        for index in halos.indices {
            halos[index].aspects.z = axis.x
            halos[index].aspects.w = axis.y
        }
        // The halo over every other face, and its faces over it (#2814).
        model.lifted = liftOfFrame()
        let (instances, aboveHalo) = model.layeredInstances()
        var rate: Float = 0
        for instance in instances {
            if instance.cell != MapFaceInstance.noCell { renderer.atlas.touch(Int(instance.cell), frame: frameCount) }
            if instance.badge != MapFaceInstance.noCell { renderer.atlas.touch(Int(instance.badge), frame: frameCount) }
            if instance.sheet != MapFaceInstance.noCell {
                renderer.sheets.touch(MapFaceSheetCode.slot(instance.sheet), frame: frameCount)
                rate = max(rate, instance.sheetRate)
            }
        }
        rate = stillRate(sheets: rate, rests: rests, at: now)
        sheetPace = sheetsMayPlay ? rate : 0
        let sheetFrame = pace == .sheets(sheetPace) && host?.facesCameraIsMoving == false
        updateRepaintLink()
        var list = MapFacesDrawList(instances: instances, isSheetFrame: sheetFrame, halos: halos)
        // The ring becoming the halo, over the faces (#3073).
        list.halosOver = list.halos.filter { $0.wave.y > 0 }
        list.halos.removeAll { $0.wave.y > 0 }
        list.flowers = flowerPass(frame)
        list.flowersOver = reticleOverFaces(at: now)
        list.aboveHalo = aboveHalo
        (list.placeNames, list.placeCount) = placeLabelQuads(frame, at: now)
        list.show(Float(aside.share(at: now)))
        onFrame?()
        let drawn = onceDrawn
        onceDrawn = nil
        drawn?()
        #if DEBUG
        debugTap?.frameDrawn()
        #endif
        return list
    }

    /// Asks the map for a frame: an idle map draws none otherwise.
    func setNeedsFrame() {
        burstUntil = CACurrentMediaTime() + Self.burst
        askForFrame()
        updateRepaintLink()
    }

    /// Whether something still moves: springs, pictures on their way, a
    /// pass or an index under way.
    var isAnimating: Bool {
        !model.active.isEmpty || renderer.atlas.hasPending || renderer.sheets.hasPending || isPlacing || isIndexing
            || haloHandoff != nil || haloQuietFade != nil || landing != nil
            || haloFade.isMoving(shown: haloIsShown)
            || heardPicture.isFading(at: CACurrentMediaTime()) || textTiles.isFading || marksMoving
            || reticleHandover.isMoving(at: CACurrentMediaTime()) || placeLabels.isMoving || levels.isFolding
            || !closingFlowers.isEmpty || aside.isMoving(at: CACurrentMediaTime())
    }

    /// The pace frames are asked for at: every display frame while
    /// something moves; the sheet's frame rate while only the top three's
    /// sheets animate (#2637); none at rest.
    var pace: MapFacesRepaintPace {
        if isAnimating { return .full }
        guard sheetPace > 0, sheetsMayPlay else { return .none }
        return CACurrentMediaTime() < burstUntil ? .full : .sheets(sheetPace)
    }

    /// Whether the sheets may ask for frames: the map on screen, the app
    /// active, no transition's twin in flight (the hero covers the map).
    private var sheetsMayPlay: Bool {
        host?.facesSheetsMayPlay == true && model.concealed.isEmpty
    }

    private func updateRepaintLink() {
        let wanted = pace
        guard wanted != repaintPace || (wanted != .none && repaintLink == nil) else { return }
        repaintLink?.invalidate()
        repaintLink = nil
        if wanted != repaintPace { host?.facesPaceChanged(wanted) }
        repaintPace = wanted
        guard let range = wanted.frameRateRange else { return }
        let link = CADisplayLink(target: MapFacesLinkTarget(self), selector: #selector(MapFacesLinkTarget.tick(_:)))
        link.preferredFrameRateRange = range
        link.add(to: .main, forMode: .common)
        repaintLink = link
    }

    fileprivate func tick() {
        guard pace != .none else {
            repaintLink?.invalidate()
            repaintLink = nil
            if repaintPace != .none { host?.facesPaceChanged(.none) }
            repaintPace = .none
            return
        }
        if pace != repaintPace { updateRepaintLink() }
        // At the sheets' pace, a frame only when their frame changes: the
        // link ticks at twice their rate or more (30 Hz on the simulator).
        if case .sheets(let rate) = repaintPace {
            let frame = Int((renderer.sheetClock(at: CACurrentMediaTime()) * rate).rounded(.down))
            guard frame != lastSheetTick else { return }
            lastSheetTick = frame
        }
        askForFrame()
    }

    private func askForFrame() {
        #if DEBUG || LOAD_SUITE
        askedFrames += 1
        #endif
        map?.triggerRepaint()
    }

    /// The faces' frames now, topmost first — the layout model the taps,
    /// VoiceOver and the hero read. Nil while the last frame is stale.
    func slots(camera: CameraState) -> [MapFaceSlot]? {
        guard let frame = freshFrame(camera) else { return nil }
        return model.slots(placing: { frame.placed($0) })
    }

    /// The last frame, if it drew `camera`.
    func freshFrame(_ camera: CameraState) -> MapFacesFrame? {
        guard let frame = lastFrame, frame.matches(
            latitude: camera.center.latitude, longitude: camera.center.longitude,
            zoom: Double(camera.zoom), bearing: camera.bearing, pitch: Double(camera.pitch)
        ) else { return nil }
        return frame
    }

}

// MARK: - Pictures

extension MapFacesScene {
    /// Asks the atlas for every placed face's picture and badge it lacks.
    func requestPictures() {
        for id in model.records.keys { requestPicture(id) }
    }

    /// Asks the atlas for `id`'s newest picture and its badge, if it is
    /// placed as a face; shows what is on the GPU already.
    private func requestPicture(_ id: String) {
        guard let record = model.records[id], record.tier?.isFace == true, !record.isLeaving else { return }
        let atlas = renderer.atlas
        // A frozen face keeps its still (#2950): no cover over it.
        if let picture = pictures[id], !heardPicture.isFrozen(id) {
            let key = "face:\(id)#\(pictureVersions[id] ?? 0)"
            if shownKeys[id] != key, wantedKeys[id] != key || atlas.existingCell(for: key) == nil {
                wantedKeys[id] = key
                owners[key] = id
                keyAspects[key] = picture.aspect
                _ = atlas.cell(for: key, frame: frameCount) { picture.draw() }
            }
            if shownKeys[id] != key, let cell = atlas.existingCell(for: key), atlas.ready.contains(cell) {
                show(key, cell: cell, for: id)
            }
        }
        requestBadge(id)
    }

    /// `id`'s marker keeps only `still` of its cover (#3166): the picture its
    /// cell is drawn from, if it is asked for again. The one drawn stays.
    func keepStill(_ still: CGImage, of id: String) {
        guard let picture = pictures[id], case .cover = picture.content else { return }
        pictures[id] = MapFacePicture(content: .still(still, aspect: picture.aspect))
    }

    /// `id` shows the picture under `key`, at the shape its cell is drawn
    /// at (#2785); the one it showed is let go. A new shape is a new
    /// footprint for the placement, and a new crop for its sheet.
    private func show(_ key: String, cell: Int, for id: String) {
        // A bubble is never bare (#2925).
        let bare = (pictures[id]?.isBare ?? false) && model.records[id]?.isBubble != true
        let reshaped = model.setPicture(
            cell: UInt32(cell), isBare: bare, aspect: keyAspects[key] ?? .square, for: id, at: CACurrentMediaTime()
        )
        if let old = shownKeys[id], old != key {
            owners[old] = nil
            keyAspects[old] = nil
            renderer.atlas.release(old)
        }
        if reshaped {
            hold.touch([id])
            dataChanged()
            refreshSheets()
        }
        shownKeys[id] = key
        if wantedKeys[id] == key { wantedKeys[id] = nil }
    }

    /// Cells reached the GPU: the faces waiting on them show their picture.
    private func cellsLanded(_ cells: [Int]) {
        for cell in cells {
            guard let key = renderer.atlas.key(of: cell) else { continue }
            if let id = owners[key], wantedKeys[id] == key {
                show(key, cell: cell, for: id)
            } else {
                badgeCellLanded(key)
            }
        }
    }

    /// `id` freezes on `image` (#2950, `MapHeardPicture`), at the shape it
    /// has: drawn now and first in the atlas's line, the next frame shows it
    /// where the live picture was. Its sheet stands still from now.
    func freeze(_ id: String, on image: CGImage) {
        guard model.records[id]?.tier?.isFace == true, let shown = shownKeys[id] else { return }
        let aspect = keyAspects[shown] ?? .square
        guard let drawn = MapFacePicture(content: .still(image, aspect: aspect)).draw(),
              let levels = MapFacesAtlas.levels(of: drawn) else { return }
        let key = heardPicture.freeze(id, on: image)
        guard renderer.atlas.place(key, levels: levels, frame: frameCount) != nil else {
            return heardPicture.forget(id)
        }
        if let wanted = wantedKeys[id] {
            owners[wanted] = nil
            keyAspects[wanted] = nil
            renderer.atlas.release(wanted)
        }
        (wantedKeys[id], owners[key], keyAspects[key]) = (key, id, aspect)
        setSheet(MapFaceInstance.noCell, rate: 0, for: id)
        setNeedsFrame()
    }

    private func releasePictures(of id: String) {
        for key in [shownKeys.removeValue(forKey: id), wantedKeys.removeValue(forKey: id)].compactMap({ $0 }) {
            owners[key] = nil
            keyAspects[key] = nil
            renderer.atlas.release(key)
        }
    }

    /// A cell went to a newer picture: its face shows as a dot until its own
    /// comes back, its badge goes.
    private func evicted(_ key: String) {
        if let id = owners.removeValue(forKey: key) {
            keyAspects[key] = nil
            heardPicture.forget(id, key: key)
            if shownKeys[id] == key {
                shownKeys[id] = nil
                model.setPicture(cell: MapFaceInstance.noCell, for: id, at: CACurrentMediaTime())
            }
            if wantedKeys[id] == key { wantedKeys[id] = nil }
        } else {
            badgeEvicted(key)
        }
    }

    private func atlasEpochChanged() -> Bool {
        let epoch = renderer.atlas.epoch
        defer { atlasEpoch = epoch }
        return epoch != atlasEpoch
    }

    /// The texture was made anew: every picture is drawn again into it.
    private func resetPictures() {
        let now = CACurrentMediaTime()
        for id in model.records.keys {
            model.setPicture(cell: MapFaceInstance.noCell, for: id, at: now)
            model.setBadge(MapFaceInstance.noCell, for: id)
        }
        shownKeys.removeAll()
        wantedKeys.removeAll()
        owners.removeAll()
        keyAspects.removeAll()
        requestPictures()
    }
}

#if DEBUG || LOAD_SUITE
extension MapFacesScene {
    /// What the faces hold alive (#3128): records, atlas cells, the pictures
    /// kept beside them, the loops running. A view come back to counts what
    /// it counted before.
    var heldCounts: [String: Int] {
        let images = pictures.values.reduce(into: MapHeldImages()) { held, picture in
            picture.sources.forEach { held.add($0) }
        }
        return [
            "faces.placed": model.records.values.count { $0.tier?.isFace == true },
            "faces.images": images.count, "faces.imageKB": images.kilobytes,
            "faces.records": model.records.count, "faces.moving": model.active.count,
            "faces.pictures": pictures.count + pictureVersions.count, "faces.shapes": shapes.count,
            "faces.keys": shownKeys.count + wantedKeys.count + owners.count + keyAspects.count,
            "faces.badges": badges.count + authors.marks.count, "faces.authorPictures": authors.pictures.count,
            "faces.sheetSources": sheetSources.count, "faces.sheetLoads": sheetLoads.count,
            "faces.textTiles": textTiles.sources.count + textTiles.tiles.count,
            "faces.stills": heardPicture.frozen.count, "faces.stillKB": heardPicture.heldBytes / 1024,
            "faces.closingFlowers": closingFlowers.count,
            "atlas.cells": renderer.atlas.usedCells, "faces.link": repaintLink == nil ? 0 : 1,
        ]
    }

    #if DEBUG
    /// Tests: the layer's place in a map there is not, so the store draws.
    func installForTests() { isInstalled = true }
    #endif
}
#endif

/// How often the repaint link asks the map for frames.
enum MapFacesRepaintPace: Equatable {
    case none
    /// Every display frame, up to 120 Hz: springs, uploads, passes.
    case full
    /// A sprite sheet's frame rate (#2637): only the top three's sheets move.
    case sheets(Float)

    /// The link's range; nil: no link. At the sheets' pace the link ticks
    /// at twice their rate (24 Hz, a divisor of 120), and a tick asks for a
    /// frame only when the sheets' frame changes (`tick`): one frame per
    /// sheet frame, within half a frame of its change.
    var frameRateRange: CAFrameRateRange? {
        switch self {
        case .none: nil
        case .full: CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        case .sheets(let rate):
            CAFrameRateRange(minimum: rate.rounded(), maximum: (rate * 2).rounded(), preferred: (rate * 2).rounded())
        }
    }
}

/// A `CGImage` handed to the atlas's background queue.
struct SendableImage: @unchecked Sendable {
    let image: CGImage
}

/// The repaint link's target, holding the scene weakly (a display link
/// retains its target).
private final class MapFacesLinkTarget: NSObject {
    weak var scene: MapFacesScene?
    init(_ scene: MapFacesScene) { self.scene = scene }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let scene else { return link.invalidate() }
        scene.tick()
    }
}
