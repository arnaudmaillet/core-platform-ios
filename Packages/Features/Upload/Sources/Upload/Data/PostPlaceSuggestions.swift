import CoreLocation
import CoreModels
import Foundation

/// The places a post is given when its author picked none (#3100): where its
/// media was shot or taken, else where the device is.
///
/// ⚠️ **ONLY WHERE THE AUTHOR CAN SEE IT.** A post placed on its own must say
/// so before it goes out (the "On the map" row, #3102), so the composition
/// root hands these over to a build that shows it, and nil to one that
/// doesn't yet: a post then has a place only when its author picked one.
public struct PostPlaceSuggestions: Sendable {
    /// Where the device was last known to be, answered at once: publishing
    /// never waits for a fix, and reading it asks for no permission.
    let device: @MainActor @Sendable () -> PostPlace?

    public init(device: @escaping @MainActor @Sendable () -> PostPlace?) {
        self.device = device
    }
}

/// Fills in the place of one post, once.
///
/// ⚠️ **KEPT FOR EVERY RETRY.** The device moves between two attempts, and
/// another place is another post under the CreatePost key (#795): read
/// again, a retry after a lost answer would post twice. Kept per set of
/// media, so a post whose pictures changed is placed by the new ones.
@MainActor
final class PostPlaceKeeper {
    private let suggestions: PostPlaceSuggestions?
    /// The places given so far. A stored post keeps them beside its keys and
    /// hands them back (`PostDraft.place(for:in:)`, #3106).
    var kept: [String: PostPlace?] = [:]

    nonisolated init(_ suggestions: PostPlaceSuggestions?) {
        self.suggestions = suggestions
    }

    /// `choice`, its place filled in when the author picked none and the
    /// post is to be on the map: the first of `items`, in the post's order,
    /// that knows where it was taken, else the device's.
    func resolved(
        _ choice: PostPlaceChoice, items: [MediaLibraryItem] = [], in library: (any MediaLibraryReading)? = nil
    ) -> PostPlaceChoice {
        guard let suggestions, choice.place == nil, choice.level != .offMap else { return choice }
        let post = items.map(\.id).joined(separator: "\u{1F}")
        let place: PostPlace?
        if let known = kept[post] {
            place = known
        } else {
            let taken = items.lazy.compactMap { library?.place(for: $0.id) }.first
            place = taken ?? suggestions.device()
            kept[post] = .some(place)
        }
        return PostPlaceChoice(place: place, level: choice.level)
    }

    /// The post is up: the next one is placed afresh.
    func settle() {
        kept = [:]
    }
}

extension PostPlace {
    /// Where a picture, a clip or a fix says it was; nil when it holds no
    /// usable point.
    init?(_ location: CLLocation?) {
        guard let coordinate = location?.coordinate, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
