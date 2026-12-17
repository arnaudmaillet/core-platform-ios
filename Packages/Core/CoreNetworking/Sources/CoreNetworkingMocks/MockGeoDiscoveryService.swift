import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import Foundation
import LaunchArguments

/// Fake of geo_discovery.v1.GeoDiscoveryService over the shared dataset. Radar
/// path only for now (QueryTile) — the Focus path (GetGeoTimeline) arrives with
/// the Maps tap/hero transition in Step B.
///
/// The mock dataset has no coordinates, so pins are scattered deterministically
/// around central Paris (matching the map's default region) from the post's
/// index. **Every** post is indexed, media or not: a text-only post is a pin
/// with an empty `thumbnail_url`, which is the only way `RadarPin` can say "no
/// cover" and is what the client classifies as a text marker. The scatter is
/// keyed on the post's index in the corpus, not on its position among the
/// mapped subset, so which posts are indexed does not move the others.
/// The result is filtered to the requested viewport and Top-K capped, so pan/
/// zoom and clustering behave like the real service without a fleet.
///
/// On top of that scatter sit three VENUES — addresses whose posts share one
/// exact coordinate, mixing kinds on purpose. Without them the fixture had a
/// property no real corpus has: every post at a distinct point, so nothing ever
/// clustered until the viewer zoomed out. See `venueAssignments`.
public final class MockGeoDiscoveryService: @unchecked Sendable {
    private let dataset: MockSocialDataset
    /// Posts pinned to a shared VENUE coordinate — see `venueAssignments`.
    private let venues: [String: Venue]
    private let antipodePositions: [String: (lat: Double, lng: Double)]
    /// Whether a deterministic THIRD of the non-venue corpus is re-anchored
    /// across `hierarchyAnchors` — the European seed the semantic-cluster
    /// surface stands on. INJECTED by the composition root, not read from
    /// ProcessInfo here: the app defaults it ON in mock mode (opt out with
    /// `-maps-mock-no-places`), while tests constructing this service
    /// directly keep the historical Paris-only scatter their fixtures are
    /// calibrated against.
    private let spreadsHierarchy: Bool
    /// A post's likes, for a place's POPULAR order (#643).
    private let likeCount: @Sendable (String) -> Int64
    /// The country that owns a coordinate, for a place asked by country code:
    /// the app's borders (`CountryAtlas`), which this package can't see.
    /// Without it, a country lists nothing.
    private let countryOf: (@Sendable (Double, Double) -> String?)?
    /// The showcase a post is (#2216), its channel's card hydrated at the
    /// read: its pin carries it. Nil unless channels are seeded.
    private let showcase: (@Sendable (_ postID: String) -> PostEmbed?)?
    /// The posts published this session (#2216): one given a place stands
    /// on the map there, as the backend indexes a post by its `location`.
    private let postStore: MockPostStore?
    /// An authored showcase's embed, read for the viewer now (#2216) — the
    /// same hydration as its page's (`MockSocialServices.setEmbedHydration`).
    private let hydrateEmbed: (@Sendable (PostEmbed) -> PostEmbed)?

    /// Central Paris — the map's default region centers here.
    private static let baseLat = 48.8566
    private static let baseLng = 2.3522
    /// Scatter radius in degrees (~±16 km), enough to exercise pan and clustering.
    private static let spread = 0.15
    /// Per-response cap, standing in for the server's per-tile Top-K. Loose
    /// on purpose: the real service caps per TILE, so a wide viewport's
    /// response spans many tiles and grows with them — a tight per-response
    /// number here would silently hide the tail of a corpus enlarged via
    /// `-mock-post-count` (the prefix is dataset-ordered, so everything past
    /// it would simply never reach the map).
    ///
    /// ⚠️ 400, not 200, since the world seed carries a post in over a
    /// hundred countries (`MockWorldSeed`): the world framing's viewport holds
    /// the whole corpus (~280 posts), the response is cut in dataset order,
    /// and the world sits at the dataset's TAIL — at 200 the cut fell inside
    /// the world, and most one-post countries never reached the world map (a
    /// country whose posts never arrive is a country with no marker).
    private static let topK = 400

    public init(
        dataset: MockSocialDataset,
        spreadsHierarchy: Bool = false,
        likeCount: @escaping @Sendable (String) -> Int64 = { _ in 0 },
        countryOf: (@Sendable (Double, Double) -> String?)? = nil,
        showcase: (@Sendable (_ postID: String) -> PostEmbed?)? = nil,
        postStore: MockPostStore? = nil,
        hydrateEmbed: (@Sendable (PostEmbed) -> PostEmbed)? = nil
    ) {
        self.showcase = showcase
        self.postStore = postStore
        self.hydrateEmbed = hydrateEmbed
        self.dataset = dataset
        self.spreadsHierarchy = spreadsHierarchy
        self.likeCount = likeCount
        self.countryOf = countryOf
        self.venues = Self.venueAssignments(for: dataset.posts)
        self.antipodePositions = Self.antipodePositions(in: dataset.posts)
    }

    // MARK: - Venues

    /// A place several posts were published FROM, at one identical coordinate.
    struct Venue: Sendable {
        let name: String
        let lat: Double
        let lng: Double
    }

    /// Three addresses inside the map's opening viewport (±0.045° of centre),
    /// spaced well beyond one collision cell (~0.014° at that zoom) so they
    /// stay three separate markers rather than merging into one.
    ///
    /// The scatter alone gives every post its own coordinate — measured: at the
    /// default region, 10 pins produce 10 markers and ZERO clusters, and no two
    /// posts anywhere share a coordinate. Clusters therefore only appeared when
    /// zoomed out, which made "tap a marker, get one post" look like a rule
    /// about text posts when it was really a rule about lone pins. Real corpora
    /// are not like that: a café, a venue, a viewpoint accumulates posts at one
    /// address, of every kind.
    ///
    /// The three exist to make each case reachable at the zoom the app opens at:
    /// - `mixed` — text AND media at one address. Its face is whichever kind
    ///   its lowest-id member is (the representative is kind-neutral), and the
    ///   tap opens all of them, both kinds, in one swipeable feed.
    /// - `textOnly` — an address with nothing but words, so the all-text case
    ///   is pinned deterministically rather than left to id arithmetic.
    /// - `mediaOnly` — the control, so the other two can be read as "same
    ///   machinery, different contents" rather than as special cases.
    static let mixedVenue = Venue(name: "mixed", lat: 48.8640, lng: 2.3400)
    static let textOnlyVenue = Venue(name: "text-only", lat: 48.8480, lng: 2.3660)
    static let mediaOnlyVenue = Venue(name: "media-only", lat: 48.8500, lng: 2.3380)

