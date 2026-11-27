public import SpotModelKit
public import UIKit

extension SpotKind {
    public var title: String {
        switch self {
        case .street: ComponentKitStrings.SpotKind.street
        case .park: ComponentKitStrings.SpotKind.park
        case .diy: ComponentKitStrings.SpotKind.diy
        case .plaza: ComponentKitStrings.SpotKind.plaza
        }
    }

    public var symbolName: String {
        switch self {
        case .street: "road.lanes"
        case .park: "figure.skateboarding"
        case .diy: "hammer.fill"
        case .plaza: "building.columns.fill"
        }
    }

    /// The slab of the kind's art, in each appearance: what stands in for a spot's photo while it loads.
    public var tint: UIColor {
        SpotArt.slab(for: self)
    }
}
