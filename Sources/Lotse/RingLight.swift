import SwiftUI

/// Das Licht des großen Rings auf der Fläche, in der er sitzt. Nur der Ring wirft Licht: Wo er steht und ob er leuchtet, meldet
/// `LensRing` nach oben; die Karte (`GlassPiece`) oder die Insel (`IslandSurface`) malt daraus Lichthof und Kante. Das Licht steht still
/// und wird nicht mit jedem Bild des Rings neu gezeichnet.
struct RingLight {
    var center: Anchor<CGPoint>
    var gold: Bool          // braucht dich
    var on: Bool

    struct Key: PreferenceKey {
        static let defaultValue: RingLight? = nil
        static func reduce(value: inout RingLight?, nextValue: () -> RingLight?) { value = value ?? nextValue() }
    }
}

/// Der große Ring in seiner Linse. Platz nimmt nur die Linse ein, der Schein ragt darüber hinaus: So steht das Glas bündig am Rand.
struct LensRing: View {
    var state: Mascot.State
    var plan: Mascot.Plan? = nil
    /// Im Kurz-Hinweis zeichnet sich der Ring erst; das Licht kommt, wenn er aufleuchtet.
    var staged = false
    @State private var built = false

    static let size: CGFloat = 92
    /// Durchmesser der Linse (0,74 × `size`), auf ganze Punkte aufgerundet.
    static let lens: CGFloat = 69

    var body: some View {
        Color.clear.frame(width: Self.lens, height: Self.lens)
            .overlay {
                Group {
                    if staged { StagedMascot(size: Self.size) { _ in state } } else { Mascot(size: Self.size, state: state, plan: plan) }
                }
                .fixedSize()
                .opacity(LayoutProbe.active ? 0 : 1)       // Messbild: der Schein außerhalb der Linse ist kein Inhalt
            }
            .background { if LayoutProbe.active { Circle().fill(LayoutProbe.card) } }
            .anchorPreference(key: RingLight.Key.self, value: .center) {
                RingLight(center: $0, gold: state == .waiting,
                          on: (state == .waiting || state == .working) && (!staged || built || Theme.calm || StagedMascot.instant))
            }
            .task {
                guard staged else { return }
                try? await Task.sleep(nanoseconds: 1_000_000_000)      // so lange baut sich `StagedMascot` auf
                if !Task.isCancelled { built = true }
            }
    }
}

/// Malt das Licht: als Lichthof (Fläche) oder als Kante. Zwei feste Lagen, Akzent und Gold, blenden mit dem Ring über; geht das Licht
/// aus, klingt es an seiner letzten Stelle aus.
struct RingGlow<S: InsettableShape>: View {
    enum Part { case hof(Double, reach: CGFloat), edge }
    var light: RingLight?
    var shape: S
    var part: Part
    @State private var last: CGPoint?

    var body: some View {
        GeometryReader { g in
            let now = light.map { g[$0.center] }
            let at = now ?? last ?? .zero
            ZStack {
                layer(Theme.accent, at, g.size).opacity(light?.on == true && light?.gold == false ? 1 : 0)
                layer(Theme.gold, at, g.size).opacity(light?.on == true && light?.gold == true ? 1 : 0)
            }
            .onChange(of: now, initial: true) { _, p in if let p { last = p } }
        }
        .animation(Motion.morph ?? Motion.fade, value: light.map { $0.on ? ($0.gold ? 2 : 1) : 0 } ?? 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func layer(_ color: Color, _ p: CGPoint, _ size: CGSize) -> some View {
        let at = UnitPoint(x: p.x / max(size.width, 1), y: p.y / max(size.height, 1))
        switch part {
        case .hof(let strength, let reach):
            shape.fill(RadialGradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(0.11), location: 0.25),
                                              .init(color: color.opacity(0.03), location: 0.60), .init(color: color.opacity(0), location: 1)],
                                      center: at, startRadius: 0, endRadius: reach))
        case .edge:
            shape.strokeBorder(RadialGradient(colors: [color.opacity(0.5), color.opacity(0)], center: at, startRadius: 0, endRadius: 230), lineWidth: 1)
        }
    }
}

/// Lichtkante einer Karte: oben links am hellsten, gegenüber halb so hell, die beiden anderen Ecken fast dunkel. Die Stützstellen
/// zeigen auf die echten Ecken, deshalb rechnet sie mit der Größe der Karte.
struct CardEdge<S: InsettableShape>: View {
    var shape: S
    var bright: Double, far: Double
    var body: some View {
        GeometryReader { g in
            let a = Double(atan2(g.size.height, g.size.width)) / (2 * .pi), dark = 0.06, seam = (dark + far) / 2
            shape.strokeBorder(AngularGradient(stops: [(0, seam), (a, far), (0.5 - a, dark), (0.5 + a, bright), (1 - a, dark), (1, seam)]
                .map { .init(color: .white.opacity($0.1), location: $0.0) }, center: .center), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}
