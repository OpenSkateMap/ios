import CustomDump
import Foundation
import Testing
@testable import ComponentKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AgentBrandTests {
    @Test
    func `an agent is known by its name or the host it gives in place of one`() {
        let names = [
            "Claude",
            "claude.ai",
            "Claude Code",
            "Anthropic",
            "ChatGPT",
            "chatgpt.com",
            "OpenAI Connector",
            "Grok",
            "grok.com",
            "xAI",
            "api.x.ai",
            "Cursor",
            "E2E Agent",
            "Claudette's Tools",
        ]
        expectNoDifference(
            names.map { AgentBrand(clientName: $0) },
            [
                .claude,
                .claude,
                .claude,
                .claude,
                .chatGPT,
                .chatGPT,
                .chatGPT,
                .grok,
                .grok,
                .grok,
                .grok,
                nil,
                nil,
                nil,
            ],
        )
    }

    @Test
    func `the client's home page wins over its name`() {
        expectNoDifference(AgentBrand(clientName: "My Agent", clientURL: URL(string: "https://chatgpt.com")), .chatGPT)
        expectNoDifference(AgentBrand(clientName: "Claude", clientURL: URL(string: "https://grok.com/connect")), .grok)
        expectNoDifference(AgentBrand(clientName: "Agent", clientURL: URL(string: "https://notclaude.ai")), nil)
    }
}
