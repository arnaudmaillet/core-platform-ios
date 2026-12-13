import DesignSystem
import MediaCore
import Testing
import UIKit
@testable import HeroPage

/// The profile's website link draws its chain whole (#2876, the owner's
/// device, 2026-12-12: its lower-left end was cut flat). The cause was the
/// button's rounded corner, which clips its content (DesignSystem's
/// `InlineLinkConfigurationTests`); the header takes the square-cornered
/// `inlineLink`. Drawn here from the header's own layers, at the default
/// text size and the app's ceiling, against the link's image view alone.
@MainActor
struct HeroHeaderWebsiteLinkTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private func alphaSum(of view: UIView, in area: CGRect) -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let image = UIGraphicsImageRenderer(size: area.size, format: format).image { context in
            context.cgContext.translateBy(x: -area.minX, y: -area.minY)
            view.layer.render(in: context.cgContext)
        }
        guard let cgImage = image.cgImage else { return 0 }
        let width = cgImage.width, height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + Double(pixels[$1]) }
    }

    private func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }

    @Test(arguments: [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func theWebsitesChainIsWhole(_ textSize: UIContentSizeCategory) throws {
        let width: CGFloat = 393
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 900))
        window.traitOverrides.preferredContentSizeCategory = textSize
        window.isHidden = false
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let header = HeroHeaderView(imagePipeline: ImagePipeline(fetcher: SilentFetcher()), counters: ["Followers", "Following"], avatar: .person)
        header.chromeTopInset = 103
        header.configure(with: HeroHeaderContent(
            title: "Demo", subtitle: "@demo", bio: "A bio.", websiteText: "example.com/demo",
            websiteURL: URL(string: "https://example.com/demo"), counterValues: ["1", "2"]
        ))
        window.addSubview(header)
        header.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        header.layoutIfNeeded()
        let link = try #require(all(header).compactMap { $0 as? UIButton }.first { $0.configuration?.title == "example.com/demo" })
        let chain = try #require(link.imageView)
        #expect(chain.image?.isSymbolImage == true)
        let alone = alphaSum(of: chain, in: chain.bounds.insetBy(dx: -2, dy: -2))
        let inPlace = alphaSum(of: link, in: chain.convert(chain.bounds, to: link).insetBy(dx: -2, dy: -2))
        try #require(alone > 0, "the chain draws nothing")
        #expect(inPlace / alone >= 0.995, "at \(textSize.rawValue), the link draws \(inPlace / alone) of its chain")
    }
}
