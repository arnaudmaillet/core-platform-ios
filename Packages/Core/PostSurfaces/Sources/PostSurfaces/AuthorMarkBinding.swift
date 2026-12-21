import CoreModels
import DesignSystem
import LaunchArguments
import MediaCore
import MediaUI
import PostGrid
import ThreadKit
import UIKit

/// Something that draws the friends mark after an author's name (#2603):
/// the bar's pill (#1972), a text page's caption row and a list card's
/// author band (#2300). Every author name a surface shows is one of these,
/// bound by `AuthorMarkBinding` (`TextPostAuthorMarkTests`' guard).
@MainActor
public protocol AuthorMarkDrawing: AnyObject {
    /// Draws `mark`; `animated` is the binding's answer to "can it be seen
    /// to change now".
    func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool)
    /// Whether a change drawn now would be seen: in a window.
    var drawsAuthorMarkOnScreen: Bool { get }
}

/// Something that also draws the author's Follow beside its name: a list
/// row's author band and a text page's caption row (#2419), from the same
/// answer as the mark, so the two never disagree.
@MainActor
public protocol AuthorFollowDrawing: AuthorMarkDrawing {
    func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool)
}

/// Something that says who the author is to the viewer on a line under
/// their name (#3035, #3036): the media page's author line and a list
/// row's band. Told after the mark and the Follow, from the same answer, so
/// a line that changes with the Follow's fold can wait for it
/// (`AuthorFollowButton.atFold`).
@MainActor
public protocol AuthorContextDrawing: AuthorMarkDrawing {
    func drawAuthorContext(_ line: AuthorContextLine, animated: Bool)
}

/// ONE RELATION BINDING FOR EVERY AUTHOR NAME (#1972, the owner 2026-10-31;
/// renamed from `AuthorBadgeBinding` when the face's badge became the mark
/// after the name, #2603): the page's author on Shots showed no mark on its
/// first pass, only once
/// the page was drawn again — while the bar's pill, re-read at every page
/// change, always caught up.
///
/// A pill is bound to the author it shows; the binding owns the rule end to
/// end:
/// - **on bind** (a configure, a reuse, a new author): the mark known now,
///   drawn at once; an unknown relation is asked for;
/// - **on an answer** for that author: EVERY pill bound to it is redrawn,
///   on screen or not — a page configured ahead of time (prefetched) wore
///   its bare face until a reconfigure, because only `visibleCells` heard;
/// - **on a viewer change**: every bound pill is redrawn, and every author
///   still unknown is asked again — an answer that stayed unknown through
///   the change reported nothing, and nothing asked again.
///
/// Its one source is `SnapAuthorFollowStore`, which reads the `EntityStore`
/// (#896). Pills are held weakly: a released cell needs no call.
@MainActor
final public class AuthorMarkBinding {
    private let store: SnapAuthorFollowStore
    /// The bound pills by identity, held weakly.
    private var bound: [ObjectIdentifier: Bound] = [:]

    public init(store: SnapAuthorFollowStore) {
        self.store = store
    }

    /// Binds `pill` to `author` — nil unbinds it, drawing no mark — and
    /// draws what is known now, without animation. `offersFollow`: the pill
    /// also draws the author's Follow (#2419), where it can
    /// (`AuthorFollowDrawing`); otherwise it is told none.
    public func bind(_ pill: any AuthorMarkDrawing, to author: ProfileID?, offersFollow: Bool = false) {
        guard let author else {
            bound[ObjectIdentifier(pill)] = nil
            pill.drawAuthorMark(.none, animated: false)
            (pill as? any AuthorFollowDrawing)?.drawAuthorFollow(.none, animated: false)
            (pill as? any AuthorContextDrawing)?.drawAuthorContext(.handle, animated: false)
            return
        }
        let entry = Bound(pill: pill, author: author, offersFollow: offersFollow)
        bound[ObjectIdentifier(pill)] = entry
        draw(entry, animated: false)
        trace("bind \(author.rawValue) known=\(store.relation(for: author) != nil) onScreen=\(pill.drawsAuthorMarkOnScreen)")
        if store.relation(for: author) == nil { store.resolve(for: author) }
    }