    /// ⚠️ LONE VIDEO ADDRESSES, because the scatter never puts a video here and
    /// a venue always clusters one.
    ///
    /// Measured with `-maps-log-pins`, the opening viewport received 3 photo and
    /// 2 text as scatter pins and 8 photo / 8 text / 8 video as venue members —
    /// so every video that reached the map was a cluster member, and a cluster
    /// draws ONE face. The result on screen was four separate photographs
    /// against a single sprite sheet, which reads as "the map has almost no
    /// video" even though the corpus in view is 8 video against 7 photo.
    ///
    /// Freeing the videos from the venues does not help: released posts fall
    /// back to an id-derived scatter coordinate and none of those lands inside
    /// the home viewport. Measured with both video quotas at zero — the answer
    /// did not move.
    ///
    /// So video gets what photographs already have by accident: its own
    /// addresses, one post each. Spaced beyond a collision cell (~0.014° at the
    /// opening zoom) from each other and from the three venues, so each stays a
    /// marker of its own rather than merging into anything.
    /// ⚠️ THE COLLISION CELL IS TWICE AS WIDE IN LONGITUDE, and that is what
    /// swallowed the first two attempts at these.
    ///
    /// Measured rather than estimated: the opening tile answers for
    /// `lat 48.8130..48.9124, lng 2.3072..2.3972` — 0.0994° of latitude over
    /// 874pt and 0.0900° of longitude over 402pt. So the map's cluster engine's
    /// 64pt merge threshold (removed in #2675) was **0.0073° of latitude but 0.0143° of longitude**. Two
    /// addresses placed 0.012° from a venue were comfortably clear on latitude
    /// and inside one cell on longitude, so they merged into it and only one of
    /// three ever became its own marker — which reads exactly like the
    /// assignment silently failing.
    ///
    /// These are ≥0.019° from every venue and from each other in longitude, and
    /// well inside the measured window.
    static let loneVideoPins = [
        Venue(name: "lone-video-1", lat: 48.8900, lng: 2.3200),
        Venue(name: "lone-video-2", lat: 48.8250, lng: 2.3850),
        Venue(name: "lone-video-3", lat: 48.8850, lng: 2.3850)
    ]


