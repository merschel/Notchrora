import AppKit
import QuartzCore
import SwiftUI

/// How much room the closed island takes at the notch (Settings → Aussehen).
enum IslandSize: String, CaseIterable {
    /// Text on both sides, 120 pt each.
    case wide
    /// Beacon and one short value, 60 pt each side or a little more.
    case slim
    /// Nothing beside the notch. The state is light below it (`NotchLight`).
    case light

    var title: String {
        switch self {
        case .wide: return "Breit mit Text"
        case .slim: return "Schmal"
        case .light: return "Nur Licht unter dem Notch"
        }
    }

    /// Until 28.12.2026 this was a switch for the slim island (`slimIsland`).
    static func stored(_ d: UserDefaults = .standard) -> IslandSize {
        d.string(forKey: "islandSize").flatMap(IslandSize.init) ?? (d.bool(forKey: "slimIsland") ? .slim : .wide)
    }
}

/// Northern lights: one ray per step of Claude's plan. Finished steps hang down in full length, the running one grows slowly,
/// open ones are only a faint dash at the edge. Pure arithmetic, shared by the painted picture and the layers.
struct Aurora: Equatable {
    var done: Int
    var total: Int
    /// Since when the running step is being worked on.
    var since: Date

    static let full: CGFloat = 22, bud: CGFloat = 4
    /// After `pace` seconds the running ray has 63 % of its way behind it, after two minutes two thirds.
    static let pace = 110.0
    /// More steps than this share a ray, otherwise the rays would be thinner than their soft edges.
    static let most = 20

    enum Part: Equatable { case done, running, open }
    var rays: Int { min(max(total, 1), Self.most) }
    private var perRay: Double { Double(max(total, 1)) / Double(rays) }
    /// Rays already in full length.
    var filled: Int { done >= total ? rays : Int(Double(max(done, 0)) / perRay + 1e-9) }
    func part(_ i: Int) -> Part { i < filled ? .done : i == filled ? .running : .open }

    /// Length of the running ray after `t` seconds in this step.
    func length(after t: Double) -> CGFloat {
        let inside = Double(max(done, 0)) / perRay - Double(filled)
        return Self.bud + (Self.full - Self.bud) * CGFloat(min(1, max(0, inside + (1 - exp(-max(0, t) / Self.pace)) / perRay)))
    }
}

/// What the light below the notch says. Only one thing at a time, in this order of importance.
enum NotchState: Equatable {
    case none, waiting, done(Date), plan(Aurora), working

    static let flash: TimeInterval = 1.9

    @MainActor static func of(_ m: IslandModel, now: Date = Date()) -> NotchState {
        // While the states are being shown (`runTour`), only its own session counts.
        let tour = m.sessions.filter { $0.id == "tour" }, sessions = tour.isEmpty ? m.sessions : tour
        if tour.isEmpty && !m.asks.isEmpty || sessions.contains(where: { $0.status == .waiting }) { return .waiting }
        // Like the wave before: no sign of work while the screen is shared, or if it is switched off.
        guard !m.discreet, m.wave != .off else { return .none }
        if let at = sessions.filter({ $0.status == .done }).compactMap(\.doneAt).max(), (0..<flash).contains(now.timeIntervalSince(at)) { return .done(at) }
        if let s = sessions.first(where: { $0.status == .working && $0.planTotal > 0 }) {
            return .plan(Aurora(done: s.planDone, total: s.planTotal, since: s.planStepAt ?? s.startedAt ?? s.updated))
        }
        return sessions.contains { $0.status == .working } || m.now < m.wavePreviewUntil ? .working : .none
    }

