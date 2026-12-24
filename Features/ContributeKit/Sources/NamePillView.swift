import ComponentKit
import PinLayout
import UIKit

final class NamePillView: UIView {

    // MARK: Static Properties

    private static let minimumHeight: CGFloat = 56

    // MARK: Properties

    let field = UITextField()

    var isEnabled = true {
        didSet {
            field.isEnabled = isEnabled
            field.textColor = isEnabled ? .label : .tertiaryLabel
        }
    }

    var placeholder = "" {
        didSet {
            updatePlaceholder()
        }
    }

    /// Asked for after a try to submit without it: red, with a mark, so it doesn't rest on colour alone.
    var isMissing = false {
        didSet {
            guard isMissing != oldValue else {
                return
            }
            updatePlaceholder()
            field.rightViewMode = isMissing ? .always : .never
            field.accessibilityHint = isMissing ? ContributeKitStrings.FormRow.missing : nil
        }
    }

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .tertiarySystemFill
        layer.cornerCurve = .continuous
        field.font = .preferredFont(forTextStyle: .title2, weight: .semibold)
        field.adjustsFontForContentSizeCategory = true
        let mark = UIImageView(image: UIImage(systemName: "exclamationmark.circle"))
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        mark.tintColor = .systemRed
        field.rightView = mark
        addSubview(field)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        layer.cornerRadius = bounds.height / 2
        field.pin
            .vertically(4)
            .horizontally(22)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let lineHeight = field.font?.lineHeight ?? 26
        return CGSize(width: size.width, height: max(Self.minimumHeight, ceil(lineHeight) + 24))
    }

    // MARK: Functions

    private func updatePlaceholder() {
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: isMissing ? UIColor.systemRed : .placeholderText],
        )
    }
}