    /// Walks the corpus in order and hands the first few posts of each kind to
    /// a venue, so the assignment is deterministic and survives a reseed.
    ///
    /// ⚠️ This is the ONE place in the pipeline that reads a post's kind to
    /// decide where it goes, and it is a fixture: the point is to co-locate
    /// kinds deliberately so the client's kind-BLIND clustering has something
    /// to prove itself on. Nothing downstream — not the tile query, not the
    /// engine — asks what a post is in order to group it.
    private static func venueAssignments(for corpus: [MockSocialDataset.PostRecord]) -> [String: Venue] {
        var assignments: [String: Venue] = [:]
        // A post that says where it was published (the world seed) stands
        // there — no Paris venue may claim it.
        let posts = corpus.filter { $0.location == nil }
        // ⚠️ TEXT MEMBERS COME FROM THE CORPUS BODY, NEVER FROM THE ARRIVALS —
        // and that is what keeps the mixed venue wearing a text face.
        //
        // A marker's face is its most-liked member, but the Radar path hydrates
        // counters only when the caller passes a counter client: without one
        // every pin arrives at likeCount 0 and the choice falls through to the
        // members' id order (the cluster engine, removed in #2675, kept the
        // first on ties). `post-00xx` sorts before `post-new-xx`, so the mixed venue's
        // face was a text post for exactly one reason — one text post from the
        // corpus body sat in it while all its media came from the arrivals.
        //
        // The arrivals are a FEED fixture. It gained a second text post (an
        // adjacent text pair the snap pager needs), the venue walk took both,
        // no `post-00xx` text member was left, and the mixed marker turned
        // media-faced — failing `aTextFacedMixedClusterOpensBothKinds`, in a
        // package that had not been touched. Drawing text from the body pins
        // the property to something the Feed cannot move.
        var text = posts.lazy
            .filter { $0.media == nil && !$0.postID.hasPrefix(MockSocialDataset.arrivalIDPrefix) }
            .map(\.postID).makeIterator()
        // ⚠️ VIDEO AND PHOTO DRAW FROM SEPARATE ITERATORS.
        //
        // One `media` iterator cannot be asked for a balance it does not know
        // about: it walks the corpus in order and hands back whatever comes
        // next. The venues are what the default viewport mostly SHOWS — the
        // scatter contributes a handful — so an assignment that counts "media"
        // decides the map's whole composition by accident. Measured before this,
        // in the default viewport: photo 7, text 8, video 3, from a corpus that
        // is an exact 40/40/40.
        // ⚠️ SHEETED VIDEOS FIRST, and this is what puts a sprite sheet on the
        // map at all.
        //
        // One video fixture in three is `mock://video/square-1`, which has no
        // frames to bake from on purpose — a post carrying it wears its cover,
        // and that fallback is the ladder working. But a venue draws its video
        // members in corpus order and a cluster wears its REPRESENTATIVE's
        // sheet, so the one video-led marker on the map elected `post-0015`,
        // whose fixture is exactly that one. Measured end to end:
        // `[sheet] post-0015 kind=video sheet=nil`, then
        // `[cluster] rep=post-0015 face=media sheet=nil catalog=ok`, and
        // `sheets_bound=0` — with nothing broken anywhere in the chain.
        //
        // A venue is the map's shop window. Ordering the draw so the posts that
        // CAN show what a video is come first costs nothing, changes no post's
        // content, and leaves the sheetless fixture reachable everywhere else —
        // which is where the cover fallback is supposed to be exercised.
        var video = posts.lazy
            .filter { $0.media.map { MockMediaFixtures.isVideoURL($0.url) } ?? false }
            .sorted { lhs, rhs in
                let l = lhs.media.flatMap { MockMediaFixtures.bakedClip(for: $0.url) } != nil
                let r = rhs.media.flatMap { MockMediaFixtures.bakedClip(for: $0.url) } != nil
                return l && !r
            }
            .map(\.postID).makeIterator()
        var photo = posts.lazy
            .filter { $0.media.map { !MockMediaFixtures.isVideoURL($0.url) } ?? false }
            .map(\.postID).makeIterator()
        // A video post that can actually SHOW what a video post is: the
        // sheetless synthetic fixture would give these addresses a still, which
        // is the one thing they exist to avoid.
        var sheeted = posts.lazy
            .filter {
                guard let media = $0.media, MockMediaFixtures.isVideoURL(media.url)
                else { return false }
                return MockMediaFixtures.bakedClip(for: media.url) != nil
            }
            .map(\.postID).makeIterator()
        func assign(_ venue: Venue, text textCount: Int, video videoCount: Int, photo photoCount: Int) {
            for _ in 0..<textCount { if let id = text.next() { assignments[id] = venue } }
            for _ in 0..<videoCount { if let id = video.next() { assignments[id] = venue } }
            for _ in 0..<photoCount { if let id = photo.next() { assignments[id] = venue } }
        }
        // ⚠️ These counts are load-bearing beyond clustering: which posts land
        // here decides each venue's MOST-LIKED member, and that is the face the
        // app draws. `aTextFacedMixedClusterOpensBothKinds` rests on the
        // arithmetic too, but on the OTHER half of it: that suite builds its
        // repository without a counter client, so its pins are all at likeCount
        // 0 and the id order decides instead — see the note on the text walk. The PLACE PROFILE's three tabs don't need more members
        // at venue scale: the mixed venue already spans all three kinds, and
        // the city/region markers roll up the whole zone's corpus.
        // Even thirds, venue by venue, so the map shows what the corpus is.
        // The mixed venue still spans all three kinds — the property
        // `aTextFacedMixedClusterOpensBothKinds` rests on — and the media-only
        // venue still holds no text.
        // ⚠️ RAISED, and evenly. The venues are what the default viewport mostly
        // holds — the scatter contributes a handful — so their quota IS the
        // map's composition. At 2/2/2 they were a minority of the pins and the
        // scatter's draw decided the balance; at 8/8/8 they dominate it, and the
        // scatter becomes a perturbation rather than the answer.
        //
        // The venues keep their meanings: the text-only one takes only text, the
        // media-only one takes no text, and the mixed one spans all three —
        // which `aTextFacedMixedClusterOpensBothKinds` rests on.
        // The photo quotas are back: `MockSocialDataset.mediaIsAlwaysVideo` is
        // off, so the corpus draws its honest thirds again and a quota asking
        // for photographs gets them. They were written as ZEROS rather than
        // deleted while the switch was on, which is why restoring them is this
        // edit and not an excavation.
        assign(mixedVenue, text: 4, video: 4, photo: 4)
        assign(textOnlyVenue, text: 4, video: 0, photo: 0)
        // ⚠️ THE MEDIA-ONLY VENUE TAKES NO PHOTOGRAPHS, and that is what puts a
        // sprite sheet on the map.
        //
        // A cluster wears its REPRESENTATIVE's sheet, and the representative is
        // the most-liked member — which no draw order controls. Traced: with
        // the venue evenly mixed the face went to `post-0013`, a photograph;
        // before that, to `post-0015`, a video whose fixture is the synthetic
        // one with no frames to bake. Video-only members, drawn sheeted-first,
        // make every candidate a marker that can show what a video post is, so
        // whichever wins carries a sheet.
        //
        // Photographs are not scarce: the mixed venue still takes four, and the
        // scatter is mostly photo.
        //
        // ⚠️ AND THESE QUOTAS CANNOT PUT A LONE VIDEO *PIN* ON THE MAP, which
        // is a different thing and worth knowing before the next person tries.
        //
        // With the corpus on honest thirds the default viewport shows
        // `kinds=photo:3,text:1` — no lone video pin. That looks like a venue
        // balance problem and is not one: measured by setting BOTH video quotas
        // to zero, so no video post was absorbed at all, the answer did not
        // move. Venue members are CLUSTER members and are never lone pins, and
        // a scatter post's coordinate is derived from its id, so which posts
        // fall inside the home viewport is fixed and none of them happens to be
        // a video. That is the condition `mediaIsAlwaysVideo = true` was
        // papering over, not a regression from turning it off.
        //
        // `-maps-force-video` is the flag that exists for exercising the video
        // pin path; widening the region or panning reaches the others.
        assign(mediaOnlyVenue, text: 0, video: 4, photo: 0)
        // ⚠️ LAST, so these WIN. `sheeted` is a separate iterator that also
        // starts at the head of the corpus, so drawing them first only had the
        // venues re-assign the very same posts a line later — measured, the
        // pins simply vanished. Assigned last they take their post back out of
        // whatever venue claimed it, which costs that venue one member.
        for address in loneVideoPins {
            if let id = sheeted.next() { assignments[id] = address }
        }
        return assignments
    }