    /// For VoiceOver; the light itself says nothing to it.
    @MainActor static func spoken(_ m: IslandModel) -> String {
        var parts: [String] = []
        if case .recording = m.recState { parts.append("Mitschnitt läuft") }
        switch of(m) {
        case .none: break
        case .waiting:
            let who = m.asks.first?.agent ?? m.sessions.first { $0.status == .waiting }?.agent ?? .claude
            parts.append("\(who.name) braucht dich")
        case .done: parts.append("fertig")
        case .plan(let a):
            let who = TopRow.workingForTrail(m)?.agent ?? .claude
            parts.append(a.done >= a.total ? "\(who.name) arbeitet, alle Schritte erledigt" : "\(who.name) arbeitet, Schritt \(a.done + 1) von \(a.total)")
        case .working: parts.append("\((m.sessions.first { $0.status == .working }?.agent ?? .claude).name) arbeitet")
        }
        return parts.isEmpty ? "Lotse" : parts.joined(separator: ", ")
    }
}

/// The closed island without any width of its own: light at the lower edge of the notch. It hangs over the top of the windows below,
/// translucent and without catching clicks, in the same strip the work wave always used.
struct NotchLight: View {
    @ObservedObject var model: IslandModel

    /// The edge lies at `edge`, below it `Aurora.full` and some air for the swaying.
    static let edge: CGFloat = 3, height: CGFloat = 30
    /// The notch is rounded at the bottom, light starts where its edge is straight.
    static let inset: CGFloat = 9

