public import UIKit

/// An AI agent whose app icon we ship, recognised from what an MCP client says about itself.
public enum AgentBrand: CaseIterable, Sendable {
    case claude
    case chatGPT
    case grok

    // MARK: Computed Properties

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        case .grok: "Grok"
        }
    }

    public var icon: UIImage {
        switch self {
        case .claude: ComponentKitAsset.claudeIcon.image
        case .chatGPT: ComponentKitAsset.chatgptIcon.image
        case .grok: ComponentKitAsset.grokIcon.image
        }
    }

    private var hosts: [String] {
        switch self {
        case .claude: ["claude.ai", "claude.com", "anthropic.com"]
        case .chatGPT: ["chatgpt.com", "openai.com"]
        case .grok: ["grok.com", "x.ai"]
        }
    }

    private var nameMarks: [String] {
        switch self {
        case .claude: ["claude", "anthropic"]
        case .chatGPT: ["chatgpt", "openai"]
        case .grok: ["grok", "xai"]
        }
    }

    // MARK: Lifecycle

    /// `clientName` is the client's own name, or its host when it gives none; `clientURL` its home page, which wins.
    public init?(clientName: String, clientURL: URL? = nil) {
        let words = clientName.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "." }.map(String.init)
        let hosts = ([clientURL?.host()?.lowercased()].compactMap(\.self) + words)
        let byHost = hosts.lazy.compactMap { host in
            Self.allCases.first { $0.hosts.contains { host == $0 || host.hasSuffix(".\($0)") } }
        }.first
        guard let brand = byHost ?? Self.allCases.first(where: { !Set($0.nameMarks).isDisjoint(with: words) }) else {
            return nil
        }
        self = brand
    }
}
