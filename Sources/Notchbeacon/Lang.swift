import AppKit

/// The language of the interface. The code holds every text once, in English: `L("Later")`. The translations live in
/// `Resources/<language>.lproj/Localizable.strings` (plurals in `Localizable.stringsdict`), so another language is another folder.
/// What has no translation appears in English. How to add one: `docs/translating.md`; `scripts/check-translations.py` finds what is missing.
/// The log, the tests and the keys Notchbeacon searches for stay as they are and never go through `L`.
enum Lang {
    /// Setting: a language code, or empty for "same as the system".
    static let key = "language"
    static var saved: String {
        let s = UserDefaults.standard.string(forKey: key) ?? ""
        return available.contains(s) ? s : ""
    }
    /// The choice Notchbeacon is running with. It holds until it quits, otherwise two languages would be mixed on screen.
    static let savedAtStart = saved
    static let code = decide(override: ProcessInfo.processInfo.environment["BEACON_LANG"], installed: installed, saved: savedAtStart,
                             system: Locale.preferredLanguages, available: available)

    /// Dates and weekdays. English the British way: day before month, 24 hours like everywhere in Notchbeacon.
    static let locale = Locale(identifier: ["en": "en_GB", "de": "de_DE"][code] ?? code)

    /// What calls are transcribed in unless chosen otherwise: German or English, the two the settings offer.
    static var speech: String { code == "de" ? "de-DE" : "en-US" }

    /// The languages there are, by their folders; English needs none.
    static let available: [String] = {
        let found = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return ["en"] + found.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.filter { $0 != "en" }.sorted()
    }()
    /// A language by its own name: „Deutsch“, „Русский“.
    static func name(_ code: String) -> String {
        let own = Locale(identifier: code), n = own.localizedString(forLanguageCode: code) ?? code
        return n.prefix(1).uppercased(with: own) + n.dropFirst()
    }

    /// In the app its resources; previews and self-test run from the folder of the repository.
    private static let folder: URL = {
        let app = Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")
        return FileManager.default.fileExists(atPath: app.appendingPathComponent("en.lproj").path) ? app : URL(fileURLWithPath: "Resources")
    }()
    private static func bundle(_ code: String) -> Bundle? { Bundle(url: folder.appendingPathComponent("\(code).lproj")) }
    private static let mine = bundle(code), english = bundle("en")

    /// Self-test and previews from the build folder are German whatever the Mac is set to (GitHub's are English); `BEACON_LANG=en` changes that.
    private static var installed: Bool {
        Bundle.main.bundlePath.hasSuffix("Applications/Notchbeacon.app") && !CommandLine.arguments.contains("--selftest")
    }

    static func decide(override: String?, installed: Bool, saved: String, system: [String], available: [String]) -> String {
        if let o = override, available.contains(o) { return o }
        guard installed else { return "de" }
        if available.contains(saved) { return saved }
        for s in system {
            if let l = s.lowercased().split(separator: "-").first.map(String.init), available.contains(l) { return l }
        }
        return "en"
    }

    fileprivate static func text(_ p: Phrase) -> String {
        let key = p.key, none = "\u{0}"
        var t = mine?.localizedString(forKey: key, value: none, table: nil) ?? none
        if t == none { t = english?.localizedString(forKey: key, value: none, table: nil) ?? none }
        if t == none { t = key.range(of: "##", options: .backwards).map { String(key[..<$0.lowerBound]) } ?? key }
        return p.args.isEmpty ? t : String(format: t, locale: locale, arguments: p.args)
    }

    /// Sample data of the previews and expected values of the self-test. No translator needs to see them, other languages show the English.
    static func sample(_ de: String, _ en: String) -> String { code == "de" ? de : en }