    var body: some View {
        let state = NotchState.of(model)
        ZStack(alignment: .top) {
            switch state {
            case .none: EmptyView()
            case .working:
                if model.wave == .outline { EmptyView() } else {
                    ZStack(alignment: .top) { Backing(height: 14); WorkWave(style: model.wave).frame(height: 22) }.transition(Motion.follow)
                }
            case .waiting: Curtain(kind: .waiting).transition(.opacity.animation(Motion.fade))
            case .done(let at): Curtain(kind: .done).id(at)
            case .plan(let a): AuroraView(aurora: a).transition(.opacity.animation(Motion.fade))
            }
            // A running recording must never go unnoticed, whatever else is shown.
            if case .recording = model.recState { RecordDot().frame(maxWidth: .infinity, alignment: .trailing).padding(.top, Self.edge + 3) }
        }
        .frame(width: max(0, model.notchWidth - 2 * Self.inset), height: Self.height, alignment: .top)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    struct RecordDot: View {
        var body: some View {
            Circle().fill(RecordTile.red).frame(width: 7, height: 7)
                .background(Circle().fill(.black.opacity(0.55)).padding(-1.5))
        }
    }

    /// Thin soft shadow along the edge: on a white window pale colours would not be seen at all. On dark ones it disappears by itself.
    struct Backing: View {
        var height: CGFloat = 7
        var body: some View {
            LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08), .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: height).padding(.top, NotchLight.edge)
        }
    }

    /// Light hanging down from the edge like a curtain: many veils of different length and strength, each fading out below. A shadow
    /// of the same length lies behind, so the light also stands out on white. `seed` varies the pattern.
    struct Ray: View {
        var colors: [Color]
        var seed = 0
        /// So much of the frame on each side is only room for the soft edge, which flows into the neighbour.
        var margin: CGFloat = 4

        static func noise(_ a: Int, _ b: Int) -> Double { let x = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453; return x - x.rounded(.down) }

        var body: some View {
            Canvas { g, size in
                let inner = size.width - 2 * margin, n = max(1, Int((inner / 5).rounded())), step = inner / CGFloat(n)
                /// A soft veil without a tip: it fades out over its own length `h`.
                func veil(_ c: GraphicsContext, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color, _ k: Double) {
                    c.fill(Path(CGRect(x: x - w / 2, y: -2, width: w, height: h + 2)), with: .linearGradient(
                        Gradient(stops: [.init(color: color.opacity(k), location: 0), .init(color: color.opacity(k * 0.6), location: 0.4),
                                         .init(color: color.opacity(k * 0.2), location: 0.75), .init(color: color.opacity(0), location: 1)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                }
                var dark = g; dark.addFilter(.blur(radius: 2.5))
                veil(dark, size.width / 2, inner, size.height, .black, 0.4)
                // An even wash keeps the ray together, the veils of different length and strength in front make the folds.
                var wash = g; wash.addFilter(.blur(radius: 2))
                var folds = g; folds.addFilter(.blur(radius: 1.3))
                for i in 0..<n {
                    let x = margin + (CGFloat(i) + 0.5) * step, color = Self.tone(colors, n > 1 ? Double(i) / Double(n - 1) : 0)
                    veil(wash, x, step + 0.5, size.height * 0.85, color, 0.5)
                    // The middle one always reaches the full length: the ray must end where its step says.
                    let h = size.height * (i == n / 2 ? 1 : 0.55 + 0.45 * CGFloat(Self.noise(i, seed + 7)))
                    veil(folds, x + CGFloat(Self.noise(i, seed) - 0.5) * step * 0.6, step * (0.35 + 0.4 * CGFloat(Self.noise(i, seed + 5))), h, color, 0.35 + 0.65 * Self.noise(i, seed + 3))
                }
            }
        }

        /// Colour at `at` (0…1) between the given ones.
        static func tone(_ c: [Color], _ at: Double) -> Color {
            guard c.count > 1 else { return c[0] }
            let x = min(1, max(0, at)) * Double(c.count - 1), k = min(Int(x), c.count - 2)
            guard let a = NSColor(c[k]).usingColorSpace(.sRGB), let b = NSColor(c[k + 1]).usingColorSpace(.sRGB) else { return c[0] }
            return Color(nsColor: a.blended(withFraction: x - Double(k), of: b) ?? a)
        }
    }

    /// Bright line right at the edge.
    struct Line: View {
        var colors: [Color]
        var body: some View {
            Capsule().fill(LinearGradient(colors: colors.count > 1 ? colors : colors + colors, startPoint: .leading, endPoint: .trailing)).frame(height: 1.8)
        }
    }

    /// The whole width at once: golden and pulsing while Claude needs you, one flash when it is done.
    struct Curtain: View {
        enum Kind { case waiting, done }
        var kind: Kind
        @ObservedObject private var sight = RingSight.shared
        @State private var over = false

        /// Period of the golden pulse, as in the beacon.
        static let pulse = 2.1

        var body: some View {
            if LightRing.live && !Theme.calm {
                CurtainLayers(kind: kind, running: sight.visible)
            } else {
                Self.picture(kind).opacity(over ? 0 : 1)
                    .onAppear {
                        guard kind == .done, LightRing.live else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + NotchState.flash) { over = true }
                    }
            }
        }

        static func picture(_ kind: Kind) -> some View {
            let colors = kind == .waiting ? [Theme.gold] : Theme.tones.wave
            return ZStack(alignment: .top) {
                Backing()
                Ray(colors: colors, margin: 6).frame(height: kind == .waiting ? 18 : Aurora.full).padding(.top, NotchLight.edge)
                Line(colors: colors).padding(.horizontal, 6).padding(.top, NotchLight.edge - 0.9)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    struct AuroraView: View {
        var aurora: Aurora
        @ObservedObject private var sight = RingSight.shared
        var body: some View {
            if LightRing.live && !Theme.calm {
                AuroraLayers(aurora: aurora, running: sight.visible)
            } else {
                GeometryReader { g in Self.picture(aurora, size: g.size, length: aurora.length(after: Self.elapsed ?? Date().timeIntervalSince(aurora.since))) }
            }
        }

        /// For previews: `LOTSE_STEP_T=60` shows the running ray after a minute.
        private static let elapsed = ProcessInfo.processInfo.environment["LOTSE_STEP_T"].flatMap(Double.init)

        /// Colour of ray `i`: the colours of the scheme spread over the whole width.
        static func color(_ i: Int, of n: Int) -> Color {
            Ray.tone(Theme.tones.wave, n > 1 ? Double(i) / Double(n - 1) : 0)
        }
        /// Rays are wider than their share by `overlap`, so that neighbours flow into each other.
        static func frame(_ i: Int, of n: Int, width: CGFloat) -> CGRect {
            let w = width / CGFloat(n), over = overlap
            return CGRect(x: CGFloat(i) * w - over, y: NotchLight.edge, width: w + 2 * over, height: Aurora.full)
        }
        static let overlap: CGFloat = 5
        static func dash(_ i: Int, of n: Int, width: CGFloat) -> CGRect {
            let w = width / CGFloat(n), gap = min(3, w * 0.25)
            return CGRect(x: CGFloat(i) * w + gap / 2, y: NotchLight.edge - 0.9, width: w - gap, height: 1.8)
        }
        static func strength(_ p: Aurora.Part) -> Double { p == .done ? 1 : p == .running ? 0.95 : 0.3 }
        static func ray(_ i: Int, of n: Int, width: CGFloat) -> Ray { Ray(colors: [color(i, of: n)], seed: i, margin: overlap) }

        static func picture(_ a: Aurora, size: CGSize, length: CGFloat) -> some View {
            let n = a.rays
            return ZStack(alignment: .topLeading) {
                Backing().frame(width: size.width)
                ForEach(0..<n, id: \.self) { i in
                    let r = frame(i, of: n, width: size.width), d = dash(i, of: n, width: size.width), p = a.part(i)
                    if p != .open {
                        ray(i, of: n, width: size.width).frame(width: r.width, height: p == .done ? Aurora.full : length).offset(x: r.minX, y: r.minY)
                    }
                    Line(colors: [color(i, of: n)]).frame(width: d.width).opacity(strength(p)).offset(x: d.minX, y: d.minY)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
    }
}

// MARK: - Layers

/// The moving versions are Core Animation layers: the window server moves them at full frame rate and Lotse draws nothing meanwhile.
/// Their contents are the painted views above, so both look the same.
private struct AuroraLayers: NSViewRepresentable {
    var aurora: Aurora
    var running: Bool
    func makeNSView(context: Context) -> AuroraLayerView { AuroraLayerView() }
    func updateNSView(_ v: AuroraLayerView, context: Context) { v.set(aurora, running: running) }
}

private struct CurtainLayers: NSViewRepresentable {
    var kind: NotchLight.Curtain.Kind
    var running: Bool
    func makeNSView(context: Context) -> CurtainLayerView { CurtainLayerView() }
    func updateNSView(_ v: CurtainLayerView, context: Context) { v.set(kind, running: running) }
}

class NotchLayerView: NSView {
    let root = CALayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(root)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); refresh() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refresh() }

    private func refresh() { if let s = window?.backingScaleFactor, bounds.width > 20 { build(bounds.size, s) } }
    func redo() { refresh() }
    func build(_ size: CGSize, _ scale: CGFloat) {}

    /// Hidden window: stand still. All animations hang on the same clock and go on where they would be.
    func run(_ on: Bool) { if on { root.speed = 1; root.timeOffset = 0 } else { root.speed = 0; root.timeOffset = CACurrentMediaTime() } }

    static func picture<V: View>(_ v: V, _ frame: CGRect, _ scale: CGFloat) -> CALayer {
        let l = CALayer(), r = ImageRenderer(content: v.frame(width: frame.width, height: frame.height))
        r.scale = scale
        l.frame = frame; l.contents = r.cgImage; l.contentsScale = scale
        return l
    }
    static func loop(_ path: String, _ period: Double, _ phase: Double = 0, _ value: (Double) -> Double) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: path), now = CACurrentMediaTime()
        a.values = (0...32).map { value(sin((Double($0) / 32 + phase) * 2 * .pi)) }
        a.duration = period; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.beginTime = now - now.truncatingRemainder(dividingBy: period)
        return a
    }
}

final class AuroraLayerView: NotchLayerView {
    private var aurora: Aurora?, running = true
    private var built: (Aurora, CGSize, CGFloat, Bool)?

    func set(_ a: Aurora, running on: Bool) { aurora = a; running = on; redo() }

    /// Growing takes minutes; one animation carries it, Lotse does not wake up for it.
    static let span = 900.0

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard let a = aurora else { return }
        if let b = built, b == (a, size, scale, running) { return }
        // The ray that was growing until now finishes its way, if only the step has changed.
        let before = built.flatMap { $0.0.total == a.total && $0.0.done < a.done && $0.1 == size ? $0.0 : nil }
        built = (a, size, scale, running)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.frame = CGRect(origin: .zero, size: size)
        typealias V = NotchLight.AuroraView
        let n = a.rays, now = CACurrentMediaTime()
        root.addSublayer(Self.picture(NotchLight.Backing().frame(maxHeight: .infinity, alignment: .top), root.bounds, scale))
        for i in 0..<n {
            let p = a.part(i), color = V.color(i, of: n)
            if p != .open {
                let f = V.frame(i, of: n, width: size.width)
                let sway = CALayer(), ray = Self.picture(V.ray(i, of: n, width: size.width), CGRect(origin: .zero, size: f.size), scale)
                sway.frame = f
                ray.anchorPoint = CGPoint(x: 0.5, y: 0); ray.position = CGPoint(x: f.width / 2, y: 0)
                sway.addSublayer(ray); root.addSublayer(sway)
                // Slow drifting, every ray at its own pace, so that no pattern shows.
                let own = Double(i) * 0.37
                sway.add(Self.loop("position.x", 6.5 + own.truncatingRemainder(dividingBy: 3), own) { f.midX + 1.6 * $0 }, forKey: "sway")
                sway.add(Self.loop("opacity", 4.3 + own.truncatingRemainder(dividingBy: 2), own * 1.7) { 0.84 + 0.16 * $0 }, forKey: "breath")
                if p == .running {
                    let g = CAKeyframeAnimation(keyPath: "transform.scale.y"), steps = 60
                    // Close together at first, where the ray grows fastest.
                    let times = (0...steps).map { pow(Double($0) / Double(steps), 2) }
                    g.values = times.map { Double(a.length(after: $0 * Self.span) / Aurora.full) }
                    g.keyTimes = times.map { NSNumber(value: $0) }
                    g.duration = Self.span; g.fillMode = .both; g.isRemovedOnCompletion = false
                    g.beginTime = now - max(0, Date().timeIntervalSince(a.since))
                    ray.add(g, forKey: "grow")
                } else if let b = before, i >= b.filled {
                    let g = CABasicAnimation(keyPath: "transform.scale.y")
                    g.fromValue = i == b.filled ? Double(b.length(after: Date().timeIntervalSince(b.since)) / Aurora.full) : 0
                    g.toValue = 1; g.duration = 0.7; g.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    ray.add(g, forKey: "finish")
                }
            }
            let line = Self.picture(NotchLight.Line(colors: [color]), V.dash(i, of: n, width: size.width), scale)
            line.opacity = Float(V.strength(p))
            root.addSublayer(line)
        }
        run(running)
    }

    /// For the self-test.
    var tally: (rays: Int, growing: Int) {
        let rays = (root.sublayers ?? []).compactMap { $0.sublayers?.first }
        return (rays.count, rays.filter { $0.animation(forKey: "grow") != nil }.count)
    }
}

final class CurtainLayerView: NotchLayerView {
    private var kind: NotchLight.Curtain.Kind?, running = true
    private var built: (NotchLight.Curtain.Kind, CGSize, CGFloat)?

    func set(_ k: NotchLight.Curtain.Kind, running on: Bool) { kind = k; running = on; redo() }

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard let kind else { return }
        run(running)
        if let b = built, b == (kind, size, scale) { return }
        built = (kind, size, scale)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.frame = CGRect(origin: .zero, size: size)
        let l = Self.picture(NotchLight.Curtain.picture(kind), root.bounds, scale)
        root.addSublayer(l)
        switch kind {
        case .waiting: l.add(Self.loop("opacity", NotchLight.Curtain.pulse) { 0.7 + 0.3 * $0 }, forKey: "pulse")
        case .done:
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 1, 1, 0]; a.keyTimes = [0, 0.16, 0.4, 1]; a.duration = NotchState.flash
            l.opacity = 0
            l.add(a, forKey: "flash")
        }
    }
}

// MARK: - Checks

extension AuroraLayerView {
    /// `--ring-compare`: painted (top) against layers (bottom) on black, four progress values.
    @MainActor static func compare(_ dir: URL) {
        let size = CGSize(width: 167, height: NotchLight.height), scale: CGFloat = 2
        for (done, total, t) in [(0, 5, 30.0), (3, 5, 120), (7, 12, 60), (17, 30, 0)] {
            let a = Aurora(done: done, total: total, since: Date().addingTimeInterval(-t)), v = AuroraLayerView(frame: .zero)
            v.aurora = a; v.build(size, scale)
            let p = ImageRenderer(content: NotchLight.AuroraView.picture(a, size: size, length: a.length(after: t)).background(Color.black)); p.scale = scale
            guard let live = LayerPicture.take(v.root, size, at: CACurrentMediaTime(), scale: scale), let drawn = p.cgImage,
                  let g = CGContext(data: nil, width: drawn.width, height: drawn.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { print("kein Bild: Nordlicht"); continue }
            g.draw(drawn, in: CGRect(x: 0, y: drawn.height, width: drawn.width, height: drawn.height)); g.draw(live, in: CGRect(x: 0, y: 0, width: live.width, height: live.height))
            if let image = g.makeImage() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("nordlicht-\(done)-\(total).png")) }
        }
    }
}

