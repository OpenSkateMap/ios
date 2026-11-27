import PinLayout
public import UIKit

// MARK: - SpotCheckView

/// "Still skateable?" at a spot: a line and three answers (Still Skateable, Knobbed, Gone), sharing a row or, at
/// accessibility sizes, one under another. The spot sheet and Contribute's card both show it.
public final class SpotCheckView: UIView {

    // MARK: Types

    public enum Answer: CaseIterable, Sendable {
        case skateable
        case knobbed
        case gone
    }

    // MARK: Static Properties

    private static let spacing: CGFloat = 8
    private static let buttonHeight: CGFloat = 40

    // MARK: Properties

    public var onAnswer: ((Answer) -> Void)?

    /// While one is on its way the answers wait.
    public var isSending = false {
        didSet {
            for button in buttons {
                button.isEnabled = !isSending
            }
        }
    }

    private let titleLabel = Label()
    private let buttons: [UIButton]

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        buttons = Answer.allCases.map { answer in
            var configuration = UIButton.Configuration.gray()
            configuration.title = answer.title
            configuration.cornerStyle = .capsule
            configuration.titleLineBreakMode = .byTruncatingTail
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = UIFont.preferredFont(forTextStyle: .subheadline, weight: .semibold)
                return attributes
            }
            return UIButton(configuration: configuration)
        }
        super.init(frame: frame)

        titleLabel.font = .preferredFont(forTextStyle: .subheadline, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        addSubview(titleLabel)
        for (answer, button) in zip(Answer.allCases, buttons) {
            button.addAction(UIAction { [weak self] _ in self?.onAnswer?(answer) }, for: .primaryActionTriggered)
            addSubview(button)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        _ = layout(width: bounds.width)
    }

    override public func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(width: size.width))
    }

    // MARK: Functions

    public func setTitle(_ title: String) {
        titleLabel.text = title
        setNeedsLayout()
    }

    private func layout(width: CGFloat) -> CGFloat {
        titleLabel.pin
            .top()
            .start()
            .width(width)
            .sizeToFit(.width)
        let stacks = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let frames = RowLayout.frames(
            for: buttons,
            width: width,
            spacing: Self.spacing,
            stacks: stacks,
            displayScale: traitCollection.displayScale,
        ) { button, buttonWidth in
            max(Self.buttonHeight, button.sizeThatFits(CGSize(width: buttonWidth, height: .greatestFiniteMagnitude)).height)
        }
        let top = titleLabel.frame.maxY + 10
        for (button, frame) in zip(buttons, frames) {
            button.pin
                .top(top + frame.minY)
                .start(frame.minX)
                .width(frame.width)
                .height(frame.height)
        }
        return top + (frames.map(\.maxY).max() ?? 0)
    }
}

extension SpotCheckView.Answer {
    var title: String {
        switch self {
        case .skateable: ComponentKitStrings.SpotCheck.skateable
        case .knobbed: ComponentKitStrings.SpotCheck.knobbed
        case .gone: ComponentKitStrings.SpotCheck.gone
        }
    }
}