    /// For the self-test: the exact wording is only written down for German and English. In other languages there has to be a text.
    static func says(_ got: String, _ de: String, _ en: String) -> Bool { ["de", "en"].contains(code) ? got == sample(de, en) : !got.isEmpty }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Sprache: " + what) } }
        let all = ["en", "de", "ru"]
        func pick(_ system: [String], saved: String = "", override: String? = nil, installed: Bool = true) -> String {
            decide(override: override, installed: installed, saved: saved, system: system, available: all)
        }
        check(pick(["de-DE"]) == "de" && pick(["de-AT", "en-US"]) == "de", "deutscher Mac zeigt nicht Deutsch")
        check(pick(["ru-RU"]) == "ru", "russischer Mac zeigt nicht Russisch")
        check(pick(["fr-FR", "de-DE"]) == "de" && pick(["fr-FR"]) == "en" && pick([]) == "en", "Ersatzsprache falsch")
        check(pick(["en-US"], saved: "de") == "de" && pick(["de-DE"], saved: "en") == "en", "gewählte Sprache gilt nicht")
        check(pick(["de-DE"], saved: "xx") == "de", "unbekannte Wahl gilt")
        check(pick(["en-US"], installed: false) == "de" && pick(["de-DE"], override: "en", installed: false) == "en", "Testfassung in falscher Sprache")
        check(available.contains("de") && mine != nil && english != nil, "Sprachdateien fehlen (Selbsttest aus dem Ordner des Repos starten)")
        // The key alone, with inserts, with a percent sign, with a context that nobody may see, and without a translation.
        check(L("Later") == sample("Später", "Later") || !["de", "en"].contains(code), "Text nicht übersetzt: \(L("Later"))")
        check(Phrase("a \("b") 5% \(count: 2)").key == "a %@ 5%% %lld" && Phrase("5%").key == "5%", "Schlüssel falsch gebildet")
        check(L("no such text, \("x") 5%##test") == "no such text, x 5%", "Text ohne Übersetzung: \(L("no such text, \("x") 5%##test"))")
        check(!["de", "en", "ru"].contains(code) || L("\(count: 1) sessions") != L("\(count: 2) sessions").replacingOccurrences(of: "2", with: "1"), "Mehrzahl gilt nicht: \(L("\(count: 1) sessions"))")
        if code == "ru" { check([1, 2, 5, 11, 21].map { L("\(count: $0) sessions") } == ["1 сессия", "2 сессии", "5 сессий", "11 сессий", "21 сессия"], "russische Mehrzahl") }
        check(name("de") == "Deutsch" && name("ru") == "Русский" && name("tr") == "Türkçe", "Name der Sprache")
        return out
    }
}

/// A text in English with its inserts. The key in the language files has `%@` for `\(x)` and `%lld` for `\(count: n)`.
struct Phrase: ExpressibleByStringInterpolation {
    var key = "", args: [CVarArg] = []

    init(stringLiteral value: String) { key = value }
    init(stringInterpolation s: StringInterpolation) {
        // With inserts the text is a format, so a percent sign of its own is doubled there.
        key = s.parts.map { $0.insert || s.args.isEmpty ? $0.text : $0.text.replacingOccurrences(of: "%", with: "%%") }.joined()
        args = s.args
    }

    struct StringInterpolation: StringInterpolationProtocol {
        fileprivate var parts: [(text: String, insert: Bool)] = [], args: [CVarArg] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { if !s.isEmpty { parts.append((s, false)) } }
        mutating func appendInterpolation<T>(_ value: T) { parts.append(("%@", true)); args.append("\(value)") }
        /// A number that decides about the form of the word next to it: 1 file, 2 files. In other languages there are more than two forms.
        mutating func appendInterpolation(count n: Int) { parts.append(("%lld", true)); args.append(n) }
    }
}

/// The text in the language of the interface. Write whole sentences, never pieces to be put together: the order of words differs.
/// `L("Play##island")`: what follows `##` is never shown, it tells apart two texts that are the same in English only.
func L(_ text: Phrase) -> String { Lang.text(text) }

/// Quits Notchbeacon and starts it again.
enum Relaunch {
    @MainActor static func now() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open '\(Bundle.main.bundlePath)'"]
        try? p.run()
        NSApp.terminate(nil)
    }
}
