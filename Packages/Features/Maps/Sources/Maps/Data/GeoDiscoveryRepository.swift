import CoreContracts
import CoreModels
import CoreNetworking
import Foundation
import LaunchArguments

public enum GeoDiscoveryError: Error, Equatable, Sendable {
    /// The call failed on the way to or at the server. `failure` keeps WHY
    /// (#794): offline, a timeout, a refusal, a server fault; nil when it did
    /// not come from the network. Defaulted, so every `.transport(message:)`
    /// still builds and every `case .transport:` still matches.
    case transport(message: String, failure: NetworkFailure? = nil)
}

extension GeoDiscoveryError: NetworkFailureCarrying {
    public var networkFailure: NetworkFailure? {
        if case .transport(_, let failure) = self { failure } else { nil }
    }
}

/// The result of one Radar query: the pins in the viewport, plus the number of
/// H3 tiles the server touched. `tileCount` is a telemetry / "zoom in for more"
/// hint (a wide viewport spans many tiles → the response is Top-K-capped per
/// tile), never an error signal.
public struct TileResult: Sendable, Equatable {
    public let pins: [MapPin]
    public let tileCount: Int
    /// The period the pins were asked for (#2980, `MapRecentWindow`): the
    /// window, or the widening a quiet view reached. Nil: none asked.
    public var period: TimeInterval?
    /// Each country reached as far back as it needed (`MapRecentWindow
    /// .byCountry`): `period` is then the furthest of them.
    public var isByCountry = false

    public init(pins: [MapPin], tileCount: Int) {
        self.pins = pins
        self.tileCount = tileCount
    }
}

/// What the map surface consumes; implemented by `GeoDiscoveryRepository`,
/// faked in view-model tests.
public protocol GeoDiscoveryProviding: Sendable {
    /// The Radar pan path: lightweight pins for the current viewport. Fail-open
    /// by contract (TIER-1) — a sparse/empty result is normal, and the caller
    /// must never block the map on it.
    ///
    /// `filter` narrows the result to one `MapFilter` bucket; `nil` is "all".
    /// Wire status is Phase 1 (see `MapFilter`): the selection rides a request
    /// header the mock honors and the fleet ignores.
    func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult
    /// The same, recent posts only (#2980): those published within
    /// `window`, widened in a quiet view (`MapRecentWindow.answer`). Nil:
    /// every post, as `queryTile(_:filter:)`.
    func queryTile(_ viewport: MapViewport, filter: MapFilter?, window: MapRecentWindow?) async throws -> TileResult
    /// The fresh like counts for `pins`, after the pins themselves (#2758):
    /// `queryTile` answers with the counts already known, so the faces stand
    /// at once; these only refine their priority.
    func refineLikes(_ pins: [MapPin]) async -> [MapPin]
}

public extension GeoDiscoveryProviding {
    /// Default: the counts came with the pins (a source with no counters,
    /// every test fake).
    func refineLikes(_ pins: [MapPin]) async -> [MapPin] { pins }

    /// Default: a source that knows no period (every test fake) answers
    /// as unwindowed, in one query.
    func queryTile(_ viewport: MapViewport, filter: MapFilter?, window: MapRecentWindow?) async throws -> TileResult {
        try await queryTile(viewport, filter: filter)
    }

    /// Unfiltered convenience — the pre-filter call shape.
    func queryTile(_ viewport: MapViewport) async throws -> TileResult {
        try await queryTile(viewport, filter: nil)
    }
}

