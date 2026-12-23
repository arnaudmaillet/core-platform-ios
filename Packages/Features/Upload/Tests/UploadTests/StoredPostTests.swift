import CoreGraphics
import CoreModels
import Foundation
import MediaPlayback
import Testing
@testable import Upload

/// The stored form of a post in the making (#3106): nothing its author did is
/// left out, and a file written by another version opens, or says why not.
struct StoredPostEditsTests {
    private static let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "stored-post-tests")

    private static func song() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "song.m4a")
        try Data([1]).write(to: url)
        return url
    }

    /// Every field of `MediaEdits`, changed, and every part of each.
    private static func everything() throws -> [(field: String, edits: MediaEdits)] {
        let song = try song()
        func edit(_ change: (inout MediaEdits) -> Void) -> MediaEdits {
            var edits = MediaEdits()
            change(&edits)
            return edits
        }
        let words = TextOverlay(
            text: "Hé, 👋\nyou", font: .marker, colour: OverlayColour(r: 0.1, g: 0.2, b: 0.3, a: 0.4),
            background: .box, alignment: .trailing
        )
        return [
            ("fit", edit { $0.fit = .fit }),
            ("filter", edit { $0.filter = .noir }),
            ("adjustments", edit { edits in
                for (index, key) in LookAdjustments.Key.allCases.enumerated() {
                    edits.adjustments[key] = 0.1 + Double(index) / 20
                }
                edits.adjustments.warmth = -0.7
            }),
            ("effect", edit { $0.effect = LookEffect(kind: .halftone, intensity: 0.37) }),
            ("crop", edit {
                $0.crop = MediaCrop(
                    rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4), angle: -12.5, isMirrored: true
                )
            }),
            ("timeline", edit {
                $0.timeline = MediaTimeline(segments: [
                    MediaSegment(
                        start: 0.25, end: 1.125, speed: 2, transitionOut: .pageCurl, transitionSeconds: 0.3,
                        filter: .mono
                    ),
                    MediaSegment(start: 2, end: 3),
                ])
            }),
            ("overlays", edit {
                $0.overlays = [
                    FrameOverlay(id: "a", content: .text(words), placement: OverlayPlacement(
                        centre: CGPoint(x: 0.2, y: 0.8), scale: 1.7, rotation: -0.4
                    )),
                    FrameOverlay(id: "b", content: .emoji("🌶️")),
                    FrameOverlay(id: "c", content: .sticker(id: "party")),
                ]
            }),
            ("soundtrack", edit {
                $0.soundtrack = VideoSoundtrack(
                    fileURL: song, title: "Song", startSeconds: 12.5, musicVolume: 0.8, originalVolume: 0.1,
                    link: PostSoundLink(reference: PostSoundReference(id: "post-7", origin: .reused), origin: nil)
                )
            }),
        ]
    }

    /// ⚠️ ASKED OF THE TYPE, as `MediaEditsSignatureTests` does: a field added to
    /// `MediaEdits` and forgotten in `StoredPost.Edits` would be lost by every
    /// draft, and nothing else would say so.
    @Test func everyFieldOfAnEditIsStored() throws {
        let declared = Mirror(reflecting: MediaEdits()).children.compactMap(\.label)
        let covered = try Self.everything().map(\.field)
        #expect(Set(declared) == Set(covered), "a field of MediaEdits has no stored form")
    }

    @Test func anEditComesBackExactlyAsItWas() throws {
        for (field, edits) in try Self.everything() {
            #expect(edits != .untouched, "witness: \(field) changed nothing")
            let stored = StoredPost.Edits(edits, name: \.lastPathComponent)
            let read = try JSONDecoder().decode(
                StoredPost.Edits.self, from: JSONEncoder().encode(stored)
            )
            let (back, losses) = read.edits { Self.folder.appending(path: $0) }
            #expect(back == edits, "\(field) changed on its way to the disk and back")
            #expect(losses.isEmpty)
        }
    }

    /// Every look, effect, transition and typeface has a name that survives.
    @Test func everyChoiceHasAStoredName() throws {
        for filter in MediaFilter.allCases {
            var edits = MediaEdits()
            edits.filter = filter
            #expect(roundTrip(edits) == edits)
        }
        for kind in LookEffectKind.allCases {
            var edits = MediaEdits()
            edits.effect = LookEffect(kind: kind, intensity: 1)
            #expect(roundTrip(edits) == edits)
        }
        for kind in VideoTransitionKind.allCases {
            var edits = MediaEdits()
            edits.timeline = MediaTimeline(segments: [MediaSegment(start: 0, end: 1, transitionOut: kind)])
            #expect(roundTrip(edits) == edits)
        }
        for font in OverlayFont.allCases {
            var edits = MediaEdits()
            edits.overlays = [FrameOverlay(content: .text(TextOverlay(text: "a", font: font)))]
            #expect(roundTrip(edits) == edits)
        }
    }

    private func roundTrip(_ edits: MediaEdits) -> MediaEdits {
        StoredPost.Edits(edits, name: \.lastPathComponent).edits { Self.folder.appending(path: $0) }.edits
    }

    /// A look this version does not have is left out and told; the rest of the
    /// edit stands.
    @Test func anUnknownPartIsLeftOutAndTold() throws {
        let json = #"""
        {"filter":"sepia2031","adjustments":{"warmth":0.5,"dehaze":0.2},
         "effect":{"kind":"hologram","intensity":0.5},
         "pieces":[{"start":0,"end":2,"transition":"teleport"}],
         "overlays":[{"id":"x","x":0.5,"y":0.5,"poll":"?"},{"id":"y","x":0.1,"y":0.2,"emoji":"🙂"}]}
        """#
        let stored = try JSONDecoder().decode(StoredPost.Edits.self, from: Data(json.utf8))

        let (edits, losses) = stored.edits { Self.folder.appending(path: $0) }

        #expect(losses == [.unknownEdit])
        #expect(edits.filter == .original)
        #expect(edits.adjustments.warmth == 0.5)
        #expect(edits.effect == nil)
        #expect(edits.timeline.segments == [MediaSegment(start: 0, end: 2)])
        #expect(edits.overlays == [FrameOverlay(
            id: "y", content: .emoji("🙂"), placement: OverlayPlacement(centre: CGPoint(x: 0.1, y: 0.2))
        )])
    }

    @Test func aSongWhoseFileIsGoneIsTold() throws {
        let song = VideoSoundtrack(fileURL: Self.folder.appending(path: "gone.m4a"), title: "Gone")
        var edits = MediaEdits()
        edits.filter = .fade
        edits.soundtrack = song
        let (back, losses) = StoredPost.Edits(edits, name: \.lastPathComponent)
            .edits { Self.folder.appending(path: $0) }
        #expect(losses == [.song])
        #expect(back.soundtrack == nil)
        #expect(back.filter == .fade)
    }
}

struct StoredPostTests {
    /// The least a file may hold: written before captions, settings, places
    /// and most edits existed. Everything absent is what it would have been.
    @Test func aDraftFromAnOlderVersionOpens() throws {
        let json = #"{"items":[{"id":"asset-1"},{"id":"asset-2","videoSeconds":4,"edits":{"filter":"mono"}}]}"#

        let post = try StoredPost.read(Data(json.utf8))

        #expect(post.version == StoredPost.currentVersion)
        #expect(post.items?.map(\.id) == ["asset-1", "asset-2"])
        #expect(post.items?.last?.edits?.edits { URL(fileURLWithPath: $0) }.edits.filter == .mono)
        #expect(post.caption == nil)
        #expect(post.place == nil)
        #expect(post.settings == nil)
        #expect(StoredPost.Settings().settings == NewPostViewController.Settings())
    }

    /// Fields this version has never heard of do not stop it, within a version.
    @Test func aFieldFromAnotherBuildIsIgnored() throws {
        let post = try StoredPost.read(Data(#"{"version":1,"caption":"Hi","audience":"friends"}"#.utf8))
        #expect(post.caption == "Hi")
    }

    @Test func aDraftFromANewerVersionSaysSo() {
        #expect(throws: DraftOpenError.fromNewerApp) {
            try StoredPost.read(Data(#"{"version":99,"items":"another shape"}"#.utf8))
        }
        #expect(DraftOpenError.fromNewerApp.localizedDescription.contains("newer version"))
    }

    @Test func aDamagedDraftSaysSo() {
        #expect(throws: DraftOpenError.unreadable) { try StoredPost.read(Data("not a post".utf8)) }
        #expect(throws: DraftOpenError.unreadable) { try StoredPost.read(Data(#"{"items":3}"#.utf8)) }
    }

    /// The place and the level (#3100), at each of the five levels.
    @Test func thePlaceAndItsLevelAreKept() throws {
        let place = PostPlace(name: "Bercy", latitude: 48.8386, longitude: 2.3785)
        for level in PostPlacePrecision.allCases {
            var post = StoredPost()
            post.place = PostPlaceChoice(place: place, level: level)
            #expect(try StoredPost.read(post.data()) == post)
        }
        #expect(PostPlacePrecision.allCases.count == 5)
    }

    @Test func theSettingsComeBack() {
        var settings = NewPostViewController.Settings()
        settings.comments = .disabled
        settings.allowsDownloads = false
        settings.disclosesAI = true
        settings.savesToPhotos = true
        settings.showsLikes = false
        #expect(StoredPost.Settings(settings).settings == settings)
    }
}

/// The keys of a publish, beside the post (#795, #3107).
@MainActor
struct PublishKeyringTests {
    @Test func aRetryAfterARelaunchUsesTheSameKeys() throws {
        let keys = PublishKeyring()
        var edits = MediaEdits()
        edits.soundtrack = VideoSoundtrack(fileURL: URL(fileURLWithPath: "/tmp/one/song.m4a"), title: "Song")
        let upload = keys.uploadKey(for: "clip", edits: edits)
        let post = keys.postKey(for: "content")

        let next = PublishKeyring()
        next.restore(try #require(keys.data))

        // The song is found under another path once stored: still that song.
        edits.soundtrack?.fileURL = URL(fileURLWithPath: "/private/drafts/song.m4a")
        #expect(next.uploadKey(for: "clip", edits: edits) == upload)
        #expect(next.postKey(for: "content") == post)
        #expect(next.postKey(for: "another caption") != post)
    }

    @Test func aChangedPictureIsAnotherUpload() {
        let keys = PublishKeyring()
        let first = keys.uploadKey(for: "photo", edits: .untouched)
        #expect(keys.uploadKey(for: "photo", edits: .untouched) == first)
        var edits = MediaEdits()
        edits.filter = .mono
        #expect(keys.uploadKey(for: "photo", edits: edits) != first)
    }

    /// Once the post is up, the same picture again is another post.
    @Test func aPublishedPostForgetsItsKeys() {
        let keys = PublishKeyring()
        let upload = keys.uploadKey(for: "photo", edits: .untouched)
        let post = keys.postKey(for: "content")
        keys.settle()
        #expect(keys.data == nil)
        #expect(keys.uploadKey(for: "photo", edits: .untouched) != upload)
        #expect(keys.postKey(for: "content") != post)
    }
}
