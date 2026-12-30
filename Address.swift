import Foundation

enum Address {
    static let key = "remoteDashboardURL"
    static let fallback = URL(string: "http://casaos.local:8123/living-room/0")!
    static func parse(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("\\"),
              text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              var parts = URLComponents(string: text, encodingInvalidCharacters: false),
              let scheme = parts.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = parts.host, !host.isEmpty, host != ".",
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 80),
              !text.dropFirst(scheme.count+3).prefix(while: { $0 != "/" }).hasSuffix(":")
        else { return nil }
        parts.scheme = scheme
        if parts.path.isEmpty || parts.path == "/" { parts.path = fallback.path }
        return parts.url?.standardized
    }
    static func load(_ defaults: UserDefaults = .standard) -> URL {
        defaults.string(forKey: key).flatMap(parse) ?? fallback
    }
}
