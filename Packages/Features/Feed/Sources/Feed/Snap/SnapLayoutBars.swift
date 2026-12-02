import CoreModels
import DesignSystem
import EmoteKit
import PostSurfaces
import UIKit

/// What #2651's bars ask of their screen: the layout, the page they wear,
/// the composers that write the bars, and the comments' two doors.
@MainActor
protocol SnapLayoutBarsHost: UIViewController {
    var layout: SnapPageLayout { get }
    /// The page the screen shows or is about to.
    var arrivalModel: FeedItemDisplayModel? { get }
    /// The navigation bar's runs as the bars stand, handed over again
    /// (`SnapNavigationBarComposer`, their only writer).
    func refreshLayoutNavigationRuns(animated: Bool)
    /// The toolbar as the bars stand, handed over again
    /// (`SnapToolbarComposer`, its only writer).
    func refreshLayoutToolbar(animated: Bool)
    /// The post's comments sheet; `composing`: the keyboard up in its
    /// composer once the sheet is on screen.
    func presentComments(for id: PostID, composing: Bool)
    /// Posts `text` to the post as a reaction (the emote strip, #2651).
    func react(_ text: String, to id: PostID)
    var canAnimateBarItems: Bool { get }
}

/// #2651's bars, for a MEDIA page under the default layout. It writes no
/// bar: the composers ask it, and stay the bars' only writers.
///
/// ```
///   TOP     [‹] alone
///   BOTTOM  nothing to see: `[input][emotes]` is the PAGE's
///           (`SnapPageFooter`), ◉ the column's, below Share
///   text page: the classic bars
/// ```
///
/// ⚠️ THE FOOTER LEFT THE TOOLBAR (the owner's eighth device check). Hosted
/// as bar items, the footer's views were placed by the bar —
/// at x 0, then 25, 27 and 33 pt in through a map present, scaled with the
/// card — and either jumped at the landing or showed ~0.5 s after it. Drawn
/// by the page, like the caption and the strip, they fly inside the card
/// from the first frame and nothing is handed over.
///
/// ⚠️ THE TOOLBAR KEEPS ONE INVISIBLE ITEM (`spacerItem`). With no items the
/// floating toolbar takes its height out of the page's safe area (measured
/// on the iOS 27.2 simulators): the caption and the strip dropped ~49 pt and
/// the footer sat on the home indicator. A 1 pt clear item with no shared
/// glass keeps the bar's zone — the page's geometry exactly as it was — and
/// draws nothing; the push and pop bar transitions are untouched.
@MainActor
final class SnapLayoutBars {
    private unowned let host: any SnapLayoutBarsHost

    init(host: any SnapLayoutBarsHost) {
        self.host = host
    }

    /// The settled page; before the first settle, the page the screen opens on.
    private var settledModel: FeedItemDisplayModel?
    private var pageModel: FeedItemDisplayModel? { settledModel ?? host.arrivalModel }

    /// The bars wear #2651's layout: the default one, over a media page — or
    /// a page not known yet, which is one (`arrivalHasMedia`): the bars are
    /// the layout's from the first frame, never swapped in mid-transition.
    var wearsLayout: Bool {
        host.layout.hasPageFooter && (pageModel.map { $0.mediaURL != nil } ?? true)
    }

    /// Over a media page, the footer is #2651's: no items.
    var ownsToolbar: Bool { wearsLayout }

    /// The toolbar over a media page under the default layout — nothing to see, one
    /// invisible item; nil otherwise.
    func toolbarItems() -> [UIBarButtonItem]? {
        ownsToolbar ? [spacerItem] : nil
    }

    static let spacerID = "feed.snap.footer-spacer"

    /// 1 pt, clear, no shared glass, nothing for VoiceOver.
    private(set) lazy var spacerItem: UIBarButtonItem = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: 1),
            view.heightAnchor.constraint(equalToConstant: 1),
        ])
        return BarItems.container(id: Self.spacerID, view: view, ownBackground: true)
    }()

    /// The settled page (`SnapSettledPageChrome.updateBarChrome`).
    func settle(on model: FeedItemDisplayModel) {
        guard host.layout.hasPageFooter else { return }
        settledModel = model
    }

    /// After the toolbar's post actions: the footer, then the top bar (no
    /// balance over a media page).
    func settleBars() {
        guard host.layout.hasPageFooter else { return }
        host.refreshLayoutToolbar(animated: host.canAnimateBarItems)
        host.refreshLayoutNavigationRuns(animated: host.canAnimateBarItems)
    }

    /// The page footer's door (`SnapPageFooter`): the field opens the
    /// comments with the keyboard in their composer (`composing`).
    func openComments(for id: PostID, composing: Bool) {
        #if DEBUG
        debugCommentOpenings.append(CommentOpening(post: id, composing: composing))
        #endif
        host.presentComments(for: id, composing: composing)
    }

    /// A tap in the emote strip: the emote posted to the post as a reaction
    /// (`FeedViewModel.react`).
    func react(with emote: Emote, to id: PostID) {
        #if DEBUG
        debugReactions.append(emote.id)
        #endif
        host.react(emote.insertionText, to: id)
    }

    #if DEBUG
    /// Every emote reacted with, in order. Tests.
    private(set) var debugReactions: [String] = []

    /// Every way into the comments taken, in order. Tests.
    struct CommentOpening: Equatable {
        let post: PostID
        let composing: Bool
    }

    private(set) var debugCommentOpenings: [CommentOpening] = []
    #endif
}