extension NotchLight {
    @MainActor static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Nur Licht: \(what)") } }

        // Setting: the old switch counts until something new is chosen.
        let suite = "local.lotse.selftest.island", d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        defer { d.removePersistentDomain(forName: suite) }
        check(IslandSize.stored(d) == .wide, "Vorgabe ist nicht breit")
        d.set(true, forKey: "slimIsland"); check(IslandSize.stored(d) == .slim, "alte Einstellung „Schmale Insel“ geht verloren")
        d.set("light", forKey: "islandSize"); check(IslandSize.stored(d) == .light, "neue Einstellung gilt nicht")

        // Length of the rays.
        let now = Date()
        func a(_ done: Int, _ total: Int) -> Aurora { Aurora(done: done, total: total, since: now) }
        let r = a(2, 5)
        check((0..<5).map(r.part) == [.done, .done, .running, .open, .open], "falsche Strahlen bei 2 von 5")
        check(r.length(after: 0) == Aurora.bud && abs((r.length(after: 120) - Aurora.bud) / (Aurora.full - Aurora.bud) - 2 / 3) < 0.02 && r.length(after: 1e6) <= Aurora.full, "Strahl wächst falsch")
        check(stride(from: 0.0, to: 900, by: 10).allSatisfy { r.length(after: $0) < r.length(after: $0 + 10) }, "Strahl schrumpft beim Wachsen")
        check(a(5, 5).filled == 5 && a(9, 5).filled == 5 && a(0, 1).part(0) == .running, "Anfang oder Ende eines Plans falsch")
        check(a(29, 30).rays == Aurora.most && a(29, 30).filled == 19 && a(30, 30).filled == 20, "viele Schritte falsch zusammengefasst")
        check((0..<30).allSatisfy { a($0, 30).filled <= a($0 + 1, 30).filled }, "Fortschritt läuft bei vielen Schritten rückwärts")
        var s = ClaudeSession(id: "x", project: "", status: .working, message: "", updated: now)
        s.planTotal = 3; let first = s.planStepAt; s.planTotal = 3
        check(first != nil && s.planStepAt == first, "Beginn eines Schritts wird nicht gemerkt"); usleep(2000)
        s.planDone = 1; check(s.planStepAt! > first!, "neuer Schritt beginnt nicht neu")

