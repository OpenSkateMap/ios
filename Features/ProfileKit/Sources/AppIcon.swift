import UIKit

/// Names must match `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` (`mise run ios:app-icons`).
enum AppIcon: CaseIterable {
    case simple
    case clear
    case swirl

    // MARK: Static Properties

    @MainActor
    static var current: AppIcon {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.alternateIconName == name } ?? .simple
    }

    // MARK: Computed Properties

    var alternateIconName: String? {
        switch self {
        case .simple: nil
        case .clear: "AppIcon-Clear"
        case .swirl: "AppIcon-Swirl"
        }
    }

    var title: String {
        switch self {
        case .simple: ProfileKitStrings.Appearance.AppIcon.simple
        case .clear: ProfileKitStrings.Appearance.AppIcon.clear
        case .swirl: ProfileKitStrings.Appearance.AppIcon.swirl
        }
    }

    var detail: String {
        switch self {
        case .simple: ProfileKitStrings.Appearance.AppIcon.Simple.detail
        case .clear: ProfileKitStrings.Appearance.AppIcon.Clear.detail
        case .swirl: ProfileKitStrings.Appearance.AppIcon.Swirl.detail
        }
    }

    var preview: UIImage {
        switch self {
        case .simple: ProfileKitAsset.appIconSimple.image
        case .clear: ProfileKitAsset.appIconClear.image
        case .swirl: ProfileKitAsset.appIconSwirl.image
        }
    }
}