    /// What a pin puts in its single `thumbnail_url` field.
    ///
    /// `RadarPin` has exactly one URL and no media kind, which is the gap
    /// `dev/issues/BACKEND_MEDIA_PREVIEW_RENDITIONS.md` §C exists to close: a
    /// video pin has nowhere to say "this is a video, here is a cheap loop".
    /// The client renders every pin through the image pipeline, so a video
    /// post's pin is always a **still of its own clip**: the clip's decoded
    /// first frame at t = 0 (`mock://frame0/`, #1850), the feed's poster of the
    /// same post — never the raw video URL,
    /// which an image pipeline renders as a blank pin, and never a photograph
    /// of something else. Under `.realAssets` it carries the `mock-kind=video`
    /// stamp that `GeoDiscoveryRepository.kind(for:)` matches on. A photo
    /// post's URL passes through untouched.
    public static func pinURL(forMediaURL url: String, catalog: MockSocialDataset.MediaCatalog) -> String {
        // ⚠️ A VIDEO POST'S MARKER SHOWS ITS OWN CLIP'S FIRST FRAME, and this
        // is the line that used to make that false.
        //
        // It answered `imageURL(index: url.count)` — a stock photograph chosen
        // by the LENGTH OF THE VIDEO'S URL. A picture of somewhere else, bound
        // to a post it has nothing to do with, on the marker AND on the card
        // that flies off it. Filmed: a marker whose post was a build log flew a
        // photograph of a sky, and the page behind it was a forest.
        //
        // The sheet the marker animates already carries the answer, and the
        // feed's poster already asks for it this way
        // (`MockSocialServices.makeAttachment`), so the two ends of a flight
        // are now one picture rather than two. Whatever the catalog: under the
        // synthetic one this line used to hand an image pipeline a video URL,
        // which decodes to nothing and is the empty marker.
        // The clip's frame at t = 0 (#1850): the feed's poster of the same post
        // is that frame too, as the media service cuts it.
        if MockMediaFixtures.isVideoURL(url), MockMediaFixtures.bakedClip(for: url) != nil {
            let frameZero = MockMediaFixtures.frameZeroURL(for: url)
            // ⚠️ The kind stamp has to survive: `GeoDiscoveryRepository.kind(for:)`
            // matches on that string and NOTHING else, so dropping it leaves the
            // map with no video pins at all. Only the real-asset catalog stamped
            // before, and changing that would reclassify every synthetic pin.
            return catalog == .realAssets ? "\(frameZero)&\(Self.videoKindMarker)" : frameZero
        }
        guard catalog == .realAssets else { return url }
        // ⚠️ THE ANNOTATION DESCRIBES THE POST, AND THE FLAG DOES NOT GET TO
        // LIE ABOUT THAT.
        //
        // This used to read `isVideoURL(url) || forcesMapVideo`, so under
        // `-maps-force-video` EVERY covered pin became a video pin — a
        // photograph's marker wearing a play badge and a looping clip that was
        // not its post's. It was reached for because forcing only real video
        // posts left none as a lone pin in the default viewport, and "a flag
        // that produces zero playing videos measures nothing". True, and it
        // bought the measurement by breaking the rule the map exists to keep:
        // a video post wears a sprite sheet (or its thumbnail), a photo or
        // gallery wears the post, a text post wears its icon or its author.
        // Filmed once photographs were back in the corpus — annotations playing
        // video over posts that are stills, which is not a thing the product can
        // ever do.
        //
        // So the flag never changes which posts are video. A photo post is
        // returned untouched.
        guard MockMediaFixtures.isVideoURL(url) else { return url }
        // ⚠️ AN ANNOTATION NEVER HOLDS A PLAYER — sprite sheet, gif, lottie or
        // still, and nothing else.
        //
        // `-maps-force-video` used to hand a video pin a PLAYABLE loop url so
        // the map's playback path could be exercised, and that put a real
        // `AVPlayer` behind a 44pt marker. In production it cannot happen —
        // `previewVideoURL` returns nil, so a marker never had a player — so the flag was the only thing that could ever
        // produce it, and what it produced was a picture of the product that
        // the product does not have. A marker's motion comes from a BAKED
        // SHEET; a player on one is a defect however it got there.
        //
        // So the flag decides nothing here: every video pin gets the stamped
        // still of its OWN clip, and its motion comes from `previewSheetID`
        // like it does in a release build. (A branch used to hand a shared
        // public "preview loop" film to video pins under the flag; it was
        // unreachable, and it named footage that was no post's own.)
        //
        // A still, because handing a raw video URL to an image view renders a
        // blank pin — but STAMPED, so the pin can say what its post is.
        //
        // ⚠️ Without the stamp the map has no video pins at all. `RadarPin`
        // carries no media kind (`media.v1.MediaKind media_kind = 5` is not
        // published to BSR, `dev/BACKEND_GAPS.md` §15), so every media pin
        // classified as `.photo` and the corpus's honest thirds — 40 video,
        // 40 photo, 40 text — reached the map as two thirds photo and no
        // video whatsoever. The stamp is a query item nothing fetches; it is a
        // mock standing in for field 5, and it disappears the day field 5
        // ships.
        //
        // No baked sheet for this clip (only the synthesized placeholder, when
        // the bundle has no clips) — so the frame comes from the clip itself.
        // Still the post's own first frame, never a photograph of somewhere
        // else, and still something the image pipeline can render, which is
        // what a pin's single URL has to be.
        return "\(MockMediaFixtures.frameZeroURL(for: url))&\(Self.videoKindMarker)"
    }

    /// The mock's stand-in for `media.v1.MediaKind`, read by
    /// `GeoDiscoveryRepository.kind(for:)` in DEBUG builds only.
    public static let videoKindMarker = "mock-kind=video"

