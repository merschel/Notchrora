import SwiftUI
import AppKit

/// Notchbeacon's beacon: a lighthouse. Its lamp says what Claude is doing: at rest it is off · working, two beams circle around the tower ·
/// needs you, the tower turns golden and waves run outwards · done, the light fans out once in all colours, then the lamp stays on. With a plan
/// the floors light up from below, one per step. Every change is the same drawing in motion (`Motion.morph`), never a swap of pictures, and turns
/// back from where it is at any time. With „Bewegung reduzieren“ one still picture fades into the next (`Motion.fade`).
struct Mascot: View {
    enum State: Equatable { case working, waiting, idle, done(since: Date) }
    struct Plan: Equatable {
        var done, total: Int
        /// Anteil erledigter Schritte (0…1).
        var share: Double { min(1, max(0, Double(done) / Double(max(total, 1)))) }
    }
    var size: CGFloat = 44
    var state: State = .idle
    /// nil = kein Plan.
    var plan: Plan? = nil
    /// Für den Aufbau einer Karte: Anteil des schon gezeichneten Turms.
    var printing: Double = 1
    var building = false
    /// VoiceOver liest den Zustand vor. Aus, wo der Text daneben dasselbe sagt.
    var spoken = false
    /// Der Date-Wert, dessen Schlussmoment schon gelaufen ist.
    @SwiftUI.State private var settled: Date?
    /// Der letzte Schlussmoment und wann er abgebrochen wurde: So klingt er beim Wechsel aus, statt zu verschwinden.
    @SwiftUI.State private var lastDone: Date?
    @SwiftUI.State private var leftDone: Date?
    /// Ein abgebrochener Schlussmoment braucht noch Bilder, bis er ausgeklungen ist.
    @SwiftUI.State private var coasting = false
    /// The last plan: when it ends its floors fade together, instead of being gone in the next picture.
    @SwiftUI.State private var held: Plan?
    @ObservedObject private var sight = RingSight.shared
    @Environment(\.sea) private var sea
    @Environment(\.agent) private var agent

    /// Dauer des Schlussmoments bei „fertig“.
    static let doneDuration: TimeInterval = 1.9
    /// Etwas länger als das Ausklingen in `flash`.
    private static let coastDuration: TimeInterval = 0.5

    static func plan(_ s: ClaudeSession?) -> Plan? {
        guard let s, s.status == .working, s.planTotal > 0 else { return nil }
        return Plan(done: s.planDone, total: s.planTotal)
    }

    private var doneSince: Date? { if case .done(let since) = state { return since } else { return nil } }
    /// Nur der Schlussmoment braucht je Bild neue Werte. Alles, was dauerhaft läuft, bewegt der Fensterserver (`LighthouseLayers`).
    private var flashing: Bool {
        if Theme.calm || Probe.time != nil || !sight.visible { return false }
        if coasting { return true }
        guard let since = doneSince else { return false }
        return settled != since && Date().timeIntervalSince(since) < Self.doneDuration
    }

    var body: some View {
        Group { if Theme.calm { still } else { live } }
            .frame(width: size, height: size)
            .onChange(of: state) { old, _ in
                if case .done(let since) = old { leftDone = Date(); coasting = settled != since && !Theme.calm } else { coasting = false }
            }
            .onChange(of: plan, initial: true) { _, new in if let new { held = new } }
            .task(id: state) {
                var left = Self.coastDuration
                if let since = doneSince {
                    lastDone = since; leftDone = nil
                    left = Self.doneDuration - Date().timeIntervalSince(since)
                }
                if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
                guard !Task.isCancelled else { return }
                if let since = doneSince { settled = since }
                coasting = false
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(label + (sea == 0 ? "" : sea == 1 ? L(", more than 80 percent of the 5-hour limit used") : L(", more than 95 percent of the 5-hour limit used")))
            .accessibilityHidden(!spoken)
    }

    private var live: some View {
        TimelineView(.animation(paused: !flashing)) { ctx in
            let f = flash(ctx.date)
            tower(time: Probe.time ?? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000), flash: f.at, strength: f.strength)
        }
        .animation(Motion.morph, value: state)
        .animation(Motion.morph, value: plan)
        .animation(Motion.morph, value: sea)
        .animation(Motion.build, value: printing)
    }

