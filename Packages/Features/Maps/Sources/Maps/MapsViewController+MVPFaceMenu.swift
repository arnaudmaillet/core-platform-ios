import CoreModels
import DesignSystem
import LaunchArguments
import PostGrid
import UIKit

// The face's menu (#2928): Hide · Show less · Fewer from {name}
// · Report · Block {name}, in the system's glass menu. It always grows out of
// the heard pill and folds back into it (the owner 2026-12-15): a face is
// drawn in Metal and has no view the menu could morph from, and a stand-in
// over it read as a blur. A long press on the heard face or on its pill opens
// it there, downward (#2948, `MapHeardMenuLift`); on another face, the map
// steps to that face first (the rotor's step), and the menu opens once the
// pill names it. Each correction is visible at once and lasting
// (`MapFaceCorrections`); Report and Block are the app's own flows.
// VoiceOver has the same verbs on the face.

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
        // The snapped navigator's press-and-move (#2803) waits for this one
        // to fail: a still press on a face is the menu's, a press that moves
        // stays the navigator's.
        for other in mapbox.mapView.gestureRecognizers ?? [] where other !== press
            && other is UILongPressGestureRecognizer && other.delegate === mapbox.snappedGestureDelegate {
            other.require(toFail: press)
        }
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
        presentFaceMenu(id)
    }

    /// The menu of face `id`, out of the heard pill: at once for the
    /// heard face, else after the map's step to it.
    func presentFaceMenu(_ id: String) {
        guard let mapbox = canvas as? MapboxCanvas, openGate.canOpen, offerSheet == nil,
              mapbox.store.entry(id) != nil else { return }
        // ⚠️ A PRESS ON THE FACE A PILL SETTLES ON OPENS THE MENU
        // (#2948, the owner's recording 2026-12-15: "sometimes a long press
        // doesn't open the menu"). A rewind or a landing runs on its own to
        // a pill at rest: the ride ends now, the pill whole under its face,
        // and the menu opens out of it (`openPendingFaceMenu`, from the
        // ride's end or the heard face's placement). The finger's own slide
        // still holds the menu: the press is the navigator's then.
        let settlesOn = mvp.pillMotion.phase == .rewinding
            ? mvp.pillFaceID : mvp.pillTarget?.id ?? mapbox.snappedNav.focusedID
        if mvp.pillMotion.settlesForMenu, id == settlesOn {
            mapbox.cancelFaceTap()
            Haptics.play(.held)
            mvp.pendingFaceMenu = (id, Date().addingTimeInterval(Self.faceMenuWait))
            mvp.pillRider.settleNow()
            return
        }
        guard !mvp.pillMotion.isMoving else { return }
        // The face's tap lets go: the lift that ends this press opens nothing.
        mapbox.cancelFaceTap()
        Haptics.play(.held)
        // ⚠️ THE FACE IN THE LIGHT, NOT ONLY A HEARD ONE (#2948, the owner's
        // recording 2026-12-15): the pill names a text post's face and a
        // silent media's too (`heardMarker`), which no sound makes heard;
        // checked against `faces.heardID` alone, a press on them stepped to
        // the face it was on and waited for a heard face that never came —
        // no menu.
        if mapbox.heardFaceID == id, mvp.heardPill?.isHidden == false, mvp.pillMotion.allowsMenu {
            mvp.pendingFaceMenu = nil
            return openHeardMenu()
        }
        mvp.pendingFaceMenu = (id, Date().addingTimeInterval(Self.faceMenuWait))
        mapbox.snappedNav.focusByRotor(id)
    }

    /// How long a pressed face may take to be heard and named by the pill.
    static let faceMenuWait: TimeInterval = 3

    /// The pill names the pressed face now: its menu opens.
    func openPendingFaceMenu() {
        guard let pending = mvp.pendingFaceMenu, let mapbox = canvas as? MapboxCanvas,
              mvp.heardPill?.isHidden == false, mvp.pillMotion.allowsMenu else { return }
        guard Date() < pending.until else { mvp.pendingFaceMenu = nil; return }
        guard mapbox.heardFaceID == pending.id else { return }
        mvp.pendingFaceMenu = nil
        openHeardMenu()
    }

    // MARK: - The verbs

    /// The menu of `annotation`'s face: who posted it, a friend or followed
    /// (#2925: the map draws the two alike), the post's verbs, then its
    /// author's when the author is known.
    func faceMenu(for annotation: MapAnnotation, anchor: UIView?) -> UIMenu {
        let post = annotation.pin.postID
        let author = mvp.postAuthors?.author(of: post)
        var corrections: [UIMenuElement] = [
            UIAction(title: "Hide this post", image: UIImage.symbol(named: "eye.slash")) { [weak self] _ in
                self?.correct(post, in: .hidden, confirmation: "Post hidden")
            },
            UIAction(title: "Show less like this", image: UIImage.symbol(named: "hand.thumbsdown")) { [weak self] _ in
                self?.correct(post, in: .showLess, confirmation: "You'll see fewer posts like this")
            }
        ]
        if let author {
            corrections.append(UIAction(
                title: "Fewer from \(author.firstName)", image: UIImage.symbol(named: "person.crop.circle.badge.minus")
            ) { [weak self] _ in
                self?.seeFewer(from: author)
            })
        }
        var safety: [UIMenuElement] = [
            UIAction(title: "Report", image: UIImage.symbol(named: "flag"), attributes: .destructive) {
                [weak self, weak anchor] _ in
                self?.reportFacePost(post, anchor: anchor)
            }
        ]
        if let author, mvp.blocking != nil {
            safety.append(UIAction(
                title: "Block \(author.firstName)", image: UIImage.symbol(named: "hand.raised"), attributes: .destructive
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
        case .friend: name + " · " + MapHeardReason.friend.title
        case .following: name + " · " + MapHeardReason.following.title
        case nil: name
        }
    }

    /// `post` goes from the map for good — a short fade, the faces' own
    /// leaving — with a confirmation that names it and an Undo.
    private func correct(_ post: PostID, in list: MapFaceCorrections.List, confirmation: String) {
        guard let corrections = mvp.corrections else { return }
        corrections.set(post.rawValue, in: list, true)
        reconcileMarkers()
        Feedback.undoable(confirmation, symbol: "eye.slash", from: self, id: "map.correction", commit: {}, undo: {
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
            "Fewer posts from \(author.firstName)", symbol: "person.crop.circle.badge.minus", from: self,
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
                    pending.succeed("Report sent", symbol: "flag.fill")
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

#if DEBUG
extension LaunchArgument {
    /// The face menu, opened by itself (#2928): the captures' long press.
    static let mapFaceMenuDemo = LaunchArgument("-map-face-menu-demo")
}
#endif
