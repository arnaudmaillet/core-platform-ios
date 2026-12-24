import CoreModels
import MediaCore

extension MapPin {
    /// The pin of a post the viewer has just published (#3108), as the tile's
    /// answer will hold it: at the point the server was sent, wearing what the
    /// post shows. Nil for a post that is not on the map.
    init?(published entry: FeedEntry) {
        guard let point = entry.post.mapPoint else { return nil }
        let media = entry.post.attachments.first
        let kind: Kind = switch media.map({ MediaKind(mimeType: $0.mimeType) }) {
        case .video: .video
        case .image: .photo
        case nil: .text
        }
        self.init(
            postID: entry.post.id,
            latitude: point.latitude,
            longitude: point.longitude,
            thumbnailURL: media.flatMap { $0.thumbnailURL ?? $0.url },
            kind: kind,
            authorAvatarURL: entry.author.avatarURL,
            voice: entry.post.voice,
            embed: entry.post.embed,
            level: point.level,
            area: point.area
        )
    }
}

extension MapFilter {
    /// Whether a post by `author` is among the ones it asks for.
    func holds(_ author: ProfileID) -> Bool {
        switch self {
        case .profile(let person): person == author
        }
    }
}

extension MapViewport {
    /// Whether `pin` stands inside, edges included.
    func contains(_ pin: MapPin) -> Bool {
        (swLat...max(swLat, neLat)).contains(pin.latitude) && (swLng...max(swLng, neLng)).contains(pin.longitude)
    }
}
