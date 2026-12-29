import SwiftUI

/// Rechnet nach, ob jede Schrift der offenen Musik-Lippe vor reinem Weiß lesbar bleibt (Kontrast nach WCAG). Teil von `--selftest`.
/// Bewacht Tönung und Schriftfarben (`LipInk`). Das Systemglas lässt sich ohne Bildschirm nicht zeichnen, sein Ton steht deshalb als
/// Messwert hier: Ändert macOS das Glas, merkt das nur eine neue Messung (`BEACON_FILM_BACK=weiss … --ring-film lippe-tausch`).
enum LipContrast {
    static let least = 5.0
    /// Glas der offenen Lippe ohne Tönung vor reinem Weiß (0…1), gemessen am 26.12.2026 am fertigen Bild.
    static func glassOnWhite(_ mode: ColorScheme) -> Double { (mode == .dark ? 198.0 : 235.0) / 255 }

    typealias RGB = SIMD3<Double>

    static func luminance(_ c: RGB) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.x) + 0.7152 * lin(c.y) + 0.0722 * lin(c.z)
    }
    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let l = [luminance(a), luminance(b)].sorted()
        return (l[1] + 0.05) / (l[0] + 0.05)
    }
    /// Farbe über einem Grund, wie sie im Menü steht (immer dunkler Modus).
    static func over(_ ground: RGB, _ color: Color) -> RGB {
        var env = EnvironmentValues(); env.colorScheme = .dark
        let r = color.resolve(in: env), a = Double(r.opacity)
        return RGB(Double(r.red), Double(r.green), Double(r.blue)) * a + ground * (1 - a)
    }
    static func ratio(_ ink: Color, on ground: RGB) -> Double { ratio(over(ground, ink), ground) }

    static func ground(_ mode: ColorScheme) -> RGB { RGB(repeating: glassOnWhite(mode) * (1 - LipInk.tint(mode))) }

    static func selfTest() -> [String] {
        var bad: [String] = []
        for mode in [ColorScheme.dark, .light] {
            let ground = Self.ground(mode), name = mode == .dark ? "dunkler Modus" : "heller Modus", button = over(ground, DockInk.raised), lit = over(ground, LipInk.lit)
            var all: [(String, Double)] = [("Titel", ratio(LipInk.title, on: ground)), ("Nebentext", ratio(LipInk.second, on: ground)),
                                           ("Knopf", ratio(LipInk.button, on: button))]
            for p in Palette.allCases {
                all += [("Knopf unter der Maus, \(p.rawValue)", ratio(p.tones.onLight, on: lit)),
                        ("Hinweis, \(p.rawValue)", ratio(LipInk.accent(p.tones, or: LipInk.title), on: ground)),
                        ("Gelandet, \(p.rawValue)", ratio(LipInk.accent(p.tones, or: LipInk.second), on: ground))]
            }
            for (what, r) in all where r < least { bad.append(String(format: "Musik-Lippe, %@: %@ hat vor Weiß %.2f : 1 statt mindestens %.1f", name, what, r, least)) }
            if ratio(DockInk.secondary, on: ground) >= least { bad.append("Musik-Lippe, \(name): Gegenprobe zum Kontrast schlägt nicht an") }
        }
        // Bekannte Werte: Schwarz auf Weiß und ein mittleres Grau.
        if abs(ratio(RGB(repeating: 1), RGB(repeating: 0)) - 21) > 0.01 || abs(ratio(RGB(repeating: 1), RGB(repeating: 119.0 / 255)) - 4.48) > 0.01 {
            bad.append("Musik-Lippe: Kontrastrechnung stimmt nicht")
        }
        return bad
    }
}