    /// „Bewegung reduzieren“: je Zustand ein Standbild, das alte blendet ins neue. „Fertig“ zeigt den Fächer so lange, wie er sonst dauert.
    private var still: some View {
        let sparks = doneSince.map { settled != $0 && (Probe.time ?? Date().timeIntervalSince($0)) < Self.doneDuration } ?? false
        let look = Look(state: state, plan: plan, sea: sea, sparks: sparks)
        return ZStack {
            tower(time: 0.8, flash: sparks ? 0.3 : 0, glint: 0).id(look).transition(.opacity)
        }
        .animation(Motion.fade, value: look)
    }

    private struct Look: Hashable {
        var kind: Int, done, total, sea: Int, sparks: Bool
        init(state: State, plan: Plan?, sea: Int, sparks: Bool) {
            switch state { case .working: kind = 1; case .waiting: kind = 2; case .done: kind = 3; case .idle: kind = 0 }
            done = plan?.done ?? -1; total = plan?.total ?? -1
            self.sea = sea; self.sparks = sparks
        }
    }

    private func tower(time: Double, flash: Double, strength: Double = 1, glint: Double = 1) -> Lighthouse {
        Lighthouse(size: size, time: time, flash: flash, strength: strength, glint: glint,
                  work: state == .working ? 1 : 0, wait: state == .waiting ? 1 : 0, sea: Double(sea),
                  plan: (plan ?? held)?.share ?? 0, planned: plan == nil ? 0 : 1, printing: printing, lit: doneSince == nil ? 0 : 1, steps: (plan ?? held)?.total ?? 0, building: building, running: sight.visible)
    }

    /// Fortschritt des Schlussmoments (0…1, 0 = keiner) und seine Stärke: Bricht ihn ein neuer Zustand ab, klingt er in 0,4 s aus.
    private func flash(_ now: Date) -> (at: Double, strength: Double) {
        guard let since = doneSince ?? lastDone, settled != since else { return (0, 1) }
        let k = (Probe.time ?? now.timeIntervalSince(since)) / Self.doneDuration
        let strength = doneSince != nil ? 1 : 1 - smooth(0, 0.4, now.timeIntervalSince(leftDone ?? now))
        return (k > 0 && k < 1 ? k : 0, strength)
    }

    private var label: String {
        switch state {
        case .working:
            guard let plan else { return L("\(agent.name) is working") }
            return L("\(agent.name) is working, step \(min(plan.done + 1, plan.total)) of \(plan.total)")
        case .waiting: return agent.needsYou
        case .idle: return L("\(agent.name) is ready")
        case .done: return agent.finished
        }
    }
}

/// Ob das Insel-Fenster gerade zu sehen ist (nicht in Vollbild-Spaces, bei gesperrtem oder schlafendem Bildschirm).
/// Sonst stehen alle Leuchtfeuer: Was niemand sieht, wird nicht gezeichnet.
final class RingSight: ObservableObject {
    static let shared = RingSight()
    @Published private(set) var visible = true
    private var observer: NSObjectProtocol?

    func watch(_ window: NSWindow) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self, weak window] _ in
            guard let self, let window else { return }
            let now = window.occlusionState.contains(.visible)
            if now != self.visible { self.visible = now }
        }
    }
}

/// Der Aufbau im Hinweis: Der Turm wächst in einem Zug und gleich in seiner Farbe, dann geht seine Lampe an.
struct StagedMascot: View {
    var size: CGFloat
    /// Der Zustand; bekommt den Zeitpunkt, zu dem der Aufbau fertig ist.
    var then: (Date) -> Mascot.State
    @State private var start = Date()
    @State private var drawn = false
    /// Für Probebilder: sofort fertig zeigen.
    static var instant = false

    var body: some View {
        let ready = Theme.calm || Self.instant
        Mascot(size: size, state: then(ready ? start : start.addingTimeInterval(Motion.drawDelay + Motion.draw)),
               printing: ready || drawn || Lighthouse.live ? 1 : 0, building: !ready && Lighthouse.live)
            .onAppear { drawn = true }
    }
}

// MARK: - Zeichnung

struct RGB {
    var r, g, b: Double
    static let cream = RGB(r: 1, g: 0.975, b: 0.93), gold = RGB(r: 0.95, g: 0.80, b: 0.60)
    static let yellow = RGB(r: 1, g: 0.80, b: 0.25), red = RGB(r: 1, g: 0.36, b: 0.28)
    static var accent: RGB {
        let c = NSColor(Theme.accent).usingColorSpace(.sRGB) ?? .white
        return RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
    func mix(_ o: RGB, _ k: Double) -> RGB {
        let k = min(1, max(0, k))
        return RGB(r: r + (o.r - r) * k, g: g + (o.g - g) * k, b: b + (o.b - b) * k)
    }
    func cg(_ a: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: min(1, max(0, a))) }
    func color(_ a: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: min(1, max(0, a))) }
}

