import ComponentKit
import UIKit

extension UIImage {
    /// The agent's own app icon when we ship it, else the sparkles tile.
    static func agentTile(_ brand: AgentBrand?, side: CGFloat? = nil, traitCollection: UITraitCollection) -> UIImage {
        guard let brand else {
            return .symbolTile(systemName: "sparkles", color: .systemIndigo, side: side, traitCollection: traitCollection)
        }
        return .tile(icon: brand.icon, side: side, traitCollection: traitCollection)
    }
}
