import ComponentKit
import PinLayout
import UIKit

/// The MCP server's address on a gray card with Copy under it, laid out left to right in every language, as a link reads.
final class ServerLinkView: UIView {

    // MARK: Static Properties

    private static let inset: CGFloat = 16

    // MARK: Properties

    private let linkLabel = Label()
    private let copyButton = UIButton(configuration: .secondaryCapsule(title: OnboardingKitStrings.Onboarding.Agent.copy))
    private let link: String
    private var restoring: Task<Void, Never>?

    // MARK: Lifecycle

    init(link: String) {
        self.link = link
        super.init(frame: .zero)

        semanticContentAttribute = .forceLeftToRight
        backgroundColor = .tertiarySystemFill
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        linkLabel.text = link
        linkLabel.font = .monospacedSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize,
            weight: .medium,
        )
        linkLabel.numberOfLines = 0
        linkLabel.lineBreakMode = .byCharWrapping
        linkLabel.isAccessibilityElement = true
        copyButton.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        copyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
        copyButton.configuration?.imagePadding = 6
        copyButton.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .subheadline)
        copyButton.addAction(UIAction { [weak self] _ in self?.copyLink() }, for: .primaryActionTriggered)
        addSubview(linkLabel)
        addSubview(copyButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        restoring?.cancel()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: bounds.width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: autoSizeThatFits(size) { layout(width: size.width) }.height + Self.inset)
    }

    // MARK: Functions

    private func layout(width: CGFloat) {
        linkLabel.pin
            .top(Self.inset)
            .horizontally(Self.inset)
            .sizeToFit(.width)
        copyButton.pin
            .below(of: linkLabel)
            .start(Self.inset)
            .size(copyButton.sizeThatFits(CGSize(width: width - 2 * Self.inset, height: .greatestFiniteMagnitude)))
            .marginTop(12)
    }

    private func copyLink() {
        UIPasteboard.general.string = link
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        copyButton.configuration?.title = OnboardingKitStrings.Onboarding.Agent.copied
        copyButton.configuration?.image = UIImage(systemName: "checkmark")
        setNeedsLayout()
        restoring?.cancel()
        restoring = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else {
                return
            }
            copyButton.configuration?.title = OnboardingKitStrings.Onboarding.Agent.copy
            copyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
            setNeedsLayout()
        }
    }
}
