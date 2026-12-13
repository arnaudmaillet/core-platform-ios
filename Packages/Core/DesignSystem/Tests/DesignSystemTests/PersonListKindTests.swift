import Testing
import UIKit
@testable import DesignSystem

/// One list contract (#2902): a list declares its kind once — `people` or
/// `shortcuts` — and the kind resolves everything the rows are laid out to;
/// a row's trailing slot holds one thing or nothing, never two.
@MainActor
struct PersonListKindTests {
    private func traits(_ category: UIContentSizeCategory) -> UITraitCollection {
        UITraitCollection(preferredContentSizeCategory: category)
    }

    // MARK: - Each kind's resolved metrics

    /// A list of people: the standard density — a 56 pt face in a 72 pt row
    /// (#2420) — its bones at the same, no hairlines, and an empty state in
    /// the list's own place.
    @Test func aPeopleListResolvesToTheStandardRow() {
        let kind = PersonListKind.people
        #expect(kind.density == .standard)
        #expect(kind.density.slot == 56 && kind.density.glyphDisc == 56)
        #expect(kind.density.textGap == 16)
        #expect(kind.density.rowHeight(lines: 1, compatibleWith: traits(.large)) == 72)
        #expect(kind.density.rowHeight(lines: 2, compatibleWith: traits(.large)) == 72)
        #expect(kind.skeletonDensity == .standard)
        #expect(!kind.showsSeparators)
        #expect(kind.emptyState == .inList)
    }

    /// A list of shortcuts (#2853): the compact density — a 40 pt slot, a
    /// 32 pt glyph disc, 56 pt person rows and 48 pt one-line rows — its
    /// bones at the same, no hairlines, and no empty state: the section goes.
    @Test func aShortcutsListResolvesToTheCompactRow() {
        let kind = PersonListKind.shortcuts
        #expect(kind.density == .compact)
        #expect(kind.density.slot == 40 && kind.density.glyphDisc == 32)
        #expect(kind.density.textGap == 12)
        #expect(kind.density.rowHeight(lines: 1, compatibleWith: traits(.large)) == 48)
        #expect(kind.density.rowHeight(lines: 2, compatibleWith: traits(.large)) == 56)
        #expect(kind.skeletonDensity == .compact)
        #expect(!kind.showsSeparators)
        #expect(kind.emptyState == .sectionLeaves)
    }

    /// The two kinds, and no third: a screen never picks a density of its own.
    @Test func thereAreTwoKindsOnTwoDensities() {
        #expect(PersonListKind.allCases.map(\.density) == [.standard, .compact])
    }

    /// The section: plain, no hairlines, a header only when titled; the first
    /// header flush with the top, a later one the app's section gap down; a
    /// footer only while a page is on its way.
    @Test func theKindLaysTheSectionOut() {
        for kind in PersonListKind.allCases {
            let first = kind.listConfiguration(section: 0, headed: true, traits: traits(.large))
            #expect(!first.showsSeparators)
            #expect(first.headerMode == .supplementary)
            #expect(first.headerTopPadding == 0)
            #expect(first.footerMode == .none)
            let later = kind.listConfiguration(section: 1, headed: true, footed: true, traits: traits(.large))
            #expect(later.headerTopPadding == SectionHeaderPillButton.sectionGap(traits: traits(.large)))
            #expect(later.footerMode == .supplementary)
            #expect(kind.listConfiguration().headerMode == .none)
        }
    }