/// Graustufen für Verläufe und Masken. Mit festen Typen, weil ältere Swift-6-Compiler sie in `colors = […].map { CGColor(…) }` nicht herleiten.
func grays(_ alphas: [Double], white: Double = 0) -> [CGColor] { alphas.map { CGColor(gray: white, alpha: $0) } }
func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
func bump(_ x: Double, _ a: Double, _ b: Double, _ c: Double) -> Double { smooth(a, b, x) * (1 - smooth(b, c, x)) }

/// Der Lichtpunkt am Ende eines Bogens (Nutzungs-Ringe am Dock) und die Lampe, wenn ein Strahl auf dich zeigt:
/// cremefarbener Kern, weicher Hof. `core` und `glow` sind Radien.
func spark(_ g: GraphicsContext, _ p: CGPoint, core: Double, glow: Double, alpha: Double = 1) {
    let s = Gradient(stops: [.init(color: RGB.cream.color(alpha), location: 0), .init(color: RGB.cream.color(alpha), location: core / glow * 0.7),
                             .init(color: RGB.cream.color(alpha * 0.25), location: min(0.95, core / glow * 1.3)), .init(color: RGB.cream.color(0), location: 1)])
    g.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: 2 * glow, height: 2 * glow)),
           with: .radialGradient(s, center: p, startRadius: 0, endRadius: glow))
}

/// Measures, colours and strengths of the lighthouse from its controls: one calculation for the painted one (`Lighthouse`) and the living one
/// (`LighthouseLayers`).
struct LighthouseLook {
    let u: Double, small: Bool
    /// While it is being built up, all light comes with the tower (0…1).
    let here: Double
    /// Last moment of „fertig“: how bright the fan of colours shines and how far it has opened.
    let fan: Double, open: Double
    /// Lit lamp: working, waiting, or just done.
    let on: Double
    let tone: RGB, shade: RGB, lampTone: RGB, power: Double
    /// Opacity of the tower and its lamp.
    let tower: Double, lamp: Double
    /// Turning beams, and how far the plan shows in the tower.
    let beams: Double, floors: Double
    /// Glow around the lamp: at the lowest point of its breath, and how much the peak adds.
    let haloLow: Double, haloSwing: Double
    let warn: RGB, storm: Double
    let share: Double, count: Int

    // Shape, in points from the top left. All edges lie on half points: at 25 pt every blurred one would show.
    let middle: Double, lampAt: CGPoint, lampBox: CGRect
    private let top: Double, foot: Double, half: (top: Double, foot: Double)
    private let deck: CGRect, eaves: (x: Double, y: Double, high: Double)

    /// One turn of the light, in seconds.
    static let turn = 3.6
    /// Half the opening of a beam (radians), and the places its brightness is given at.
    static let spread = 0.38
    static let places = (0...72).map { Double($0) / 72 }

    init(_ r: Lighthouse) {
        u = Double(r.size) / 2; small = r.size < Lighthouse.lensFrom
        here = smooth(0.35, 1, r.printing)
        fan = (r.flash > 0 ? bump(r.flash, 0, 0.22, 1) * r.strength : 0) * here
        open = 0.35 + 0.65 * smooth(0, 0.45, r.flash)
        on = min(1, max(max(r.work, r.wait), max(r.lit, fan)))
        tone = RGB.accent.mix(.gold, r.wait)
        shade = RGB.cream.mix(tone, mix(0.22, 0.95, r.wait))
        lampTone = RGB(r: 1, g: 1, b: 1).mix(RGB(r: 1, g: 0.95, b: 0.80), r.wait)
        power = (0.55 + 0.25 * r.work + 0.75 * r.wait + 0.9 * fan) * here
        tower = mix(0.5, 1, on); lamp = mix(0.22, 1, on * here)
        beams = r.work * (1 - r.wait) * (1 - fan) * here
        floors = r.planned * r.work * (1 - r.wait)
        haloLow = mix(0.5 * max(r.work, 0.7 * r.lit), 0.55, r.wait) * here
        haloSwing = 0.35 * r.wait * here
        // „Braucht dich“ hat Vorrang: Die Warnung tritt zurück.
        warn = RGB.yellow.mix(.red, r.sea - 1); storm = min(1, max(0, r.sea)) * (1 - 0.7 * r.wait) * here
        share = min(1, max(0, r.plan))

        // In parts of the lens or of the whole surface, from its middle; then onto half points.
        let k = (small ? 2.0 : 1.48) * u / 100, c = u
        func at(_ v: Double) -> Double { ((c + (v - 50) * k) * 2).rounded() / 2 }
        func wide(_ v: Double) -> Double { max(0.5, (v * k * 2).rounded() / 2) }
        let floor = at(small ? 41 : 43), thick = max(1, wide(small ? 5 : 4)), gap = small ? 0.5 : max(0.5, wide(1.6))
        let lampHigh = wide(small ? 14 : 11.5), lampHalf = wide(small ? 9 : 6.8), roofHalf = wide(small ? 14 : 10)
        middle = c
        deck = CGRect(x: c - wide(small ? 18 : 12.5), y: floor, width: 2 * wide(small ? 18 : 12.5), height: thick)
        lampBox = CGRect(x: c - lampHalf, y: floor - lampHigh, width: 2 * lampHalf, height: lampHigh)
        lampAt = CGPoint(x: c, y: floor - lampHigh / 2)
        eaves = (roofHalf, floor - lampHigh - gap, roofHalf * 1.35)
        top = floor + thick + gap; foot = at(small ? 93 : 85)
        half = (wide(small ? 11.5 : 7.8), wide(small ? 18 : 12.8))
        // As many floors as the plan has steps, as long as each is high enough to be told apart. Otherwise the tower fills without them.
        count = r.steps > 0 && (foot - top) / Double(r.steps) >= (small ? 2.2 : 2.5) ? r.steps : 0
    }

