public import Foundation
public import OpenAPIRuntime
import OpenAPIURLSession

extension Client {
    public static func production(serverURL: URL = .openSkateMapAPI, middlewares: [any ClientMiddleware] = []) -> Client {
        production(serverURL: serverURL, transport: URLSessionTransport(), middlewares: middlewares)
    }

    public static func production(serverURL: URL = .openSkateMapAPI,
                                  transport: any ClientTransport,
                                  middlewares: [any ClientMiddleware] = []) -> Client {
        Client(
            serverURL: serverURL,
            configuration: .openSkateMapAPI,
            transport: transport,
            middlewares: [FailureEnvelopeMiddleware()] + middlewares,
        )
    }
}

extension Configuration {
    /// The server's `toISOString()` dates carry milliseconds, which the default transcoder rejects. Bodies go out compact,
    /// not sorted and pretty-printed as the runtime's default encodes them.
    static let openSkateMapAPI = Configuration(dateTranscoder: MillisecondDateTranscoder(), jsonEncodingOptions: [])
}

// MARK: - MillisecondDateTranscoder

/// Reads a date as the database reads its stored text, so an unchanged row fetched again compares equal: the runtime's
/// `ISO8601DateFormatter` comes out a fraction of a microsecond off for half of all milliseconds.
struct MillisecondDateTranscoder: DateTranscoder {
    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let formatter = ISO8601DateTranscoder.iso8601WithFractionalSeconds

    /// WORKAROUND: The format style cuts milliseconds off instead of rounding, so half of them would go out one short.
    func encode(_ date: Date) throws -> String {
        try Self.formatter.encode(date)
    }

    func decode(_ text: String) throws -> Date {
        try Self.style.parse(text)
    }
}

extension URL {
    public static let openSkateMapAPI = URL(string: "https://api.openskatemap.app")!
}