        // Which state wins, and what is painted: never anything beside the notch.
        let states: [(String, NotchState?, (IslandModel) -> Void)] = [
            ("ruht", NotchState.none, { $0.sessions = [] }),
            ("arbeitet", .working, { m in m.sessions.removeAll { $0.status != .working }; m.sessions[0].planTotal = 0 }),
            ("Plan", nil, { m in m.sessions.removeAll { $0.status != .working } }),
            ("braucht dich", .waiting, { $0.sessions[0].status = .waiting }),
            ("fertig", nil, { m in m.sessions = [m.sessions[0]]; m.sessions[0].status = .done; m.sessions[0].doneAt = Date() }),
            ("Besprechung", NotchState.none, { m in m.sessions.removeAll { $0.status != .working }; m.inCall = true }),
            ("Anzeige aus", NotchState.none, { m in m.sessions.removeAll { $0.status != .working }; m.wave = .off }),
        ]
        for (name, want, change) in states {
            for recording in [false, true] {
                let m = Demo.build(mode: "compact", notch: true).0
                m.meetingSetting = .auto; m.asks = []; m.wave = .fine
                m.islandSize = .light
                change(m)
                if recording { m.recState = .recording(since: now) }
                let got = NotchState.of(m)
                if let want { check(got == want, "\(name): Zustand \(got)") }
                if name == "Plan" { if case .plan(let p) = got { check(p.done == 2 && p.total == 5, "Plan falsch gelesen") } else { check(false, "Plan nicht erkannt") } }
                if name == "fertig" { if case .done = got {} else { check(false, "Fertig nicht erkannt") } }
                check(NotchState.spoken(m).contains("Mitschnitt") == recording, "\(name): VoiceOver und Mitschnitt")
                check(IslandView.compactWidth(m) == m.notchWidth, "\(name): \(IslandView.compactWidth(m)) pt breit statt \(m.notchWidth)")
                guard let img = LayoutCheck.render(m), let px = LayoutCheck.Pixels(img) else { check(false, "\(name): kein Bild"); continue }
                let left = Int((CGFloat(px.w) - m.notchWidth) / 2), right = px.w - left
                func touched(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = px.rgb(x, y); return r < 250 || g > 5 || b < 250 }
                let beside = (0..<120).reduce(0) { n, y in n + (0..<left).filter { touched($0, y) }.count + (right..<px.w).filter { touched($0, y) }.count }
                check(beside == 0, "\(name)\(recording ? " mit Mitschnitt" : ""): \(beside) Pixel neben dem Notch")
                let below = (Int(m.topInset) + 2..<120).reduce(0) { n, y in n + (left..<right).filter { touched($0, y) }.count }
                check((below > 0) == (got != .none || recording), "\(name): \(below) Pixel unter dem Notch")
                let red = (Int(m.topInset)..<60).contains { y in (left..<right).contains { x in let (r, g, b) = px.rgb(x, y); return r > 240 && (90...140).contains(g) && (85...130).contains(b) } }
                check(red == recording, "\(name): Mitschnitt-Punkt \(red ? "zu viel" : "fehlt")")
            }
        }

        // The layers in a window that never reaches the screen: one ray grows, the others hang.
        let v = AuroraLayerView(frame: CGRect(x: 0, y: 0, width: 167, height: height))
        let win = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 167, height: height), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = v
        v.set(a(2, 5), running: true); check(v.tally == (3, 1), "Lagen bei 2 von 5: \(v.tally)")
        v.set(a(5, 5), running: true); check(v.tally == (5, 0), "Lagen am Ende: \(v.tally)")
        win.contentView = nil; win.close()
        return out
    }
}
