import PinLayout
public import SpotModelKit
public import UIKit

// MARK: - SpotCheckView

/// "Still skateable?" at a spot: a line and two answers, Yes in one tap and Not Anymore with Knobbed or Gone in its
/// menu, sharing a row or, at accessibility sizes, one under another. It sends through `send` and says how that went.
/// The spot sheet and Contribute's card both show it.
public final class SpotCheckView: UIView {

    // MARK: Static Properties

    /// What Not Anymore's menu offers.
    private static let notAnymore: [SpotCheckAnswer] = [.knobbed, .gone]
    private static let spacing: CGFloat = 8
    private static let buttonHeight: CGFloat = 40

    // MARK: Computed Properties

    public var yesButton: UIButton {
        buttons[0]
    }

    public var notAnymoreButton: UIButton {
        buttons[1]
    }

    // MARK: Properties

    /// Sends an answer; set anew for each spot shown, which drops what the last one had on its way.
    public var send: ((SpotCheckAnswer) async throws -> SpotCheckResult)? {
        didSet {
            sending?.cancel()
            sending = nil
            isSending = false
        }
    }

    /// While one is on its way the answers wait.
    public private(set) var isSending = false {
        didSet {
            for button in buttons {
                button.isEnabled = !isSending
            }
        }
    }

    private var sending: Task<Void, Never>?
    private let titleLabel = Label()
    private let buttons: [UIButton]

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        buttons = [ComponentKitStrings.SpotCheck.yes, ComponentKitStrings.SpotCheck.notAnymore].map { title in
            var configuration = UIButton.Configuration.gray()
            configuration.title = title
            configuration.cornerStyle = .capsule
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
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
        yesButton.addAction(UIAction { [weak self] _ in self?.answer(.skateable) }, for: .primaryActionTriggered)
        notAnymoreButton.menu = UIMenu(children: Self.notAnymore.map { answer in
            UIAction(title: answer.title) { [weak self] _ in self?.answer(answer) }
        })
        notAnymoreButton.showsMenuAsPrimaryAction = true
        for button in buttons {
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

    // MARK: Static Functions

    /// A confirmation always; a knobbed or gone answer also says what the server did with it.
    static func confirmation(for answer: SpotCheckAnswer, result: SpotCheckResult) -> String? {
        guard answer.goesToCurators else {
            return nil
        }
        return switch result.editStatus {
        case .approved: ComponentKitStrings.SpotCheck.applied
        case .pending: ComponentKitStrings.SpotCheck.sentToCurators
        case .rejected, nil: ComponentKitStrings.SpotCheck.noted
        }
    }

    // MARK: Functions

    public func setTitle(_ title: String) {
        titleLabel.text = title
        setNeedsLayout()
    }

    private func answer(_ answer: SpotCheckAnswer) {
        guard let send, !isSending else {
            return
        }
        isSending = true
        sending = Task { [weak self] in
            let sent: Result<SpotCheckResult, any Error>
            do {
                sent = try await .success(send(answer))
            } catch {
                sent = .failure(error)
            }
            // A send replaced by the next spot's says nothing.
            guard let self, !Task.isCancelled else {
                return
            }
            isSending = false
            switch sent {
            case .success(let result):
                UINotificationFeedbackGenerator(view: self).notificationOccurred(.success)
                await ToastView().show(.icon(
                    predefinedIcon: .success,
                    title: ComponentKitStrings.SpotCheck.done,
                    subtitle: Self.confirmation(for: answer, result: result),
                ))

            case .failure(let error) where error is CancellationError:
                break

            case .failure:
                ToastView.showFailure(ComponentKitStrings.SpotCheck.failed)
            }
        }
    }

    private func layout(width: CGFloat) -> CGFloat {
        titleLabel.pin
            .top()
            .start()
            .width(width)
            .sizeToFit(.width)
        let top = titleLabel.frame.maxY + 10
        let fitted = buttons.map { $0.sizeThatFits(CGSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: .greatestFiniteMagnitude,
        )) }
        let room = width - Self.spacing * CGFloat(buttons.count - 1) - fitted.reduce(0) { $0 + ceil($1.width) }
        // Each answer is its title's width plus an even share; they stack when one won't fit or at accessibility sizes.
        let stacks = room < 0 || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        var frames = [CGRect]()
        var x: CGFloat = 0
        var y: CGFloat = 0
        for (button, size) in zip(buttons, fitted) {
            let buttonWidth = stacks ? width : ceil(size.width) + room / CGFloat(buttons.count)
            let height = max(
                Self.buttonHeight,
                ceil(button.sizeThatFits(CGSize(width: buttonWidth, height: .greatestFiniteMagnitude)).height),
            )
            frames.append(CGRect(x: x, y: y, width: buttonWidth, height: height))
            if stacks {
                y += height + Self.spacing
            } else {
                x += buttonWidth + Self.spacing
            }
        }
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

extension SpotCheckAnswer {
    fileprivate var title: String {
        switch self {
        case .skateable, .visited: ComponentKitStrings.SpotCheck.yes
        case .knobbed: ComponentKitStrings.SpotCheck.knobbed
        case .gone: ComponentKitStrings.SpotCheck.gone
        }
    }
}