    var roof: CGPath {
        let p = CGMutablePath(), x = eaves.x, y = eaves.y
        p.move(to: CGPoint(x: middle - x, y: y))
        p.addCurve(to: CGPoint(x: middle + x, y: y), control1: CGPoint(x: middle - x * 0.8, y: y - eaves.high), control2: CGPoint(x: middle + x * 0.8, y: y - eaves.high))
        p.closeSubpath()
        return p
    }
    var gallery: CGPath { CGPath(rect: deck, transform: nil) }
    /// Slice of the tower between two heights (0 at the foot, 1 at the top).
    private func slice(_ a: Double, _ b: Double) -> CGPath {
        func edge(_ h: Double) -> (y: Double, x: Double) { (mix(foot, top, h), mix(half.foot, half.top, h)) }
        let (low, high) = (edge(a), edge(b)), p = CGMutablePath()
        p.addLines(between: [CGPoint(x: middle - low.x, y: low.y), CGPoint(x: middle + low.x, y: low.y), CGPoint(x: middle + high.x, y: high.y), CGPoint(x: middle - high.x, y: high.y)])
        p.closeSubpath()
        return p
    }
    static let most = 12
    /// The tower in pieces with their opacity: the whole one, and over it the floors of the plan. On top of each other they give exactly the mixture.
    var pieces: [(path: CGPath, alpha: Double)] {
        var out = [(slice(0, 1), 1 - floors)]
        guard floors > 0.005 else { return out }
        // Done, in work, still to do.
        if count > 0 {
            let gap = (small ? 0.5 : 1) / (foot - top), high = (1 - gap * Double(count - 1)) / Double(count)
            for i in 0..<count {
                let from = Double(i) * (high + gap), done = min(1, max(0, share * Double(count) - Double(i))), next = min(1, max(0, share * Double(count) - Double(i) + 1))
                out.append((slice(from, from + high), mix(mix(0.22, 0.48, next), 1, done)))
            }
        } else {
            if share > 0.002 { out.append((slice(0, share), 1)) }
            if share < 0.998 { out.append((slice(share, 1), 0.28)) }
        }
        return out
    }

    // MARK: Light

    /// How far light reaches from the lamp: beams to the side, waves and the fan up to the edge above.
    var reach: Double { (small ? 0.98 : 0.70) * u }
    var above: Double { small ? lampAt.y : lampAt.y - 0.26 * u - 0.5 }
    /// Glow around the lamp up to `above`.
    func haloStops(_ strength: Double) -> [(color: RGB, alpha: Double, at: Double)] {
        (0...6).map { i in let x = Double(i) / 6; return (tone, strength * pow(1 - x, 1.8), x) }
    }
    /// Brightness of a beam around the lamp (0 at the right, clockwise): soft towards its edges.
    static func beam(_ at: Double) -> Double { let a = abs(at > 0.5 ? at - 1 : at) * 2 * .pi; return a >= spread ? 0 : pow(cos(a / spread * .pi / 2), 1.3) }
    /// The same along its length.
    var beamFade: [(alpha: Double, at: Double)] { [(1, 0), (1, 0.3), (0.8, 0.55), (0.4, 0.8), (0, 1)] }
    /// The two beams run around the tower like those of a real one, seen from the side: `x` and `y` stretch them, towards the viewer they are wider
    /// and brighter. `part` 0…1 of a turn.
    static func swing(_ part: Double, back: Bool) -> (x: Double, y: Double, alpha: Double) {
        let a = (part + (back ? 0.5 : 0)) * 2 * .pi, near = sin(a)
        return (cos(a), 1 + 0.5 * near, (0.8 + 0.2 * near) * smooth(0.05, 0.35, abs(cos(a))))
    }
    /// The lamp flares up when a beam points at the viewer; that is twice a turn.
    static func flare(_ part: Double) -> Double { pow(abs(sin(part * 2 * .pi)), 10) }

