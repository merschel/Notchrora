import AppKit
import SwiftUI

/// Bewegung an einem Ort (nach den Animations-Grundsätzen von Glide Studio): eine Kurve für Öffnen und Inhaltswechsel,
/// sofortiges Feedback beim Drücken, und „Bewegung reduzieren“ an einer Stelle statt in jeder Ansicht.
enum Motion {
    /// macOS-Einstellung „Bewegung reduzieren“ (Bedienungshilfen → Anzeige). Für Tests: `LOTSE_REDUCE_MOTION=1`.
    static var reduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || forced
    }
    private static let forced = ProcessInfo.processInfo.environment["LOTSE_REDUCE_MOTION"] == "1"

    /// Öffnen per Hover und Inhaltswechsel (Reiter, Karten, Woche): gleichmäßig, in beide Richtungen gleich.
    static let duration: TimeInterval = 0.35
    static let ease = Animation.easeInOut(duration: duration)

    /// Kleines, das an seinen neuen Platz gleitet (Griff des Lautstärkereglers). Mit „Bewegung reduzieren“ springt es.
    static var small: Animation? { reduced ? nil : .easeOut(duration: 0.2) }

    /// Zustandswechsel des Leuchtfeuers (`Mascot`): dieselbe Form in Bewegung, jederzeit umkehrbar. Mit „Bewegung reduzieren“ blendet
    /// `Mascot` stattdessen in 0,2 s von Standbild zu Standbild (`fade`).
    static var morph: Animation? { reduced ? nil : .easeInOut(duration: 0.7) }

    /// Aufbau des Rings im Hinweis: wartet, bis die Insel fast steht, und zeichnet sich dann in einem Zug.
    static let drawDelay: TimeInterval = 0.28, draw: TimeInterval = 0.65
    static var build: Animation? { reduced ? nil : .easeInOut(duration: draw).delay(drawDelay) }

    /// Ein Umlauf des Lichtpunkts um die Linse von Mail und Kopfhörer (`LensOrbit`), beginnt wie der Ring nach `drawDelay`.
    static let orbit: TimeInterval = 0.8

    /// Kleines, das an seinem Platz ein- oder ausblendet; bleibt auch mit „Bewegung reduzieren“.
    static let fadeTime: TimeInterval = 0.2
    static let fade = Animation.easeOut(duration: fadeTime)

    /// Bildrate des Bildschirms, auf dem die Insel steht.
    static var displayRate: Double { Double(max(30, NSScreen.main?.maximumFramesPerSecond ?? 60)) }
    /// Abstand für `TimelineView`, wenn etwas Langsames nicht jedes Bild braucht: ein ganzer Teil des Bildschirmtakts nahe an `fps`.
    /// 20 oder 30 Bilder/s auf 50 Hz wechseln zwischen zwei und drei Bildern Abstand, das sieht man als Ruckeln.
    static func evenInterval(_ fps: Double) -> TimeInterval { (max(1, (displayRate / fps).rounded(.down)) - 0.1) / displayRate }
    /// Tempo nahe an `points` je Sekunde, bei dem in jedem n-ten Bild genau ein Pixel (oder in jedem Bild n Pixel) vergeht.
    static func evenSpeed(_ points: Double) -> Double {
        let perFrame = points * Double(NSScreen.main?.backingScaleFactor ?? 2) / displayRate
        if perFrame >= 1 { return points / perFrame * perFrame.rounded() }
        let n = (1 / perFrame).rounded(.down), fast = 1 / n, slow = 1 / (n + 1)
        return points / perFrame * (fast - perFrame < perFrame - slow ? fast : slow)
    }

    /// Drücken: Der Knopf gibt sofort nach (0,96) und federt beim Loslassen zurück, beides in 0,1 s.
    static let pressScale: CGFloat = 0.96
    static let pressDuration: TimeInterval = 0.1

    /// Größenänderung (Insel, Lippe). Mit „Bewegung reduzieren“ springt die Größe, die Fläche blendet nur ein (`ReducedFade`).
    static func size(_ a: Animation) -> Animation? { reduced ? nil : a }
    /// Inhaltswechsel bei offener Insel. Mit „Bewegung reduzieren“ ohne Wachsen, nur die Übergänge blenden.
    static var content: Animation? { reduced ? nil : ease }

    /// Inhalt eines Kurz-Hinweises: kommt mit der aufgehenden Form und steht nach 0,35 s ganz da. `step` staffelt die Zeilen um je 30 ms.
    static func arrive(_ step: Int = 0) -> Animation { .easeInOut(duration: 0.25).delay(0.03 * Double(min(step, 3))) }
    /// Das Alte geht an seinem Platz, bevor `swap` das Neue bringt.
    static let leaveTime: TimeInterval = 0.1
    static let leave = Animation.easeOut(duration: leaveTime)
    /// Kopfzeile wechselt zwischen Ruhe-Pille und Kurz-Hinweis: Das Alte ist weg, bevor das Neue kommt – nie zwei Texte übereinander.
    static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.2).delay(leaveTime)),
                                               removal: .opacity.animation(leave))

    /// Text, Laufzeit und Leuchtlinie der kleinen Insel: kommen, sobald sie Platz hat, und sind weg, bevor etwas über sie wandert.
    /// Mit „Bewegung reduzieren“ springt die Pille, deshalb geht das Alte im selben Bild.
    static var follow: AnyTransition {
        reduced ? .asymmetric(insertion: .opacity.animation(fade), removal: .identity)
            : .asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.2).delay(0.18)), removal: .opacity.animation(.easeOut(duration: 0.06)))
    }

    /// Zeile, die oben aufklappt (Woche, Vorhersage): rutscht herein, mit „Bewegung reduzieren“ nur Einblenden.
    static var reveal: AnyTransition {
        reduced ? .opacity.animation(ease) : .opacity.combined(with: .move(edge: .top))
    }
    /// Neuer Reiter: steht sofort da; mit „Bewegung reduzieren“ blendet er ein, weil die Fläche nicht mitwächst.
    static var tabInsertion: AnyTransition { reduced ? .opacity.animation(ease) : .identity }
}

