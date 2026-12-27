import CoreModels
import DesignSystem
import LaunchArguments
import PostGrid
import UIKit

// The face's menu (#2928): Hide · Show less · Fewer from {name}
// · Report · Block {name}, the system's menu. A still long press on a face
// opens it, on the heard face as on any other (#2995: the heard pill went,
// and its menu with it to the face's own press). A face is drawn in Metal
// and has no view the menu could grow out of, and a stand-in over it read
// as a blur (the owner 2026-12-15); opened beside the face, on the side
// with more room, the menu "appears a bit anywhere and you don't really
// know which annotation it belongs to" (the owner's device check
// 2026-12-21). So the press brings the face onto the reticle and hears it
// (#3064, `bringOntoReticle`), then the menu grows out of a clear strip
// right under it — over it only when the room under it is too short and
// there is more over it — so it always opens at the same place, never over
// the face (`MapFaceMenuAnchor`).
// Each correction is visible at once and lasting (`MapFaceCorrections`);
// Report and Block are the app's own flows. VoiceOver has the same verbs on
// the face.

extension MapsViewController {
    /// The press, once (`configureMapView`).
    func installFaceMenu() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        let press = UILongPressGestureRecognizer(target: self, action: #selector(faceMenuPressed(_:)))
        press.minimumPressDuration = MapFaceMenuPress.duration
        press.allowableMovement = MapFaceMenuPress.movement
        let delegate = MapFaceMenuPress(canvas: mapbox)
        press.delegate = delegate
        mvp.faceMenuPress = delegate
        mapbox.mapView.addGestureRecognizer(press)
        let anchor = MapFaceMenuAnchor()
        view.insertSubview(anchor, belowSubview: barsStack)
        mvp.faceMenuAnchor = anchor
        mapbox.faceActions = { [weak self] marker in self?.faceAccessibilityActions(for: marker) ?? [] }
        #if DEBUG
        // `-map-face-menu-demo [s]`: the heard face's menu (else the first
        // face's) that long after launch — a long press, for the captures.
        if LaunchArgument.mapFaceMenuDemo.isPassed() {
            let delay = LaunchArgument.mapFaceMenuDemo.doubleValue() ?? 18
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak mapbox] in
                guard let mapbox else { return }
                let id = mapbox.heardFaceID ?? mapbox.faces.slots(camera: mapbox.map.cameraState)?
                    .first { !$0.isDot && mapbox.store.entry($0.id) != nil }?.id
                if let id { self?.presentFaceMenu(id) }
            }
        }
        #endif
    }

    @objc private func faceMenuPressed(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let mapbox = canvas as? MapboxCanvas,
              let id = mapbox.faceHit(at: press.location(in: mapbox.mapView)) else { return }
        presentFaceMenu(id, pressedAt: press.location(in: view))
    }

    /// The menu of face `id`: the face brought onto the reticle and heard
    /// (#3064), then its menu right under it. `finger`: where the press
    /// stood, in the view.
    func presentFaceMenu(_ id: String, pressedAt finger: CGPoint? = nil) {
        guard let mapbox = canvas as? MapboxCanvas, openGate.canOpen, offerSheet == nil,
              mapbox.store.entry(id)?.marker is MapAnnotation, mapbox.faceFrame(of: id) != nil else { return }
        // The face's tap lets go: the lift that ends this press opens nothing.
        mapbox.cancelFaceTap()
        Haptics.play(.held)
        mapbox.bringOntoReticle(id) { [weak self] in self?.openFaceMenu(id, pressedAt: finger) }
    }

    /// The menu of face `id`, now on the reticle: under it at its heard
    /// size, over it when the room under it, to the screen's safe area, is
    /// shorter than the menu and than the room over it (small phones). A face with no
    /// place on the screen opens it at `finger` (#3131).
    private func openFaceMenu(_ id: String, pressedAt finger: CGPoint?) {
        guard let mapbox = canvas as? MapboxCanvas, openGate.canOpen, offerSheet == nil,
              let annotation = mapbox.store.entry(id)?.marker as? MapAnnotation,
              let anchor = mvp.faceMenuAnchor else { return }
        let room = view.bounds.inset(by: view.safeAreaInsets)
        let heard = mapbox.heardFaceFrame(of: id).map { mapbox.mapView.convert($0, to: view) }
        guard let source = MapFaceMenuAnchor.source(face: heard, finger: finger, room: room) else { return }
        let menu = faceMenu(for: annotation, anchor: anchor)
        let rows = menu.children.reduce(0) { $0 + (($1 as? UIMenu)?.children.count ?? 1) }
        let height = MapFaceMenuAnchor.menuHeight(
            rows: rows, sections: menu.children.count, titled: !menu.title.isEmpty, traits: view.traitCollection
        )
        anchor.open(menu, under: source, room: room, menuHeight: height)
    }

    // MARK: - The verbs

    /// The menu of `annotation`'s face: who posted it, a friend or followed
    /// (#2925: the map draws the two alike), the post's verbs, then its
    /// author's when the author is known.
    func faceMenu(for annotation: MapAnnotation, anchor: UIView?) -> UIMenu {
        let post = annotation.pin.postID
        let author = mvp.postAuthors?.author(of: post)
        var corrections: [UIMenuElement] = [
            UIAction(title: "Hide this post", image: AppSymbol.eyeSlash.image(role: .control)) { [weak self] _ in
                self?.correct(post, in: .hidden, confirmation: "Post hidden")
            },
            UIAction(title: "Show less like this", image: AppSymbol.thumbsDown.image(role: .control)) { [weak self] _ in
                self?.correct(post, in: .showLess, confirmation: "You'll see fewer posts like this")
            }
        ]
        if let author {
            corrections.append(UIAction(
                title: "Fewer from \(author.firstName)", image: AppSymbol.unfollow.image(role: .control)
            ) { [weak self] _ in
                self?.seeFewer(from: author)
            })
        }
        var safety: [UIMenuElement] = [
            UIAction(title: "Report", image: AppSymbol.reportFlag.image(role: .control), attributes: .destructive) {
                [weak self, weak anchor] _ in
                self?.reportFacePost(post, anchor: anchor)
            }
        ]
        if let author, mvp.blocking != nil {
            safety.append(UIAction(
                title: "Block \(author.firstName)", image: AppSymbol.handRaised.image(role: .control), attributes: .destructive
            ) { [weak self, weak anchor] _ in
                self?.confirmBlock(author, anchor: anchor)
            })
        }
        let relation = author.flatMap { mvp.people.relation(of: $0.profileID) }
        let title = author.map { Self.faceMenuTitle(name: $0.firstName, relation: relation) } ?? ""
        return UIMenu(title: title, children: [
            UIMenu(options: .displayInline, children: corrections), UIMenu(options: .displayInline, children: safety)
        ])
    }

    /// The menu's title: "Léa · Friend", "Tom · Following", or a stranger's
    /// name alone (#2925).
    nonisolated static func faceMenuTitle(name: String, relation: MapKnownPeople.Relation?) -> String {
        switch relation {
        case let relation?: name + " · " + relation.title
        case nil: name
        }
    }

    /// `post` goes from the map for good — a short fade, the faces' own
    /// leaving — with a confirmation that names it and an Undo.
    private func correct(_ post: PostID, in list: MapFaceCorrections.List, confirmation: String) {
        guard let corrections = mvp.corrections else { return }
        corrections.set(post.rawValue, in: list, true)
        reconcileMarkers()
        Feedback.undoable(confirmation, symbol: AppSymbol.eyeSlash.name(role: .mark), from: self, id: "map.correction", commit: {}, undo: {
            [weak self] in
            corrections.set(post.rawValue, in: list, false)
            self?.reconcileMarkers()
        })
    }

    /// Fewer of `author`'s faces: one stays, their most liked (`MapFewerFrom`).
    private func seeFewer(from author: MapPostAuthor) {
        guard let corrections = mvp.corrections else { return }
        let id = author.profileID.rawValue
        corrections.set(id, in: .fewerFrom, true)
        reconcileMarkers()
        Feedback.undoable(
            "Fewer posts from \(author.firstName)", symbol: AppSymbol.unfollow.name(role: .mark), from: self,
            id: "map.correction", commit: {}, undo: { [weak self] in
                corrections.set(id, in: .fewerFrom, false)
                self?.reconcileMarkers()
            }
        )
    }

    /// The post's report: the app's reasons sheet, then the report filed and
    /// its outcome said (`SnapPostActions`' flow).
    private func reportFacePost(_ post: PostID, anchor: UIView?) {
        ReportReasonSheet.present(from: self, subject: "this post", sourceView: anchor ?? view) { [weak self] reason in
            guard let self, let reporting = mvp.reporting else { return }
            let pending = PendingFeedback("Sending report…", from: self)
            Task {
                do {
                    try await reporting.report(.post(post), reason: reason, surface: "ios.map")
                    pending.succeed("Report sent", symbol: AppSymbol.reportFlag.name(role: .mark))
                } catch {
                    pending.fail("Couldn't send this report")
                }
            }
        }
    }

    /// The author's block, asked first as a profile asks it; blocked, their
    /// posts leave the map.
    private func confirmBlock(_ author: MapPostAuthor, anchor: UIView?) {
        guard let blocking = mvp.blocking else { return }
        let sheet = UIAlertController(
            title: "Block \(author.firstName)?",
            message: "They won't be able to find your profile or message you, and you'll stop seeing their posts. "
                + "They aren't notified.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Block \(author.firstName)", style: .destructive) { [weak self] _ in
            Task { [weak self] in
                do {
                    try await blocking(author.profileID)
                    guard let self else { return }
                    mvp.blocked.insert(author.profileID)
                    reconcileMarkers()
                    Feedback.info("Blocked \(author.firstName)", from: self, id: "map.correction")
                } catch {
                    guard let self else { return }
                    Feedback.failure("Couldn't block \(author.firstName)", from: self)
                }
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = anchor ?? view
        present(sheet, animated: true)
    }

    // MARK: - What the map leaves out

    /// `ordered` less what the viewer corrected away (#2928): the hidden and
    /// "show less" posts, all but one of a "fewer from" person's, a blocked
    /// person's.
    func correctedPins(_ ordered: [MapPin]) -> [MapPin] {
        guard let corrections = mvp.corrections else { return ordered }
        let authors = mvp.postAuthors
        let blocked = mvp.blocked
        let leftOut = MapFewerFrom.leftOut(ordered, fewer: corrections.ids(.fewerFrom)) {
            authors?.author(of: $0)?.profileID
        }
        return ordered.filter { pin in
            guard !corrections.hides(pin.postID), !leftOut.contains(pin.postID) else { return false }
            guard let author = authors?.author(of: pin.postID)?.profileID else { return true }
            return !blocked.contains(author)
        }
    }

    // MARK: - VoiceOver

    /// The face's verbs as VoiceOver's custom actions: the same as the menu.
    func faceAccessibilityActions(for marker: any MapMarker) -> [UIAccessibilityCustomAction] {
        guard let annotation = marker as? MapAnnotation else { return [] }
        return faceMenu(for: annotation, anchor: nil).children.flatMap { ($0 as? UIMenu)?.children ?? [$0] }
            .compactMap { element -> UIAccessibilityCustomAction? in
                guard let action = element as? UIAction else { return nil }
                return UIAccessibilityCustomAction(name: action.title, image: action.image) { _ in
                    action.performWithSender(nil, target: nil)
                    return true
                }
            }
    }
}

/// The face menu's press (#2928): it begins only on a face, and only still.
@MainActor
final class MapFaceMenuPress: NSObject, UIGestureRecognizerDelegate {
    /// A still press this long opens the menu: longer than the navigator's
    /// 0.3 s, so a press that moves first stays its.
    nonisolated static let duration: TimeInterval = 0.5
    /// It may wander this far, in points, and still be still.
    nonisolated static let movement: CGFloat = 8

    private weak var canvas: MapboxCanvas?

    init(canvas: MapboxCanvas) {
        self.canvas = canvas
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let canvas else { return false }
        return canvas.faceHit(at: touch.location(in: canvas.mapView)) != nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// What the face menu grows out of (#2995): the faces are drawn in Metal
/// and have no view of their own, and a stand-in over the face read as a
/// blur (the owner 2026-12-15) — so a clear strip, the face's width, a small
/// gap under its bottom edge (#3064: the face on the reticle, the menu
/// attached right under it), or over its top edge when the room under it is
/// too short for the menu and there is more over it. The system menu opens
/// out of it, away from the face (`menuAttachmentPoint`). It takes no touch:
/// the map's gestures stay the map's.
///
/// ⚠️ UIKIT OPENS A BUTTON'S MENU BY THE BUTTON'S HALF OF THE SCREEN, NOT BY
/// THE ROOM (measured for the heard pill, #2948, on the iOS 27 simulator):
/// its default attachment point is (0, +22.5) — down — while the button's
/// centre is above the window's middle, (0, −22.5) — up, the items reversed
/// — past it; attached at y = 0 or at its bottom edge, it opened downward at
/// every height measured. So the strip attaches the menu at its bottom edge
/// (down) under the face, at UIKit's own upward point over it (up).
final class MapFaceMenuAnchor: UIButton {
    /// The strip's height.
    nonisolated static let thickness: CGFloat = 2
    /// The gap between the face and its menu, in points.
    nonisolated static let gap: CGFloat = 8
    /// A row of the system menu at the default text size, its title's, and
    /// the separator between its sections, in points: what the room is
    /// measured against. ⚠️ AN ESTIMATE: UIKit does not say how tall its
    /// menu will be before it opens.
    nonisolated static let rowHeight: CGFloat = 44
    nonisolated static let titleHeight: CGFloat = 32
    nonisolated static let sectionGap: CGFloat = 8
    /// The menu opens upward, from the face's top edge.
    private(set) var opensUpward = false
    /// Opens the menu out of the strip, now in its place: the system's own
    /// way (tests swap it).
    var presentsMenu: (MapFaceMenuAnchor) -> Void = { $0.performPrimaryAction() }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Opens `menu`, `menuHeight` points tall, right under the face drawn in
    /// `face` — over it when the room under it in `room` (the screen's safe
    /// area) is too short and there is more over it.
    ///
    /// ⚠️ THE STRIP IS ON THE SCREEN BEFORE ITS MENU OPENS (#3131): UIKit
    /// grows the menu out of where the button was last DRAWN, not out of its
    /// frame. The strip had never been drawn before the first menu after a
    /// launch, so that menu opened in the top-left corner, and every later
    /// one out of the previous menu's place — near the same, on the reticle,
    /// which hid it. So its new frame is committed first.
    func open(_ menu: UIMenu, under face: CGRect, room: CGRect, menuHeight: CGFloat) {
        opensUpward = Self.opensUpward(face: face, room: room, menuHeight: menuHeight)
        frame = Self.frame(by: face, upward: opensUpward)
        self.menu = menu
        showsMenuAsPrimaryAction = true
        CATransaction.flush()
        presentsMenu(self)
    }

    /// What the menu opens under: `face` while it stands in `room`, else a
    /// point at the `finger`; nil with neither, and no menu opens. Never a
    /// corner of the screen (#3131). Pure.
    nonisolated static func source(face: CGRect?, finger: CGPoint?, room: CGRect) -> CGRect? {
        if let face, room.contains(CGPoint(x: face.midX, y: face.midY)) { return face }
        return finger.map { CGRect(origin: $0, size: .zero) }
    }

    /// Whether the room under `face` in `room`, past the gap, is shorter
    /// than `menuHeight` and than the room over it: the menu then opens over
    /// the face. A menu too tall for both (the largest text sizes) opens on
    /// the roomier side, where it covers the least of the face. Pure.
    nonisolated static func opensUpward(face: CGRect, room: CGRect, menuHeight: CGFloat) -> Bool {
        let under = room.maxY - (face.maxY + gap), over = face.minY - gap - room.minY
        return under < menuHeight && over > under
    }

    /// The strip a gap over `face`'s top edge (`upward`) or under its
    /// bottom one. Pure.
    nonisolated static func frame(by face: CGRect, upward: Bool) -> CGRect {
        let y = upward ? face.minY - gap - thickness : face.maxY + gap
        return CGRect(x: face.minX, y: y, width: face.width, height: thickness)
    }

    /// The system menu's height, estimated (#3064): `rows` actions in
    /// `sections`, `titled` or not, at `traits`' text size.
    static func menuHeight(rows: Int, sections: Int, titled: Bool, traits: UITraitCollection) -> CGFloat {
        let row = UIFontMetrics(forTextStyle: .body).scaledValue(for: rowHeight, compatibleWith: traits)
        let title = UIFontMetrics(forTextStyle: .footnote).scaledValue(for: titleHeight, compatibleWith: traits)
        return CGFloat(rows) * row + (titled ? title : 0) + CGFloat(max(sections - 1, 0)) * sectionGap
    }

    /// Where its menu attaches, vertically: its bottom edge (down), or
    /// UIKit's own upward point — above the strip — when it opens up. Pure.
    nonisolated static func attachment(opensUpward: Bool, system: CGFloat, bounds: CGRect) -> CGFloat {
        guard opensUpward else { return bounds.maxY }
        return system != 0 ? -abs(system) : -bounds.height
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
        let system = super.menuAttachmentPoint(for: configuration)
        return CGPoint(x: system.x, y: Self.attachment(opensUpward: opensUpward, system: system.y, bounds: bounds))
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        showsMenuAsPrimaryAction = false
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        showsMenuAsPrimaryAction = false
    }
}

#if DEBUG
extension LaunchArgument {
    /// The face menu, opened by itself (#2928): the captures' long press.
    static let mapFaceMenuDemo = LaunchArgument("-map-face-menu-demo")
}
#endif
