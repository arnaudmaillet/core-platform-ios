import DesignSystem
import Testing
import UIKit
@testable import ThreadKit

/// A glass's content changed as a bar's item (#3160): copies play it, and the
/// content itself is always given back, however the change ends.
@MainActor
struct ContentMorphBarTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
    private let content = UIView(frame: CGRect(x: 60, y: 100, width: 280, height: 48))
    private let words = UILabel(frame: CGRect(x: 16, y: 0, width: 200, height: 48))
    private let bar = ContentMorphBar()

    init() {
        window.isHidden = false
        window.addSubview(content)
        words.text = "Message…"
        content.addSubview(words)
    }

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// Swaps the words for `text`, in a new label.
    private func swap(to text: String) -> UILabel {
        let next = UILabel(frame: words.frame)
        next.text = text
        content.subviews.filter { $0 is UILabel }.forEach { $0.removeFromSuperview() }
        content.addSubview(next)
        return next
    }

    @Test func itCopiesTheWordsLiveThenGivesTheContentBack() async {
        defer { window.isHidden = true }
        var next: UILabel?
        var ends = 0
        bar.play(in: content, { next = swap(to: "0:01") }, then: { ends += 1 })
        guard let next else { return #expect(Bool(false), "the change was not made") }
        // A label in the item, never a picture: glass inks it as it is composited.
        #expect(bar.debugIsPlaying && bar.debugWords == ["0:01"])
        #expect(ContentMorphBar.debugVeils(next) && !next.isHidden && next.alpha == 1)
        #expect(bar.hitTest(CGPoint(x: 100, y: 24), with: nil) == nil, "the copies take the touches")
        #expect(await settle { !bar.debugIsPlaying })
        #expect(next.layer.mask == nil && ends == 1)
    }

    /// Changed again meanwhile: the last content shows, and only it ends.
    @Test func aChangeOverAnotherEndsOnTheLast() async {
        defer { window.isHidden = true }
        var ends: [String] = []
        bar.play(in: content, { _ = swap(to: "0:01") }, then: { ends.append("first") })
        bar.play(in: content, { _ = swap(to: "Message…") }, then: { ends.append("last") })
        #expect(bar.debugWords == ["Message…"])
        #expect(await settle { !bar.debugIsPlaying })
        #expect(content.subviews.allSatisfy { $0.layer.mask == nil } && ends == ["last"])
    }

    /// Gone on in another bar mid-change (a take's strip), a view is not left
    /// hidden there.
    @Test func aViewThatLeavesMeanwhileIsShownAgain() async {
        defer { window.isHidden = true }
        var strip: UILabel?
        bar.play(in: content, { strip = swap(to: "0:01") })
        guard let strip else { return #expect(Bool(false), "the change was not made") }
        window.addSubview(strip)
        #expect(await settle { !bar.debugIsPlaying })
        #expect(strip.layer.mask == nil)
    }

    /// Off screen, a change is made at once, and ends the one under way.
    @Test func offScreenItChangesAtOnce() {
        defer { window.isHidden = true }
        bar.play(in: content, { _ = swap(to: "0:01") })
        content.removeFromSuperview()
        var ended = false
        bar.play(in: content, { _ = swap(to: "Message…") }, then: { ended = true })
        #expect(ended && !bar.debugIsPlaying)
        #expect(content.subviews.count == 1 && content.subviews.allSatisfy { $0.layer.mask == nil })
    }

    /// A mask of the view's own is given back.
    @Test func aViewsOwnMaskIsGivenBack() {
        defer { window.isHidden = true }
        let own = CALayer()
        words.layer.mask = own
        bar.play(in: content, {})
        #expect(ContentMorphBar.debugVeils(words))
        bar.play(in: content, {})
        bar.finish()
        #expect(words.layer.mask === own)
    }
}
