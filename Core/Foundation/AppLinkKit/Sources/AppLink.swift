public import Foundation

public enum AppLink: Hashable, Sendable {
    case spot(id: String)
    case collection(id: String)
    case collectionMap(id: String)
    /// An agent asking to connect to the account through MCP; the code expires.
    case connect(code: String)

    // MARK: Static Properties

    public static let host = "openskatemap.app"

    /// The app's own scheme, for links an agent opens on this device.
    public static let scheme = "openskatemap"

    // swiftlint:disable:next force_unwrapping - an https URL of a literal host always parses
    public static let site = URL(string: "https://\(host)")!

    // MARK: Computed Properties

    public var url: URL {
        switch self {
        case .spot(let id):
            Self.site.appending(components: "spots", id, directoryHint: .notDirectory)
        case .collection(let id):
            Self.site.appending(components: "collections", id, directoryHint: .notDirectory)
        case .collectionMap(let id):
            Self.site.appending(components: "collections", id, "map", directoryHint: .notDirectory)
        case .connect(let code):
            Self.site.appending(components: "connect", code, directoryHint: .notDirectory)
        }
    }

    // MARK: Lifecycle

    public init?(url: URL) {
        let path: [String]
        switch (url.scheme?.lowercased(), url.host()?.lowercased()) {
        case ("https", Self.host):
            path = Array(url.pathComponents.dropFirst())
        case (Self.scheme, let host?):
            // INVARIANT: `openskatemap://connect/<code>` parses its first segment as the host.
            path = [host] + url.pathComponents.dropFirst()
        default:
            return nil
        }
        guard path.count >= 2, !path[1].isEmpty else {
            return nil
        }
        let id = path[1]
        switch (path[0], Array(path.dropFirst(2))) {
        case ("spots", []): self = .spot(id: id)
        case ("collections", []): self = .collection(id: id)
        case ("collections", ["map"]): self = .collectionMap(id: id)
        case ("connect", []): self = .connect(code: id)
        default: return nil
        }
    }
}
