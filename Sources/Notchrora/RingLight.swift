import SwiftUI

/// Das Licht des großen Nordlichts auf der Fläche, in der es sitzt. Nur es wirft Licht: Wo es steht und ob es leuchtet, meldet
/// `LensAurora` nach oben; die Karte (`GlassPiece`) oder die Insel (`IslandSurface`) malt daraus Lichthof und Kante. Das Licht steht still
/// und wird nicht mit jedem Bild des Nordlichts neu gezeichnet.
struct RingLight {
    var center: Anchor<CGPoint>
    var gold: Bool          // braucht dich
    var on: Bool

    struct Key: PreferenceKey {
        static let defaultValue: RingLight? = nil
        static func reduce(value: inout RingLight?, nextValue: () -> RingLight?) { value = value ?? nextValue() }
    }
}

/// Das große Nordlicht in seiner Linse. Platz nimmt nur die Linse ein, der Schein ragt darüber hinaus: So steht das Glas bündig am Rand.
struct LensAurora: View {
    var state: Mascot.State
    var plan: Mascot.Plan? = nil
    /// Im Kurz-Hinweis steigt es erst auf; das Licht auf der Fläche kommt mit ihm.
    var staged = false
    @State private var begun = false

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
                          on: (state == .waiting || state == .working) && (!staged || begun || Theme.calm || StagedMascot.instant))
            }
            .task {
                guard staged else { return }
                try? await Task.sleep(nanoseconds: UInt64(Motion.drawDelay * 1_000_000_000))
                if !Task.isCancelled { begun = true }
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
                lit(layer(Theme.accent, at, g.size), light?.on == true && light?.gold == false)
                lit(layer(Theme.gold, at, g.size), light?.on == true && light?.gold == true)
            }
            .onChange(of: now, initial: true) { _, p in if let p { last = p } }
        }
        .animation(Motion.morph ?? Motion.fade, value: light.map { $0.on ? ($0.gold ? 2 : 1) : 0 } ?? 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Ohne Ring keine Lagen: Leere rechneten bei jedem Bild der Größenänderung mit und kosteten die kleine Insel sichtbare Bilder.
    @ViewBuilder private func lit(_ v: some View, _ on: Bool) -> some View {
        if light != nil, Aurora.live && !Theme.calm { FadeLayer(on: on, content: v) } else { v.opacity(on ? 1 : 0) }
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

/// Stehendes Bild, das der Fensterserver ein- und ausblendet: Von SwiftUI geführt, stand das Licht beim Aufbau des Rings einzelne Bilder still.
private struct FadeLayer<Content: View>: NSViewRepresentable {
    var on: Bool
    var content: Content
    final class Host: NSHostingView<Content> {
        var on = false
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Host {
        let v = Host(rootView: content)
        v.sizingOptions = []; v.safeAreaRegions = []; v.wantsLayer = true
        v.on = on; v.alphaValue = on ? 1 : 0
        return v
    }
    func updateNSView(_ v: Host, context: Context) {
        v.rootView = content
        guard v.on != on else { return }
        v.on = on
        let a = CABasicAnimation(keyPath: "opacity"), to: Double = on ? 1 : 0
        a.fromValue = v.layer?.presentation()?.opacity ?? Float(1 - to); a.toValue = to
        a.duration = 0.7; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        v.alphaValue = to
        v.layer?.add(a, forKey: "light")
    }
    func sizeThatFits(_ p: ProposedViewSize, nsView: Host, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions() }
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
