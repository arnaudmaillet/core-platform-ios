import CoreModels
import DesignSystem
import Foundation

/// The people picked for the words being written, and those words as the server
/// takes them (#3134).
///
/// A field holds `@handle` like any other text. Which profile it names is known
/// only when it was picked from the suggestions, or was already a mention in
/// the caption being edited: those are kept here and become links on the way
/// out. A handle typed by hand stays plain text, as the server reads it.
public struct MentionDraft: Equatable, Sendable {
    /// By lowercased handle: a handle names one person, however it is typed.
    private var profiles: [String: ProfileID] = [:]

    public init() {}

    /// The people a caption already mentions.
    public init(caption: String) {
        adopt(caption)
    }

    public mutating func pick(handle: String, profileID: ProfileID) {
        profiles[handle.lowercased()] = profileID
    }

    /// Adds the people `caption` mentions to those already picked.
    public mutating func adopt(_ caption: String) {
        for person in MentionText.people(in: caption) {
            pick(handle: person.handle, profileID: person.profileID)
        }
    }

    /// `text` with every picked person's `@handle` turned into their link, as
    /// it was typed: what a caption is sent and kept as.
    ///
    /// ⚠️ **A MENTION NEVER COSTS THE POST.** A link is some fifty characters
    /// longer than the handle it stands for, and the server counts it whole; it
    /// also refuses a caption that mentions too many people. A link that would
    /// go past either limit is left out: the handle is still there to read, and
    /// only its notification is lost. So a caption that fits as it reads always
    /// fits as it is sent.
    public func caption(for text: String) -> String {
        var draft = self
        draft.adopt(text)
        let shown = MentionText.shown(text)
        guard !draft.profiles.isEmpty else { return shown }

        var room = PostLimits.captionScalars - shown.unicodeScalars.count
        var mentioned: Set<ProfileID> = []
        var links: [(range: NSRange, link: String)] = []
        let characters = shown as NSString
        for entity in TextEntityScanner.entities(in: shown) where entity.kind == .mention {
            guard let id = draft.profiles[entity.value] else { continue }
            let typed = characters.substring(with: entity.range)
            let link = MentionedPerson(handle: String(typed.dropFirst()), profileID: id).link
            let cost = link.unicodeScalars.count - typed.unicodeScalars.count
            guard cost <= room, mentioned.contains(id) || mentioned.count < PostLimits.mentions else { continue }
            room -= cost
            mentioned.insert(id)
            links.append((entity.range, link))
        }
        let caption = NSMutableString(string: shown)
        for link in links.reversed() { caption.replaceCharacters(in: link.range, with: link.link) }
        return caption as String
    }
}