    /// `-maps-mock-density <n>`: emit `n` copies of every matching post,
    /// scattered across the queried viewport.
    ///
    /// The corpus is ~100 posts spread over Paris, so a viewport holds five to
    /// thirteen markers — enough to prove a feature works and nowhere near
    /// enough to prove it scales. The map's real worst case is a SATURATED
    /// marker lattice: markers 64pt apart (the cluster engine's pitch until
    /// #2675), so a
    /// 440x956pt screen tops out at 8 x 16 = 128, and in any populated city
    /// that is the ordinary count rather than a rare peak.
    ///
    /// Replication rather than more fixtures: the point is marker COUNT under
    /// pan and zoom, and inventing a hundred more posts would drag every other
    /// mock surface — like counts, venues, arrivals — along with it. Position
    /// is derived from the post id and the copy index, so a run is
    /// reproducible.
    /// `-maps-mock-pitch <points>` — see `replicated`.
    static let pitchOverride: Double? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let value = LaunchArgument.mapsMockPitch.doubleValue(in: arguments) else { return nil }
        // ⚠️ Floor of 16, not 64. The 64 was a guard against laying pins
        // closer than the cluster engine's merge threshold — sensible while
        // clustering was on, and exactly wrong once it was off (#2675),
        // because then a tighter pitch is the ONLY way to stand a
        // 128-marker field in front of the renderer. Clamping silently made
        // `-maps-mock-pitch 45` and `-maps-mock-pitch 32` identical to 64, and
        // the marker count did not move across three runs.
        return max(16, value)
    }()

    static let density: Int = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let value = LaunchArgument.mapsMockDensity.intValue(in: arguments) else { return 1 }
        return max(1, min(value, 40))
    }()

    /// Where every post of the corpus stands — the same placement the tiles
    /// answer with (a venue's shared address, or the post's own scatter). For
    /// the mock's per-country standings, which the backend will own.
    public func placements() -> [(postID: String, latitude: Double, longitude: Double)] {
        dataset.posts.enumerated().map { index, post in
            let (lat, lng) = position(of: post, at: index)
            return (post.postID, lat, lng)
        }
    }

    /// `-maps-mock-antipodes`: the map holds TWO posts only, one in Paris and
    /// one on its exact antipode (the Pacific south-east of New Zealand, past
    /// the date line) — the snapped navigation's farthest reach (#2803). Both
    /// stand open: France is the mock's home country, the sea is nobody's.
    /// Two photo posts, so both faces wear a picture.
    static let antipodes: Bool = LaunchArgument.mapsMockAntipodes.isPassed()

    private static func antipodePositions(
        in posts: [MockSocialDataset.PostRecord]
    ) -> [String: (lat: Double, lng: Double)] {
        guard antipodes else { return [:] }
        let photos = posts.filter { post in
            post.media.map { !MockMediaFixtures.isVideoURL($0.url) } ?? false
        }
        let paris = (lat: 48.8566, lng: 2.3522)
        let points = [paris, (lat: -paris.lat, lng: paris.lng - 180)]
        return Dictionary(uniqueKeysWithValues: zip(photos.prefix(2).map(\.postID), points).map { ($0, $1) })
    }

    /// Where a post stands: its own seeded location (the world seed), a
    /// venue's shared address, or its scatter point — served, as the backend
    /// will serve it (core-platform-backend#1007, #2930), at neighbourhood
    /// precision: its cell's centre, never the point itself. The antipodes'
    /// two posts (a navigation fixture) keep their exact points.
    private func position(of post: MockSocialDataset.PostRecord, at index: Int) -> (lat: Double, lng: Double) {
        if Self.antipodes, let point = antipodePositions[post.postID] { return point }
        let exact: (lat: Double, lng: Double)
        if let location = post.location {
            exact = (location.latitude, location.longitude)
        } else {
            exact = venues[post.postID].map { ($0.lat, $0.lng) } ?? coordinate(forIndex: index, postID: post.postID)
        }
        return Self.neighbourhood(exact)
    }

    /// `point` at neighbourhood precision (#2930).
    static func neighbourhood(_ point: (lat: Double, lng: Double)) -> (lat: Double, lng: Double) {
        let centre = NeighbourhoodCell.centre(latitude: point.lat, longitude: point.lng)
        return (centre.latitude, centre.longitude)
    }

    public func register(on bff: MockBFF) {
        // Country access from location (backend B10). The mock has no GeoIP:
        // a sent code is granted, nothing sent is NOT_SENT.
        bff.register(path: "/geo_discovery.v1.GeoDiscoveryService/GetCountryAccess") { (request: GeoDiscovery_V1_GetCountryAccessRequest) in
            var response = GeoDiscovery_V1_GetCountryAccessResponse()
            if request.currentCountry.isEmpty {
                response.outcome = .notSent
            } else {
                response.outcome = .granted
                response.currentCountry = request.currentCountry.uppercased()
            }
            return .success(response)
        }
        bff.register(path: "/geo_discovery.v1.GeoDiscoveryService/QueryTile") { [self] (request: GeoDiscovery_V1_QueryTileRequest, headers: Headers) in
            queryTile(
                request, filter: headers[Self.filterHeader]?.first,
                since: headers[Self.sinceHeader]?.first.flatMap { Int64($0) }
            )
        }
        bff.register(path: "/geo_discovery.v1.GeoDiscoveryService/ListPlacePosts") { [self] (request: GeoDiscovery_V1_ListPlacePostsRequest) in
            listPlacePosts(request)
        }
    }

    // MARK: - Place posts

    /// One place's posts, a page at a time (#643): a country by its code, a
    /// city by the posts within `spread` of its marker's centre (the reach of
    /// the scatter, so central Paris is one city). POPULAR ranks by likes,
    /// newest first between equals; RECENT is newest first. The token is the
    /// next page's offset. A raw H3 cell is not modelled: nothing.
    func listPlacePosts(
        _ request: GeoDiscovery_V1_ListPlacePostsRequest
    ) -> Result<GeoDiscovery_V1_ListPlacePostsResponse, ConnectError> {
        let member: (Double, Double) -> Bool
        switch request.place {
        case .countryCode(let code)?:
            let code = code.uppercased()
            member = { [countryOf] lat, lng in countryOf?(lat, lng) == code }
        case .point(let point)?:
            member = { lat, lng in abs(lat - point.lat) <= Self.spread && abs(lng - point.lng) <= Self.spread }
        case .h3Cell?:
            member = { _, _ in false }
        case nil:
            return .failure(ConnectError(code: .invalidArgument, message: "a place is required"))
        }
        let posts = dataset.posts.enumerated().compactMap { index, post -> MockSocialDataset.PostRecord? in
            let (lat, lng) = position(of: post, at: index)
            return member(lat, lng) ? post : nil
        }
        let ranked: [MockSocialDataset.PostRecord]
        if request.sort == .popular {
            let likes = Dictionary(uniqueKeysWithValues: posts.map { ($0.postID, likeCount($0.postID)) })
            ranked = posts.sorted {
                let (left, right) = (likes[$0.postID] ?? 0, likes[$1.postID] ?? 0)
                return left != right ? left > right : $0.publishedAtMS > $1.publishedAtMS
            }
        } else {
            ranked = posts.sorted { $0.publishedAtMS > $1.publishedAtMS }
        }
        let limit = request.limit <= 0 ? 20 : Int(min(request.limit, 50))
        let start = min(Int(request.pageToken) ?? 0, ranked.count)
        let end = min(start + limit, ranked.count)
        var response = GeoDiscovery_V1_ListPlacePostsResponse()
        response.cards = ranked[start..<end].map { post in
            var card = GeoDiscovery_V1_MapPostCard()
            card.postID = post.postID
            card.authorID = post.authorProfileID
            card.publishedAtMs = post.publishedAtMS
            card.caption = post.caption
            card.thumbnailURL = post.media.map {
                Self.pinURL(forMediaURL: $0.url, catalog: dataset.mediaCatalog)
            } ?? ""
            return card
        }
        response.nextPageToken = end < ranked.count ? String(end) : ""
        #if DEBUG
        // `-maps-log-place-posts`: each page a place page asks for (#643).
        if LaunchArgument.mapsLogPlacePosts.isPassed() {
            let place: String = switch request.place {
            case .countryCode(let code)?: "country \(code)"
            case .point(let point)?: "point \(point.lat),\(point.lng)"
            case .h3Cell(let cell)?: "cell \(cell)"
            case nil: "none"
            }
            let token: String = request.pageToken.isEmpty ? "-" : request.pageToken
            let next: String = response.nextPageToken.isEmpty ? "-" : response.nextPageToken
            print("[place-posts] \(place) token=\(token) limit=\(request.limit) → \(response.cards.count) of \(ranked.count) next=\(next)")
        }
        #endif
        return .success(response)
    }

    /// The Phase-1 map-filter side channel: `QueryTileRequest` has no filter
    /// field on the wire, so the Maps repository sends the active pill as this
    /// request header. The values are `MapFilter.rawValue` strings from the
    /// Maps feature, matched literally here (this package can't import it);
    /// unknown or absent tokens fail open to "all".
    static let filterHeader = "x-map-filter"

    /// The map's recent period (#2980, backend#1010 until it lands): the
    /// earliest publication time, milliseconds since 1970, as the Maps
    /// repository sends it (`MapRecentWindow.headerName`). Only posts
    /// published since show; absent or unreadable, every post, as before.
    /// The widening of a quiet view is the client's: it asks again.
    static let sinceHeader = "x-map-since"

    private func queryTile(
        _ request: GeoDiscovery_V1_QueryTileRequest,
        filter: String?,
        since: Int64? = nil
    ) -> Result<GeoDiscovery_V1_QueryTileResponse, ConnectError> {
        let viewport = request.viewport
        #if DEBUG
        // The window the tile actually answers for. Estimating it from the
        // screen's aspect put two deliberate addresses outside it, and a pin
        // that is filtered here looks exactly like one that was never assigned.
        if LaunchArgument.mapsLogPins.isPassed() {
            print(String(format: "[viewport] lat %.4f..%.4f  lng %.4f..%.4f",
                         viewport.swLat, viewport.neLat,
                         viewport.swLng, viewport.neLng))
        }
        #endif
        var response = GeoDiscovery_V1_QueryTileResponse()

        let pins = dataset.posts.enumerated().compactMap { index, post -> GeoDiscovery_V1_RadarPin? in
            // A venue's members share ONE coordinate exactly, so they cluster
            // at every zoom; a world post stands where it was published;
            // everything else keeps its own scattered point.
            if Self.antipodes, antipodePositions[post.postID] == nil { return nil }
            let (lat, lng) = position(of: post, at: index)
            guard Self.contains(viewport: viewport, lat: lat, lng: lng),
                  matches(filter: filter, post: post), post.publishedAtMS >= since ?? .min
            else { return nil }

            #if DEBUG
            if LaunchArgument.mapsLogPins.isPassed() {
                let kind = post.media.map {
                    MockMediaFixtures.isVideoURL($0.url) ? "video" : "photo"
                } ?? "text"
                // The venue's NAME, not merely "in a venue": the three
                // `loneVideoPins` are venues of one, and picking a pin to open
                // by hand needs to tell those apart from a crowd of twelve.
                // The URL too: "this marker is empty" and "this marker was
                // given a picture it cannot render" look identical on screen.
                print("[pins] \(post.postID) \(kind) "
                      + "\(venues[post.postID]?.name ?? "scatter") "
                      + "url=\(post.media.map { Self.pinURL(forMediaURL: $0.url, catalog: dataset.mediaCatalog) } ?? "-")")
            }
            #endif
            var pin = GeoDiscovery_V1_RadarPin()
            pin.postID = post.postID
            pin.lat = lat
            pin.lng = lng
            // A text-only post is indexed like any other, with an EMPTY
            // thumbnail — the only way the wire can say "no cover" (`RadarPin`
            // has no media kind). The client reads that as `MapPin.Kind.text`
            // and gives the marker a symbol face.
            pin.thumbnailURL = post.media.map {
                Self.pinURL(forMediaURL: $0.url, catalog: dataset.mediaCatalog)
            } ?? ""
            // A voice post's pin says so (#2206; `has_voice` once #994 lands).
            if let seeded = dataset.seededVoice(forPostID: post.postID) {
                PostVoiceWire.write(seeded.voice, to: &pin)
            }
            // A showcase's pin carries its channel's card (#2216).
            if let embed = showcase?(post.postID) { PostEmbedWire.write(embed, to: &pin) }
            return pin
        }

        // ⚠️ The Top-K cap is lifted for the density fixture. It is 200 by
        // default, and a saturated lattice is allowed to exceed that — capping
        // it here would silently thin the very field the flag exists to build.
        // The session's own placed posts come first (#2216), so the cut,
        // made in order, never drops the post the viewer just published.
        let replicated = Self.replicated(authoredPins(in: viewport, filter: filter) + pins, across: viewport)
        response.pins = Array(replicated.prefix(Self.density > 1 ? replicated.count : Self.topK))
        // Stand-in tile count: scales with how wide the viewport is.
        response.tileCount = Int32(max(1, pins.count / 12 + 1))
        return .success(response)
    }

    /// The posts published this session with a place, inside `viewport`
    /// (#2216): a showcase published "at the Bercy skatepark" is found on the
    /// map there, its pin carrying its card. Text only — an authored media
    /// post carries no place yet. A person's filter leaves them out, but the
    /// author's own (`profile:<id>`).
    func authoredPins(in viewport: GeoDiscovery_V1_Viewport, filter: String?) -> [GeoDiscovery_V1_RadarPin] {
        guard let postStore, !Self.antipodes else { return [] }
        return postStore.publishedRecords.compactMap { record -> GeoDiscovery_V1_RadarPin? in
            // At neighbourhood precision (#2930), whatever the request sent.
            guard record.media == nil, let exact = record.location else { return nil }
            let location = Self.neighbourhood((exact.latitude, exact.longitude))
            guard Self.contains(viewport: viewport, lat: location.lat, lng: location.lng) else { return nil }
            if let filter, filter != "all", filter != "profile:\(record.profileID)" { return nil }
            var pin = GeoDiscovery_V1_RadarPin()
            pin.postID = record.postID
            pin.lat = location.lat
            pin.lng = location.lng
            // An empty thumbnail: the wire's "no cover", a text marker.
            pin.thumbnailURL = ""
            if let voice = record.voice { PostVoiceWire.write(voice, to: &pin) }
            if let embed = record.embed { PostEmbedWire.write(hydrateEmbed?(embed) ?? embed, to: &pin) }
            return pin
        }
    }

    /// Spreads `density` copies of each pin over the viewport.
    ///
    /// ⚠️ Each copy needs its OWN post id, or the client's diffing engine —
    /// which keys annotations by `postID` — collapses them all back into one
    /// marker and the density knob silently does nothing. The suffix keeps the
    /// original id as a prefix so `-maps-open-first-text-pin` and the icon seed
    /// still recognise it, and the ORIGINAL keeps its exact id so nothing that
    /// looks a post up by name breaks.
    private static func replicated(
        _ pins: [GeoDiscovery_V1_RadarPin], across viewport: GeoDiscovery_V1_Viewport
    ) -> [GeoDiscovery_V1_RadarPin] {
        guard density > 1, !pins.isEmpty else { return pins }
        let latSpan = abs(viewport.neLat - viewport.swLat)
        let lngSpan = abs(viewport.neLng - viewport.swLng)
        // ⚠️ SPACED AT THE CLUSTER PITCH, not packed as tightly as possible.
        //
        // Two wrong versions preceded this one, and both produced FEWER markers
        // by trying for more. The cluster engine (until #2675) merged anything
        // closer than 64pt, so clones dropped on a fine grid collapse right back into a
        // handful of clusters: a 15x15 lattice over a 440x956pt screen puts
        // markers 29pt apart and 200 pins came back as 13 markers.
        //
        // The saturated field IS the lattice — 440/64 ≈ 7 columns by 956/64 ≈ 15
        // rows, which is the 128-marker worst case this feature was designed
        // against. So the grid is derived from that pitch, in span fractions,
        // and `density` chooses how much of it to fill.
        // The lattice is derived from GEOMETRY, not guessed, and two guesses
        // preceded it — each producing FEWER markers than the last.
        //
        // The trap is that the queried viewport is not the visible screen.
        // The map's region is a region that CONTAINS the visible rect, so
        // on a tall phone it overshoots vertically — measured here at roughly
        // 2.8x the screen's height. A grid laid out as "one row per 64pt of
        // viewport" therefore puts most of its rows off-screen: 14 rows arrived
        // as five, spaced ~190pt apart, and the field looked sparse while the
        // arithmetic said it was saturated.
        //
        // So: convert the viewport to METRES, work out how many points it maps
        // to at the map's own fit, and space the grid at the cluster pitch in
        // those points. Everything off-screen is wasted rather than wrong.
        let metresPerDegree = 111_320.0
        let centreLat = (viewport.neLat + viewport.swLat) / 2
        let metresLat = latSpan * metresPerDegree
        let metresLng = lngSpan * metresPerDegree * cos(centreLat * .pi / 180)
        // The reference screen. A DEBUG fixture may know the device it is being
        // run on; production code may not, which is one more reason this lives
        // in the mock.
        let screen = (width: 440.0, height: 956.0)
        // The map fits the region to the view, so the binding axis is whichever
        // needs the smaller scale.
        let pointsPerMetre = min(screen.width / max(metresLng, 1), screen.height / max(metresLat, 1))
        // Just ABOVE the 64pt merge threshold by default: at exactly 64 the
        // engine is entitled to fold the pair, and one point under it certainly
        // does.
        //
        // ⚠️ `-maps-mock-pitch <points>` widens it, and the reason is not
        // cosmetic. At 70pt the engine's CHAINING merge still folds the field
        // into a handful of clusters (until #2675). Widening the pitch is what
        // produces LONE pins.
        let pitch = Self.pitchOverride ?? 70.0
        let columns = max(1, Int((metresLng * pointsPerMetre / pitch).rounded(.down)))
        let rows = max(1, Int((metresLat * pointsPerMetre / pitch).rounded(.down)))
        let slots = columns * rows
        let wanted = min(slots, max(1, density) * pins.count)

        return pins.enumerated().flatMap { pinIndex, pin -> [GeoDiscovery_V1_RadarPin] in
            let copies = wanted / pins.count + (pinIndex < wanted % pins.count ? 1 : 0)
            return (0..<max(1, copies)).map { copy in
                guard copy > 0 else { return pin }
                var clone = pin
                clone.postID = "\(pin.postID)#\(copy)"
                let slot = (pinIndex * (wanted / pins.count + 1) + copy) % slots
                let row = slot / columns, column = slot % columns
                clone.lat = viewport.swLat + latSpan * (Double(row) + 0.5) / Double(rows)
                clone.lng = viewport.swLng + lngSpan * (Double(column) + 0.5) / Double(columns)
                return clone
            }
        }
    }

    /// The map's one filter (#2703), resolved against the shared dataset:
    /// `profile:<id>`, that person's posts only — the row's selection. The
    /// mock knows authorship even though `RadarPin` carries no `author_id`.
    /// The Friends / Following / Places / nearby buckets and the comma-joined
    /// multi-selection went with the map's second row.
    private func matches(filter: String?, post: MockSocialDataset.PostRecord) -> Bool {
        guard let filter, filter.hasPrefix("profile:") else {
            return true // no/unknown filter → fail open, show everything
        }
        return post.authorProfileID == String(filter.dropFirst("profile:".count))
    }

    // `spreadsHierarchy` (see the stored property above): when set, a
    // deterministic THIRD of the non-venue corpus is seeded across European
    // anchors — cities and countries beyond Paris — so the H3 hierarchy has
    // several distinct entities per level to band, at every geographic
    // scale. Unset, the scatter is exactly the historical Paris-only
    // fixture.

    /// The European anchors the spread rotates over, matching the zone
    /// ladders in the Maps feature's `MapMockPlaces` (the spec's mock-parity
    /// contract ties the two files): seven cities at tight jitter (0.10 —
    /// inside their 0.15° city circles, so every pin carries the city
    /// ladder) and three country-level countryside scatters (wide jitter,
    /// outside any circle → country-only ladders, hidden at the city band).
    /// Madrid and Berlin were promoted from countryside to cities on
    /// 2026-08-31 (with Rome and London added); the German countryside
    /// anchor keeps the country-only coverage Berlin's wide ring used to
    /// provide.
    static let hierarchyAnchors: [(lat: Double, lng: Double, jitter: Double)] = [
        (45.7640, 4.8357, 0.10),  // Lyon (city)
        (43.2965, 5.3698, 0.10),  // Marseille (city)
        (43.9000, 6.2000, 0.30),  // Provence countryside (France, country)
        (41.3874, 2.1686, 0.10),  // Barcelona (city)
        (41.9000, 1.6000, 0.30),  // Catalonia countryside (Spain, country)
        (40.4200, -3.7000, 0.10), // Madrid (city)
        (52.5200, 13.4050, 0.10), // Berlin (city)
        (51.0000, 9.5000, 0.40),  // Hesse countryside (Germany, country)
        (41.8933, 12.4829, 0.10), // Rome (city)
        (51.5074, -0.1278, 0.10), // London (city)
    ]

    /// Deterministic scatter: two coprime strides over the index fan posts out
    /// across the box without randomness, so runs are reproducible. Under the
    /// hierarchy flag, every third post is re-anchored across Europe instead —
    /// same strides, so which posts travel never changes between runs.
    private func coordinate(forIndex index: Int, postID: String) -> (lat: Double, lng: Double) {
        // ⚠️ SCATTERED BY THE POST'S ID, NOT BY ITS ARRAY INDEX.
        //
        // The kind is `index % 3` in this corpus, so a placement that is also a
        // function of `index` correlates position with kind, and the viewport
        // rectangle then samples the three classes unevenly — deterministically,
        // which is worse than noise because every launch shows the same skew.
        // Measured in the default viewport before this: photo 7, text 8, video 3
        // out of 18, from a corpus that is an exact 40/40/40.
        //
        // FNV-1a over the id, not `hashValue`: Swift seeds that per launch, and
        // a map whose pins move between runs is a fixture nobody can film twice.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in postID.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        // ⚠️ FINALISE, then read the HIGH bits. FNV-1a's low bits barely move
        // for inputs that differ only in their last characters — and every id
        // here is `post-00NN`. Taking `hash % 1000` therefore kept the aliasing
        // with `index % 3` that switching away from the index was meant to
        // break: measured, the scatter placed FOUR photos and ZERO videos in the
        // default viewport, the same four every launch.
        hash ^= hash >> 33
        hash = hash &* 0xff51_afd7_ed55_8ccd
        hash ^= hash >> 33
        let latFraction = Double(hash >> 40) / 16777216.0
        let lngFraction = Double((hash >> 16) & 0xFF_FFFF) / 16777216.0
        if spreadsHierarchy, index % 3 == 2 {
            let anchor = Self.hierarchyAnchors[(index / 3) % Self.hierarchyAnchors.count]
            return (
                anchor.lat + (latFraction * 2 - 1) * anchor.jitter,
                anchor.lng + (lngFraction * 2 - 1) * anchor.jitter
            )
        }
        let lat = Self.baseLat + (latFraction * 2 - 1) * Self.spread
        let lng = Self.baseLng + (lngFraction * 2 - 1) * Self.spread
        return (lat, lng)
    }

    private static func contains(viewport: GeoDiscovery_V1_Viewport, lat: Double, lng: Double) -> Bool {
        lat >= viewport.swLat && lat <= viewport.neLat
            && lng >= viewport.swLng && lng <= viewport.neLng
    }
}
