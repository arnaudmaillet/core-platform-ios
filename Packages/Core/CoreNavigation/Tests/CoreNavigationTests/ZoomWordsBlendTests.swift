import CoreGraphics
import Testing
@testable import Transitions

/// The fades of a page of words in a hero (#3229), at the ends and between:
/// the rule is arithmetic on the window's size, so it is held without a flight.
struct ZoomWordsBlendTests {
    private static let page = CGSize(width: 440, height: 956)
    private static let marker = CGSize(width: 44, height: 44)
    private static let faces: [ZoomRestingFace] = [.picture, .mark]

    @Test("The share runs from the page to the source, on the axis that travels most")
    func shareRunsFromPageToSource() {
        let share = { ZoomWordsBlend.share(of: $0, source: Self.marker, page: Self.page) }
        #expect(share(Self.page) == 0)
        #expect(share(Self.marker) == 1)
        #expect(share(CGSize(width: 242, height: 500)) == 0.5)
        // A spring's overshoot, either end.
        #expect(share(CGSize(width: 40, height: 40)) == 1)
        #expect(share(CGSize(width: 450, height: 970)) == 0)
        // A source of the page's size: there is nothing between the two.
        #expect(ZoomWordsBlend.share(of: Self.page, source: Self.page, page: Self.page) == 1)
    }

    @Test("On the page the words are whole; at the source they are gone and its face is whole", arguments: faces)
    func endsAreWhole(face: ZoomRestingFace) {
        #expect(ZoomWordsBlend.words(at: 0, over: face) == 1)
        #expect(ZoomWordsBlend.words(at: 1, over: face) == 0)
        #expect(ZoomWordsBlend.face(at: 1, face) == 1)
    }

    @Test("Half way the words are whole", arguments: faces)
    func halfWayReads(face: ZoomRestingFace) {
        #expect(ZoomWordsBlend.words(at: 0.5, over: face) == 1)
    }

    /// The owner's rule: two runs of words, or words over a mark, are never
    /// drawn together. A picture is whole behind the words instead.
    @Test("A mark is never drawn with the words; a picture always is")
    func aMarkWaitsForTheWords() {
        for step in 0...200 {
            let share = CGFloat(step) / 200
            #expect(ZoomWordsBlend.words(at: share, over: .mark) * ZoomWordsBlend.face(at: share, .mark) == 0)
            #expect(ZoomWordsBlend.face(at: share, .picture) == 1)
        }
    }
}