    /// Colours of the fan at „fertig“ around the lamp, as rays; dark below the horizon.
    static let fanColors: [(color: RGB, alpha: Double)] = {
        let tones = [Activity.write, .read, .run, .web].map { a -> RGB in
            let c = NSColor(a.tones[0]).usingColorSpace(.sRGB) ?? .white
            return RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
        }
        return (0...144).map { i in
            // From straight right clockwise; left is 0.5, up 0.75. The rays stand between 0.44 and 1.06.
            let at = Double(i) / 144, way = ((at < 0.25 ? at + 1 : at) - 0.44) / 0.62
            guard way >= 0, way <= 1 else { return (tones[0], 0) }
            let x = way * 3, n = min(2, Int(x)), ray = pow(0.5 + 0.5 * cos((way * 12 - 0.5) * 2 * .pi + .pi), 1.4)
            return (tones[n].mix(tones[n + 1], x - Double(n)), (0.3 + 0.7 * ray) * smooth(0, 0.06, way) * (1 - smooth(0.94, 1, way)))
        }
    }()
    var fanFade: [(alpha: Double, at: Double)] { [(1, 0), (1, 0.55), (0.6, 0.8), (0, 1)] }

    /// „Braucht dich“: a wave leaves the lamp, becoming slower, thinner and paler. `p` 0…1 of its way.
    func wave(_ p: Double) -> (r: Double, width: Double, alpha: Double) {
        let thick = max(small ? 0.10 * u : 0.04 * u, 1), from = (small ? 0.24 : 0.16) * u, width = thick * (1 - 0.5 * p)
        return (from + (above - width / 2 - from) * (1 - (1 - p) * (1 - p)), width, 0.9 * pow(1 - p, 1.1) * smooth(0, 0.08, p))
    }

    /// Limit nearly used up: a glow behind the small tower, a ring of light at the edge of the lens.
    var warnBox: CGRect { small ? CGRect(x: middle - 0.86 * u, y: u * 0.30, width: 1.72 * u, height: 1.7 * u) : CGRect(x: 0, y: 0, width: 2 * u, height: 2 * u) }
    var warnStops: [(alpha: Double, at: Double)] {
        (small ? [(0.95, 0), (0.85, 0.35), (0.35, 0.68), (0, 1)] : [(0, 0), (0, 0.44), (0.28, 0.6), (0.85, 0.72), (0.42, 0.79), (0, 0.98)]).map { ($0.0 * storm, $0.1) }
    }
    static let rim: [(Double, Double)] = [(0, 0.20), (0.125, 0.80), (0.25, 0.20), (0.5, 0.18), (0.625, 0.95), (0.75, 0.20), (1, 0.20)]
}

/// All states as continuous controls: SwiftUI leads them softly to their goal.
struct Lighthouse: View, Animatable {
    var size: CGFloat
    var time: Double = 0
    var flash: Double = 0
    /// Strength of the last moment (dies away if a new state cuts it off).
    var strength: Double = 1
    /// 0 in a still picture: the beams then stand to both sides, and there is one wave.
    var glint: Double = 1
    var work: Double = 0
    var wait: Double = 0
    var sea: Double = 0
    var plan: Double = 0
    var planned: Double = 0
    /// Building up: how much of the tower stands already. Its light comes last.
    var printing: Double = 1
    /// The lamp stays on after „fertig“.
    var lit: Double = 0
    /// Steps of the plan, one floor each.
    var steps = 0
    /// New in the window the tower is built up. The layers do that themselves (`LighthouseView.addBuild`); `printing` is 1 already.
    var building = false
    /// Off where nobody sees the island.
    var running = true
    /// In the window it runs as layers (`LighthouseLayers`). Preview pictures and „Bewegung reduzieren“ paint it, there it stands still.
    nonisolated(unsafe) static var live = false

