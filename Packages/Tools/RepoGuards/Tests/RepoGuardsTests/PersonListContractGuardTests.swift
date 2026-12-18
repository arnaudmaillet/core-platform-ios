import Foundation
import RepoGuards
import Testing

/// ONE LIST CONTRACT FOR EVERY VERTICAL LIST OF PEOPLE (#2902).
///
/// A vertical list of people, queries or hashtags declares its kind once
/// (`PersonListKind`: `people` or `shortcuts`) and is made of the shared row
/// (`PersonListCell`), whose density, skeleton and one trailing slot come
/// from that kind. Three ways to drift, each held here:
///
/// - **A hand-built row**: a cell that lays a face and a label out itself.
///   Each one left is on the list below with the reason it is not a person
///   row; a new one joins the shared row, or argues its case here.
/// - **A row outside its kind**: a `PersonListCell` or `PersonSkeletonCell`
///   registered by hand skips the kind, and with it the density.
/// - **A second accessory**: a host that writes a `PersonListCell`'s
///   `accessories` replaces its face or stacks a second accessory beside the
///   slot. The slot (`PersonRowTrailing`) is the only trailing thing a row has.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct PersonListContractGuardTests {
    /// File name → why its avatar row is not the shared person row.
    static let handBuilt: [String: String] = [
        "PersonListCell.swift": "the shared row itself",
        "NotificationCell.swift":
            "an event, not a person: one or two faces with the event's badge, a sentence of several lines, a still at the end, the unseen dot's column (#2891) and the select mode (#2730)",
        "ConversationRowView.swift":
            "a conversation, not a person: a group's faces, the last message, its time, the unread mark and the pinned band (the inbox and its search)",
        "MessageRequestCell.swift":
            "a message request: the person with the message's preview and an Accept / ✕ column of its own (#2231)",
        "SuggestionCell.swift":
            "an inbox suggestion: three lines (name, handle, why) and a Follow / ✕ column of its own",
        "ProfileChannelCell.swift":
            "a channel, not a person: its photo, its name after the megaphone, its count, a line of its description and its own action (#2232); and the create row",
        "PostHistoryRowCell.swift": "a post, not a person: the author is beside the content (#2145)",
        "CommentRowView.swift": "a comment thread: a conversation, not a list of items (#2902, out of scope)",
        "EditProfileViewController.swift": "Edit Profile's hero, a form, not a list (#2902, out of scope)",
        "MapRowCell.swift":
            "the map's row of faces, sideways like Stories, not a vertical list: a face with the unseen ring and its first name under it (#2813, #2934)",
    ]

    /// Where the shared row and its skeleton may be registered by hand: the
    /// kind's own registrations.
    static let registrars: Set<String> = ["PersonListKind.swift"]

    /// The classes a row extends, after a type named for a row.
    static let rowSuperclasses = ["UICollectionViewListCell", "UICollectionViewCell", "UITableViewCell", "UIView"]

    /// Whether `code` declares a type named for a row (`…Cell`, `…Row`,
    /// `…RowView`) extending a cell or a view.
    static func declaresRow(_ code: String) throws -> Bool {
        let declaration = try Regex(#"(?:class|struct)\s+\w+(?:Cell|Row|RowView)\s*:\s*(\w+)"#)
        return code.matches(of: declaration).contains { match in
            match.output[1].substring.map { rowSuperclasses.contains(String($0)) } ?? false
        }
    }

    /// Whether `code` builds the app's face: an `AvatarView(`, a group's
    /// (`GroupAvatarView(`), or the row disc's host — not a type that merely
    /// ends in the word (`NotificationAvatarView(` holds one of its own).
    static func buildsFace(_ code: String) -> Bool {
        if code.contains("MonogramAccessoryHost(") { return true }
        var search = code.startIndex
        while let found = code.range(of: "AvatarView(", range: search..<code.endIndex) {
            search = found.upperBound
            let before = code[..<found.lowerBound]
            if before.hasSuffix("Group") { return true }
            guard let last = before.last else { return true }
            if !last.isLetter, !last.isNumber, last != "_" { return true }
        }
        return false
    }

    /// Whether `code` lays a face and a label out in a row of its own — a
    /// time label (`TimeLabel`, #3028) counts as one.
    static func buildsAvatarRow(_ code: String) throws -> Bool {
        try declaresRow(code) && buildsFace(code)
            && ["UILabel(", "TimeLabel(", "nameLabel", "displayName"].contains { code.contains($0) }
    }

    /// Whether `code` registers the shared row or its skeleton by hand.
    static func registersRowByHand(_ code: String) -> Bool {
        code.contains("CellRegistration<PersonListCell") || code.contains("CellRegistration<PersonSkeletonCell")
    }

    /// The bodies that configure a `PersonListCell`: a kind's row
    /// registration's handler, and a function handed the cell.
    static func rowBodies(_ code: String) -> [Substring] {
        var bodies: [Substring] = []
        for marker in [".rowRegistration", "PersonListCell, with", ": PersonListCell"] {
            var search = code.startIndex
            while let found = code.range(of: marker, range: search..<code.endIndex) {
                search = found.upperBound
                guard let open = code[found.upperBound...].firstIndex(of: "{") else { break }
                var depth = 0
                var index = open
                while index < code.endIndex {
                    if code[index] == "{" { depth += 1 }
                    if code[index] == "}" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    index = code.index(after: index)
                }
                bodies.append(code[open..<min(index, code.endIndex)])
            }
        }
        return bodies
    }

    /// Whether a row's configuring body writes its accessories.
    static func writesRowAccessories(_ code: String) -> Bool {
        rowBodies(code).contains { $0.contains(".accessories") }
    }

    /// `source` without its `//` comments, doc comments included: a comment
    /// may name the shapes this guard looks for.
    static func code(_ source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.range(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: "\n")
    }

    static func sources() -> [(name: String, code: String)] {
        var sources: [(name: String, code: String)] = []
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: RepoRoot.url.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/"),
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                sources.append((url.lastPathComponent, code(text)))
            }
        }
        return sources
    }

    @Test func everyAvatarRowIsTheSharedRowOrArguesItsCase() throws {
        let sources = Self.sources()
        #expect(sources.count > 100, "the guard reads no source")
        let found = try Set(sources.filter { try Self.buildsAvatarRow($0.code) }.map(\.name))
        let unexplained = found.subtracting(Self.handBuilt.keys)
        #expect(unexplained.isEmpty, "a list of people is made of `PersonListCell` through its kind, or argues its case here: \(unexplained.sorted())")
        let stale = Set(Self.handBuilt.keys).subtracting(found)
        #expect(stale.isEmpty, "these no longer lay out an avatar row — drop them from the list: \(stale.sorted())")
    }

    @Test func everyRowComesFromItsListsKindAndHasOneTrailingSlot() {
        var offenders: [String] = []
        for source in Self.sources() where !Self.registrars.contains(source.name) {
            if Self.registersRowByHand(source.code) {
                offenders.append("\(source.name): registers the person row by hand — `PersonListKind.rowRegistration` / `skeletonRegistration`")
            }
            if Self.writesRowAccessories(source.code) {
                offenders.append("\(source.name): writes a person row's accessories — give it a `PersonRowTrailing`")
            }
        }
        #expect(offenders.isEmpty, "\(offenders.sorted().joined(separator: "\n"))")
    }

    /// The scans cannot pass by matching nothing.
    @Test func thePatternsFindTheShapes() throws {
        let handMade = """
        final class FriendCell: UICollectionViewListCell {
            private let face = AvatarView(diameter: 56, size: .avatar)
            private let nameLabel = UILabel()
        }
        """
        #expect(try Self.buildsAvatarRow(handMade))
        #expect(try !Self.buildsAvatarRow(handMade.replacingOccurrences(of: "AvatarView(", with: "AvatarSkeletonView(")))
        #expect(try !Self.buildsAvatarRow("final class Face: UIView { let avatar = AvatarView(size: .avatar) }"))
        #expect(try !Self.buildsAvatarRow(handMade.replacingOccurrences(of: "UICollectionViewListCell", with: "NSObject")))

        #expect(Self.registersRowByHand("let row = UICollectionView.CellRegistration<PersonListCell, ProfileID> { _, _, _ in }"))
        #expect(!Self.registersRowByHand("let row = PersonListKind.people.rowRegistration(of: ProfileID.self) { cell, _, id in }"))

        #expect(Self.writesRowAccessories("""
        let row = PersonListKind.people.rowRegistration(of: ProfileID.self) { cell, _, id in
            cell.configure(with: content)
            cell.accessories.append(.checkmark())
        }
        """))
        #expect(Self.writesRowAccessories("""
        private func configure(_ cell: PersonListCell, with row: Row) {
            if row.ok { cell.accessories = [] }
        }
        """))
        #expect(!Self.writesRowAccessories("""
        let row = PersonListKind.people.rowRegistration(of: ProfileID.self) { cell, _, id in
            cell.configure(with: content, trailing: .checkmark(isOn: true))
        }
        let other = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { cell, _, _ in
            cell.accessories = []
        }
        """))
        #expect(Self.code("let a = 1 // cell.accessories = []") == "let a = 1 ")
    }
}