/// Mit „Bewegung reduzieren“: Ändert sich `value` (Insel auf/zu, Lippe auf/zu), springt die Form und die Fläche blendet
/// in `Motion.duration` ein – statt zu wachsen oder zu federn. Ohne die Einstellung tut der Modifier nichts.
struct ReducedFade<V: Equatable>: ViewModifier {
    var value: V
    /// Höhe des schwarzen Streifens der Ruhe-Pille, der beim Blenden stehen bleibt: So ist die Insel nie ganz weg.
    var strip: CGFloat = 0, radius: CGFloat = 0
    @State private var shown: Double = 1
    @State private var turn = 0
    @State private var hold = false
    func body(content: Content) -> some View {
        content
            .opacity(shown)
            .background(alignment: .top) { if hold, strip > 0 { NotchShape(bottomRadius: radius).fill(.black).frame(height: strip) } }
            .onChange(of: value) { _, _ in
                guard Motion.reduced else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = 0; hold = true }; turn += 1
                DispatchQueue.main.async { withAnimation(Motion.ease) { shown = 1 } }
                let mine = turn
                DispatchQueue.main.asyncAfter(deadline: .now() + Motion.duration + 0.05) { if turn == mine { hold = false } }
            }
    }
}

/// Gedrückt: etwas kleiner (`Motion.pressScale`), mit „Bewegung reduzieren“ nur etwas blasser.
struct Pressed: ViewModifier {
    var pressed: Bool
    var scale: CGFloat = Motion.pressScale
    func body(content: Content) -> some View {
        let still = Motion.reduced
        content
            .scaleEffect(pressed && !still ? scale : 1)
            .opacity(pressed ? 0.75 : 1)
            .animation(.easeOut(duration: Motion.pressDuration), value: pressed)
    }
}

/// Gemeinsamer Stil für Knöpfe ohne eigene Fläche (Musik-Tasten, Dock-Kacheln, Chips): drückt sich kurz ein.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(Pressed(pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
}