    typealias Pair = AnimatablePair
    var animatableData: Pair<Pair<Pair<Double, Double>, Pair<Double, Double>>, Pair<Pair<Double, Double>, Double>> {
        get { .init(.init(.init(work, wait), .init(sea, plan)), .init(.init(planned, printing), lit)) }
        set {
            work = newValue.first.first.first; wait = newValue.first.first.second
            sea = newValue.first.second.first; plan = newValue.first.second.second
            planned = newValue.second.first.first; printing = newValue.second.first.second; lit = newValue.second.second
        }
    }

    /// Ab dieser Größe sitzt das Licht in einer Glaslinse; darunter bleibt nur das Licht.
    static let lensFrom: CGFloat = 42
    /// Umlauf einer Welle bei „braucht dich“; die zweite folgt um die halbe Zeit versetzt.
    static let wavePeriod = 2.1
    /// Weiches Ende beim Aufbau, Anteil der Höhe.
    static let tip = 0.12

    var body: some View {
        Group {
            if Self.live && !Theme.calm { LighthouseLayers(tower: self, running: running).allowsHitTesting(false) } else { Canvas { ctx, sz in draw(ctx, sz) } }
        }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private func circle(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

    private func draw(_ base: GraphicsContext, _ sz: CGSize) {
        let k = LighthouseLook(self), u = k.u, at = k.lampAt
        if !k.small { Self.glass(base, CGPoint(x: u, y: u), u, k.tone, k.power) }

        if k.storm > 0.01 {
            var g = base; let b = k.warnBox
            g.translateBy(x: b.midX, y: b.midY); g.scaleBy(x: b.width / 2, y: b.height / 2)
            g.fill(circle(.zero, 1), with: .radialGradient(Gradient(stops: k.warnStops.map { .init(color: k.warn.color($0.alpha), location: $0.at) }), center: .zero, startRadius: 0, endRadius: 1))
        }

        // Glow of the lamp, breathing in time with the waves.
        let halo = k.haloLow + k.haloSwing * (0.5 + 0.5 * cos(time / Self.wavePeriod * 4 * .pi) * glint)
        if halo > 0.01 {
            base.fill(circle(at, k.above), with: .radialGradient(Gradient(stops: k.haloStops(halo).map { .init(color: $0.color.color($0.alpha), location: $0.at) }), center: at, startRadius: 0, endRadius: k.above))
        }
        if wait > 0.01 {
            let t = time / Self.wavePeriod
            for p in glint > 0 ? [t, t + 0.5].map({ $0 - $0.rounded(.down) }) : [0.35] {
                let w = k.wave(p)
                base.stroke(circle(at, w.r), with: .color(RGB.gold.mix(.cream, 0.25).color(w.alpha * wait)), lineWidth: w.width)
            }
        }
        /// Light around the lamp: brightness by direction, times brightness by distance.
        func shine(_ g: GraphicsContext, _ r: Double, _ around: [Gradient.Stop], _ fade: [(alpha: Double, at: Double)], _ alpha: Double) {
            var g = g; g.opacity = alpha
            g.drawLayer { l in
                l.fill(circle(.zero, r), with: .conicGradient(Gradient(stops: around), center: .zero))
                l.blendMode = .destinationIn
                l.fill(circle(.zero, r * 1.2), with: .radialGradient(Gradient(stops: fade.map { .init(color: .black.opacity($0.alpha), location: $0.at) }), center: .zero, startRadius: 0, endRadius: r))
            }
        }
        let part = glint > 0 ? (time / LighthouseLook.turn).truncatingRemainder(dividingBy: 1) : 0.04
        if k.beams > 0.01 {
            let color = RGB.cream.mix(k.tone, 0.35), stops = LighthouseLook.places.map { Gradient.Stop(color: color.color(LighthouseLook.beam($0)), location: $0) }
            for back in [false, true] {
                let s = LighthouseLook.swing(part, back: back)
                guard s.alpha > 0.005 else { continue }
                var g = base; g.translateBy(x: at.x, y: at.y); g.scaleBy(x: s.x, y: s.y)
                shine(g, k.reach, stops, k.beamFade, k.beams * s.alpha)
            }
        }
        if k.fan > 0.01 {
            var g = base; g.translateBy(x: at.x, y: at.y); g.scaleBy(x: k.open, y: k.open)
            let c = LighthouseLook.fanColors
            shine(g, k.above, c.indices.map { .init(color: c[$0].color.color(c[$0].alpha), location: Double($0) / Double(c.count - 1)) }, k.fanFade, k.fan)
        }

        base.drawLayer { g in
            // The opacity belongs to the tower as a whole, its pieces lie on top of each other.
            var whole = g
            whole.opacity = k.tower
            whole.drawLayer { w in
                for p in k.pieces where p.alpha > 0.004 { w.fill(Path(p.path), with: .color(k.shade.color(p.alpha))) }
                w.fill(Path(k.gallery), with: .color(k.shade.color())); w.fill(Path(k.roof), with: .color(k.shade.color()))
            }
            g.fill(Path(k.lampBox), with: .color(k.lampTone.color(k.lamp)))
            guard printing < 1 else { return }
            // Built up from the foot, with a soft end.
            let end = printing * (1 + Self.tip), h = Double(size)
            g.blendMode = .destinationIn
            g.fill(Path(CGRect(x: 0, y: 0, width: h, height: h)), with: .linearGradient(Gradient(stops: (0...30).map { i in
                let x = Double(i) / 30; return .init(color: .black.opacity(min(1, max(0, (end - x) / Self.tip))), location: x)
            }), startPoint: CGPoint(x: 0, y: h), endPoint: .zero))
        }
        let flare = k.beams * LighthouseLook.flare(part)
        if flare > 0.01 { spark(base, at, core: u * (k.small ? 0.2 : 0.11), glow: u * (k.small ? 0.52 : 0.34), alpha: flare) }
    }

    /// Glaslinse mit doppelter Kante, oben links und unten rechts am hellsten. `LensIcon` fasst damit auch Mail.
    static func glass(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ tone: RGB, _ power: Double) {
        let r = 0.74 * u
        func ring(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        func rim(_ a: Double) -> GraphicsContext.Shading {
            return .conicGradient(Gradient(stops: LighthouseLook.rim.map { .init(color: RGB.cream.color($0.1 * a), location: $0.0) }), center: c)
        }
        g.fill(ring(r), with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.03), location: 0), .init(color: .white.opacity(0.05), location: 0.7),
                                                                    .init(color: tone.color(0.10 + 0.08 * power), location: 1)]), center: c, startRadius: 0, endRadius: r))
        g.stroke(ring(r - 0.5), with: rim(0.85), lineWidth: max(0.75, u * 0.022))
        g.stroke(ring(r - u * 0.075), with: rim(0.22), lineWidth: max(0.5, u * 0.025))
    }
}

