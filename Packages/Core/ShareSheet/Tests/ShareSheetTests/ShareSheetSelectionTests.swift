import CoreModels
import DesignSystem
import MediaCore
import Testing
import UIKit
@testable import ShareSheet

/// A post's share sheet sends in place (#2719): a tap selects a person or a
/// group, the note and Send come with the first one, and Send closes the
/// sheet with the people and the note. Without a send in place, a tap sends
/// to that one person, as before.
@MainActor
struct ShareSheetSelectionTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private struct Targets: ShareTargeting {
        let people: [ShareTarget]
        let found: [ShareTarget]
        func shareTargets(limit: Int) async -> [ShareTarget] { Array(people.prefix(limit)) }
        func searchTargets(query: String, limit: Int) async -> [ShareTarget] { found }
    }

    private static let lena = ShareTarget(
        id: ProfileID("p-lena"), displayName: "Lena Klein", handle: "lena", avatarURL: nil
    )
    private static let tom = ShareTarget(
        id: ProfileID("p-tom"), displayName: "Tom Okafor", handle: "tom", avatarURL: nil
    )
    private static let mia = ShareTarget(
        id: ProfileID("p-mia"), displayName: "Mia Chen", handle: "mia", avatarURL: nil
    )
    private static let crew = ShareTarget(group: ConversationID("grp-crew"), name: "Weekend crew", avatarURL: nil)

    private static let card = ShareCard(
        displayName: "Lena Klein", handle: "@lena", avatarURL: nil,
        url: URL(string: "https://core-platform.click/post/post-1")!
    )

    private final class Sent {
        var targets: [ShareTarget] = []
        var note: String?
        var calls = 0
    }

    private func sheet(sent: Sent?) -> ShareSheetViewController {
        var sends: (@MainActor ([ShareTarget], String?) -> Void)?
        if let sent {
            sends = { targets, note in
                sent.targets = targets
                sent.note = note
                sent.calls += 1
            }
        }
        let configuration = ShareSheetConfiguration(sendsSelection: sends)
        let sheet = ShareSheetViewController(
            card: Self.card, imagePipeline: ImagePipeline(fetcher: SilentFetcher()),
            targeting: Targets(people: [Self.lena, Self.crew, Self.tom], found: [Self.mia]),
            deviceCornerRadius: 0, fallbackWidth: 402, configuration: configuration
        )
        sheet.loadViewIfNeeded()
        return sheet
    }

    /// Records the sheet's close and runs what follows it at once: a
    /// presentation never completes in the test host.
    private final class Closes {
        var count = 0
    }

    private func recordingCloses(_ sheet: ShareSheetViewController) -> Closes {
        let closes = Closes()
        sheet.closeSheet = { then in
            closes.count += 1
            then()
        }
        return closes
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<400 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aTapSelectsAndASecondDeselects() async {
        let sheet = sheet(sent: Sent())
        await settle { sheet.debugShowsTargetsRow && sheet.qaCheckedTargets.isEmpty }
        #expect(!sheet.qaShowsSendSection, "no note and no Send before anyone is picked")

        sheet.qaTap(Self.lena)
        #expect(sheet.qaSelectedTargets == [Self.lena])
        #expect(sheet.qaShowsSendSection)
        #expect(sheet.qaSendTitle == "Send")

        sheet.qaTap(Self.crew)
        #expect(sheet.qaSelectedTargets == [Self.lena, Self.crew], "a group is picked as a person is")
        #expect(sheet.qaSendTitle == "Send (2)")
        await settle { sheet.qaCheckedTargets.count == 2 }
        #expect(Set(sheet.qaCheckedTargets) == [Self.lena, Self.crew])

        sheet.qaTap(Self.lena)
        #expect(sheet.qaSelectedTargets == [Self.crew])
        #expect(sheet.qaSendTitle == "Send")
        sheet.qaTap(Self.crew)
        #expect(sheet.qaSelectedTargets.isEmpty)
        #expect(!sheet.qaShowsSendSection, "the last one deselected takes the note and Send away")
    }

    /// Someone found by search is picked from the results, and stands
    /// selected at the head of the row on the way back.
    @Test func aSearchResultIsPickedAndJoinsTheRow() async {
        let sheet = sheet(sent: Sent())
        await settle { sheet.debugShowsTargetsRow }
        sheet.qaBeginSearch("mi")
        await settle { sheet.qaHasResult(Self.mia) }
        sheet.qaSelectFirstResult()
        #expect(sheet.qaSelectedTargets == [Self.mia])
        #expect(!sheet.qaShowsSendSection, "search keeps the sheet to the field and the results")
        sheet.qaSelectFirstResult()
        #expect(sheet.qaSelectedTargets.isEmpty, "a second tap on the result deselects it")
        sheet.qaSelectFirstResult()

        sheet.qaCancelSearch()
        #expect(sheet.qaShowsSendSection)
        #expect(sheet.qaCheckedTargets.contains(Self.mia))
    }

    /// Writing the note clears the card and the actions, so the row, the
    /// note and Send sit above the keyboard; they come back with it.
    @Test func writingTheNoteClearsTheCardAway() {
        let sheet = sheet(sent: Sent())
        sheet.qaTap(Self.lena)
        let aside = sheet.nonSearchSections.filter { $0 !== sheet.targetsView }
        #expect(!aside.isEmpty && aside.allSatisfy { !$0.isHidden })
        sheet.sendSection.textViewDidBeginEditing(UITextView())
        #expect(aside.allSatisfy { $0.isHidden }, "the card and the actions step aside")
        #expect(!sheet.targetsView.isHidden && sheet.qaShowsSendSection, "the row, the note and Send stay")
        sheet.sendSection.textViewDidEndEditing(UITextView())
        #expect(aside.allSatisfy { !$0.isHidden }, "they come back with the keyboard's leaving")
    }

    @Test func sendClosesTheSheetWithThePeopleAndTheNote() {
        let sent = Sent()
        let sheet = sheet(sent: sent)
        let closes = recordingCloses(sheet)
        sheet.qaTap(Self.lena)
        sheet.qaTap(Self.crew)
        #expect(closes.count == 0, "picking keeps the sheet open")
        sheet.qaSend(note: "  Look at this one  ")
        #expect(closes.count == 1, "Send closes the sheet")
        #expect(sent.calls == 1)
        #expect(sent.targets == [Self.lena, Self.crew])
        #expect(sent.note == "Look at this one")
    }

    @Test func anEmptyNoteSendsNone() {
        let sent = Sent()
        let sheet = sheet(sent: sent)
        _ = recordingCloses(sheet)
        sheet.qaTap(Self.tom)
        sheet.qaSend(note: "   ")
        #expect(sent.targets == [Self.tom])
        #expect(sent.note == nil)
    }

    /// Flag off: the sheet has no send in place, and a tap closes it and
    /// sends to that one person — the draft conversation with the link, as
    /// before.
    @Test func withoutASendInPlaceATapSendsToThatPerson() {
        let sheet = sheet(sent: nil)
        let closes = recordingCloses(sheet)
        var sentTo: ShareTarget?
        sheet.onSendToTarget = { target, _ in sentTo = target }
        sheet.qaTap(Self.lena)
        #expect(closes.count == 1)
        #expect(sentTo == Self.lena)
        #expect(sheet.qaSelectedTargets.isEmpty)
        #expect(!sheet.qaShowsSendSection)
    }

    @Test func theToastsSayWhoGotIt() {
        #expect(ShareSendWording.sent(to: [Self.lena]) == "Sent to Lena")
        #expect(ShareSendWording.sent(to: [Self.lena, Self.tom]) == "Sent to Lena and Tom")
        #expect(ShareSendWording.sent(to: [Self.lena, Self.tom, Self.crew]) == "Sent to 3 people")
        #expect(ShareSendWording.sent(to: [Self.crew]) == "Sent to Weekend crew", "a group by its whole name")
        #expect(ShareSendWording.failed(to: [Self.tom]) == "Couldn't send to Tom")
        #expect(ShareSendWording.failed(to: [Self.tom, Self.mia]) == "Couldn't send to Tom and Mia")
        #expect(ShareSendWording.sendTitle(count: 1) == "Send")
        #expect(ShareSendWording.sendTitle(count: 3) == "Send (3)")
    }

    /// Send is the composer's arrow with no word (the owner, 2026-12-05):
    /// the number of people shows on it once there are several, and
    /// VoiceOver says it.
    @Test func sendShowsTheNumberOfPeopleOnlyWhenSeveral() {
        let section = ShareSendSection(margin: 16)
        section.setCount(1)
        #expect(section.debugCountBadge == nil)
        #expect(section.debugSendLabel == "Send")
        section.setCount(3)
        #expect(section.debugCountBadge == "3")
        #expect(section.debugSendLabel == "Send to 3")
        section.setCount(1)
        #expect(section.debugCountBadge == nil, "back to one: no number")
    }

    // MARK: - The row's size (#3185)

    private func laidOut(_ section: ShareSendSection, at category: UIContentSizeCategory) {
        section.traitOverrides.preferredContentSizeCategory = category
        section.updateTraitsIfNeeded()
        let size = section.systemLayoutSizeFitting(
            CGSize(width: 375, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        section.frame = CGRect(origin: .zero, size: CGSize(width: 375, height: size.height))
        section.layoutIfNeeded()
    }

    /// The write bar's 40 pt, the note and Send (the owner 2026-12-26); a
    /// larger text grows both, on one line.
    @Test func theNoteAndSendAreTheWriteBarsHeight() {
        let section = ShareSendSection(margin: 16)
        laidOut(section, at: .large)
        #expect(abs(section.debugRow.note.height - WriteFieldSize.height) < 0.5, "\(section.debugRow.note)")
        #expect(abs(section.debugRow.send.height - WriteFieldSize.height) < 0.5, "\(section.debugRow.send)")

        laidOut(section, at: .accessibilityExtraExtraExtraLarge)
        let row = section.debugRow
        #expect(row.note.height > WriteFieldSize.height + 1, "the line is taller than 40 pt: \(row.note)")
        #expect(abs(row.note.height - row.send.height) < 0.5, "Send as tall as the note's line")

        laidOut(section, at: .large)
        #expect(abs(section.debugRow.note.height - WriteFieldSize.height) < 0.5, "back to 40: \(section.debugRow.note)")
    }

    /// Two lines grow the note alone, Send on its bottom line; past three the
    /// note scrolls.
    @Test func aLongerNoteGrowsAloneToThreeLines() {
        let section = ShareSendSection(margin: 16)
        laidOut(section, at: .large)
        section.debugType("one\ntwo")
        laidOut(section, at: .large)
        let two = section.debugRow
        #expect(two.note.height > WriteFieldSize.height + 1 && abs(two.send.height - WriteFieldSize.height) < 0.5)
        #expect(abs(two.note.maxY - two.send.maxY) < 0.5, "Send on the bottom line")
        section.debugType("1\n2\n3")
        laidOut(section, at: .large)
        let three = section.debugRow.note.height
        section.debugType("1\n2\n3\n4\n5")
        laidOut(section, at: .large)
        let five = section.debugRow.note.height
        #expect(abs(five - three) < 1, "never past three lines: \(three), \(five)")
    }

    /// 40 pt under a finger's 44: just over or under the row is still it,
    /// farther is not.
    @Test func aTouchJustPastTheRowIsTheRows() throws {
        let section = ShareSendSection(margin: 16)
        laidOut(section, at: .large)
        let send = section.debugRow.send
        for y in [send.minY - 1.5, send.midY, send.maxY + 1.5] {
            let hit = try #require(section.hitTest(CGPoint(x: send.midX, y: y), with: nil), "\(y)")
            #expect(hit is AppButton || hit.superview is AppButton, "\(y): \(hit)")
        }
        #expect(section.hitTest(CGPoint(x: send.midX, y: send.maxY + 3), with: nil) == nil)
    }
}
