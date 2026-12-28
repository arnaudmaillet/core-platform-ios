import ProfileData
import TestSupport
import Testing
import UIKit
@testable import Profile

/// The profile's links (#3185): when Save is offered and what it sends, the
/// same before and after their fields are the shared one.
@MainActor
struct EditLinksFormTests {
    private final class Sent { var links: [[ProfileLink]] = [] }

    private func screen(_ links: [ProfileLink], _ sent: Sent = Sent()) -> EditLinksViewController {
        let screen = EditLinksViewController(links: links) { sent.links.append($0) }
        screen.loadViewIfNeeded()
        return screen
    }

    private func inputs(_ screen: EditLinksViewController) -> [TypedInput] { TypedInput.all(in: screen.view) }

    private func canSave(_ screen: EditLinksViewController) -> Bool {
        screen.navigationItem.rightBarButtonItem?.isEnabled == true
    }

    private func save(_ screen: EditLinksViewController) {
        guard let item = screen.navigationItem.rightBarButtonItem, item.isEnabled, let action = item.action else { return }
        _ = (item.target as? NSObject)?.perform(action, with: item)
    }

    private func buttons(in view: UIView) -> [UIButton] {
        // The clear button of a field is its own.
        if view is UITextField { return [] }
        return (view as? UIButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }

    private func add(_ screen: EditLinksViewController) throws {
        let add = try #require(buttons(in: screen.view).first { $0.configuration?.title == "Add link" })
        add.sendActions(for: .touchUpInside)
    }

    private let shop = ProfileLink(label: "Shop", url: "https://example.com/shop")
    private let blog = ProfileLink(label: "Blog", url: "https://example.com/blog")

    @Test func eachLinkIsATitleThenAnAddress() throws {
        let fields = inputs(screen([shop, blog]))
        #expect(fields.map(\.text) == [shop.label, shop.url, blog.label, blog.url])
        let title = try #require(fields[0].field)
        #expect(title.attributedPlaceholder?.string == "Title")
        #expect(title.autocapitalizationType == .words)
        #expect(title.keyboardType == .default)
        #expect(title.returnKeyType == .default)
        let address = try #require(fields[1].field)
        #expect(address.attributedPlaceholder?.string == "https://")
        #expect(address.keyboardType == .URL)
        #expect(address.autocapitalizationType == .none)
        #expect(address.autocorrectionType == .no)
        #expect(address.returnKeyType == .default)
    }

    @Test func aChangedLinkIsSentTrimmed() {
        let sent = Sent()
        let screen = screen([shop], sent)
        #expect(!canSave(screen))
        inputs(screen)[0].type(" Shop ")
        #expect(!canSave(screen), "the same title with spaces round it")
        inputs(screen)[0].type(" My shop ")
        #expect(canSave(screen))
        save(screen)
        #expect(sent.links == [[ProfileLink(label: "My shop", url: shop.url)]])
    }

    /// A row half filled in blocks Save; an empty one is left out.
    @Test func aRowNeedsBothOrNeither() throws {
        let sent = Sent()
        let screen = screen([shop], sent)
        try add(screen)
        #expect(inputs(screen).count == 4)
        #expect(!canSave(screen), "an empty row changes nothing")
        inputs(screen)[2].type("Blog")
        #expect(!canSave(screen))
        inputs(screen)[3].type(blog.url)
        #expect(canSave(screen))
        inputs(screen)[2].type("")
        #expect(!canSave(screen))
        inputs(screen)[2].type("Blog")
        try add(screen)
        #expect(canSave(screen))
        save(screen)
        #expect(sent.links == [[shop, blog]])
    }

    @Test func aRowIsRemovedByItsButton() throws {
        let sent = Sent()
        let screen = screen([shop, blog], sent)
        let remove = try #require(buttons(in: screen.view).first { $0.configuration?.title == nil })
        remove.sendActions(for: .touchUpInside)
        #expect(inputs(screen).map(\.text) == [blog.label, blog.url])
        save(screen)
        #expect(sent.links == [[blog]])
    }

    /// "Add link" goes to the new row's title.
    @Test func aNewRowTakesTheCaret() throws {
        let screen = screen([shop])
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.isHidden = false
        window.addSubview(screen.view)
        defer {
            screen.view.endEditing(true)
            screen.view.removeFromSuperview()
            window.isHidden = true
        }
        try add(screen)
        #expect(inputs(screen)[2].field?.isFirstResponder == true)
    }
}