/// Reads map pins from `geo_discovery.v1` over the authenticated edge. Maps the
/// generated `RadarPin` onto the engine-free `MapPin` projection.
public actor GeoDiscoveryRepository: GeoDiscoveryProviding {
    private let geoClient: any GeoDiscovery_V1_GeoDiscoveryServiceClientInterface
    /// counter.v1, for the one engagement read the Radar path makes: each
    /// pin's LIKE count, batch-fetched per tile query so a cluster can put
    /// its most popular member's face forward. Optional — a caller without
    /// counters (tests, a future surface) still gets pins, at likeCount 0.
    private let counterClient: (any Counter_V1_CounterServiceClientInterface)?
    /// Every like count read so far, per post (#2758): the pins of a query
    /// wear them at once, before the counters answer.
    private var knownLikes: [String: Int64] = [:]
    /// Each post's country, looked up once: the borders are 177 outlines.
    private var countries: [PostID: String] = [:]

    public init(
        geoClient: any GeoDiscovery_V1_GeoDiscoveryServiceClientInterface,
        counterClient: (any Counter_V1_CounterServiceClientInterface)? = nil
    ) {
        self.geoClient = geoClient
        self.counterClient = counterClient
    }

    public func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
        try await query(viewport, filter: filter, since: nil)
    }

    public func queryTile(
        _ viewport: MapViewport, filter: MapFilter?, window: MapRecentWindow?
    ) async throws -> TileResult {
        guard let window else { return try await query(viewport, filter: filter, since: nil) }
        guard window.widens, MapRecentWindow.isByCountry(viewport) else {
            return try await window.answer { since in try await self.query(viewport, filter: filter, since: since) }
        }
        let answers = try await window.recentAndOlder { since in
            try await self.query(viewport, filter: filter, since: since)
        }
        return MapRecentWindow.byCountry(recent: answers.recent, older: answers.older) { country(of: $0) }
    }

    private func country(of pin: MapPin) -> String {
        if let known = countries[pin.postID] { return known }
        let country = MapRecentWindow.country(of: pin)
        countries[pin.postID] = country
        return country
    }

    /// One tile query: `viewport`'s pins under `filter`, published since
    /// `since` when given (#2980).
    private func query(_ viewport: MapViewport, filter: MapFilter?, since: Date?) async throws -> TileResult {
        var request = GeoDiscovery_V1_QueryTileRequest()
        var box = GeoDiscovery_V1_Viewport()
        box.swLat = viewport.swLat
        box.swLng = viewport.swLng
        box.neLat = viewport.neLat
        box.neLng = viewport.neLng
        request.viewport = box
        request.zoomLevel = viewport.zoomLevel

        // Phase-1 filter channel (see `MapFilter`): a request header, not a
        // proto field — `QueryTileRequest` has none yet. Absent when nil, so
        // the unfiltered request stays byte-identical to the pre-filter one.
        // The recent period rides the same way (#2980, `MapRecentWindow`).
        var headers: [String: [String]] = [:]
        if let filter { headers[MapFilter.headerName] = [filter.wireToken] }
        if let since { headers[MapRecentWindow.headerName] = [MapRecentWindow.wireValue(since)] }
        let response = await geoClient.queryTile(request: request, headers: headers)
        switch response.result {
        case .success(let body):
            // Pins first, the counts after (#2758): the counts known so far
            // now, the fresh ones from `refineLikes`.
            return TileResult(
                pins: Self.stamped(body.pins.compactMap(Self.makePin), likesByPostID: knownLikes),
                tileCount: Int(body.tileCount)
            )
        case .failure(let error):
            throw GeoDiscoveryError.transport(message: error.message ?? "code \(error.code)", failure: NetworkFailure(error))
        }
    }

    public func refineLikes(_ pins: [MapPin]) async -> [MapPin] {
        await withLikeCounts(pins)
    }

    /// Stamps each pin with its counter.v1 LIKE projection, in one batch —
    /// the popularity signal the faces' sort key reads.
    ///
    /// This is the one deliberate exception to "engagement is hydrated on
    /// tap": a cluster face has to be chosen BEFORE any tap, and one batch
    /// read per query, after its pins (#2758), is the whole cost. Fail-open like the rest
    /// of the Radar path — no client, an error, or a missing snapshot all
    /// leave 0, which only costs those pins their claim on a group's face.
    private func withLikeCounts(_ pins: [MapPin]) async -> [MapPin] {
        guard let counterClient, !pins.isEmpty else { return pins }
        var request = Counter_V1_BatchGetCountersRequest()
        request.entities = pins.map { pin in
            var entity = Counter_V1_EntityRef()
            entity.entityType = .post
            entity.id = pin.postID.rawValue
            return entity
        }
        request.metrics = [.like]
        let response = await counterClient.batchGetCounters(request: request, headers: [:])
        guard let snapshots = response.message?.snapshots else { return pins }
        let likes = Dictionary(
            snapshots.compactMap { snapshot in
                snapshot.values.first { $0.metric == .like }.map { (snapshot.entity.id, $0.value) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        knownLikes.merge(likes) { _, fresh in fresh }
        return Self.stamped(pins, likesByPostID: likes)
    }

    /// The pure half of the stamping, split out so the mapping rule is
    /// testable without a client: known ids take their count, unknown ids
    /// keep 0.
    static func stamped(_ pins: [MapPin], likesByPostID: [String: Int64]) -> [MapPin] {
        pins.map { pin in
            guard let likes = likesByPostID[pin.postID.rawValue] else { return pin }
            return pin.liked(likes)
        }
    }

    /// A `RadarPin` becomes a `MapPin` only if it carries a post id. An empty
    /// `thumbnail_url` maps to a `nil` URL rather than a broken marker image,
    /// and classifies the pin as `.text` — see `kind(for:)`.
    static func makePin(from pin: GeoDiscovery_V1_RadarPin) -> MapPin? {
        guard !pin.postID.isEmpty else { return nil }
        let thumbnailURL = pin.thumbnailURL.isEmpty ? nil : URL(string: pin.thumbnailURL)
        let kind = kind(for: pin)
        return MapPin(
            postID: PostID(pin.postID),
            latitude: pin.lat,
            longitude: pin.lng,
            thumbnailURL: thumbnailURL,
            kind: kind,
            previewVideoURL: previewVideoURL(for: pin, kind: kind, thumbnailURL: thumbnailURL),
            // A text post's voice (#2206), from the pin's `has_voice` summary
            // once #994 lands; the proposed field until then.
            voice: kind == .text ? PostVoiceWire.voice(in: pin) : nil,
            // A showcase's card (#2216), hydrated with the pin (#995); a
            // text pin's alone — a cover never shows a card.
            embed: kind == .text ? PostEmbedWire.embed(in: pin) : nil,
            // The author's level and the city or country it stands for
            // (#3101): the mock's until backend#1014.
            level: PostPlaceWire.level(in: pin),
            area: PostPlaceWire.area(in: pin, latitude: pin.lat, longitude: pin.lng)
        )
    }

    /// What the pin renders as.
    ///
    /// **An empty `thumbnail_url` is the only "this post is text" signal the
    /// wire has.** `RadarPin` is `post_id`, `lat`, `lng`, `thumbnail_url` and
    /// nothing else — the additive `media.v1.MediaKind media_kind = 5` field is
    /// not published to BSR (`dev/BACKEND_GAPS.md` §15). So a media post whose
    /// thumbnail the backend never generated also reads as `.text` here. That
    /// is the safe direction: a symbol marker is a legible pin, where a media
    /// pin with no cover is the blank grey square this classification exists to
    /// remove. It resolves exactly when field 5 ships.
    ///
    /// Photo-vs-video stays stubbed for the same reason — in production every
    /// media pin reads as `.photo` and live-preview autoplay stays dark. When the field ships and the contracts are regenerated,
    /// replace the media branch with `pin.mediaKind == .video ? .video : .photo`
    /// (and add the `.video` case to `media.v1.MediaKind`).
    ///
    /// `-maps-force-video` (DEBUG) treats mock `video/*` pins as video so the
    /// badge and autoplay pool can be exercised live in the simulator before the
    /// field lands.
    static func kind(for pin: GeoDiscovery_V1_RadarPin) -> MapPin.Kind {
        guard !pin.thumbnailURL.isEmpty else { return .text }
        #if DEBUG
        if LaunchArgument.mapsForceVideo.isPassed(),
           pin.thumbnailURL.contains("video") {
            return .video
        }
        // The mock's stand-in for field 5, and it needs NO launch argument: a
        // map on which no pin is ever a video is not a smaller version of the
        // product, it is a different one. The corpus is an honest third video, a
        // third photo, a third text, and this is what lets that reach the map.
        // Release is untouched — every media pin still reads `.photo` there,
        // which is the truth until field 5 ships.
        if pin.thumbnailURL.contains("mock-kind=video") { return .video }
        #endif
        return .photo
    }

    /// The looping preview URL for a video pin. `nil` in production (Radar
    /// carries no video URL). Under `-maps-force-video`, the mock's
    /// `mock://video/*` thumbnail doubles as a synthesizable clip, so the pool
    /// has something real to play.
    /// ⚠️ ALWAYS NIL, AND NOW ON PURPOSE RATHER THAN BY OMISSION.
    ///
    /// **At most one face holds a player: the one heard** (#2769, which
    /// replaced "an annotation never holds a player"). Of the top three, the
    /// first — the largest, the halo's — plays its post's own player when it
    /// has a sound, reached by the post's id through the feed (`MapHeardFace`),
    /// never by a URL here.
    /// Every other marker wears a baked sprite sheet, a lottie mark, or a
    /// still: its motion comes from frames the app already has, never from a
    /// decoder behind it.
    ///
    /// This is what production does anyway: `RadarPin` carries no video URL, so
    /// nil was the only answer the wire could produce. But `-maps-force-video`
    /// used to hand back the thumbnail here, and that fed the marker playback
    /// path (removed in #2675) — so the flag put a real `AVPlayer`
    /// behind a marker, measured as `players=1` in the map HUD. It was reached
    /// for to exercise the marker-playback path; the path itself is the thing
    /// the product does not want, so exercising it was measuring a feature that
    /// should not exist.
    ///
    /// The flag still earns its name: `kind(for:)` keeps classifying pins as
    /// `.video`, so a video marker is reachable and wears its sheet. What it no
    /// longer does is play.
    ///
    /// The day `RadarPin` gains a preview rendition
    /// (`dev/issues/BACKEND_MEDIA_PREVIEW_RENDITIONS.md` §C), it feeds the SHEET
    /// baker, not a player.
    static func previewVideoURL(for pin: GeoDiscovery_V1_RadarPin, kind: MapPin.Kind, thumbnailURL: URL?) -> URL? {
        nil
    }
}
