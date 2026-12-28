import DesignSystem
import MediaCore
import Testing
import UIKit
@testable import HeroPage

/// A collapsed header — a place's, its identity just under the bar — over a
/// picture (#3210): the shortest strip the page fades, and still a name
/// readable over the worst pictures.
@MainActor
struct HeroHeaderFadeTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private static let pictureURL = URL(string: "https://paris.example/banner.jpg")!

    /// Keeps a test's hidden windows alive while it measures.
    private final class WindowHosts { var windows: [UIWindow] = [] }
    private let hosts = WindowHosts()

    private func header(
        white: CGFloat?, style: UIUserInterfaceStyle, width: CGFloat, chrome: CGFloat, textSize: UIContentSizeCategory
    ) -> HeroHeaderView {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 90, height: 160)
        let pipeline = ImagePipeline(fetcher: SilentFetcher())
        if let white {
            pipeline.store(UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(white: white, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }, for: Self.pictureURL)
        }
        let flag = UIView()
        flag.backgroundColor = .systemRed
        let header = HeroHeaderView(imagePipeline: pipeline, counters: ["Likes"], avatar: .custom(flag))
        header.restsCollapsed = true
        header.chromeTopInset = chrome
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 2000))
        window.overrideUserInterfaceStyle = style
        window.traitOverrides.preferredContentSizeCategory = textSize
        window.addSubview(header)
        hosts.windows.append(window)
        header.configure(with: HeroHeaderContent(
            title: "Paris", subtitle: "France", counterValues: ["1.2K"],
            bannerImageURL: white == nil ? nil : Self.pictureURL
        ))
        header.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        window.layoutIfNeeded()
        window.layoutIfNeeded()
        return header
    }

    /// As the page moves the header: up by `travelled`, stretched when negative.
    private func move(_ header: HeroHeaderView, by travelled: CGFloat) {
        header.frame.origin.y = -travelled
        header.setTravelled(travelled)
        header.superview?.layoutIfNeeded()
    }

    /// The name and the region at 4.5:1 or more over a black and a white
    /// picture, light and dark, under a tall bar and an iPhone SE's — at rest,
    /// pulled down, and with the name about to reach the bar. The counter's
    /// caption, the lightest type there, loses little of what it has on the
    /// bare page.
    @Test(arguments: [(CGFloat(440), CGFloat(116)), (320, 64)], [UIUserInterfaceStyle.light, .dark])
    func aCollapsedHeadersTypeIsReadable(screen: (width: CGFloat, chrome: CGFloat), style: UIUserInterfaceStyle) throws {
        for textSize in [UIContentSizeCategory.large, TextSizeCeiling.maximum] {
            func header(_ white: CGFloat?) -> HeroHeaderView {
                self.header(white: white, style: style, width: screen.width, chrome: screen.chrome, textSize: textSize)
            }
            func caption(_ header: HeroHeaderView) throws -> CGFloat {
                try #require(header.debugBodyContrast()?.first { $0.0 == "caption" }).1.min
            }
            let page = try caption(header(nil))
            for white in [CGFloat(0), 1] {
                let header = header(white)
                #expect(header.bannerFormat == .fade && header.debugBannerHasPicture)
                #expect(abs(header.debugBannerFrame.minX) < 0.01
                    && abs(header.debugBannerFrame.width - screen.width) < 0.01)
                for travelled in [CGFloat(0), -90, 30] {
                    move(header, by: travelled)
                    let at = "\(screen.width) pt, picture \(white), travelled \(travelled), \(textSize.rawValue)"
                    let contrast = try #require(header.debugIdentityContrast())
                    #expect(contrast.name.min >= 4.5, "name \(contrast.name) \(at)")
                    #expect(contrast.handle.min >= 4.5, "region \(contrast.handle) \(at)")
                    let measured = try caption(header)
                    #expect(measured >= page - 0.5, "caption \(measured), \(page) on the page, \(at)")
                }
            }
        }
    }
}
