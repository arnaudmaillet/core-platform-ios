import CoreModels
import TestSupport
import Testing
import Transitions
import UIKit
@testable import Chat

/// The forms of a group and a channel (#3185): what is typed, when the button
/// is offered and what is sent, the same before and after they share one field.
@MainActor
@Suite(.timeLimit(.minutes(10)))
struct ConversationFormsTests {
    /// Creates nothing, and answers when it is told to.
    private final class Service: ConversationManaging, @unchecked Sendable {
        struct Unused: Error {}
        var drafts: [ConversationDraft] = []
        var answers = AsyncStream<Bool>.makeStream()

        func create(_ draft: ConversationDraft) async throws -> ConversationID {
            drafts.append(draft)
            for await created in answers.stream {
                if created { return ConversationID("new") }
                throw Unused()
            }
            throw Unused()
        }

        func details(of conversationID: ConversationID) async throws -> ConversationIdentity { throw Unused() }
        func members(of conversationID: ConversationID) async throws -> [ConversationMember] { throw Unused() }
        func members(
            of conversationID: ConversationID, roles: Set<ConversationRole>, after pageToken: String?, limit: Int
        ) async throws -> ConversationMemberPage { throw Unused() }
        func editIdentity(of conversationID: ConversationID, name: String, photoURL: URL?, description: String) async throws {
            throw Unused()
        }
        func invite(_ profileIDs: [ProfileID], to conversationID: ConversationID) async throws { throw Unused() }
        func answerInvitation(to conversationID: ConversationID, accept: Bool) async throws { throw Unused() }
        func requestToJoin(_ conversationID: ConversationID) async throws -> ConversationViewerState { throw Unused() }
        func cancelJoinRequest(_ conversationID: ConversationID) async throws { throw Unused() }
        func joinRequests(to conversationID: ConversationID) async throws -> [ConversationJoinRequest] { throw Unused() }
        func answerJoinRequest(from profileID: ProfileID, to conversationID: ConversationID, approve: Bool) async throws {
            throw Unused()
        }
        func setRole(_ role: ConversationRole, of profileID: ProfileID, in conversationID: ConversationID) async throws {
            throw Unused()
        }
        func remove(_ profileID: ProfileID, from conversationID: ConversationID, ban: Bool) async throws { throw Unused() }
        func transferOwnership(of conversationID: ConversationID, to profileID: ProfileID) async throws { throw Unused() }
        func leave(_ conversationID: ConversationID) async throws { throw Unused() }
        func setVisibility(_ visibility: ConversationVisibility, of conversationID: ConversationID) async throws {
            throw Unused()
        }
        func subscribe(to conversationID: ConversationID) async throws { throw Unused() }
        func unsubscribe(from conversationID: ConversationID) async throws { throw Unused() }
    }

