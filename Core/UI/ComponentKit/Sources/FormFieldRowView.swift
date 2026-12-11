import PinLayout
public import UIKit

public final class FormFieldRowView: UIView {

    // MARK: Properties

    public let textField = UITextField()

    // MARK: Lifecycle

    public init(placeholder: String) {
        super.init(frame: .zero)

        textField.placeholder = placeholder
        textField.font = .preferredFont(forTextStyle: .body)
        textField.adjustsFontForContentSizeCategory = true
        textField.clearButtonMode = .whileEditing
        textField.returnKeyType = .done
        // WORKAROUND: An empty action is enough: `.editingDidEndOnExit` with any target makes Return resign the field.
        textField.addAction(UIAction { _ in }, for: .editingDidEndOnExit)
        addSubview(textField)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        textField.pin
            .vertically(4)
            .horizontally(16)
    }

    override public func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: max(56, textField.sizeThatFits(.zero).height + 24))
    }
}
