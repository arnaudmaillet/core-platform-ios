import CoreModels
import Foundation

/// The ordered selection behind the grid's numbers and the tray's thumbnails.
///
/// A value type with no UIKit in it, because the part worth testing — what the
/// numbering does when an item in the middle is dropped, and what happens at the
/// cap — should not need a window, a collection view or a photo library to ask.
struct MediaPickerSelection: Equatable {
    /// What a post holds, photos and videos alike (`PostLimits`).
    static let limit = PostLimits.items
    /// What is sent at once in a conversation: each item is a message of its
    /// own there, so no post's limit applies.
    static let messageLimit = 20

    let limit: Int
    private(set) var ids: [String] = []

    init(limit: Int = Self.limit) {
        self.limit = limit
    }

    /// What was chosen earlier, whole: a draft from before the limit can hold
    /// more, and dropping the rest unsaid would lose the author's pictures.
    /// Nothing can be added to it, and it goes no further until it fits
    /// (`UIViewController.refusesToGoOn(with:)`).
    init(restoring ids: [String]) {
        self.init()
        var seen: Set<String> = []
        self.ids = ids.filter { seen.insert($0).inserted }
    }

    var isEmpty: Bool { ids.isEmpty }
    var count: Int { ids.count }
    var isFull: Bool { ids.count >= limit }

    /// 1-based — the number the grid stamps on a chosen cell. Nil when the item
    /// is not chosen.
    func order(of id: String) -> Int? {
        ids.firstIndex(of: id).map { $0 + 1 }
    }

    /// What a tap on a cell did, so the screen knows whether to say anything.
    enum Outcome: Equatable {
        case added(order: Int)
        case removed
        /// The cap refused it, and nothing changed.
        case refused
    }

    @discardableResult
    mutating func toggle(_ id: String) -> Outcome {
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
            return .removed
        }
        guard !isFull else { return .refused }
        ids.append(id)
        return .added(order: ids.count)
    }

    mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
    }

    /// Takes the order a finished drag left the tray in.
    ///
    /// ⚠️ A PERMUTATION OR NOTHING. The tray reports the order it now shows, and
    /// a report that has lost, gained or duplicated an item is a bug upstream —
    /// applying it would silently drop a chosen photo from a selection the
    /// viewer can still see on screen. Refusing leaves the model as it was, and
    /// the tray is re-rendered from it.
    @discardableResult
    mutating func setOrder(_ newOrder: [String]) -> Bool {
        guard newOrder.count == ids.count, Set(newOrder) == Set(ids) else { return false }
        ids = newOrder
        return true
    }
}
