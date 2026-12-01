import ComponentKit
import PinLayout
import ReviewKit
import UIKit

/// An application: who, for which city, their spots there and recent rejections, their note, and Decline / Approve.
final class CuratorApplicationCell: UICollectionViewListCell {

    // MARK: Properties

    var onDecide: ((_ approve: Bool) -> Void)?

    private let nameLabel = Label()
    private let detailLabel = Label()
    private let noteLabel = Label()
    private let declineButton = UIButton(configuration: .gray())
    private let approveButton =
        UIButton(configuration: .primaryCapsule(title: ContributeKitStrings.Contribute.CuratorApplications.approve))

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        nameLabel.font = .preferredFont(forTextStyle: .headline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.numberOfLines = 0
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        noteLabel.font = .preferredFont(forTextStyle: .body)
        noteLabel.adjustsFontForContentSizeCategory = true
        noteLabel.numberOfLines = 0
        declineButton.configuration?.title = ContributeKitStrings.Contribute.CuratorApplications.decline
        declineButton.configuration?.cornerStyle = .capsule
        for button in [declineButton, approveButton] {
            button.configuration?.buttonSize = .medium
        }
        declineButton.addAction(UIAction { [weak self] _ in self?.onDecide?(false) }, for: .primaryActionTriggered)
        approveButton.addAction(UIAction { [weak self] _ in self?.onDecide?(true) }, for: .primaryActionTriggered)
        for view in [nameLabel, detailLabel, noteLabel, declineButton, approveButton] {
            contentView.addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        _ = layout(width: contentView.bounds.width)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitted = attributes.copy() as? UICollectionViewLayoutAttributes ?? attributes
        fitted.size.height = layout(width: attributes.size.width)
        return fitted
    }

    // MARK: Functions

    func configure(with application: CuratorApplication, isDeciding: Bool) {
        nameLabel.text = [application.applicantName, application.applicantUsername.map { "@\($0)" }]
            .compactMap(\.self)
            .joined(separator: " · ")
        detailLabel.text = [
            application.cityName,
            ContributeKitStrings.Contribute.CuratorApplications.spots(application.spotsOnMap),
            ContributeKitStrings.Contribute.CuratorApplications.rejects(application.rejectsLast90Days),
        ].joined(separator: " · ")
        noteLabel.text = application.note.isEmpty ? nil : application.note
        noteLabel.isHidden = noteLabel.text == nil
        for button in [declineButton, approveButton] {
            button.isEnabled = !isDeciding
        }
        approveButton.configuration?.showsActivityIndicator = isDeciding
        setNeedsLayout()
    }

    private func layout(width: CGFloat) -> CGFloat {
        let margins = contentView.layoutMargins
        let inner = max(width - margins.left - margins.right, 0)
        nameLabel.pin
            .top(14)
            .start(margins)
            .width(inner)
            .sizeToFit(.width)
        detailLabel.pin
            .below(of: nameLabel)
            .start(margins)
            .width(inner)
            .marginTop(2)
            .sizeToFit(.width)
        var bottom = detailLabel.frame.maxY
        if !noteLabel.isHidden {
            noteLabel.pin
                .top(bottom + 8)
                .start(margins)
                .width(inner)
                .sizeToFit(.width)
            bottom = noteLabel.frame.maxY
        }
        let frames = RowLayout.frames(
            for: [declineButton, approveButton],
            width: inner,
            spacing: 10,
            stacks: traitCollection.preferredContentSizeCategory.isAccessibilityCategory,
            displayScale: traitCollection.displayScale,
        ) { button, buttonWidth in
            max(44, button.sizeThatFits(CGSize(width: buttonWidth, height: .greatestFiniteMagnitude)).height)
        }
        for (button, frame) in zip([declineButton, approveButton], frames) {
            button.pin
                .top(bottom + 12 + frame.minY)
                .start(margins)
                .width(frame.width)
                .height(frame.height)
                .marginStart(frame.minX)
        }
        return bottom + 12 + (frames.map(\.maxY).max() ?? 0) + 14
    }
}