// MARK: - Plan

/// Planschritte als Leiste: ein Abschnitt je Schritt, erledigte leuchten, der laufende glimmt.
/// Wird es zu eng für einzelne Abschnitte, bleibt eine durchgehende Leiste.
struct PlanTrack: View {
    var done: Int
    var total: Int
    var thickness: CGFloat = 3

    var body: some View {
        PlanBar(progress: Double(min(max(done, 0), max(total, 1))), total: max(total, 1), thickness: thickness)
            .animation(Motion.content, value: done)
            .frame(height: thickness)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Step \(min(done + 1, max(total, 1))) of \(total)"))
    }
}

private struct PlanBar: View, Animatable {
    var progress: Double
    var total: Int
    var thickness: CGFloat
    var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        Canvas { g, sz in
            let split = sz.width / CGFloat(total) >= 6
            let n = split ? total : 1, gap: CGFloat = split ? 2 : 0
            let w = (sz.width - gap * CGFloat(n - 1)) / CGFloat(n)
            let p = split ? progress : progress / Double(total)
            func bar(_ x: CGFloat, _ w: CGFloat, _ c: Color) {
                guard w > 0.2 else { return }
                g.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: sz.height), cornerRadius: min(w, sz.height) / 2), with: .color(c))
            }
            for i in 0..<n {
                let x = CGFloat(i) * (w + gap), full = min(1, max(0, p - Double(i)))
                let current = split && Double(i) <= p && p < Double(i + 1)
                bar(x, w, current ? Theme.accent.opacity(0.42) : Color.white.opacity(0.18))
                if !split, progress < Double(total) { bar(x, w * CGFloat((progress + 1) / Double(total)), Theme.accent.opacity(0.42)) }
                bar(x, w * CGFloat(full), Theme.accent)
            }
        }
    }
}

// MARK: - Symbole