    /// The kind's registration lays every row out to the kind, the handler
    /// saying nothing about its size: a face, a gap, a height.
    @Test(arguments: PersonListKind.allCases)
    func aRowTakesItsGeometryFromItsList(_ kind: PersonListKind) throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let list = UICollectionView(
            frame: window.bounds,
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: kind.listConfiguration())
        )
        let person = PersonRowContent(displayName: "Ada Lovelace", handle: "ada", monogram: "AL")
        let registration = kind.rowRegistration(of: Int.self) { cell, _, _ in cell.configure(with: person) }
        let source = UICollectionViewDiffableDataSource<Int, Int>(collectionView: list) { view, path, item in
            view.dequeueConfiguredReusableCell(using: registration, for: path, item: item)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems([0])
        source.apply(snapshot, animatingDifferences: false)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        list.layoutIfNeeded()
        let cell = try #require(list.cellForItem(at: IndexPath(item: 0, section: 0)) as? PersonListCell)
        #expect(cell.kind == kind)
        #expect(cell.debugSlot == kind.density.slot)
        #expect(cell.debugTextGap == kind.density.textGap)
        #expect(abs(cell.frame.height - kind.density.rowHeight(lines: 2)) < 0.01, "\(cell.frame.height)")
    }

    /// The kind's bones stand at its density.
    @Test(arguments: PersonListKind.allCases)
    func aSkeletonRowTakesItsListsDensity(_ kind: PersonListKind) {
        let cell = PersonSkeletonCell(frame: CGRect(x: 0, y: 0, width: 440, height: 100))
        cell.kind = kind
        cell.configure(at: 0)
        #expect(cell.debugAvatarSide == kind.skeletonDensity.slot)
    }

    // MARK: - One trailing slot

    /// Every variant of the slot, as a host hands it over.
    private static let everySlot: [(name: String, slot: PersonRowTrailing)] = [
        ("none", .none),
        ("remove", .remove("Ada", handler: {})),
        ("fill", .fill("ada lovelace", handler: {})),
        ("relationship", .relationship(PersonRowRelationship(
            person: "ada", title: "Follow", isSelected: false, accessibilityLabel: "Follow Ada",
            titles: ["Follow", "Following"]
        ) {})),
        ("answer", .answer(PersonRowAnswer(name: "Ada", onApprove: {}, onDecline: {}))),
        ("custom", .custom(PersonRowTrailingAction(image: nil, tint: .secondaryLabel, accessibilityLabel: "View on map") {})),
        ("checkmark on", .checkmark(isOn: true)),
        ("checkmark off", .checkmark(isOn: false)),
        ("busy", .busy),
        ("disclosure", .disclosure),
    ]

    /// Each variant puts one accessory at the row's trailing edge — none for
    /// `.none` — beside the face, which every row keeps.
    @Test func theSlotHoldsOneAccessoryAtMost() {
        let person = PersonRowContent(displayName: "Ada Lovelace", handle: "ada", monogram: "AL")
        for (name, slot) in Self.everySlot {
            let cell = PersonListCell(frame: CGRect(x: 0, y: 0, width: 440, height: 72))
            cell.configure(with: person, trailing: slot)
            let expected = name == "none" ? 0 : 1
            #expect(cell.debugTrailingAccessoryCount == expected, "\(name): \(cell.accessories.count - 1) trailing")
            #expect(cell.accessories.count == expected + 1, "\(name) lost its face")
        }
    }

    /// One row reconfigured through every variant, as a recycled row is:
    /// each replaces the last, none stacks beside it.
    @Test func aReconfiguredRowNeverStacksTwoAccessories() {
        let person = PersonRowContent(displayName: "Ada Lovelace", handle: "ada", monogram: "AL")
        let cell = PersonListCell(frame: CGRect(x: 0, y: 0, width: 440, height: 72))
        for (name, slot) in Self.everySlot + Self.everySlot.reversed() {
            cell.configure(with: person, trailing: slot)
            #expect(cell.debugTrailingAccessoryCount <= 1, "\(name) stacked a second accessory")
        }
        cell.configure(with: person)
        #expect(cell.debugTrailingAccessoryCount == 0, "the slot kept the last row's accessory")
        #expect(cell.debugTrailingLabel == nil)
    }

    /// A request's two answers are ONE accessory holding both buttons, each
    /// naming the person.
    @Test func aRequestsAnswersAreOneControl() {
        var answers: [Bool] = []
        let cell = PersonListCell(frame: CGRect(x: 0, y: 0, width: 440, height: 72))
        cell.configure(
            with: PersonRowContent(displayName: "Ada", handle: "@ada", monogram: "A"),
            trailing: .answer(PersonRowAnswer(name: "Ada", onApprove: { answers.append(true) }, onDecline: { answers.append(false) }))
        )
        #expect(cell.debugTrailingAccessoryCount == 1)
        let (approve, decline) = cell.debugAnswerButtons
        #expect(approve.accessibilityLabel == "Approve Ada" && decline.accessibilityLabel == "Decline Ada")
        approve.sendActions(for: .primaryActionTriggered)
        decline.sendActions(for: .primaryActionTriggered)
        #expect(answers == [true, false])
    }

    /// The glyph slots keep their button's label and tap, and VoiceOver's
    /// custom action (#2854).
    @Test func aGlyphSlotIsTappableAndNamed() {
        var taps = 0
        let cell = PersonListCell(frame: CGRect(x: 0, y: 0, width: 440, height: 72))
        cell.configure(
            with: PersonRowContent(displayName: "jjk", handle: "", monogram: "", subject: .symbol("clock")),
            trailing: .remove("jjk", handler: { taps += 1 })
        )
        #expect(cell.debugTrailingLabel == "Remove jjk")
        cell.debugTapTrailing()
        #expect(taps == 1)
        #expect(cell.accessibilityCustomActions?.map(\.name) == ["Remove jjk"])
    }

    /// "(Me)" after the viewer's own name, read by VoiceOver too.
    @Test func theViewersRowSaysMe() {
        let cell = PersonListCell(frame: CGRect(x: 0, y: 0, width: 440, height: 72))
        cell.configure(with: PersonRowContent(displayName: "Ada", handle: "@ada", monogram: "A", nameNote: "Me"))
        #expect(cell.accessibilityLabel == "Ada, Me, @ada")
    }
}
