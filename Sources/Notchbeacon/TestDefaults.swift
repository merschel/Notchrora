import Foundation

/// Settings for the self-test, kept in memory only. A `UserDefaults(suiteName:)` leaves a file in ~/Library/Preferences on every run,
/// even after `removePersistentDomain`: macOS empties it but never deletes it. By 29.12.2026 there were 110 of them.
/// Every way to read and write that the app uses is overridden, so nothing reaches the real settings.
final class TestDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    convenience init() { self.init(suiteName: nil)! }

    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func array(forKey key: String) -> [Any]? { values[key] as? [Any] }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }

    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Double, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Testspeicher: \(what)") } }
        let d = TestDefaults(), key = "testspeicher-probe"
        check(UserDefaults.standard.object(forKey: "AppleLanguages") != nil && d.object(forKey: "AppleLanguages") == nil, "liest die echten Einstellungen")
        d.set(true, forKey: key); check(d.bool(forKey: key) && d.object(forKey: key) as? Bool == true, "verliert einen Schalter")
        d.set(0.6, forKey: key); check(d.object(forKey: key) as? Double == 0.6, "verliert eine Zahl")
        d.set(["a"], forKey: key); check(d.stringArray(forKey: key) == ["a"], "verliert eine Liste")
        check(UserDefaults.standard.object(forKey: key) == nil, "schreibt in die echten Einstellungen")
        d.removeObject(forKey: key); check(d.object(forKey: key) == nil, "löscht nicht")
        return out
    }
}