    /// The author `pill` is bound to, if any.
    public func author(of pill: any AuthorMarkDrawing) -> ProfileID? {
        guard let entry = bound[ObjectIdentifier(pill)], entry.pill === pill else { return nil }
        return entry.author
    }

    /// Draws `pill`'s mark again as known now, without animation: a page
    /// scrolling in shows the truth whatever it was configured with.
    public func reapply(_ pill: any AuthorMarkDrawing) {
        guard let entry = bound[ObjectIdentifier(pill)], entry.pill === pill else { return }
        draw(entry, animated: false)
    }

    /// `author`'s answer changed: every pill bound to it, redrawn —
    /// animated where it can be seen.
    public func relationDidChange(for author: ProfileID) {
        prune()
        let entries = bound.values.filter { $0.author == author && $0.pill != nil }
        trace("answer \(author.rawValue) mark=\(store.mark(for: author)) pills=\(entries.count)")
        for entry in entries {
            draw(entry, animated: entry.pill?.drawsAuthorMarkOnScreen == true)
        }
    }

    /// The viewer changed (a sign-in, a sign-out): every pill redrawn, and
    /// every author still unknown asked again.
    public func viewerDidChange() {
        prune()
        trace("viewer changed: \(bound.count) pills")
        var asked: Set<ProfileID> = []
        for entry in bound.values {
            guard let pill = entry.pill else { continue }
            let author = entry.author
            draw(entry, animated: pill.drawsAuthorMarkOnScreen)
            if store.relation(for: author) == nil, asked.insert(author).inserted {
                store.resolve(for: author)
            }
        }
    }

    /// The live pills bound to `author`. Tests read it too.
    func pills(boundTo author: ProfileID) -> [any AuthorMarkDrawing] {
        prune()
        return bound.values.compactMap { $0.author == author ? $0.pill : nil }
    }

    /// Draws `entry`'s mark, its Follow where it offers one, then the line
    /// under its name where it draws one, as known now.
    private func draw(_ entry: Bound, animated: Bool) {
        guard let pill = entry.pill else { return }
        pill.drawAuthorMark(store.mark(for: entry.author), animated: animated)
        if let follows = pill as? any AuthorFollowDrawing {
            follows.drawAuthorFollow(entry.offersFollow ? store.followOffer(for: entry.author) : .none, animated: animated)
        }
        (pill as? any AuthorContextDrawing)?.drawAuthorContext(store.contextLine(for: entry.author), animated: animated)
    }

    /// Forgets the pills that went away.
    private func prune() {
        bound = bound.filter { $0.value.pill != nil }
    }

    /// `-author-badge-trace` (DEBUG): binds, answers and viewer changes.
    private func trace(_ line: @autoclosure () -> String) {
        #if DEBUG
        guard LaunchArgument.authorBadgeTrace.isPassed() else { return }
        print("[author-badge] \(line())")
        #endif
    }

    private struct Bound {
        weak var pill: (any AuthorMarkDrawing)?
        let author: ProfileID
        let offersFollow: Bool
    }
}

/// A text page's author face (#2300) and its Follow left of the ♥ count
/// (#2419): its caption's row, as the screen's binding draws it — bound at
/// configure, redrawn on every answer.
extension CaptionBubbleCell: AuthorFollowDrawing {
    public func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool) {
        setAuthorMark(mark, animated: animated)
    }

    public func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool) {
        setAuthorFollowOffer(offer, animated: animated)
    }

    public var drawsAuthorMarkOnScreen: Bool { window != nil }
}

/// A list card's author band (#2300): the flat rows and a shelf's text card,
/// bound by their host through `PostAuthorMarks`. The flat rows draw its
/// Follow too (#2419); a shelf's card is told none. Its name wears no mark:
/// the line under it says who the author is (#3036).
extension PostGridListRowCell: AuthorFollowDrawing, AuthorContextDrawing {
    public func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool) {}

    public func drawAuthorContext(_ line: AuthorContextLine, animated: Bool) {
        setAuthorContextLine(line, animated: animated)
    }

    public func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool) {
        setAuthorFollowOffer(offer, animated: animated)
    }

    public var drawsAuthorMarkOnScreen: Bool { window != nil }
}
