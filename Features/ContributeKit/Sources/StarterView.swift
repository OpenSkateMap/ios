import ComponentKit
import PinLayout
import UIKit

// MARK: - StarterView

/// Three first steps until Level 2: add a spot, add a photo to a spot, check a spot close to you, each with its state
/// and each row doing what it says. The card goes at Level 2 or once all three are done.
final class StarterView: UIView {

    // MARK: Types

    enum Step: CaseIterable {
        case addSpot
        case addPhoto
        case check

        // MARK: Computed Properties

        var title: String {
            switch self {
            case .addSpot: ContributeKitStrings.Contribute.Starter.addSpot
            case .addPhoto: ContributeKitStrings.Contribute.Starter.addPhoto
            case .check: ContributeKitStrings.Contribute.Starter.check
            }
        }
    }

    // MARK: Static Properties

    private static let rowHeight: CGFloat = 44
    private static let glyphColumn: CGFloat = 32

    // MARK: Properties

    var onStep: ((Step) -> Void)?

    private let titleLabel = Label()
    private let rows: [(step: Step, button: UIButton, glyph: UIImageView, chevron: UIImageView)]

    // MARK: Lifecycle

    override init(frame: CGRect) {
        rows = Step.allCases.map { step in
            var configuration = UIButton.Configuration.plain()
            configuration.title = step.title
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 24)
            configuration.titleLineBreakMode = .byWordWrapping
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = .preferredFont(forTextStyle: .body)
                return attributes
            }
            let button = UIButton(configuration: configuration)
            button.contentHorizontalAlignment = .leading
            let glyph = UIImageView()
            glyph.contentMode = .center
            glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
            glyph.isUserInteractionEnabled = false
            let chevron = UIImageView(image: UIImage(systemName: "chevron.forward"))
            chevron.tintColor = .tertiaryLabel
            chevron.contentMode = .center
            chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
            chevron.isUserInteractionEnabled = false
            return (step, button, glyph, chevron)
        }
        super.init(frame: frame)

        titleLabel.text = ContributeKitStrings.Contribute.Starter.title
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits = .header
        addSubview(titleLabel)
        for row in rows {
            row.button.addAction(UIAction { [weak self] _ in self?.onStep?(row.step) }, for: .primaryActionTriggered)
            addSubview(row.button)
            addSubview(row.glyph)
            addSubview(row.chevron)
        }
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

    /// A done step shows a check in the brand orange and stays tappable; the rest an empty circle.
    func configure(done: Set<Step>) {
        for row in rows {
            let isDone = done.contains(row.step)
            row.glyph.image = UIImage(systemName: isDone ? "checkmark.circle.fill" : "circle")
            row.glyph.tintColor = isDone ? .brand : .tertiaryLabel
            row.button.configuration?.baseForegroundColor = isDone ? .secondaryLabel : .label
            row.button.accessibilityValue = isDone ? ContributeKitStrings.Contribute.Starter.done : nil
        }
    }

    private func layout(width: CGFloat) -> CGFloat {
        let column = UIFontMetrics(forTextStyle: .body).scaledValue(for: Self.glyphColumn, compatibleWith: traitCollection)
        titleLabel.pin
            .top()
            .start()
            .width(width)
            .sizeToFit(.width)
        var top = titleLabel.frame.maxY + 4
        for row in rows {
            if row.button.configuration?.contentInsets.leading != column {
                row.button.configuration?.contentInsets.leading = column
            }
            let height = max(Self.rowHeight, ceil(row.button.sizeThatFits(CGSize(width: width, height: 0)).height))
            row.button.pin
                .top(top)
                .start()
                .width(width)
                .height(height)
            row.glyph.pin
                .top(top)
                .start()
                .width(column - 8)
                .height(height)
            row.chevron.pin
                .top(top)
                .end()
                .width(16)
                .height(height)
            top += height
        }
        return top
    }
}
