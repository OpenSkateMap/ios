public import FactoryKit
public import UIKit

extension Container {
    /// The map step's demo: the app binds it to SpotsMapKit's `MapDemoView` with SpotDetailKit's page. Nil leaves the
    /// frame empty.
    public var introductionMapDemo: Factory<UIView?> {
        promised()
    }

    /// The shots step's demo: the app binds it to ContributeKit's `NewSpotDemoView`.
    public var introductionNewSpotDemo: Factory<UIView?> {
        promised()
    }
}
