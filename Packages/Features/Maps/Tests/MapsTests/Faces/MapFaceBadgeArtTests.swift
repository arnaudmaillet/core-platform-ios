import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Maps

/// A face's ONE badge (#3046): its author, its kind, both — the kind's glyph
/// over the darkened avatar, readable at 3:1 or more — or none.
@MainActor
struct MapFaceBadgeArtTests {
    private let author = MapFaceAuthorMark(key: "author:https://example.test/ana.jpg")

    @Test func theBadgeShowsWhatTheFaceHas() {
        #expect(MapFaceBadgeArt.of(kind: nil, author: author) == .author(author))
        #expect(MapFaceBadgeArt.of(kind: .voice, author: nil) == .kind(.voice))
        #expect(MapFaceBadgeArt.of(kind: .video, author: author) == .kindOverAuthor(.video, author))
        #expect(MapFaceBadgeArt.of(kind: nil, author: nil) == nil, "a face with neither stays whole")
        // One cell each: the author's avatar's own, the kind's own, a pair's.
        #expect(MapFaceBadgeArt.author(author).key == author.key)
        #expect(MapFaceBadgeArt.kind(.lock).key == MapFaceBadge.lock.key)
        let both = MapFaceBadgeArt.kindOverAuthor(.voice, author).key
        #expect(both != author.key && both != MapFaceBadge.voice.key && both.contains(author.key))
    }

    /// The white glyph over the lightest avatar, darkened: 3:1 or more.
    @Test func theGlyphReadsOverTheDarkenedAvatar() throws {
        let white = try #require(MapFacePicture.square(side: 64) { context, rect in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(rect)
        })
        let picture = try #require(MapFaceBadgeArt.darkened(white, glyph: MapFaceBadge.voice.glyph(side: 64), side: 64))
        let data = try #require(picture.dataProvider?.data as Data?)
        // A corner of the cell, clear of the glyph: the darkened avatar.
        let ground = (Double(data[0]) / 255, Double(data[1]) / 255, Double(data[2]) / 255)
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(ground.0) + 0.7152 * linear(ground.1) + 0.0722 * linear(ground.2)
        let contrast = 1.05 / (luminance + 0.05)
        #expect(contrast >= 3, "the glyph reads at \(contrast):1 on a white avatar")
        #expect(contrast < 7, "the avatar is hidden, not darkened: \(contrast):1")
        // And the glyph is there, white, over it.
        let step = picture.bitsPerPixel / 8
        let bright = stride(from: 0, to: data.count - 2, by: step).filter { data[$0] > 230 && data[$0 + 1] > 230 }
        #expect(!bright.isEmpty, "no glyph over the avatar")
    }
}