    /// `screen` on a window, with no system keyboard: it would rise in every
    /// window of the tests.
    private func shown(_ screen: UIViewController, _ body: () async throws -> Void) async rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.isHidden = false
        window.addSubview(screen.view)
        screen.view.frame = window.bounds
        for input in TypedInput.all(in: screen.view) {
            input.field?.inputView = UIView()
            input.textView?.inputView = UIView()
        }
        defer {
            screen.view.endEditing(true)
            screen.view.removeFromSuperview()
            window.isHidden = true
        }
        try await body()
    }

    private static func shows(_ words: String, in view: UIView) -> Bool {
        if view.isHidden { return false }
        if let label = view as? UILabel, label.text == words { return true }
        return view.subviews.contains { Self.shows(words, in: $0) }
    }

    // MARK: - Editing a group or a channel

    private func editor(name: String = "Night walks", requiresName: Bool = true) -> ConversationEditViewController {
        let screen = ConversationEditViewController(
            title: "Edit Channel", fields: .init(name: name, description: "Every Friday."), photoURL: nil,
            imagePipeline: nil, requiresName: requiresName, namePlaceholder: "Channel name"
        )
        screen.loadViewIfNeeded()
        return screen
    }

    @Test func editingStartsFromWhatThereIs() throws {
        let screen = editor()
        let inputs = TypedInput.all(in: screen.view)
        #expect(inputs.map(\.text) == ["Night walks", "Every Friday."])
        let name = try #require(inputs[0].field)
        #expect(name.attributedPlaceholder?.string == "Channel name")
        #expect(name.returnKeyType == .done)
        #expect(name.autocapitalizationType == .sentences)
        #expect(name.clearButtonMode == .whileEditing)
        #expect(inputs[1].textView != nil, "a description has several lines")
        #expect(Self.shows("Name", in: screen.view) && Self.shows("Description", in: screen.view))
    }

    /// It is left by a ✕, as every creation screen (#3271).
    @Test func theEditingSheetIsLeftByACross() throws {
        let screen = editor()
        let (_, presenter) = FakeSheet.presented(screen)
        let cross = try #require(screen.navigationItem.leftBarButtonItem)
        #expect(cross.image != nil && cross.title == nil && cross.accessibilityLabel == "Cancel")
        cross.primaryAction?.performWithSender(cross, target: nil)
        #expect(presenter.leave != nil)
    }

    /// A channel keeps a name; a group may lose its own.
    @Test func saveWaitsForANameWhereOneIsNeeded() {
        for requiresName in [true, false] {
            let screen = editor(requiresName: requiresName)
            let name = TypedInput.all(in: screen.view)[0]
            let canSave = { screen.navigationItem.rightBarButtonItem?.isEnabled }
            #expect(canSave() == true)
            name.type("  ")
            #expect(canSave() == !requiresName)
            name.type("Day walks")
            #expect(canSave() == true)
        }
    }

    /// What is typed goes as it is typed, once the sheet has left, and only
    /// if it changed.
    @Test(arguments: [true, false])
    func saveSendsWhatChanged(changes: Bool) throws {
        let screen = editor()
        var sent: [ConversationEditViewController.Fields] = []
        screen.onSave = { sent.append($0) }
        let (sheet, presenter) = FakeSheet.presented(screen)
        if changes {
            let inputs = TypedInput.all(in: screen.view)
            inputs[0].type("Day walks ")
            inputs[1].type("Every Friday.\nAnd Sunday.")
        }
        let save = try #require(screen.navigationItem.rightBarButtonItem)
        save.primaryAction?.performWithSender(save, target: nil)
        let leave = try #require(presenter.leave, "Save closes the sheet")
        #expect(sent.isEmpty, "not before the sheet has left")
        leave()
        #expect(presenter.sheet !== sheet)
        #expect(sent == (changes ? [.init(name: "Day walks ", description: "Every Friday.\nAnd Sunday.")] : []))
    }

    // MARK: - A new group's name

    private func person(_ name: String) -> PersonDisplayModel {
        PersonDisplayModel(id: ProfileID(name), displayName: name, handle: name.lowercased(), monogram: "P")
    }

    @Test func aGroupsNameIsOptionalAndLockedWhileItIsCreated() async throws {
        let service = Service()
        let creation = GroupCreationViewModel(members: [person("Sofia"), person("Tom")], service: service)
        let screen = GroupNameViewController(viewModel: creation)
        screen.loadViewIfNeeded()
        let name = try #require(TypedInput("Group name", in: screen.view))
        let field = try #require(name.field)
        #expect(field.attributedPlaceholder?.string == creation.placeholderName)
        #expect(field.returnKeyType == .done)
        #expect(field.clearButtonMode == .whileEditing)
        try await shown(screen) {
            screen.viewDidAppear(false)
            #expect(field.isFirstResponder)
            // Return leaves the field, and creates nothing.
            name.pressReturn()
            #expect(service.drafts.isEmpty)
            #expect(creation.draft.name.isEmpty)
            name.type("  Darkroom  ")
            #expect(creation.draft.name == "Darkroom")
            #expect(name.text == "  Darkroom  ", "what is typed stays as it is typed")

            creation.create()
            #expect(!name.isTouchable, "locked at once")
            service.answers.continuation.yield(false)
            #expect(await settle { name.isTouchable })
            guard case .failed(let message) = creation.phase else {
                Issue.record("\(creation.phase)")
                return
            }
            #expect(Self.shows(message, in: screen.view))
            #expect(name.text == "  Darkroom  ", "a failure keeps the name")
            #expect(screen.navigationItem.rightBarButtonItem?.title == "Create", "it can be tried again")
            name.type("Darkroom 2")
            #expect(!Self.shows(message, in: screen.view))
        }
        #expect(service.drafts.map(\.name) == ["Darkroom"])
    }

    // MARK: - A new channel

    @Test func aChannelNeedsANameAndSendsItsDescription() async throws {
        let service = Service()
        let creation = ChannelCreationViewModel(service: service)
        let screen = ChannelCreationViewController(viewModel: creation)
        screen.loadViewIfNeeded()
        let name = try #require(TypedInput("Channel name", in: screen.view))
        let description = try #require(TypedInput("Description", in: screen.view))
        let field = try #require(name.field)
        #expect(field.attributedPlaceholder?.string == "Channel name")
        #expect(field.returnKeyType == .next)
        #expect(field.autocapitalizationType == .sentences)
        #expect(field.clearButtonMode == .whileEditing)
        try await shown(screen) {
            screen.viewDidAppear(false)
            #expect(field.isFirstResponder)
            name.type("  ")
            #expect(!creation.canCreate)
            name.type("Night walks ")
            #expect(creation.canCreate)
            // Next goes to the description.
            name.pressReturn()
            #expect(description.view.isFirstResponder)
            description.type("Every Friday. ")

            creation.create()
            #expect(!name.isTouchable && !description.isTouchable, "locked at once")
            service.answers.continuation.yield(false)
            #expect(await settle { name.isTouchable && description.isTouchable })
            guard case .failed(let message) = creation.phase else {
                Issue.record("\(creation.phase)")
                return
            }
            #expect(await settle { Self.shows(message, in: screen.view) })
            #expect(name.text == "Night walks " && description.text == "Every Friday. ", "a failure keeps the words")
            let create = try #require(screen.navigationItem.rightBarButtonItem)
            #expect(create.title == "Create" && create.isEnabled, "it can be tried again")
        }
        #expect(service.drafts.map(\.name) == ["Night walks"])
        #expect(service.drafts.map(\.description) == ["Every Friday."])
    }

    /// Full screen, its ✕ and a pull down (#3279) lose no word unasked.
    @Test func leavingAWrittenChannelAsks() async throws {
        let service = Service()
        let creation = ChannelCreationViewModel(service: service)
        let screen = ChannelCreationViewController(viewModel: creation)
        var left = 0
        screen.onCancel = { left += 1 }
        screen.loadViewIfNeeded()
        let cross = try #require(screen.navigationItem.leftBarButtonItem)
        let name = try #require(TypedInput("Channel name", in: screen.view))
        name.type("  ")
        #expect(screen.pagePull == .closes, "spaces are nothing to lose")
        cross.primaryAction?.performWithSender(cross, target: nil)
        #expect(left == 1)

        name.type("Night walks")
        #expect(screen.pagePull == .asks)
        try await shown(screen) {
            screen.askBeforeClosing()
            #expect(await settle { screen.presentedViewController is UIAlertController })
            let alert = screen.presentedViewController as? UIAlertController
            #expect(alert?.title == "Discard this channel?")
            #expect(alert?.actions.map(\.title) == ["Keep Editing", "Discard"])
            #expect(left == 1 && name.text == "Night walks")
            // ⚠️ Not waited for: a window with no scene never ends a dismissal.
            screen.dismiss(animated: false)
        }
        creation.create()
        #expect(screen.pagePull == .stays, "the channel is being made")
        cross.primaryAction?.performWithSender(cross, target: nil)
        #expect(left == 2, "its cross still leaves, at once")
        service.answers.continuation.yield(false)
        #expect(await settle { creation.phase != .creating })
        screen.onCancel = nil
        #expect(screen.pagePull == .stays, "pushed in a sheet, the sheet has its own pull")
    }

    /// A name longer than a channel takes is typed whole, and sent cut.
    @Test func aLongChannelNameIsSentCut() throws {
        let creation = ChannelCreationViewModel(service: Service())
        let screen = ChannelCreationViewController(viewModel: creation)
        screen.loadViewIfNeeded()
        let name = try #require(TypedInput("Channel name", in: screen.view))
        name.type(String(repeating: "a", count: ChannelCreationViewModel.nameLimit + 6))
        #expect(name.text.count == ChannelCreationViewModel.nameLimit + 6)
        #expect(creation.draft.name.count == ChannelCreationViewModel.nameLimit)
    }
}
