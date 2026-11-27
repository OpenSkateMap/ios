import AccountKit
import ComponentKit
import PinLayout
import UIKit

/// The invitation to curate a city, with Apply; once applied, that it's with the admins.
final class CuratorInviteView: UIView {

    // MARK: Types

    enum Content: Equatable {
        case invite(CuratorCity)
        case sent(cityName: String)
    }

    // MARK: Properties

    var onApply: (() -> Void)?

    private let messageLabel = Label()
    private let applyButton = UIButton(configuration: NearYouCell.addPhotosConfiguration())

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        messageLabel.font = .preferredFont(forTextStyle: .subheadline, weight: .medium)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        applyButton.configuration?.title = ContributeKitStrings.Contribute.CuratorInvite.apply
        applyButton.addAction(UIAction { [weak self] _ in self?.onApply?() }, for: .primaryActionTriggered)
        addSubview(messageLabel)
        addSubview(applyButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        _ = layout(width: bounds.width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(width: size.width))
    }

    // MARK: Functions

    func configure(with content: Content) {
        switch content {
        case .invite(let city):
            messageLabel.text = ContributeKitStrings.Contribute.CuratorInvite.message(city.spotsOnMap, city.cityName)
            applyButton.isHidden = false

        case .sent(let cityName):
            messageLabel.text = ContributeKitStrings.Contribute.CuratorInvite.sent(cityName)
            applyButton.isHidden = true
        }
        setNeedsLayout()
    }

    private func layout(width: CGFloat) -> CGFloat {
        messageLabel.pin
            .top()
            .start()
            .width(width)
            .sizeToFit(.width)
        guard !applyButton.isHidden else {
            return messageLabel.frame.maxY
        }
        let size = applyButton.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        applyButton.pin
            .below(of: messageLabel)
            .start()
            .width(min(ceil(size.width), width))
            .height(max(36, ceil(size.height)))
            .marginTop(12)
        return applyButton.frame.maxY
    }
}
