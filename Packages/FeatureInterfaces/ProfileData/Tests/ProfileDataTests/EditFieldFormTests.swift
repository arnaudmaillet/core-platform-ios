import TestSupport
import Testing
import UIKit
@testable import ProfileData

/// What the editor of one field (a name, a username, a bio, a website) keeps,
/// refuses and sends (#3185): the same before and after it shares one field.
@MainActor
struct EditFieldFormTests {
    @MainActor
    private final class Editor {
        let screen: EditFieldViewController
        let input: TypedInput
        private(set) var saved: [String] = []

        init(_ change: (inout EditFieldViewController.Config) -> Void = { _ in }) throws {
            final class Box { var saved: (String) -> Void = { _ in } }
            let box = Box()
            var config = EditFieldViewController.Config(title: "Name", initialValue: "Nora", placeholder: "Name") {
                box.saved($0)
            }
            change(&config)
            screen = EditFieldViewController(config: config)
            screen.loadViewIfNeeded()
            input = try #require(TypedInput(firstIn: screen.view))
            box.saved = { [weak self] in self?.saved.append($0) }
        }

        var save: UIBarButtonItem? { screen.navigationItem.rightBarButtonItem }
        var canSave: Bool { save?.isEnabled == true }
        func tapSave() {
            guard let save, save.isEnabled, let action = save.action else { return }
            _ = (save.target as? NSObject)?.perform(action, with: save)
        }

        func shows(_ words: String) -> Bool { Self.shows(words, in: screen.view) }
        private static func shows(_ words: String, in view: UIView) -> Bool {
            if view.isHidden { return false }
            if let label = view as? UILabel, label.text == words { return true }
            return view.subviews.contains { shows(words, in: $0) }
        }
    }

    private static func letters(_ count: Int) -> String { String(repeating: "a", count: count) }

    @Test func aNameIsSentTrimmedOnceItChanged() throws {
        let editor = try Editor { $0.helperText = "Your name as it appears on your profile." }
        #expect(editor.input.text == "Nora")
        #expect(editor.shows("Your name as it appears on your profile."))
        #expect(!editor.canSave)
        editor.input.type("Nora  ")
        #expect(!editor.canSave, "the same name with spaces after it")
        editor.input.type(" Nora Martin ")
        #expect(editor.canSave)
        #expect(editor.input.text == " Nora Martin ", "what is typed stays as it is typed")
        editor.tapSave()
        #expect(editor.saved == ["Nora Martin"])
    }

    /// Return is Save, and does nothing while Save is off.
    @Test func theReturnKeySaves() throws {
        let editor = try Editor()
        #expect(editor.input.field?.returnKeyType == .done)
        editor.input.pressReturn()
        #expect(editor.saved.isEmpty)
        editor.input.type("Nora Martin")
        editor.input.pressReturn()
        #expect(editor.saved == ["Nora Martin"])
    }

    @Test(arguments: [false, true])
    func theLimitCountsWhatIsLeftAndStops(multiline: Bool) throws {
        let editor = try Editor {
            $0.multiline = multiline
            $0.characterLimit = 30
        }
        #expect(editor.shows("26"))
        editor.input.type(Self.letters(28))
        #expect(editor.shows("2"))
        editor.input.type("bcdef", after: true)
        #expect(editor.input.text == Self.letters(28) + "bc", "what fits of a paste goes in")
        #expect(editor.shows("0"))
        editor.input.type("g", after: true)
        #expect(editor.input.text == Self.letters(28) + "bc")
        editor.tapSave()
        #expect(editor.saved == [Self.letters(28) + "bc"])
    }

    /// Without a rule of its own a field may be emptied (a bio, a website);
    /// with one it says what is wrong, once the value changed.
    @Test func anEmptyValueIsSentOnlyWhereItIsAllowed() throws {
        let bio = try Editor { $0.multiline = true }
        bio.input.type("")
        #expect(bio.canSave)
        bio.tapSave()
        #expect(bio.saved == [""])

        let rule: (String) -> String? = { $0.count < 2 ? "Use at least 2 characters." : nil }
        let username = try Editor {
            $0.initialValue = "n"
            $0.helperText = "Letters and numbers."
            $0.validate = rule
        }
        #expect(username.shows("Letters and numbers."), "nothing is wrong before a change")
        #expect(!username.canSave)
        username.input.type("a")
        #expect(username.shows("Use at least 2 characters."))
        #expect(!username.shows("Letters and numbers."))
        #expect(!username.canSave)
        username.input.type("b")
        #expect(username.shows("Use at least 2 characters."), "still wrong after another letter")
        username.input.type("nora")
        #expect(username.shows("Letters and numbers."))
        #expect(username.canSave)
    }

    @Test func theKeyboardIsTheOneTheFieldAsksFor() throws {
        let website = try #require(try Editor {
            $0.initialValue = ""
            $0.placeholder = "https://"
            $0.keyboardType = .URL
            $0.autocapitalization = .none
            $0.autocorrection = .no
        }.input.field)
        #expect(website.keyboardType == .URL)
        #expect(website.autocapitalizationType == .none)
        #expect(website.autocorrectionType == .no)
        #expect(website.attributedPlaceholder?.string == "https://")
        #expect(website.clearButtonMode == .whileEditing)
        let name = try #require(try Editor { $0.autocapitalization = .words }.input.field)
        #expect(name.autocapitalizationType == .words)
        #expect(name.autocorrectionType == .default)
        let bio = try #require(try Editor { $0.multiline = true }.input.textView)
        #expect(bio.autocapitalizationType == .sentences)
        #expect(bio.keyboardType == .default)
    }
}
