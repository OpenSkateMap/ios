import PinLayout
public import UIKit

// MARK: - EmailCodeSheet

/// An address, then the code emailed to it: signing in with email, and connecting an address in Settings.
public enum EmailCodeSheet {
    public static func make(title: String,
                            message: String,
                            confirmTitle: String,
                            failureTitle: String,
                            sendCode: @escaping (_ email: String) async throws -> Void,
                            verify: @escaping (_ email: String, _ code: String) async throws -> Void,
                            failureMessage: @escaping (any Error) -> String?) -> OptionSheetViewController {
        let content = EmailCodeContentView()
        weak var sheet: OptionSheetViewController?
        let made = OptionSheetViewController(
            title: title,
            message: message,
            content: content,
            tint: nil,
            confirmTitle: ComponentKitStrings.EmailCode.sendCode,
            failureTitle: failureTitle,
        ) { [weak content] in
            guard let content else {
                return
            }
            switch content.step {
            case .email:
                let email = content.text
                try await sendCode(email)
                content.showCode(sentTo: email)
                sheet?.setTitle(ComponentKitStrings.EmailCode.codeTitle)
                sheet?.setMessage(ComponentKitStrings.EmailCode.codeMessage(email))
                sheet?.setConfirmTitle(confirmTitle)
                sheet?.isConfirmEnabled = false
                sheet?.closesOnConfirm = true
                sheet?.contentDidChange()

            case .code(let email):
                try await verify(email, content.text)
            }
        }
        sheet = made
        made.closesOnConfirm = false
        made.waitsOnStep = true
        made.isConfirmEnabled = false
        made.failureMessage = failureMessage
        content.onChange = { [weak made, weak content] in
            made?.isConfirmEnabled = content?.isComplete ?? false
        }
        content.onResend = { email in
            try await sendCode(email)
        }
        content.onResendFailure = { error in
            ToastView.showFailure(failureTitle, subtitle: failureMessage(error))
        }
        return made
    }
}

// MARK: - EmailCodeContentView

final class EmailCodeContentView: UIView {

    // MARK: Types

    enum Step: Equatable {
        case email
        case code(email: String)
    }

    // MARK: Static Properties

    /// How long before a new code can be asked for.
    private static let resendDelay = 30

    // MARK: Computed Properties

    var text: String {
        field.textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var isComplete: Bool {
        switch step {
        case .email: Self.looksLikeEmail(text)
        case .code: text.count >= 4
        }
    }

    // MARK: Properties

    var onChange: (() -> Void)?
    var onResend: ((String) async throws -> Void)?
    var onResendFailure: ((any Error) -> Void)?

    private(set) var step = Step.email

    private let field = FormFieldRowView(placeholder: ComponentKitStrings.EmailCode.emailPlaceholder)
    private let card: FormCardView
    private let resendButton = UIButton(configuration: .plain())
    private var countdown: Task<Void, Never>?

    // MARK: Lifecycle

    init() {
        card = FormCardView(rows: [field])
        super.init(frame: .zero)

        field.textField.keyboardType = .emailAddress
        field.textField.textContentType = .emailAddress
        field.textField.autocapitalizationType = .none
        field.textField.autocorrectionType = .no
        field.textField.returnKeyType = .next
        field.textField.runsLeftToRight()
        field.textField.addAction(UIAction { [weak self] _ in self?.onChange?() }, for: .editingChanged)
        resendButton.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0)
        resendButton.isHidden = true
        resendButton.addAction(UIAction { [weak self] _ in self?.resend() }, for: .primaryActionTriggered)
        addSubview(card)
        addSubview(resendButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        countdown?.cancel()
    }

    // MARK: Overrides

    override func didMoveToWindow() {
        super.didMoveToWindow()

        if window != nil {
            field.textField.becomeFirstResponder()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: bounds.width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(width: size.width))
    }

    // MARK: Static Functions

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasSuffix(".")
            && !text.contains(where: \.isWhitespace)
    }

    // MARK: Functions

    func showCode(sentTo email: String) {
        step = .code(email: email)
        field.textField.text = nil
        field.textField.placeholder = ComponentKitStrings.EmailCode.codePlaceholder
        field.textField.keyboardType = .numberPad
        field.textField.textContentType = .oneTimeCode
        field.textField.reloadInputViews()
        resendButton.isHidden = false
        startCountdown()
        setNeedsLayout()
        onChange?()
    }

    @discardableResult
    private func layout(width: CGFloat) -> CGFloat {
        let cardHeight = card.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        card.pin
            .top()
            .start()
            .width(width)
            .height(cardHeight)
        guard !resendButton.isHidden else {
            return card.frame.maxY
        }
        resendButton.pin
            .below(of: card)
            .start()
            .marginTop(4)
            .sizeToFit()
        return resendButton.frame.maxY - 12
    }

    private func startCountdown() {
        countdown?.cancel()
        countdown = Task { [weak self] in
            for remaining in stride(from: Self.resendDelay, to: 0, by: -1) {
                self?.showResend(waiting: remaining)
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else {
                    return
                }
            }
            self?.showResend(waiting: 0)
        }
    }

    private func showResend(waiting seconds: Int) {
        let title =
            if seconds > 0 {
                ComponentKitStrings.EmailCode.resendIn(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
            } else {
                ComponentKitStrings.EmailCode.resend
            }
        resendButton.configuration?.attributedTitle = AttributedString(
            title,
            attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .subheadline, weight: .semibold)]),
        )
        resendButton.isEnabled = seconds == 0
        setNeedsLayout()
    }

    private func resend() {
        guard case .code(let email) = step, countdown != nil else {
            return
        }
        startCountdown()
        Task { [weak self] in
            do {
                try await self?.onResend?(email)
            } catch is CancellationError {
            } catch {
                self?.onResendFailure?(error)
                self?.showResend(waiting: 0)
                self?.countdown?.cancel()
            }
        }
    }
}
