public import FactoryKit
public import UIKit

extension Container {
    /// Replay Introduction: the app binds it to OnboardingKit's introduction, presented full screen.
    public var introductionScreen: Factory<UIViewController?> {
        promised()
    }
}
