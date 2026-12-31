import SwiftUI
import AppKit

/// The mascot: northern lights behind a gap in the mountains (a "notch"). They travel all the time, and their light says what Claude is doing: at rest
/// pale and slow · working, bright and quick · with a plan, bright from the left up to the step in work · needs you, golden, swelling and sinking ·
/// done, flaring up once in all colours. Every change is the same drawing in motion (`Motion.morph`), never a swap of pictures, and turns back from
/// where it is at any time. With „Bewegung reduzieren“ one still picture fades into the next (`Motion.fade`).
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
    /// Für den Aufbau einer Karte: wie weit das Licht schon aufgestiegen ist.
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
    /// The last plan: when it ends the dark part fades in, instead of being bright in the next picture.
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
    /// Nur der Schlussmoment braucht je Bild neue Werte. Alles, was dauerhaft läuft, bewegt der Fensterserver (`AuroraLayers`).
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
            sky(time: Probe.time ?? Aurora.moment, flash: f.at, strength: f.strength)
        }
        .animation(Motion.morph, value: state)
        .animation(Motion.morph, value: plan)
        .animation(Motion.morph, value: sea)
        .animation(Motion.build, value: printing)
    }

    /// „Bewegung reduzieren“: je Zustand ein Standbild, das alte blendet ins neue. „Fertig“ zeigt alle Farben so lange, wie das Aufleuchten sonst dauert.
    private var still: some View {
        let sparks = doneSince.map { settled != $0 && (Probe.time ?? Date().timeIntervalSince($0)) < Self.doneDuration } ?? false
        let look = Look(state: state, plan: plan, sea: sea, sparks: sparks)
        return ZStack {
            sky(time: Aurora.moment, flash: sparks ? 0.3 : 0, glint: 0).id(look).transition(.opacity)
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

    private func sky(time: Double, flash: Double, strength: Double = 1, glint: Double = 1) -> Aurora {
        Aurora(size: size, time: time, flash: flash, strength: strength, glint: glint,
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
/// Sonst steht jedes Nordlicht: Was niemand sieht, wird nicht gezeichnet.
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

/// Der Aufbau im Hinweis: Das Nordlicht steigt in einem Zug und gleich in seiner Farbe hinter den Bergen auf.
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
               printing: ready || drawn || Aurora.live ? 1 : 0, building: !ready && Aurora.live)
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

/// Der Lichtpunkt am Ende eines Bogens (Nutzungs-Ringe am Dock): cremefarbener Kern, weicher Hof. `core` und `glow` sind Radien.
func spark(_ g: GraphicsContext, _ p: CGPoint, core: Double, glow: Double, alpha: Double = 1) {
    let s = Gradient(stops: [.init(color: RGB.cream.color(alpha), location: 0), .init(color: RGB.cream.color(alpha), location: core / glow * 0.7),
                             .init(color: RGB.cream.color(alpha * 0.25), location: min(0.95, core / glow * 1.3)), .init(color: RGB.cream.color(0), location: 1)])
    g.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: 2 * glow, height: 2 * glow)),
           with: .radialGradient(s, center: p, startRadius: 0, endRadius: glow))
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
    /// The app icon for the menu bar, in one colour: macOS tints it for a light or dark bar. Two peaks with the gap between them, above it an arc of light.
    static func menuBar() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let range = NSBezierPath()
            for (i, p) in ([(0.5, 16), (5, 8), (8, 13), (10, 13), (13, 7), (17.5, 16)] as [(CGFloat, CGFloat)]).enumerated() {
                let q = NSPoint(x: p.0, y: p.1)
                if i == 0 { range.move(to: q) } else { range.line(to: q) }
            }
            range.close(); range.fill()
            let light = NSBezierPath()
            light.move(to: NSPoint(x: 1.6, y: 4.6))
            light.curve(to: NSPoint(x: 9, y: 6), controlPoint1: NSPoint(x: 4.2, y: 1.6), controlPoint2: NSPoint(x: 6.6, y: 4.2))
            light.curve(to: NSPoint(x: 16.4, y: 3.2), controlPoint1: NSPoint(x: 11.6, y: 7.9), controlPoint2: NSPoint(x: 13.8, y: 6.4))
            light.lineWidth = 1.5; light.lineCapStyle = .round; light.stroke()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Notchbeacon"
        return img
    }

    /// Kontaktbogen (Probebild `ring-sheet`): alle Zustände des Nordlichts, je in 54, 25 (vierfach vergrößert) und 25 pt; ganz unten das
    /// Menüleisten-Symbol in 18 pt auf hell und dunkel.
    struct Sheet: View {
        private struct Cell { var name: String; var sky: (CGFloat) -> Aurora }
        private var cells: [Cell] {
            [Cell(name: "ruht") { Aurora(size: $0, time: 18) },
             Cell(name: L("working")) { Aurora(size: $0, time: 18, work: 1) },
             Cell(name: "2 s später") { Aurora(size: $0, time: 20, work: 1) },
             Cell(name: "Plan 0/5") { Aurora(size: $0, time: 18, work: 1, planned: 1, steps: 5) },
             Cell(name: "Plan 2/5") { Aurora(size: $0, time: 18, work: 1, plan: 0.4, planned: 1, steps: 5) },
             Cell(name: "Plan 17/30") { Aurora(size: $0, time: 18, work: 1, plan: 17 / 30, planned: 1, steps: 30) },
             Cell(name: "braucht dich") { Aurora(size: $0, time: 18, glint: 0, wait: 1) }]
        }
        private var more: [Cell] {
            [Cell(name: "Übergang") { Aurora(size: $0, time: 18, work: 0.6, wait: 0.4) },
             Cell(name: "fertig 0,3 s") { Aurora(size: $0, time: 18, flash: 0.15, lit: 1) },
             Cell(name: "fertig 0,9 s") { Aurora(size: $0, time: 18, flash: 0.45, lit: 1) },
             Cell(name: "danach") { Aurora(size: $0, time: 18, lit: 1) },
             Cell(name: "Aufbau") { Aurora(size: $0, time: 18, work: 1, printing: 0.55) },
             Cell(name: "arbeitet · 95 %") { Aurora(size: $0, time: 18, work: 1, sea: 2) },
             Cell(name: "braucht dich · 95 %") { Aurora(size: $0, time: 18, wait: 1, sea: 2) }]
        }
        private func row(_ list: [Cell]) -> some View {
            HStack(spacing: 8) {
                ForEach(list.indices, id: \.self) { i in
                    VStack(spacing: 12) {
                        list[i].sky(54)
                        list[i].sky(25).scaleEffect(4).frame(width: 110, height: 100)
                        list[i].sky(25)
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
