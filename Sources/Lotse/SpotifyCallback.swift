import Foundation

/// Was der Browser nach der Spotify-Anmeldung an 127.0.0.1 zurückmeldet.
enum SpotifyCallback: Equatable {
    /// Anmeldung erlaubt, mit dem Code für das Token.
    case code(String)
    /// Von Spotify oder der Person abgelehnt.
    case denied
    /// Gehört nicht zu dieser Anmeldung (anderer Pfad, falsches `state`): weiter warten.
    case ignore

    static func read(_ request: String, state: String) -> SpotifyCallback {
        let parts = request.split(separator: " ")
        guard parts.count > 1, parts[0] == "GET", let c = URLComponents(string: "http://127.0.0.1" + parts[1]), c.path == "/callback" else { return .ignore }
        func value(_ name: String) -> String? { c.queryItems?.first { $0.name == name }?.value }
        guard value("state") == state else { return .ignore }
        return value("code").map { .code($0) } ?? .denied
    }

    static func selfTest() -> [String] {
        let cases: [(String, SpotifyCallback)] = [
            ("GET /callback?code=abc&state=s1 HTTP/1.1\r\n", .code("abc")),
            ("GET /callback?error=access_denied&state=s1 HTTP/1.1\r\n", .denied),
            ("GET /callback?code=abc&state=fremd HTTP/1.1\r\n", .ignore),
            ("GET /callback?code=abc HTTP/1.1\r\n", .ignore),
            ("GET /callbackx?code=abc&state=s1 HTTP/1.1\r\n", .ignore),
            ("POST /callback?code=abc&state=s1 HTTP/1.1\r\n", .ignore),
            ("GET /favicon.ico HTTP/1.1\r\n", .ignore),
            ("", .ignore),
        ]
        return cases.filter { read($0.0, state: "s1") != $0.1 }.map { "Spotify: Rückmeldung falsch gelesen: \($0.0.prefix(50))" }
    }
}