enum BeaconSymbol {
    /// The lighthouse of the app icon for the menu bar, in one colour: macOS tints it for a light or dark bar. The lamp shines in short rays,
    /// without them the tower looks like a chess piece. Every straight edge lies on a whole point, so it is sharp without Retina too.
    static func menuBar() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let roof = NSBezierPath()
            roof.move(to: NSPoint(x: 6, y: 3))
            roof.curve(to: NSPoint(x: 12, y: 3), controlPoint1: NSPoint(x: 6.6, y: 0.1), controlPoint2: NSPoint(x: 11.4, y: 0.1))
            roof.close(); roof.fill()
            NSRect(x: 7, y: 4, width: 4, height: 3).fill()      // lamp
            NSRect(x: 5, y: 7, width: 8, height: 1).fill()      // gallery
            let tower = NSBezierPath()
            tower.move(to: NSPoint(x: 7, y: 9)); tower.line(to: NSPoint(x: 11, y: 9)); tower.line(to: NSPoint(x: 12, y: 17)); tower.line(to: NSPoint(x: 6, y: 17))
            tower.close(); tower.fill()
            let rays = NSBezierPath()
            for side: CGFloat in [-1, 1] {
                for (from, to) in [((5.6, 5.5), (7.9, 5.5)), ((5.2, 2.9), (7.2, 1.7)), ((5.2, 8.1), (7.2, 9.3))] as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
                    rays.move(to: NSPoint(x: 9 + side * from.0, y: from.1)); rays.line(to: NSPoint(x: 9 + side * to.0, y: to.1))
                }
            }
            rays.lineWidth = 1.2; rays.lineCapStyle = .round; rays.stroke()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Notchbeacon"
        return img
    }

    /// Kontaktbogen (Probebild `ring-sheet`): alle Zustände des Leuchtturms, je in 54, 25 (vierfach vergrößert) und 25 pt; ganz unten das
    /// Menüleisten-Symbol in 18 pt auf hell und dunkel.
    struct Sheet: View {
        private struct Cell { var name: String; var tower: (CGFloat) -> Lighthouse }
        private var cells: [Cell] {
            [Cell(name: "ruht") { Lighthouse(size: $0) },
             Cell(name: L("working")) { Lighthouse(size: $0, time: 0.25, work: 1) },
             Cell(name: "auf dich zu") { Lighthouse(size: $0, time: 0.9, work: 1) },
             Cell(name: "Plan 0/5") { Lighthouse(size: $0, time: 0.25, work: 1, planned: 1, steps: 5) },
             Cell(name: "Plan 2/5") { Lighthouse(size: $0, time: 1.5, work: 1, plan: 0.4, planned: 1, steps: 5) },
             Cell(name: "Plan 17/30") { Lighthouse(size: $0, time: 0.25, work: 1, plan: 17 / 30, planned: 1, steps: 30) },
             Cell(name: "braucht dich") { Lighthouse(size: $0, time: 2.7, wait: 1) }]
        }
        private var more: [Cell] {
            [Cell(name: "Übergang") { Lighthouse(size: $0, time: 0.25, work: 0.6, wait: 0.4) },
             Cell(name: "fertig 0,3 s") { Lighthouse(size: $0, flash: 0.15, lit: 1) },
             Cell(name: "fertig 0,9 s") { Lighthouse(size: $0, flash: 0.45, lit: 1) },
             Cell(name: "danach") { Lighthouse(size: $0, lit: 1) },
             Cell(name: "Aufbau") { Lighthouse(size: $0, printing: 0.55) },
             Cell(name: "arbeitet · 95 %") { Lighthouse(size: $0, time: 0.25, work: 1, sea: 2) },
             Cell(name: "braucht dich · 95 %") { Lighthouse(size: $0, time: 2.7, wait: 1, sea: 2) }]
        }
        private func row(_ list: [Cell]) -> some View {
            HStack(spacing: 8) {
                ForEach(list.indices, id: \.self) { i in
                    VStack(spacing: 12) {
                        list[i].tower(54)
                        list[i].tower(25).scaleEffect(4).frame(width: 110, height: 100)
                        list[i].tower(25)
                        Text(list[i].name).font(.system(size: 11)).foregroundStyle(.white)
                    }
                }
            }
        }
        var body: some View {
            VStack(spacing: 24) {
                row(cells)
                row(more)
                HStack(spacing: 0) {
                    ForEach([true, false], id: \.self) { light in
                        HStack(spacing: 24) {
                            Image(nsImage: BeaconSymbol.menuBar()).renderingMode(.template)
                            Image(nsImage: BeaconSymbol.menuBar()).renderingMode(.template).resizable().frame(width: 72, height: 72)
                        }
                        .foregroundStyle(light ? Color.black : Color.white)
                        .padding(16).background(light ? Color(white: 0.93) : Color(white: 0.13))
                    }
                }
            }
            .padding(16).background(Color.black)
        }
    }
}
