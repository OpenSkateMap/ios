import UIKit

extension UIWindow {
    /// The window a system sign-in sheet presents over.
    @MainActor
    static func foreground() -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            preconditionFailure("Signing in starts from a visible screen, so a window scene exists")
        }
        return scene.keyWindow ?? scene.windows.first ?? UIWindow(windowScene: scene)
    }
}
