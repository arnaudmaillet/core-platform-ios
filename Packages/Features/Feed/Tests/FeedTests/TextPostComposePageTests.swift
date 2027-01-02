import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import FeedInterface
import TestSupport
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import ThreadKit

/// **THE "+" MENU'S TEXT POST IS A PAGE TO WRITE ON (#3272)**: full screen, one
/// free text, and "Post", which stores the post and closes the page. It is not
/// a conversation, and never becomes the post's page.
@MainActor
struct TextPostComposePageTests {
    private typealias ID = TextPostComposerViewController.ItemID

    // MARK: - What it is

    @Test func itIsAFullScreenPageWithNothingOfAConversation() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        #expect(host.navigation.modalPresentationStyle == .fullScreen)
        #expect(host.page.traitOverrides.userInterfaceLevel == .elevated, "grey in the dark, not black")
        #expect(host.page.children.isEmpty, "a panel of comments is in the page")
        #expect(TextPostPageFixture.all(CommentsInputBar.self, in: host.navigation.view).isEmpty, "a message's field")
        #expect(host.page.toolbarItems?.isEmpty != false, "a post's actions, before there is a post")
        #expect(host.page.navigationItem.title == nil)
        #expect(host.item(ID.cancel)?.accessibilityLabel == "Cancel")
        #expect(host.page.navigationItem.rightBarButtonItems?.map(\.identifier) == [ID.post, ID.drafts], "the edge first")
        #expect(host.item(ID.post)?.style == .done && host.item(ID.post)?.title == "Post")
    }

    /// The text starts where the page does, and takes the keys.
    @Test func theTextIsTheFirstThingToWriteIn() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let text = try #require(TextPostPageFixture.all(UITextView.self, in: host.page.view).first)
        #expect(text.accessibilityIdentifier == "textpost.text")
        #expect(text.isFirstResponder, "the first key goes nowhere")
        #expect(text.accessibilityLabel == "Your post")
    }

    /// One line over the keyboard, at the largest text on the narrowest phone
    /// too: the place, then @ and the emotes, whole and on screen.
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
    func theLineOverTheKeyboardKeepsItsButtons(category: UIContentSizeCategory) throws {
        let host = try TextPostPageFixture(size: CGSize(width: 320, height: 568), contentSize: category)
        defer { host.window.isHidden = true }
        let line = try #require(TextPostPageFixture.all(TextPostKeyboardLine.self, in: host.page.view).first)
        #expect(host.place.row.isDescendant(of: line))
        let buttons = TextPostPageFixture.all(UIButton.self, in: line)
        #expect(buttons.map(\.accessibilityLabel) == ["Mention someone", "Emotes"])
        for button in buttons {
            let frame = button.convert(button.bounds, to: host.window)
            #expect(frame.width > 43.5 && frame.height > 43.5, "too small to touch: \(frame)")
            #expect(host.window.bounds.contains(frame), "off the screen: \(frame)")
        }
    }

    // MARK: - Posting

    @Test func postWaitsForWords() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        #expect(host.item(ID.post)?.isEnabled == false)
        host.write("  \n ")
        #expect(host.item(ID.post)?.isEnabled == false, "blanks are not a post")
        host.write("Hello")
        #expect(host.item(ID.post)?.isEnabled == true)
        host.write("")
        #expect(host.item(ID.post)?.isEnabled == false)
    }

    /// Two taps, one post: as the profile shown, where the line says; and the
    /// page closes.
    @Test func postGoesOutOnceAndThePageCloses() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        host.place.choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .city)
        host.write("Hello from the page")
        host.publisher.hold()

        host.tap(ID.post)
        host.page.post()
        #expect(await settle { host.publisher.calls.count == 1 })
        #expect(host.item(ID.post)?.isEnabled == false)
        #expect(host.closes.count == 0, "closed before the post was kept")

        host.publisher.release()
        #expect(await settle { host.closes.count == 1 }, "the page stayed")
        #expect(host.publisher.calls == [
            .post("Hello from the page", seconds: nil, host.place.choice, by: "prof-me")
        ])
        #expect(!host.page.hasUnsavedChanges, "a post that went is nothing to lose")
    }

    /// ⚠️ A POST CANNOT FAIL WITHOUT ITS AUTHOR BEING TOLD (#795), and loses
    /// nothing: the words are on the page, and can go again.
    @Test func aPostThatCannotBeKeptLeavesThePageAsItWas() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        host.publisher.fail(with: TextPostPageFixture.Publisher.Refused())
        host.write("Did not go")

        host.page.post()
        #expect(await settle { host.asked != nil }, "the failure was not said")
        #expect(host.asked?.title == "Couldn't Post" && host.asked?.message == "Your text is too long.")
        #expect(host.closes.count == 0 && host.page.field.text == "Did not go")
        #expect(host.item(ID.post)?.isEnabled == true && host.page.hasUnsavedChanges)

        host.publisher.fail(with: nil)
        host.page.post()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.publisher.calls.count == 2)
    }

    /// A post with no author would go out as the account's first profile, which
    /// the page never named.
    @Test func nobodyPostsNothing() async throws {
        let host = try TextPostPageFixture(as: nil)
        defer { host.window.isHidden = true }
        host.write("Whose?")
        host.page.post()
        #expect(await settle { host.asked != nil })
        #expect(host.publisher.calls.isEmpty && host.closes.count == 0)
    }

    /// Without network before any face came: the post is kept for the active
    /// profile, and the page closes without waiting for the server.
    @Test func withoutNetworkNorAFaceItPostsAsTheActiveProfile() async throws {
        let host = try TextPostPageFixture(as: nil, profile: ProfileID("prof-me"), isOffline: true)
        defer { host.window.isHidden = true }
        host.write("From the underground")
        host.page.post()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.publisher.calls == [
            .post("From the underground", seconds: nil, PostPlaceChoice(), by: "prof-me")
        ])
    }

    /// The profile changed while writing, here or elsewhere: the page shows it,
    /// and the post is that profile's.
    @Test func itPostsAsTheProfileShown() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let row = try #require(TextPostPageFixture.all(TextPostAuthorRow.self, in: host.page.view).first)
        #expect(row.accessibilityLabel == "Posting as Demo Viewer")
        host.write("Kept while the face changes")

        host.viewerEvents.publishActiveProfileChange(ProfileID("prof-night"))
        #expect(await settle { row.accessibilityLabel == "Posting as Night Radio" }, "\(row.accessibilityLabel ?? "nobody")")
        #expect(host.page.field.text == "Kept while the face changes")

        host.page.post()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.publisher.calls == [
            .post("Kept while the face changes", seconds: nil, PostPlaceChoice(), by: "prof-night")
        ])
    }

    // MARK: - Leaving

    @Test func leavingWrittenWordsAsks() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        host.write("Half a thought")
        host.tap(ID.cancel)
        #expect(await settle { host.asked != nil })
        #expect(host.asked?.actions.map(\.title) == ["Save Draft", "Delete Draft", "Keep Editing"])
        #expect(host.asked?.popoverPresentationController?.sourceItem as? UIBarButtonItem === host.item(ID.cancel))
        #expect(host.closes.count == 0)
    }

    /// The app chose the place: alone, it is nothing to lose.
    @Test func leavingAnEmptyPageAsksNothing() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        host.place.choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .city)
        host.tap(ID.cancel)
        #expect(host.asked == nil && host.closes.count == 1)
    }

    /// Pulled down from its top (#3279): the ✕'s own answer.
    @Test func aPullAsksWhatTheCrossAsks() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        #expect(host.page.pagePull == .closes)
        host.write("Half a thought")
        #expect(host.page.pagePull == .asks)
        host.page.askBeforeClosing()
        #expect(await settle { host.asked != nil })
        #expect(host.asked?.actions.map(\.title) == ["Save Draft", "Delete Draft", "Keep Editing"])
    }

    /// Only the ✕ leaves: a swipe would lose the words unasked.
    @Test func noSwipeLeaves() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        #expect(host.page.leaving == .controlsOnly)
    }

    // MARK: - Drafts

    @Test func savingKeepsTheWordsAndTheirPlace() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .city)
        host.place.choice = choice
        host.write("For later")
        host.page.saveDraftAndClose()
        #expect(host.drafts.drafts.map(\.text) == ["For later"])
        #expect(host.drafts.drafts.first?.place == choice)
        #expect(host.closes.count == 1)
    }

    /// The bar counts the drafts, as the gallery's.
    @Test func theBarCountsTheDrafts() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        #expect(host.item(ID.drafts)?.title == "Drafts")
        host.drafts.save("One")
        host.drafts.save("Two")
        #expect(await settle { host.item(ID.drafts)?.title == "Drafts (2)" }, "\(host.item(ID.drafts)?.title ?? "gone")")
    }

    @Test func itOpensOnTheDraftItWasAskedFor() throws {
        let choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .precise)
        let host = try TextPostPageFixture { drafts in
            drafts.save("Another")
            return drafts.save("Kept", place: choice)?.id
        }
        defer { host.window.isHidden = true }
        #expect(host.page.field.text == "Kept" && host.place.choice == choice)
        #expect(host.item(ID.post)?.isEnabled == true)
        #expect(!host.page.hasUnsavedChanges, "unchanged from its saved draft")
        host.write("Kept, and more")
        #expect(host.page.hasUnsavedChanges)
    }

    /// Its place moved is a change; one kept without a place takes none from
    /// the draft before it.
    @Test func aDraftsPlaceIsItsOwn() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .city)
        host.page.open(try #require(host.drafts.save("Kept", place: choice)))
        #expect(!host.page.hasUnsavedChanges)
        host.place.choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .precise)
        #expect(host.page.hasUnsavedChanges)
        host.place.choice = choice
        host.page.open(try #require(host.drafts.save("Older")))
        #expect(host.place.choice == PostPlaceChoice(), "another draft's place was carried over")
    }

    @Test func openingADraftKeepsWhatWasBeingWritten() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let other = try #require(host.drafts.save("Second"))
        host.write("First")
        host.page.open(other)
        #expect(host.page.field.text == "Second")
        #expect(Set(host.drafts.drafts.map(\.text)) == ["First", "Second"])
    }

    /// Its row was read before the edits were made.
    @Test func openingTheOpenDraftKeepsTheEdits() throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let draft = try #require(host.drafts.save("Hello"))
        host.page.open(draft)
        host.write("Hello world")
        host.page.open(draft)
        #expect(host.page.field.text == "Hello world")
        host.drafts.delete(draft.id)
        #expect(host.page.hasUnsavedChanges, "deleted from the list, the words are kept nowhere")
    }

    /// Posted, a draft is no draft; refused, it still is.
    @Test func aDraftLeavesTheListOnceItsPostIsKept() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        host.page.open(try #require(host.drafts.save("From a draft")))
        host.publisher.fail(with: TextPostPageFixture.Publisher.Refused())
        host.page.post()
        #expect(await settle { host.asked != nil })
        #expect(host.drafts.drafts.count == 1, "a post that did not go took its draft")

        host.publisher.fail(with: nil)
        host.page.post()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.drafts.drafts.isEmpty)
    }

    @Test func noDraftOpensIntoAPostOnItsWay() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let other = try #require(host.drafts.save("Another draft"))
        host.publisher.hold()
        host.write("On its way")
        host.page.post()
        #expect(await settle { host.publisher.calls.count == 1 })
        host.page.open(other)
        #expect(host.page.field.text == "On its way")
        host.publisher.release()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.drafts.drafts.map(\.text) == ["Another draft"])
    }

    // MARK: - A draft's recording (#2209)

    /// A take of the test's own, in the temporary folder, as a recording leaves one.
    private func take(_ seconds: TimeInterval) throws -> PostDraftVoiceTake {
        let url = FileManager.default.temporaryDirectory.appending(path: "draft-take-\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: url)
        return PostDraftVoiceTake(fileURL: url, duration: seconds, waveform: [1, 5, 9])
    }

    /// Saved over, a draft keeps the recording it had; posted, it goes out
    /// with it, words or not.
    @Test func aDraftsRecordingIsKeptAndGoesOutWithIt() async throws {
        let host = try TextPostPageFixture()
        defer { host.window.isHidden = true }
        let draft = try #require(host.drafts.save("", voice: try take(5)))
        host.page.open(draft)
        #expect(host.item(ID.post)?.isEnabled == true, "a recording alone is a post")
        host.write("Listen")
        host.page.saveDraft()
        #expect(host.drafts.draft(draft.id)?.text == "Listen")
        #expect(host.drafts.draft(draft.id)?.voice?.duration == 5, "saving dropped the recording")

        host.page.post()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.publisher.calls == [.post("Listen", seconds: 5, PostPlaceChoice(), by: "prof-me")])
    }

    /// The list says a draft speaks, and for how long: in a voice post's
    /// seconds (#2294), rounded down as the timer rounds them.
    @Test func theDraftsListSaysAVoiceAndItsLength() {
        let saved = Date(timeIntervalSince1970: 0)
        let voice = PostDraft(text: "", updatedAtMS: 0, voice: .init(fileName: "x.m4a", duration: 42.8, waveform: []))
        let line = PostDraftsViewController.secondLine(for: voice, saved: saved, now: saved)
        #expect(line.hasPrefix("Voice 42\u{2033} \u{00B7} Saved "), "\(line)")
        let full = PostDraft(text: "", updatedAtMS: 0, voice: .init(fileName: "x.m4a", duration: 60, waveform: []))
        #expect(PostDraftsViewController.secondLine(for: full, saved: saved, now: saved).hasPrefix("Voice 60\u{2033} "))
        let words = PostDraft(text: "Hi", updatedAtMS: 0)
        #expect(PostDraftsViewController.secondLine(for: words, saved: saved, now: saved).hasPrefix("Saved "))
    }
}
