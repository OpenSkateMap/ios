public import FactoryKit
import Foundation

extension Container {
    /// The client id comes from the app's Info.plist (`GoogleClientID`, from the `GOOGLE_IOS_CLIENT_ID` build setting).
    public var googleSignInManager: Factory<GoogleSignInManager> {
        self { .live(clientID: Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String) }
            .singleton
            .onPreview { .preview }
    }
}
