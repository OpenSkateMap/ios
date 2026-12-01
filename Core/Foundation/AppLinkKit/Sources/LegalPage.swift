public import Foundation

public enum LegalPage: CaseIterable, Sendable {
    case privacy
    case terms

    // MARK: Computed Properties

    public var title: String {
        switch self {
        case .privacy: AppLinkKitStrings.LegalPage.privacy
        case .terms: AppLinkKitStrings.LegalPage.terms
        }
    }

    public var url: URL {
        switch self {
        case .privacy: AppLink.site.appending(path: "privacy")
        case .terms: AppLink.site.appending(path: "terms")
        }
    }
}
