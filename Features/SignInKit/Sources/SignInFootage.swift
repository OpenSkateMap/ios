import ComponentKit
import UIKit

/// Romain Batard's footage, in the bundle only when `mise run ios:fetch-assets` fetched it before the build.
struct SignInFootage {

    // MARK: Nested Types

    struct Cut: Equatable {
        let video: URL
        let poster: UIImage
        /// Width over height.
        let aspect: CGFloat
    }

    // MARK: Static Computed Properties

    static var bundled: SignInFootage? {
        guard let phone = bundledCut(named: "", aspect: 9 / 16) else {
            return nil
        }
        return SignInFootage(
            phone: phone,
            padCuts: [bundledCut(named: "PadLandscape", aspect: 4 / 3), bundledCut(named: "PadPortrait", aspect: 3 / 4)]
                .compactMap(\.self),
        )
    }

    // MARK: Properties

    let phone: Cut
    /// Sharper cuts for iPad windows; the phone's cut stands in without them.
    let padCuts: [Cut]

    // MARK: Lifecycle

    init(phone: Cut, padCuts: [Cut] = []) {
        self.phone = phone
        self.padCuts = padCuts
    }

    // MARK: Static Functions

    private static func bundledCut(named variant: String, aspect: CGFloat) -> Cut? {
        // swiftlint:disable generated_resource_accessors - the files may be absent, so no accessor is generated for them
        guard let video = Bundle.module.url(forResource: "SignInLoop\(variant)", withExtension: "mp4"),
              let posterPath = Bundle.module.path(forResource: "SignInPoster\(variant)", ofType: "jpg"),
              let poster = UIImage(contentsOfFile: posterPath) else {
            return nil
        }
        // swiftlint:enable generated_resource_accessors
        return Cut(video: video, poster: poster, aspect: aspect)
    }

    // MARK: Functions

    func cut(filling size: CGSize, traits: UITraitCollection) -> Cut {
        let expanded = traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular
        guard traits.userInterfaceIdiom == .pad || traits.prefersVerticalBar || expanded, size.width > 0, size.height > 0 else {
            return phone
        }
        let aspect = size.width / size.height
        return ([phone] + padCuts).min { abs(log($0.aspect / aspect)) < abs(log($1.aspect / aspect)) } ?? phone
    }
}
