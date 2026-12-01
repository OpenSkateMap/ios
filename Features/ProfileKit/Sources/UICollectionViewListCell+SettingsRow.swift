import UIKit

extension UICollectionViewListCell {
    /// A settings row: its content and accessories, the attention dot first when `attention` says why the setting can't
    /// work as chosen, and VoiceOver reading the value, then that reason.
    func applySettingsRow(_ content: UIListContentConfiguration,
                          accessories: [UICellAccessory],
                          value: String?,
                          attention: String?,
                          hint: String? = nil) {
        contentConfiguration = content
        self.accessories = attention == nil ? accessories : [.attentionDot()] + accessories
        let spoken = [value, attention].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityLabel = spoken.isEmpty ? nil : content.text
        accessibilityValue = spoken.isEmpty ? nil : spoken
        accessibilityHint = hint
        accessibilityTraits = .button
        accessibilityUserInputLabels = content.text.map { [$0] }
    }
}
