import AppKit
import QuartzCore
import SwiftUI

/// How much room the closed island takes at the notch (Settings → Aussehen).
enum IslandSize: String, CaseIterable {
    /// Text on both sides, 120 pt each.
    case wide
    /// Beacon and one short value, 60 pt each side or a little more.
    case slim
    /// No island at all. The state is translucent light around the notch (`NotchLight`).
    case light

    var title: String {
        switch self {
        case .wide: return "Breit mit Text"
        case .slim: return "Schmal"
        case .light: return "Nur Licht am Notch"
        }
    }

    /// Until 28.12.2026 this was a switch for the slim island (`slimIsland`).
    static func stored(_ d: UserDefaults = .standard) -> IslandSize {
        d.string(forKey: "islandSize").flatMap(IslandSize.init) ?? (d.bool(forKey: "slimIsland") ? .slim : .wide)
    }
}

/// What Claude is doing right now, read from the kind of its last tool call. It decides the colour of the light at the notch.
enum Activity: String, CaseIterable {
    case read, write, run, web

    static func of(_ tool: String) -> Activity? {
        switch tool {
        case "Read", "Grep", "Glob", "LSP", "NotebookRead": return .read
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return .write
        case "WebSearch", "WebFetch": return .web
        // Bookkeeping of Claude itself is no work of its own; the colour stays.
        case "", "TodoWrite", "ToolSearch", "AskUserQuestion", "ExitPlanMode", "EnterPlanMode", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet": return nil
        default:
            guard tool.hasPrefix("mcp__") else { return .run }
            if tool.hasPrefix("mcp__ccd_") || tool.hasSuffix("update_plan") { return nil }
            return ["browser", "chrome"].contains { tool.lowercased().contains($0) } ? .web : .run
        }
    }

    var said: String {
        switch self {
        case .read: return "liest"
        case .write: return "schreibt"
        case .run: return "führt etwas aus"
        case .web: return "ist im Internet"
        }
    }
    var tones: [Color] { (LightColor(rawValue: rawValue) ?? .think).tones }
    /// Thinking, or nothing known yet.
    static var thinking: [Color] { LightColor.think.tones }
}

/// Colours of the light at the notch, one per state; every one can be chosen (Settings → Aussehen). „Fertig“ shows the four of the work together.
enum LightColor: String, CaseIterable {
    case read, write, run, web, think, need

    var title: String {
        switch self {
        case .read: return "Claude liest"
        case .write: return "Claude schreibt"
        case .run: return "führt etwas aus"
        case .web: return "ist im Internet"
        case .think: return "denkt nach"
        case .need: return "braucht dich"
        }
    }
    /// The state that shows this colour, for trying it out.
    var state: NotchState { self == .need ? .waiting : .working(Activity(rawValue: rawValue)) }

    /// Two neighbouring tones each, the light changes between them along the edge. As supplied no yellow or red: those are warnings.
    var usual: [Color] {
        switch self {
        case .read: return [Color(red: 0.25, green: 0.58, blue: 1), Color(red: 0.30, green: 0.80, blue: 1)]
        case .write: return [Color(red: 0.18, green: 0.88, blue: 0.48), Color(red: 0.50, green: 0.96, blue: 0.42)]
        case .run: return [Color(red: 0.55, green: 0.40, blue: 1), Color(red: 0.74, green: 0.52, blue: 1)]
        case .web: return [Color(red: 1, green: 0.36, blue: 0.70), Color(red: 1, green: 0.55, blue: 0.86)]
        case .think: return [Color(red: 0.80, green: 0.88, blue: 0.96), Color(red: 0.94, green: 0.96, blue: 1)]
        case .need: return [Theme.gold, Color(red: 1, green: 0.74, blue: 0.36)]
        }
    }

    /// Chosen colours as „RRGGBB“. The model writes them (`IslandModel.lightColors`), everything that draws reads them here.
    nonisolated(unsafe) static var chosen: [String: String] = stored()
    static let key = "lightColors"
    static func stored(_ d: UserDefaults = .standard) -> [String: String] {
        (d.dictionary(forKey: key) as? [String: String] ?? [:]).filter { LightColor(rawValue: $0.key) != nil && color($0.value) != nil }
    }

    var tones: [Color] {
        guard let c = Self.chosen[rawValue].flatMap(Self.color) else { return usual }
        // The neighbour of a chosen colour: a little further round the colour wheel and lighter, like the supplied pairs.
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return [Color(nsColor: c), Color(nsColor: NSColor(hue: (h + 0.05).truncatingRemainder(dividingBy: 1), saturation: s * 0.82, brightness: min(1, b * 1.1 + 0.04), alpha: 1))]
    }
    /// As text on the black of the island: dark colours are lightened until they can be read.
    var ink: Color {
        guard let c = NSColor(tones[0]).usingColorSpace(.sRGB) else { return tones[0] }
        let light = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return light >= 0.5 ? tones[0] : Color(nsColor: c.blended(withFraction: (0.5 - light) / (1 - light), of: .white) ?? c)
    }

    static func hex(_ c: Color) -> String? {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return nil }
        func part(_ x: CGFloat) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "%02X%02X%02X", part(n.redComponent), part(n.greenComponent), part(n.blueComponent))
    }
    static func color(_ hex: String) -> NSColor? {
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

/// Claude's plan as light that wanders around the notch: the edge is divided into one piece per step, beginning at the top left. What is
/// finished shines strongly, the rest faintly. Pure arithmetic, shared by the painted picture and the layers.
struct PlanSteps: Equatable {
    var done: Int
    var total: Int
    /// Since when the running step is being worked on.
    var since: Date

    /// More steps than this share a piece, otherwise the pieces would be hardly longer than the gaps.
    static let most = 24
    /// Between two pieces.
    static let gap: CGFloat = 3
    /// After `pace` seconds the running piece has 63 % of its way behind it, after two minutes two thirds.
    static let pace = 110.0

    enum Part: Equatable { case done, running, open }
    var count: Int { min(max(total, 1), Self.most) }
    private var perPiece: Double { Double(max(total, 1)) / Double(count) }
    /// Pieces already finished.
    var filled: Int { done >= total ? count : Int(Double(max(done, 0)) / perPiece + 1e-9) }
    func part(_ i: Int) -> Part { i < filled ? .done : i == filled ? .running : .open }

    /// How much of the running piece is lit after `t` seconds in this step (0…1). Never quite full: that means finished.
    func fill(after t: Double) -> Double {
        let inside = Double(max(done, 0)) / perPiece - Double(filled)
        return 0.1 + 0.75 * min(1, max(0, inside + (1 - exp(-max(0, t) / Self.pace)) / perPiece))
    }

    /// Where piece `i` of `n` lies on the edge.
    static func piece(_ i: Int, of n: Int, _ edge: NotchEdge) -> ClosedRange<CGFloat> {
        let w = (edge.length - edge.spare) / CGFloat(n)
        return CGFloat(i) * w + (i == 0 ? 0 : gap / 2)...(i == n - 1 && edge.spare == 0 ? edge.length : CGFloat(i + 1) * w - gap / 2)
    }
    /// So many of the pieces are finished.
    struct Share: Hashable { var done: Int; var of: Int }
    var share: Share { Share(done: filled, of: count) }

    @MainActor static func of(_ m: IslandModel) -> PlanSteps? {
        guard !m.discreet, m.wave != .off else { return nil }
        let tour = m.sessions.filter { $0.id == "tour" }, sessions = tour.isEmpty ? m.sessions : tour
        guard let s = sessions.first(where: { $0.status == .working && $0.planTotal > 0 }) ?? sessions.first(where: { $0.status == .waiting && $0.planTotal > 0 }) else { return nil }
        return PlanSteps(done: s.planDone, total: s.planTotal, since: s.planStepAt ?? s.startedAt ?? s.updated)
    }
}

/// What the light at the notch says. Only one thing at a time, in this order of importance.
enum NotchState: Equatable {
    /// `stays`: nothing else is running, so the light waits until it has been seen.
    case none, waiting, done(Date, stays: Bool), working(Activity?)

    static let flash: TimeInterval = 1.9
    /// So long „fertig“ keeps shining, if the pointer does not come to the notch before.
    static let glow: TimeInterval = 60

    @MainActor static func of(_ m: IslandModel, now: Date = Date()) -> NotchState {
        // While the states are being shown (`runTour`), only its own session counts.
        let tour = m.sessions.filter { $0.id == "tour" }, sessions = tour.isEmpty ? m.sessions : tour
        if tour.isEmpty && !m.asks.isEmpty || sessions.contains(where: { $0.status == .waiting }) { return .waiting }
        // Like the wave before: no sign of work while the screen is shared, or if it is switched off.
        guard !m.discreet, m.wave != .off else { return .none }
        // A colour just chosen in the settings is shown for a moment, even while Claude works.
        if let p = m.colorPreview { return p.state }
        if let at = sessions.filter({ $0.status == .done }).compactMap(\.doneAt).max() {
            let t = now.timeIntervalSince(at), stays = !sessions.contains { $0.status == .working }
            if (0..<(stays ? glow : flash)).contains(t), !stays || at > m.lastSeen { return .done(at, stays: stays) }
        }
        // The session whose steps are shown also gives the colour.
        if let s = sessions.first(where: { $0.status == .working && $0.planTotal > 0 }) ?? sessions.first(where: { $0.status == .working }) { return .working(s.activity) }
        return m.now < m.wavePreviewUntil ? .working(nil) : .none
    }

    var look: NotchLight.Look? {
        switch self {
        case .none: return nil
        case .waiting: return .waiting
        case .done(_, let stays): return stays ? .finished : .done
        case .working(let a): return .working(a)
        }
    }

    /// For VoiceOver; the light itself says nothing to it.
    @MainActor static func spoken(_ m: IslandModel) -> String {
        var parts: [String] = []
        if case .recording = m.recState { parts.append("Mitschnitt läuft") }
        let state = of(m)
        switch state {
        case .none: break
        case .waiting:
            let who = m.asks.first?.agent ?? m.sessions.first { $0.status == .waiting }?.agent ?? .claude
            parts.append("\(who.name) braucht dich")
            if let w = NotchWings.of(m), !m.asks.isEmpty { parts.append(([w.kind, w.project, w.matter].filter { !$0.isEmpty }).joined(separator: ", ")) }
        case .done: parts.append("fertig")
        case .working(let a):
            let who = TopRow.workingForTrail(m)?.agent ?? .claude
            parts.append("\(who.name) \(a?.said ?? "arbeitet")")
        }
        if state != .none, let d = PlanSteps.of(m) { parts.append(d.done >= d.total ? "alle Schritte erledigt" : "Schritt \(d.done + 1) von \(d.total)") }
        return parts.isEmpty ? "Lotse" : parts.joined(separator: ", ")
    }
}

/// Claude needs you: the island grows out of the notch to both sides and says what it is about, left the kind, right the matter. There are no
/// buttons here on purpose. Whoever allows something must see all of it, and that needs the open island (pointer on the notch, or ⌃⌥Y).
struct NotchWings: Equatable {
    var kind: String
    var project = ""
    var matter = ""

    /// Air at the outer end and next to the notch; and the widest a wing may become.
    static let outer: CGFloat = 12, inner: CGFloat = 10, most: CGFloat = 190

    @MainActor static func of(_ m: IslandModel) -> NotchWings? {
        guard m.lightOnly, NotchState.of(m) == .waiting else { return nil }
        if m.sessions.contains(where: { $0.id == "tour" }) { return NotchWings(kind: "Freigabe", project: "Vorführung", matter: "App neu bauen") }
        guard let a = m.asks.first(where: { !$0.later }) else {
            // Put off with „Später“: the golden light alone remains.
            guard m.asks.isEmpty, let s = m.sessions.first(where: { $0.status == .waiting }) else { return nil }
            return NotchWings(kind: "\(s.agent.name) wartet", matter: m.discreet ? "auf dich" : s.project)
        }
        let kind = a.isQuestion ? "Frage" : a.risk.isEmpty ? "Freigabe" : "Riskante Freigabe"
        // In a call or while the screen is shared neither project nor contents.
        if m.discreet { return NotchWings(kind: kind, matter: "von \(a.agent.name)") }
        let first = (a.isQuestion ? a.questions[0].text : a.summary.isEmpty ? a.detail : a.summary).components(separatedBy: "\n").first ?? ""
        return NotchWings(kind: kind, project: a.project, matter: first.isEmpty ? ClaudeSource.readable(a.tool) : a.isQuestion ? first : ClaudeSource.shorten(first))
    }

    private static func measure(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width) }
    /// Both sides are equally wide, the notch stays in the middle.
    @MainActor static func width(_ m: IslandModel) -> CGFloat {
        guard let w = of(m) else { return 0 }
        let text = max(measure(w.kind + (w.project.isEmpty ? "" : " · " + w.project)), measure(w.matter))
        return min(most, NotchShape.earWidth + outer + text + 2 + inner)
    }

    struct Row: View {
        var wings: NotchWings
        var notch: CGFloat
        var body: some View {
            HStack(spacing: 0) {
                (Text(wings.kind).foregroundColor(LightColor.need.ink) + Text(wings.project.isEmpty ? "" : " · " + wings.project).foregroundColor(Theme.soft))
                    .truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: notch + 2 * inner)
                Text(wings.matter).foregroundColor(Theme.text).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(Theme.bar).lineLimit(1)
            .padding(.horizontal, NotchShape.earWidth + outer)
        }
        private var inner: CGFloat { NotchWings.inner }
        private var outer: CGFloat { NotchWings.outer }
    }
}

/// The outline of the notch as a line one can walk along: down its left side, around both rounded corners, up the right side.
struct NotchEdge: Equatable {
    /// The notch in the coordinates of the light: `left` before it, `strip` high.
    var left: CGFloat, width: CGFloat, strip: CGFloat
    var radius: CGFloat = 10
    /// The end at the top right belongs to the recording while there is one; otherwise the line runs through to the top.
    var spare: CGFloat = 0
    /// How strong the light on it shines (`IslandModel.auroraStrength`): brighter, and a little longer.
    var strength = 1.0
    /// Counts the changes of colours (`IslandModel.lightPaint`): the light is drawn anew then.
    var paint = 0
    var stretch: CGFloat { 1 + CGFloat(strength - 1) * 0.6 }

    /// The whole picture: the notch and the room around it.
    var room: CGSize { CGSize(width: left + width + NotchLight.beside, height: strip + NotchLight.below) }
    var side: CGFloat { max(0, strip - radius) }
    var arc: CGFloat { radius * .pi / 2 }
    var flat: CGFloat { max(0, width - 2 * radius) }
    var length: CGFloat { 2 * side + 2 * arc + flat }

    /// Point and outward direction at `s`.
    func at(_ s: CGFloat) -> (p: CGPoint, n: CGVector) {
        let r = radius, right = left + width
        if s <= side { return (CGPoint(x: left, y: s), CGVector(dx: -1, dy: 0)) }
        if s <= side + arc {
            let a = (s - side) / r, n = CGVector(dx: -cos(a), dy: sin(a))
            return (CGPoint(x: left + r + n.dx * r, y: strip - r + n.dy * r), n)
        }
        if s <= side + arc + flat { return (CGPoint(x: left + r + s - side - arc, y: strip), CGVector(dx: 0, dy: 1)) }
        if s <= side + 2 * arc + flat {
            let a = (s - side - arc - flat) / r, n = CGVector(dx: sin(a), dy: cos(a))
            return (CGPoint(x: right - r + n.dx * r, y: strip - r + n.dy * r), n)
        }
        return (CGPoint(x: right, y: strip - r - (s - side - 2 * arc - flat)), CGVector(dx: 1, dy: 0))
    }
    /// The edge between two places, moved outwards by `d`.
    func path(_ r: ClosedRange<CGFloat>, out d: CGFloat) -> CGPath {
        let p = CGMutablePath(), n = max(2, Int((r.upperBound - r.lowerBound).rounded(.up)))
        for i in 0...n {
            let e = at(r.lowerBound + (r.upperBound - r.lowerBound) * CGFloat(i) / CGFloat(n)), q = CGPoint(x: e.p.x + e.n.dx * d, y: e.p.y + e.n.dy * d)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }
    /// Turns a shape that hangs down from (0, 0) so that it sticks to the edge at `s`.
    func hang(_ s: CGFloat) -> CGAffineTransform {
        let e = at(s)
        return CGAffineTransform(translationX: e.p.x, y: e.p.y).rotated(by: atan2(e.n.dy, e.n.dx) - .pi / 2)
    }
    /// 0 on the sides, 1 at the bottom, soft in the corners.
    func bottom(_ s: CGFloat) -> CGFloat {
        let x = min(1, max(0, min(s - side, length - side - s) / arc))
        return x * x * (3 - 2 * x)
    }
}

/// Half circle, flat at the notch and round outside; hangs down from (0, 0). It begins a little inside the notch, so that no gap shows in the
/// rounding, where the notch falls away below the straight side.
enum EdgeMark {
    static let inside: CGFloat = 1.5
    static func path(_ size: CGSize, inside: CGFloat = EdgeMark.inside) -> CGPath {
        let w = size.width / 2, r = min(w, size.height), p = CGMutablePath()
        p.move(to: CGPoint(x: -w, y: -inside)); p.addLine(to: CGPoint(x: -w, y: size.height - r))
        p.addArc(center: CGPoint(x: 0, y: size.height - r), radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addLine(to: CGPoint(x: w, y: -inside)); p.closeSubpath()
        return p
    }
}

/// The closed island without any width of its own: northern lights around the edge of the notch, translucent and without catching
/// clicks. The colour says what Claude is doing; with a plan it wanders around the notch step by step.
struct NotchLight: View {
    @ObservedObject var model: IslandModel

    /// Room around the notch, for the golden light and some air.
    static let beside: CGFloat = 36, below: CGFloat = 58
    /// The recording: always in the same place, right at the top.
    static let recording = CGSize(width: 11, height: 5.5)

    enum Look: Hashable {
        case working(Activity?), waiting, done, finished
        /// Only while Claude works the light shows how far it is. When it needs you, everything shines.
        var wanders: Bool { if case .working = self { return true } else { return false } }
        /// Length of the light below the notch and at its sides. When Claude needs you, it is twice as large.
        var full: CGFloat { self == .waiting ? 46 : 23 }
        var side: CGFloat { self == .waiting ? 27 : 13 }
        var tones: [Color] {
            switch self {
            case .working(let a): return a?.tones ?? Activity.thinking
            case .waiting: return LightColor.need.tones
            // All colours at once: the work is done.
            case .done, .finished: return [Activity.write, .read, .run, .web].map { $0.tones[0] }
            }
        }
    }

    var body: some View {
        let state = NotchState.of(model), plan = state.look?.wanders == true ? PlanSteps.of(model) : nil
        let recording = if case .recording = model.recState { true } else { false }
        // With wings the island itself is the edge; its black is narrower than its frame by the ears of `NotchShape`.
        let wide = NotchWings.width(model) > 0, width = wide ? IslandView.compactWidth(model) - 2 * NotchShape.earWidth : model.notchWidth
        let edge = NotchEdge(left: Self.beside, width: width, strip: model.topInset + IslandView.chin, radius: wide ? 11 : 10, spare: recording ? 14 : 0,
                             strength: state == .waiting ? 1 : model.auroraStrength, paint: model.lightPaint)
        ZStack(alignment: .topLeading) {
            if let look = state.look { Glow(look: look, share: plan?.share, edge: edge).transition(.opacity.animation(Motion.fade)) }
            if let plan, let look = state.look { RunningPiece(plan: plan, look: look, edge: edge).transition(.opacity.animation(Motion.fade)) }
            // A running recording must never go unnoticed, whatever else is shown.
            if recording { RecordTab(edge: edge) }
        }
        .frame(width: width + 2 * Self.beside, height: edge.strip + Self.below, alignment: .topLeading)
        .background(alignment: .top) { // In the app the curtain has its own window (`FlareWindow`); here only for previews.
            if !LightRing.live, let f = model.flare { FlareCurtain.picture(f.look).frame(width: 1512, height: 246) } }
        .onChange(of: Flare.Cue.of(model), initial: true) { _, cue in model.light(cue) }
        // The light takes its new place at once; only its brightness moves. Growing frame by frame it would be drawn anew each time.
        .transaction(value: width) { $0.animation = nil }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onChange(of: state, initial: true) { _, new in
            // Nothing else tells the island when „fertig“ is over.
            guard case .done(let at, let stays) = new else { return }
            let end = at.addingTimeInterval((stays ? NotchState.glow : NotchState.flash) + 0.05).timeIntervalSinceNow
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, end)) { model.now = Date() }
        }
    }

    struct RecordTab: View {
        var edge: NotchEdge
        var body: some View {
            Canvas { g, _ in
                let t = edge.hang(edge.length - 1.2 - NotchLight.recording.width / 2), path = Path(EdgeMark.path(NotchLight.recording)).applying(t)
                var dark = g; dark.addFilter(.blur(radius: 1.5))
                dark.fill(path, with: .color(.black.opacity(0.5)))
                g.fill(path, with: .color(RecordTile.red))
            }
            .frame(width: edge.left + edge.width + NotchLight.beside, height: edge.strip + NotchLight.below)
        }
    }

    // MARK: Light

    /// One picture of the light. It consists of a still wash and `folds` pictures with every so many veils each; their strength goes up
    /// and down one after the other, so that brightness wanders along the edge like northern lights.
    struct Veils: View {
        /// Nil: the wash with the bright line at the edge.
        var fold: Int?
        var look: Look
        var share: PlanSteps.Share?
        var edge: NotchEdge

        static let folds = 6, period = 7.0
        /// Strength of picture `k`, `x` being the sine of its phase.
        static func strength(_ x: Double) -> Double { 0.58 + 0.42 * x }
        static func phase(_ k: Int) -> Double { -Double(k) / Double(folds) }

        static func noise(_ a: Int, _ b: Int) -> Double { let x = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453; return x - x.rounded(.down) }

        /// 1 where the plan is finished, 0 where it is still open, soft in between. Without a plan the light is the same everywhere (nil).
        private func finished(_ s: CGFloat) -> Double? {
            guard let share else { return nil }
            if share.done >= share.of { return 1 }
            let front = PlanSteps.piece(max(0, share.done - 1), of: share.of, edge).upperBound
            return share.done == 0 ? 0 : Double(min(1, max(0, (front - s) / 7 + 0.5)))
        }
        /// How far the light reaches at `s`.
        private func reach(_ s: CGFloat) -> CGFloat {
            (look.side + (look.full - look.side) * edge.bottom(s)) * (finished(s).map { 0.8 + 0.35 * $0 } ?? 1) * edge.stretch
        }
        private func weight(_ s: CGFloat) -> Double {
            if let f = finished(s) { return 0.45 + 0.65 * f }
            // Without steps the sides fade out upwards, so that the light belongs to the rounding and does not end at the edge of the screen.
            let up = max(0, edge.side - min(s, edge.length - s))
            return Double(max(0, 1 - up / (look == .waiting ? 40 : 17)))
        }

        var body: some View {
            Canvas { g, _ in
                // Whole pieces of about 4.4 pt, so that the light does not stop short of the top right.
                let n = max(1, Int((edge.length / 4.4).rounded())), step = edge.length / CGFloat(n)
                /// The piece of light between `a` and `b`, `h` long, fading out over its own length. In the corners it opens like a fan.
                func veil(_ c: GraphicsContext, _ a: CGFloat, _ b: CGFloat, _ h: CGFloat, _ color: Color, _ k: Double) {
                    let p = edge.at(a), q = edge.at(b), m = edge.at((a + b) / 2)
                    func out(_ e: (p: CGPoint, n: CGVector), _ d: CGFloat) -> CGPoint { CGPoint(x: e.p.x + e.n.dx * d, y: e.p.y + e.n.dy * d) }
                    var path = Path()
                    path.move(to: out(p, -3)); path.addLine(to: out(p, h)); path.addLine(to: out(q, h)); path.addLine(to: out(q, -3)); path.closeSubpath()
                    c.fill(path, with: .linearGradient(
                        Gradient(stops: [.init(color: color.opacity(min(1, k)), location: 0), .init(color: color.opacity(k * 0.6), location: 0.4),
                                         .init(color: color.opacity(k * 0.2), location: 0.75), .init(color: color.opacity(0), location: 1)]),
                        startPoint: m.p, endPoint: out(m, h)))
                }
                let tones = look.tones
                if let fold {
                    var soft = g; soft.addFilter(.blur(radius: 1.3))
                    for i in 0..<n where (i / 2) % Self.folds == fold {
                        let s = (CGFloat(i) + 0.5) * step, w = step * (0.45 + 0.75 * CGFloat(Self.noise(i, 5))), x = s + CGFloat(Self.noise(i, 1) - 0.5) * step * 0.6
                        veil(soft, max(0, x - w / 2), min(edge.length, x + w / 2), reach(s) * (0.62 + 0.38 * CGFloat(Self.noise(i, 7))),
                             Self.tone(tones, Self.noise(i / 3, 2)), (0.45 + 0.5 * Self.noise(i, 3)) * weight(s) * edge.strength)
                    }
                } else {
                    // A soft shadow of the same shape: on a white window or menu bar pale colours would not be seen at all.
                    var dark = g; dark.addFilter(.blur(radius: 2.5))
                    var wash = g; wash.addFilter(.blur(radius: 2))
                    for i in 0..<n { let s = (CGFloat(i) + 0.5) * step; veil(dark, s - step / 2 - 0.3, s + step / 2 + 0.3, reach(s), .black, 0.28 * weight(s)) }
                    for i in 0..<n {
                        let s = (CGFloat(i) + 0.5) * step
                        veil(wash, s - step / 2 - 0.3, s + step / 2 + 0.3, reach(s) * 0.85, Self.tone(tones, Double(s / edge.length)), 0.5 * weight(s) * edge.strength)
                    }
                    if let share {
                        // The line at the edge in one piece per step: so many are done, so many are still to come.
                        for i in 0..<share.of {
                            let r = PlanSteps.piece(i, of: share.of, edge), done = i < share.done, line = Path(edge.path(r, out: done ? 1.1 : 0.7))
                            let color = Self.tone(tones, Double((r.lowerBound + r.upperBound) / 2 / edge.length))
                            dark.stroke(line, with: .color(.black.opacity(0.45)), lineWidth: done ? 4 : 3)
                            if done { wash.stroke(line, with: .color(color), lineWidth: 5) }
                            g.stroke(line, with: .color(done ? Self.tone([color, .white], 0.6) : color.opacity(0.7)), lineWidth: done ? 2.8 : 1.6)
                        }
                        return
                    }
                    // One line, equally strong up to the top on both sides. The pieces overlap a little and are opaque, so no joint shows.
                    g.drawLayer { line in
                        for i in 0..<(n * 2) {
                            let a = CGFloat(i) * step / 2, b = min(edge.length, a + step / 2 + 0.3)
                            line.stroke(Path(edge.path(a...b, out: 0.7)), with: .color(Self.tone(tones, Double(a / edge.length))), lineWidth: 1.8)
                        }
                    }
                }
            }
            .frame(width: edge.left + edge.width + NotchLight.beside, height: edge.strip + NotchLight.below)
        }

        /// Colour at `at` (0…1) between the given ones.
        static func tone(_ c: [Color], _ at: Double) -> Color {
            guard c.count > 1 else { return c[0] }
            let x = min(1, max(0, at)) * Double(c.count - 1), k = min(Int(x), c.count - 2)
            guard let a = NSColor(c[k]).usingColorSpace(.sRGB), let b = NSColor(c[k + 1]).usingColorSpace(.sRGB) else { return c[0] }
            return Color(nsColor: a.blended(withFraction: x - Double(k), of: b) ?? a)
        }
    }

    struct Glow: View {
        var look: Look
        var share: PlanSteps.Share?
        var edge: NotchEdge
        @ObservedObject private var sight = RingSight.shared
        @State private var over = false

        /// Period of the golden pulse, as in the beacon.
        static let pulse = 2.1

        var body: some View {
            if LightRing.live && !Theme.calm {
                GlowLayers(look: look, share: share, edge: edge, running: sight.visible)
            } else {
                Self.picture(look, share: share, edge: edge, t: 0).opacity(over ? 0 : 1).id(look).transition(.opacity.animation(Motion.fade))
                    .onAppear {
                        guard look == .done, LightRing.live else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + NotchState.flash) { over = true }
                    }
            }
        }

        static func picture(_ look: Look, share: PlanSteps.Share?, edge: NotchEdge, t: Double) -> some View {
            ZStack(alignment: .topLeading) {
                Veils(fold: nil, look: look, share: share, edge: edge)
                ForEach(0..<Veils.folds, id: \.self) { k in
                    Veils(fold: k, look: look, share: share, edge: edge).opacity(Veils.strength(sin((t / Veils.period + Veils.phase(k)) * 2 * .pi)))
                }
            }
        }
    }

    // MARK: Running step

    /// The piece of the step Claude is working on: it fills slowly along the edge.
    struct RunningPiece: View {
        var plan: PlanSteps
        var look: Look
        var edge: NotchEdge
        @ObservedObject private var sight = RingSight.shared
        var body: some View {
            if LightRing.live && !Theme.calm {
                RunningLayers(plan: plan, look: look, edge: edge, running: sight.visible)
            } else {
                Self.picture(plan, look: look, edge: edge, fill: plan.fill(after: Self.elapsed ?? Date().timeIntervalSince(plan.since)))
            }
        }

        /// For previews: `LOTSE_STEP_T=60` shows the running piece after a minute.
        private static let elapsed = ProcessInfo.processInfo.environment["LOTSE_STEP_T"].flatMap(Double.init)
        static let width: CGFloat = 2.8, out: CGFloat = 1.1

        /// The full colour of what Claude is doing, as in the light. Finished pieces are paler, open ones thinner.
        static func ink(_ d: PlanSteps, look: Look, edge: NotchEdge) -> Color {
            let r = PlanSteps.piece(min(d.filled, d.count - 1), of: d.count, edge)
            return Veils.tone([Veils.tone(look.tones, Double((r.lowerBound + r.upperBound) / 2 / edge.length)), .white], 0.12)
        }

        static func picture(_ d: PlanSteps, look: Look, edge: NotchEdge, fill: Double) -> some View {
            Canvas { g, _ in
                guard d.filled < d.count else { return }
                let r = PlanSteps.piece(d.filled, of: d.count, edge)
                g.stroke(Path(edge.path(r.lowerBound...(r.lowerBound + (r.upperBound - r.lowerBound) * fill), out: out)), with: .color(ink(d, look: look, edge: edge)), lineWidth: width)
            }
            .frame(width: edge.left + edge.width + NotchLight.beside, height: edge.strip + NotchLight.below)
        }
    }

    /// What the colours mean, and the choice of them, for the settings.
    struct Colors: View {
        @ObservedObject var model: IslandModel
        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Farben des Nordlichts")
                    Spacer()
                    if !model.lightColors.isEmpty { Button("Zurücksetzen") { model.resetLightColors() }.controlSize(.small) }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .leading), count: 3), alignment: .leading, spacing: 8) {
                    ForEach(LightColor.allCases, id: \.self) { c in
                        HStack(spacing: 8) {
                            ColorPicker("", selection: Binding(get: { c.tones[0] }, set: { model.choose($0, for: c) }), supportsOpacity: false).labelsHidden()
                            Text(c.title).font(.callout)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("Klick auf ein Feld, um die Farbe zu ändern. Der Notch zeigt sie ein paar Sekunden zur Probe. Ist Claude fertig, leuchten die vier Farben der Arbeit zusammen.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Flare

/// When Claude is done or needs you, the light flares up once, a quarter of the screen high, so that nobody misses it. Then the usual light
/// remains. Clicks go through as everywhere.
struct Flare: Equatable {
    let id = UUID()
    var look: NotchLight.Look
    static let time = 2.6

    /// The occasion. None in a call or while the screen is shared, and none for answers within five seconds (they never opened the island either).
    struct Cue: Equatable {
        var key: String
        var at: Date
        var look: NotchLight.Look
        /// Still the same matter, only its request has run out: Claude now asks in its own window.
        var goesOn = false

        @MainActor static func of(_ m: IslandModel) -> Cue? {
            guard m.lightOnly, !m.discreet else { return nil }
            switch NotchState.of(m) {
            case .waiting:
                let tour = m.sessions.contains { $0.id == "tour" }
                if !tour, !m.asks.isEmpty { return m.asks.first { !$0.later }.map { Cue(key: $0.id, at: $0.date, look: .waiting) } }
                return m.sessions.first { $0.status == .waiting && (!tour || $0.id == "tour") }.map { Cue(key: "wartet", at: $0.updated, look: .waiting, goesOn: true) }
            case .done(let at, _):
                guard (m.sessions.first { $0.doneAt == at }?.tookSeconds ?? 60) >= 5 else { return nil }
                return Cue(key: "fertig \(at.timeIntervalSince1970)", at: at, look: .finished)
            default: return nil
            }
        }
        /// The moment moves on with every sign of life; the occasion stays the same.
        static func == (a: Cue, b: Cue) -> Bool { a.key == b.key && a.look == b.look }
    }

    /// The whole width of the screen, a quarter of its height.
    static func size(_ screen: CGSize) -> CGSize { CGSize(width: screen.width, height: (screen.height / 4).rounded()) }
}

/// A curtain of northern lights along the upper edge of the screen: upright veils, longest at the notch, shorter and fainter to both sides,
/// with a wavy lower edge. No slanted rays: they look like the cone of a lamp.
struct FlareCurtain: View {
    /// −1: the broad glow with its shadow; otherwise every third veil.
    var fold: Int
    var look: NotchLight.Look
    static let folds = 3

    /// All of it on top of each other, at its brightest.
    static func picture(_ look: NotchLight.Look) -> some View {
        ZStack { ForEach(-1..<folds, id: \.self) { FlareCurtain(fold: $0, look: look) } }
    }

    /// 1 at the notch, 0 at the sides of the screen (`u` −1…1).
    static func swell(_ u: Double) -> Double { pow(max(0, cos(u * .pi / 2)), 0.8) }
    /// Lower edge in parts of the height: two slow waves, so that it hangs in folds.
    static func reach(_ u: Double) -> Double {
        (0.34 + 0.66 * swell(u)) * (0.82 + 0.11 * sin(u * 8.3 + 0.9) + 0.07 * sin(u * 19 + 2.1))
    }

    var body: some View {
        Canvas { g, size in
            typealias V = NotchLight.Veils
            let tones = look.tones, n = max(24, Int(size.width / 9)), step = size.width / CGFloat(n), foot = Double(size.height) * 0.96
            /// An upright veil: brightest in its upper half, softly running out below.
            func veil(_ c: GraphicsContext, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color, _ k: Double) {
                c.fill(Path(CGRect(x: x - w / 2, y: 0, width: w, height: h)), with: .linearGradient(
                    Gradient(stops: [.init(color: color.opacity(k * 0.75), location: 0), .init(color: color.opacity(k), location: 0.3),
                                     .init(color: color.opacity(k * 0.6), location: 0.65), .init(color: color.opacity(0), location: 1)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            }
            var dark = g, glow = g, soft = g
            dark.addFilter(.blur(radius: 12)); glow.addFilter(.blur(radius: 8)); soft.addFilter(.blur(radius: 2.5))
            for i in 0..<n {
                let x = (CGFloat(i) + 0.5) * step, at = Double(x / size.width), u = 2 * at - 1, k = Self.swell(u), h = CGFloat(foot * Self.reach(u))
                if fold < 0 {
                    veil(dark, x, step + 1, h, .black, 0.28 * k)
                    veil(glow, x, step + 1, h * 0.94, V.tone(tones, at), 0.8 * k)
                } else if i % Self.folds == fold {
                    veil(soft, x + CGFloat(V.noise(i, 21) - 0.5) * step, step * (0.4 + 1.1 * CGFloat(V.noise(i, 23))), h * (0.66 + 0.34 * CGFloat(V.noise(i, 25))),
                         V.tone([V.tone(tones, at), .white], 0.25), (0.35 + 0.65 * V.noise(i, 27)) * k)
                }
            }
        }
    }
}

/// Runs once and is empty afterwards; like all light moved by the window server.
final class FlareLayerView: NotchLayerView {
    private let look: NotchLight.Look, size: CGSize, wait: Double
    private var started = false
    override var wanted: CGSize? { size }

    /// `wait`: the island first has to grow to the sides, and a new window has to settle.
    init(look: NotchLight.Look, size: CGSize, wait: Double) {
        self.look = look; self.size = size; self.wait = wait
        super.init(frame: CGRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard !started else { return }
        started = true
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.frame = CGRect(origin: .zero, size: size)
        let now = CACurrentMediaTime()
        for k in -1..<FlareCurtain.folds {
            // Large and soft: single resolution is enough.
            let l = Self.layer(Self.image(FlareCurtain(fold: k, look: look), size, 1), size, 1)
            l.anchorPoint = CGPoint(x: 0.5, y: 0); l.position = CGPoint(x: size.width / 2, y: 0); l.opacity = 0
            // It runs out from the notch to both sides while it falls. Afterwards the veils drift on, each picture at its own speed.
            let wide = CAKeyframeAnimation(keyPath: "transform.scale.x"), long = CAKeyframeAnimation(keyPath: "transform.scale.y"), shine = CAKeyframeAnimation(keyPath: "opacity")
            let drift = 0.03 * Double(k + 2)
            wide.values = [0.14, 1, 1 + drift / 2, 1 + drift]; long.values = [0.2, 1, 1.02, 0.96]; shine.values = [0, 1, 0.9, 0]
            for a in [wide, long, shine] {
                a.keyTimes = [0, 0.26, 0.55, 1]; a.timingFunctions = [.easeOut, .linear, .easeInEaseOut].map { CAMediaTimingFunction(name: $0) }
            }
            let all = CAAnimationGroup()
            all.animations = [wide, long, shine]; all.duration = Flare.time
            all.beginTime = now + wait + 0.05 * Double(k + 1); all.fillMode = .backwards
            l.add(all, forKey: "flare")
            root.addSublayer(l)
        }
    }

    /// `--ring-compare`: the movement as a strip of pictures on black.
    @MainActor static func film(_ dir: URL) {
        let size = Flare.size(CGSize(width: 1512, height: 982))
        for (name, look) in [("gold", NotchLight.Look.waiting), ("fertig", .finished)] {
            for (i, t) in [0.12, 0.35, 0.7, 1.3, 2.0].enumerated() {
                let v = FlareLayerView(look: look, size: size, wait: 0)
                v.build(size, 1)
                guard let image = LayerPicture.take(v.root, size, at: CACurrentMediaTime() + t, scale: 1) else { continue }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("vorhang-\(name)-\(i).png"))
            }
        }
    }
}

/// The curtain has a window of its own, as wide as the screen and right behind the island. It never takes a click. Once there it stays, empty:
/// macOS takes a new window off the screen again for about 0.13 s right after it has appeared, which made the light flicker (28.12.2026).
final class FlareWindow {
    private var panel: NSPanel?
    static let settle = 0.2

    func show(_ f: Flare, on screen: NSRect, middle: CGFloat, late: Bool, behind island: NSWindow) {
        let size = Flare.size(screen.size), new = panel == nil, p = panel ?? IslandPanel()
        p.setFrame(NSRect(x: middle - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height), display: false)
        p.contentView = FlareLayerView(look: f.look, size: size, wait: (late ? 0.25 : 0) + (new ? Self.settle : 0))
        p.order(.below, relativeTo: island.windowNumber)
        panel = p
    }
    func clear() { panel?.contentView = NSView() }
}

// MARK: - Layers

/// The moving versions are Core Animation layers: the window server moves them at full frame rate and Lotse draws nothing meanwhile.
/// Their contents are the painted views above, so both look the same.
private struct GlowLayers: NSViewRepresentable {
    var look: NotchLight.Look
    var share: PlanSteps.Share?
    var edge: NotchEdge
    var running: Bool
    func makeNSView(context: Context) -> GlowLayerView { GlowLayerView() }
    func updateNSView(_ v: GlowLayerView, context: Context) { v.set(look, share: share, edge: edge, running: running) }
}

private struct RunningLayers: NSViewRepresentable {
    var plan: PlanSteps
    var look: NotchLight.Look
    var edge: NotchEdge
    var running: Bool
    func makeNSView(context: Context) -> RunningLayerView { RunningLayerView() }
    func updateNSView(_ v: RunningLayerView, context: Context) { v.set(plan, look: look, edge: edge, running: running) }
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
    override func layout() { super.layout(); redo() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); redo() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); redo() }

    /// Fixed by what is shown, not by the frame: that one may still be on its way.
    var wanted: CGSize? { nil }
    func redo() { if let s = window?.backingScaleFactor, bounds.width > 20 { build(wanted ?? bounds.size, s) } }
    func build(_ size: CGSize, _ scale: CGFloat) {}

    /// Hidden window: stand still. All animations hang on the same clock and go on where they would be.
    func run(_ on: Bool) {
        if on { root.speed = 1; root.timeOffset = 0 } else if root.speed != 0 { root.timeOffset = root.convertTime(CACurrentMediaTime(), from: nil); root.speed = 0 }
    }

    static func image<V: View>(_ v: V, _ size: CGSize, _ scale: CGFloat) -> CGImage? {
        let r = ImageRenderer(content: v.frame(width: size.width, height: size.height, alignment: .topLeading))
        r.scale = scale
        return r.cgImage
    }
    static func layer(_ image: CGImage?, _ size: CGSize, _ scale: CGFloat) -> CALayer {
        let l = CALayer()
        l.frame = CGRect(origin: .zero, size: size); l.contents = image; l.contentsScale = scale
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

final class GlowLayerView: NotchLayerView {
    override var wanted: CGSize? { edge?.room }
    private struct Form: Hashable { var look: NotchLight.Look; var share: PlanSteps.Share? }
    private var form: Form?, edge: NotchEdge?, running = true
    private var built: Form?, base: (NotchEdge, CGSize, CGFloat)?
    private var changed = 0.0, pending = false
    /// A picture is drawn once and kept for as long as the step lasts: Claude goes back and forth between the same few activities all the time.
    private var drawn: [Form: [CGImage?]] = [:]

    /// Calls follow each other within fractions of a second. A colour stays at least this long, otherwise the light would flicker.
    static let hold = 1.6, fade = 0.8

    func set(_ look: NotchLight.Look, share: PlanSteps.Share?, edge e: NotchEdge, running on: Bool) { form = Form(look: look, share: share); edge = e; running = on; redo() }

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard let form, let edge else { return }
        run(running)
        let fresh = base.map { $0 != (edge, size, scale) } ?? true
        if fresh { drawn = [:] } else if built == form { return }
        let now = CACurrentMediaTime()
        // Only colours of work wait; that Claude needs you or is done shows at once.
        if !fresh, case .working = form.look, case .working? = built?.look, now - changed < Self.hold {
            if !pending { pending = true; DispatchQueue.main.asyncAfter(deadline: .now() + Self.hold - (now - changed)) { [weak self] in self?.pending = false; self?.redo() } }
            return
        }
        if built?.share != form.share { drawn = [:] }
        var images: [CGImage?] = drawn[form] ?? []
        if images.isEmpty {
            // First the wash (-1 → nil), then the veils.
            images = (-1..<NotchLight.Veils.folds).map { Self.image(NotchLight.Veils(fold: $0 < 0 ? nil : $0, look: form.look, share: form.share, edge: edge), size, scale) }
        }
        drawn[form] = images
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.frame = CGRect(origin: .zero, size: size)
        for old in root.sublayers ?? [] {
            if fresh { old.removeFromSuperlayer(); continue }
            guard old.name == nil else { continue }
            old.name = "goes"
            let from = old.presentation()?.opacity ?? 1
            old.opacity = 0
            old.add(Self.fading(from: Double(from), to: 0), forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.fade + 0.1) { old.removeFromSuperlayer() }
        }
        // `group` crossfades, `inner` pulses or flashes, the veils in it wander.
        let group = CALayer(), inner = CALayer()
        group.frame = root.bounds; inner.frame = root.bounds
        group.addSublayer(inner); root.addSublayer(group)
        for (i, image) in images.enumerated() {
            let l = Self.layer(image, size, scale)
            if i > 0 { l.add(Self.loop("opacity", NotchLight.Veils.period, NotchLight.Veils.phase(i - 1)) { NotchLight.Veils.strength($0) }, forKey: "wander") }
            inner.addSublayer(l)
        }
        switch form.look {
        case .working: break
        case .waiting: inner.add(Self.loop("opacity", NotchLight.Glow.pulse) { 0.8 + 0.2 * $0 }, forKey: "pulse")
        case .finished: inner.add(Self.loop("opacity", 5) { 0.82 + 0.18 * $0 }, forKey: "breath")
        case .done:
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 1, 1, 0]; a.keyTimes = [0, 0.16, 0.4, 1]; a.duration = NotchState.flash
            inner.opacity = 0
            inner.add(a, forKey: "flash")
        }
        if !fresh { group.add(Self.fading(from: 0, to: 1), forKey: "fade") } else if base != nil {
            // The island has just become wider or narrower: the light comes when it has arrived.
            let a = Self.fading(from: 0, to: 1)
            a.beginTime = root.convertTime(now, from: nil) + 0.2; a.duration = 0.5; a.fillMode = .backwards
            group.add(a, forKey: "fade")
        }
        built = form; base = (edge, size, scale); changed = now
    }

    private static func fading(from: Double, to: Double) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from; a.toValue = to; a.duration = fade; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return a
    }

    /// For the self-test: lights that stay, and lights fading out.
    var tally: (stay: Int, go: Int) { let l = root.sublayers ?? []; return (l.filter { $0.name == nil }.count, l.filter { $0.name != nil }.count) }
}

final class RunningLayerView: NotchLayerView {
    override var wanted: CGSize? { edge?.room }
    private var plan: PlanSteps?, edge: NotchEdge?, running = true
    private var built: (PlanSteps, NotchEdge, CGSize, CGFloat)?

    /// Growing takes minutes; one animation carries it, Lotse does not wake up for it.
    static let span = 900.0

    /// The colour follows the light: same hold, same fade (`GlowLayerView`).
    private var look = NotchLight.Look.working(nil), shown: NotchLight.Look?, changed = 0.0, pending = false

    func set(_ d: PlanSteps, look l: NotchLight.Look, edge e: NotchEdge, running on: Bool) { plan = d; look = l; edge = e; running = on; redo() }

    private func tint(_ d: PlanSteps, _ edge: NotchEdge) {
        guard shown != look else { return }
        let now = CACurrentMediaTime()
        if shown != nil, now - changed < GlowLayerView.hold {
            if !pending { pending = true; DispatchQueue.main.asyncAfter(deadline: .now() + GlowLayerView.hold - (now - changed)) { [weak self] in self?.pending = false; self?.redo() } }
            return
        }
        CATransaction.begin(); CATransaction.setAnimationDuration(shown == nil ? 0 : GlowLayerView.fade)
        shown = look; changed = now
        let ink = NSColor(NotchLight.RunningPiece.ink(d, look: look, edge: edge)).cgColor
        for case let l as CAShapeLayer in root.sublayers ?? [] { l.strokeColor = ink }
        CATransaction.commit()
    }

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard let d = plan, let edge else { return }
        run(running)
        defer { tint(d, edge) }
        if let b = built, b == (d, edge, size, scale) { return }
        let before = built.flatMap { $0.0.total == d.total && $0.0.filled < d.filled ? $0.0 : nil }
        built = (d, edge, size, scale)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.frame = CGRect(origin: .zero, size: size)
        let now = CACurrentMediaTime()
        func piece(_ i: Int) -> CAShapeLayer {
            let l = CAShapeLayer()
            l.path = edge.path(PlanSteps.piece(i, of: d.count, edge), out: NotchLight.RunningPiece.out)
            l.fillColor = nil; l.strokeColor = NSColor(NotchLight.RunningPiece.ink(d, look: shown ?? look, edge: edge)).cgColor; l.lineWidth = NotchLight.RunningPiece.width; l.contentsScale = scale
            root.addSublayer(l)
            return l
        }
        if d.filled < d.count {
            let l = piece(d.filled), g = CAKeyframeAnimation(keyPath: "strokeEnd"), steps = 60
            // Close together at first, where the piece grows fastest.
            let times = (0...steps).map { pow(Double($0) / Double(steps), 2) }
            g.values = times.map { d.fill(after: $0 * Self.span) }
            g.keyTimes = times.map { NSNumber(value: $0) }
            g.duration = Self.span; g.fillMode = .both; g.isRemovedOnCompletion = false
            g.beginTime = now - max(0, Date().timeIntervalSince(d.since))
            l.add(g, forKey: "grow")
            l.add(Self.loop("opacity", 2.4) { 0.72 + 0.28 * $0 }, forKey: "breath")
        }
        // What was just finished runs to its end and stays until the light has followed (`GlowLayerView.hold`), then it fades into it.
        if let before {
            for i in before.filled..<d.filled {
                let l = piece(i), end = CABasicAnimation(keyPath: "strokeEnd"), away = CAKeyframeAnimation(keyPath: "opacity")
                end.fromValue = i == before.filled ? before.fill(after: Date().timeIntervalSince(before.since)) : 0
                end.toValue = 1; end.duration = 0.5; end.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                away.values = [1, 1, 0]; away.keyTimes = [0, 0.75, 1]; away.duration = 3.4
                l.opacity = 0
                l.add(end, forKey: "finish"); l.add(away, forKey: "away")
            }
        }
    }

    /// For the self-test.
    var ink: CGColor? { (root.sublayers ?? []).compactMap { $0 as? CAShapeLayer }.first?.strokeColor }
    var growing: Int { (root.sublayers ?? []).filter { $0.animation(forKey: "grow") != nil }.count }
}

// MARK: - Checks

extension GlowLayerView {
    /// `--ring-compare`: painted (top) against layers (bottom) on black, some colours and plans.
    @MainActor static func compare(_ dir: URL) {
        let edge = NotchEdge(left: NotchLight.beside, width: 185, strip: 33.7), scale: CGFloat = 2
        let size = CGSize(width: edge.left + edge.width + NotchLight.beside, height: edge.strip + NotchLight.below)
        for (look, done, total): (NotchLight.Look, Int, Int) in [(NotchLight.Look.working(.read), 3, 5), (.working(.write), 7, 12), (.working(.run), 17, 30), (.working(nil), 0, 0), (.waiting, 4, 8)] {
            let d = total > 0 ? PlanSteps(done: done, total: total, since: Date().addingTimeInterval(-60)) : nil
            let glow = GlowLayerView(frame: .zero), dots = RunningLayerView(frame: .zero), both = CALayer()
            glow.form = Form(look: look, share: look.wanders ? d?.share : nil); glow.edge = edge; glow.build(size, scale)
            both.bounds = CGRect(origin: .zero, size: size)
            glow.root.removeFromSuperlayer(); both.addSublayer(glow.root)
            if let d, look.wanders { dots.set(d, look: look, edge: edge, running: true); dots.build(size, scale); dots.root.removeFromSuperlayer(); both.addSublayer(dots.root) }
            let now = CACurrentMediaTime()
            let p = ImageRenderer(content: ZStack(alignment: .topLeading) {
                NotchLight.Glow.picture(look, share: look.wanders ? d?.share : nil, edge: edge, t: now)
                if let d, look.wanders { NotchLight.RunningPiece.picture(d, look: look, edge: edge, fill: d.fill(after: 60)) }
            }.background(Color.black)); p.scale = scale
            guard let live = LayerPicture.take(both, size, at: now, scale: scale), let drawn = p.cgImage,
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

        // Colours of one's own: kept as text, used at once, and gone after a reset. Nothing of it touches the real settings.
        let had = LightColor.chosen
        LightColor.chosen = [:]
        let cm = IslandModel(persist: false); cm.lightColors = [:]
        check(LightColor.color("3366CC").flatMap { LightColor.hex(Color(nsColor: $0)) } == "3366CC" && LightColor.color("blau") == nil && LightColor.color("12345G") == nil, "Farbe geht beim Speichern verloren")
        let was = Look.working(.read).tones, others = Look.working(.write).tones
        cm.choose(Color(red: 1, green: 0.5, blue: 0), for: .read)
        check(cm.lightColors == ["read": "FF8000"] && Look.working(.read).tones != was && Look.working(.write).tones == others && Look.finished.tones[1] == Look.working(.read).tones[0], "gewählte Farbe gilt nicht oder ändert andere mit")
        cm.islandSize = .light; cm.hasNotch = true; cm.wave = .fine; cm.meetingSetting = .off
        check(NotchState.of(cm) == .working(.read), "neue Farbe wird nicht zur Probe gezeigt")
        cm.choose(.black, for: .need)
        check(LightColor.need.ink != LightColor.need.tones[0] && NotchWings.of(cm) == nil && Flare.Cue.of(cm) == nil, "dunkle Farbe unlesbar, oder die Probe tut wie eine echte Rückfrage")
        cm.sessions = [ClaudeSession(id: "x", project: "", status: .waiting, message: "", updated: Date())]; cm.choose(.blue, for: .read)
        check(NotchState.of(cm) == .waiting, "Probe verdeckt eine echte Rückfrage")
        cm.resetLightColors()
        check(cm.lightColors.isEmpty && Look.working(.read).tones == was, "Zurücksetzen wirkt nicht")
        d.set(["read": "00FF00", "quatsch": "00FF00", "web": "xyz"], forKey: LightColor.key)
        check(LightColor.stored(d) == ["read": "00FF00"], "ungültige Einträge werden übernommen")
        LightColor.chosen = had

        // Even the strongest light fits into its room.
        let most = NotchEdge(left: beside, width: 185, strip: 33, strength: IslandModel.auroraRange.upperBound).stretch
        for l in [Look.working(nil), .finished] { check(l.full * 1.15 * most + 6 < below && l.side * 1.15 * most + 6 < beside, "stärkstes Licht wird abgeschnitten") }
        check(IslandModel.auroraUsual > 1 && IslandModel.auroraRange.contains(IslandModel.auroraUsual), "Vorgabe ist nicht stärker als bisher")

        // Kinds of work.
        let tools: [(String, Activity?)] = [("Read", .read), ("Grep", .read), ("Edit", .write), ("Write", .write), ("Bash", .run), ("Agent", .run), ("WebSearch", .web), ("mcp__Claude_Browser__navigate", .web),
                                            ("mcp__matlab__run_matlab_file", .run), ("mcp__ccd_turn__update_plan", nil), ("TodoWrite", nil), ("AskUserQuestion", nil), ("", nil)]
        for (tool, want) in tools { check(Activity.of(tool) == want, "„\(tool)“ gilt als \(Activity.of(tool)?.rawValue ?? "nichts")") }

        // Steps.
        let now = Date()
        func a(_ done: Int, _ total: Int) -> PlanSteps { PlanSteps(done: done, total: total, since: now) }
        let r = a(2, 5)
        check((0..<5).map(r.part) == [.done, .done, .running, .open, .open], "falsche Stücke bei 2 von 5")
        check(r.fill(after: 0) == 0.1 && r.fill(after: 1e6) <= 0.86, "Stück füllt sich falsch")
        check(stride(from: 0.0, to: 900, by: 10).allSatisfy { r.fill(after: $0) < r.fill(after: $0 + 10) }, "Stück schrumpft beim Füllen")
        check(a(5, 5).filled == 5 && a(9, 5).filled == 5 && a(0, 1).part(0) == .running, "Anfang oder Ende eines Plans falsch")
        check(a(29, 30).count == PlanSteps.most && a(29, 30).filled == PlanSteps.most - 1 && a(30, 30).filled == PlanSteps.most, "viele Schritte falsch zusammengefasst")
        check((0..<30).allSatisfy { a($0, 30).filled <= a($0 + 1, 30).filled }, "Fortschritt läuft bei vielen Schritten rückwärts")
        let edge = NotchEdge(left: beside, width: 185, strip: 33)
        for n in 1...PlanSteps.most {
            let all = (0..<n).map { PlanSteps.piece($0, of: n, edge) }
            var busy = edge; busy.spare = 14
            check(all[0].lowerBound == 0 && all[n - 1].upperBound == edge.length, "\(n) Schritte: Linie läuft nicht von oben links bis oben rechts durch")
            check(PlanSteps.piece(n - 1, of: n, busy).upperBound < edge.length - recording.width - 1, "\(n) Schritte: Linie reicht in die Aufzeichnung")
            check(zip(all, all.dropFirst()).allSatisfy { abs($1.lowerBound - $0.upperBound - PlanSteps.gap) < 0.01 } && all.allSatisfy { $0.upperBound - $0.lowerBound > 2 * PlanSteps.gap }, "\(n) Schritte: Stücke nicht zu unterscheiden")
        }
        check(Look.waiting.full >= 1.8 * Look.working(nil).full && Look.waiting.full + 6 < below && Look.waiting.side + 6 < beside, "goldenes Licht zu klein oder abgeschnitten")
        var s = ClaudeSession(id: "x", project: "", status: .working, message: "", updated: now)
        s.planTotal = 3; let first = s.planStepAt; s.planTotal = 3
        check(first != nil && s.planStepAt == first, "Beginn eines Schritts wird nicht gemerkt"); usleep(2000)
        s.planDone = 1; check(s.planStepAt! > first!, "neuer Schritt beginnt nicht neu")

        // The edge has no jumps and always points away from the notch.
        for i in 0..<Int(edge.length * 2) {
            let p = edge.at(CGFloat(i) / 2), q = edge.at(CGFloat(i) / 2 + 0.5)
            if hypot(p.p.x - q.p.x, p.p.y - q.p.y) > 0.55 || abs(hypot(p.n.dx, p.n.dy) - 1) > 0.001 || CGRect(x: beside + 0.01, y: 0, width: 184.98, height: 32.99).contains(CGPoint(x: p.p.x + p.n.dx * 5, y: p.p.y + p.n.dy * 5)) {
                check(false, "Rand des Notch springt bei \(Double(i) / 2)"); break
            }
        }

        // Which state wins, and where light falls.
        let states: [(String, NotchState?, Bool, (IslandModel) -> Void)] = [
            ("ruht", NotchState.none, false, { $0.sessions = [] }),
            ("arbeitet", .working(.run), false, { m in m.sessions.removeAll { $0.status != .working }; m.sessions[0].planTotal = 0; m.sessions[0].activity = .run }),
            ("Plan", .working(.read), true, { m in m.sessions.removeAll { $0.status != .working }; m.sessions[0].activity = .read }),
            ("braucht dich", .waiting, true, { m in m.sessions = [m.sessions[0]]; m.sessions[0].status = .waiting }),
            ("fertig", nil, false, { m in m.sessions = [m.sessions[0]]; m.sessions[0].status = .done; m.sessions[0].doneAt = Date() }),
            ("fertig gesehen", NotchState.none, false, { m in m.sessions = [m.sessions[0]]; m.sessions[0].status = .done; m.sessions[0].doneAt = Date(); m.setHover(true); m.setHover(false) }),
            ("fertig vorbei", NotchState.none, false, { m in m.sessions = [m.sessions[0]]; m.sessions[0].status = .done; m.sessions[0].doneAt = Date().addingTimeInterval(-NotchState.glow - 1) }),
            ("Besprechung", NotchState.none, false, { m in m.sessions.removeAll { $0.status != .working }; m.inCall = true }),
            ("Anzeige aus", NotchState.none, false, { m in m.sessions.removeAll { $0.status != .working }; m.wave = .off }),
        ]
        for (name, want, steps, change) in states {
            for recording in [false, true] {
                let m = Demo.build(mode: "compact", notch: true).0
                m.meetingSetting = .auto; m.asks = []; m.wave = .fine
                m.islandSize = .light; m.auroraStrength = 1
                change(m)
                if recording { m.recState = .recording(since: now) }
                let got = NotchState.of(m)
                if let want { check(got == want, "\(name): Zustand \(got)") }
                if name == "fertig" { check(got.look == .finished, "Fertig leuchtet nicht weiter") }
                let shown = got == .none ? nil : PlanSteps.of(m)
                check((shown != nil) == steps, "\(name): Schritte \(shown == nil ? "fehlen" : "zu viel")")
                if let shown { check(shown.done == 2 && shown.total == 5, "\(name): Plan falsch gelesen") }
                check(NotchState.spoken(m).contains("Mitschnitt") == recording && NotchState.spoken(m).contains("Schritt 3 von 5") == steps, "\(name): VoiceOver sagt „\(NotchState.spoken(m))“")
                // Only when Claude needs you the island comes out of the notch, and then to both sides.
                let whole = IslandView.compactWidth(m), wide = got == .waiting, span = wide ? whole - 2 * NotchShape.earWidth : m.notchWidth
                check(wide ? whole > m.notchWidth + 80 && whole <= m.notchWidth + 2 * NotchWings.most : whole == m.notchWidth, "\(name): \(whole) pt breit, Notch \(m.notchWidth)")
                guard let img = LayoutCheck.render(m), let px = LayoutCheck.Pixels(img) else { check(false, "\(name): kein Bild"); continue }
                let from = Int((CGFloat(px.w) - span) / 2), to = px.w - from, strip = Int(m.topInset)
                func touched(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = px.rgb(x, y); return r < 246 || g > 9 || b < 246 }
                func count(_ xs: Range<Int>, _ ys: Range<Int>) -> Int { ys.reduce(0) { n, y in n + xs.filter { touched($0, y) }.count } }
                let lit = got != .none, tag = name + (recording ? " mit Mitschnitt" : "")
                // Without steps only the soft light around the rounding, with them a narrow strip on the left; never anything further out.
                let long = got.look?.full ?? 0, side = Int(got.look?.side ?? 0) + 6, room = steps ? side + 3 : side
                check(count(0..<(from - room - (wide ? 2 : 0)), 0..<120) == 0, "\(tag): Licht zu weit links")
                check(count((to + max(room, recording ? Int(NotchLight.recording.height) + 4 : 0))..<px.w, 0..<120) == 0, "\(tag): Licht zu weit rechts")
                check(count(from..<to, (strip + Int(long * 1.15) + 6)..<120) == 0, "\(tag): Licht zu weit unten")
                check((count((from - 4)..<from, (strip - 6)..<strip) > 0) == lit && (count(to..<(to + 4), (strip - 6)..<strip) > 0) == lit, "\(tag): Licht an den Rundungen \(lit ? "fehlt" : "zu viel")")
                check((count(from..<to, (strip + 2)..<(strip + 20)) > 0) == lit, "\(tag): Licht unter dem Notch \(lit ? "fehlt" : "zu viel")")
                // With a plan the finished left side shines clearly stronger than the open right one; gold shines everywhere.
                func shine(_ xs: Range<Int>) -> Int { (strip + 2..<strip + 16).reduce(0) { n, y in n + xs.reduce(0) { $0 + px.rgb($1, y).1 } } }
                let l = shine(from + 14..<from + 44), r = shine(to - 44..<to - 14)
                if name == "Plan" { check(Double(l) > 1.8 * Double(r) && r > 0, "\(tag): Fertiges leuchtet nicht stärker (\(l) gegen \(r))") }
                if name == "braucht dich" { check(Double(l) > 0.6 * Double(r) && Double(r) > 0.6 * Double(l), "\(tag): Gold leuchtet nicht überall (\(l) gegen \(r))") }
                // Nothing beside the notch is opaque black like an island.
                check(wide || !(0..<strip).contains { y in ((from - 36)..<(from - 1)).contains { px.lum($0, y) < 40 } }, "\(tag): schwarze Fläche links")
                // The line runs through to the top on both sides, unless the recording sits there.
                if lit, !wide { check((1..<strip - 12).allSatisfy { touched(from - 1, $0) && (recording || touched(to, $0)) }, "\(tag): Linie an der Seite nicht durchgezogen") }
                // The recording sticks to the upper right corner, whatever else is shown.
                let red = (4..<9).allSatisfy { y in let (r, g, b) = px.rgb(to + 3, y); return r > 235 && (90...140).contains(g) && (85...130).contains(b) }
                check(red == recording, "\(tag): Mitschnitt \(red ? "zu viel" : "fehlt oben rechts")")
            }
        }

        // A new prompt starts without the steps of the last one, but goes on with them if Claude does.
        let fed = IslandModel(persist: false), source = ClaudeSource(model: fed)
        func send(_ event: String, _ more: [String: Any] = [:]) { source.inject(["hook_event_name": event, "session_id": "plan", "cwd": "/tmp/probe"].merging(more) { $1 }, file: "plan") }
        func steps() -> [Int] { [fed.sessions.first?.planDone ?? -1, fed.sessions.first?.planTotal ?? -1] }
        send("UserPromptSubmit")
        send("PreToolUse", ["tool_name": "mcp__ccd_turn__update_plan", "tool_input": ["items": [["content": "a", "status": "completed"], ["content": "b", "status": "in_progress"], ["content": "c", "status": "pending"]]]])
        check(steps() == [1, 3], "Plan kommt nicht an: \(steps())")
        send("UserPromptSubmit"); check(steps() == [0, 0], "neuer Auftrag zeigt noch die Schritte des alten: \(steps())")
        send("PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/tmp/x"]]); check(steps() == [0, 0], "alte Schritte kommen ohne Plan zurück: \(steps())")
        send("PreToolUse", ["tool_name": "mcp__ccd_turn__update_plan", "tool_input": ["advance": true]]); check(steps() == [2, 3], "Plan geht nach einer Zwischennachricht verloren: \(steps())")

        // While something else is still running, „fertig“ only flashes.
        let both = Demo.build(mode: "compact", notch: true).0
        both.asks = []; both.wave = .fine; both.meetingSetting = .off; both.islandSize = .light
        both.sessions = [both.sessions[0], both.sessions[0]]; both.sessions[1].status = .done; both.sessions[1].doneAt = Date()
        check(NotchState.of(both).look == .done, "Fertig neben laufender Arbeit blitzt nicht nur auf")
        both.sessions[1].doneAt = Date().addingTimeInterval(-3)
        if case .working = NotchState.of(both) {} else { check(false, "Fertig verdeckt laufende Arbeit") }

        // The big flash: once per occasion, never in a call, never after it was seen.
        let f = Demo.build(mode: "compact", notch: true).0
        f.asks = []; f.wave = .fine; f.meetingSetting = .off; f.islandSize = .light; f.sessions = [f.sessions[0]]
        func flashes() -> Bool { f.flare = nil; f.light(.of(f), moving: true); return f.flare != nil }
        f.sessions[0].status = .working; check(!flashes(), "Aufleuchten bei der Arbeit")
        f.sessions[0].status = .waiting; f.sessions[0].updated = Date()
        var first1 = PermissionAsk(id: "f1", sessionID: f.sessions[0].id, project: "", tool: "Bash", detail: ""); first1.date = Date()
        f.asks = [first1]; check(flashes() && f.flare?.look == .waiting, "kein Aufleuchten bei einer Rückfrage")
        check(!flashes(), "dieselbe Rückfrage leuchtet zweimal auf")
        f.asks = []; check(!flashes(), "abgelaufene Rückfrage leuchtet noch einmal auf")
        f.asks = [PermissionAsk(id: "f2", sessionID: f.sessions[0].id, project: "", tool: "Bash", detail: "")]; check(flashes(), "zweite Rückfrage leuchtet nicht auf")
        f.asks = []; f.sessions[0].status = .done; f.sessions[0].doneAt = Date(); f.sessions[0].tookSeconds = 40
        check(flashes() && f.flare?.look == .finished && !flashes(), "Fertig leuchtet nicht genau einmal auf")
        f.sessions[0].doneAt = Date(); f.sessions[0].tookSeconds = 2; check(!flashes(), "sehr kurze Antwort leuchtet auf")
        f.sessions[0].doneAt = Date(); f.sessions[0].tookSeconds = 40; f.meetingSetting = .on; check(!flashes(), "Aufleuchten in der Besprechung")
        f.meetingSetting = .off; f.setHover(true); f.setHover(false); check(!flashes(), "schon Gesehenes leuchtet auf")
        f.flare = nil
        let full = Flare.size(CGSize(width: 1512, height: 982))
        check(full.width == 1512 && abs(full.height - 245.5) < 1, "Aufleuchten ist nicht ein Viertel des Bildschirms: \(full)")
        check((0...100).allSatisfy { FlareCurtain.reach(Double($0) / 50 - 1) <= 1 } && FlareCurtain.swell(1) < 0.01 && FlareCurtain.swell(0.6) > 0.5, "Vorhang wird abgeschnitten oder reicht nicht zur Seite")
        let look = FlareLayerView(look: .waiting, size: full, wait: 0.25); look.build(full, 1)
        check(look.root.sublayers?.count == FlareCurtain.folds + 1 && look.root.sublayers?.allSatisfy { $0.opacity == 0 && $0.animation(forKey: "flare") != nil } == true, "Vorhang bewegt sich nicht oder bleibt stehen")

        // Claude's notices stay closed, but nothing is ever answered unseen.
        let m = Demo.build(mode: "compact", notch: true).0
        m.asks = []; m.wave = .fine; m.meetingSetting = .off; m.islandSize = .light; m.claudeOpens = false; m.islandVisible = true
        m.sessions = [m.sessions[0]]; m.sessions[0].status = .waiting
        let sid = m.sessions[0].id
        func note(_ title: String) -> Notice { Notice(kind: .claude, appID: nil, appName: "Claude", title: title, body: "x", sessionID: sid) }
        var ask = PermissionAsk(id: "w", sessionID: sid, project: "lotse", tool: "Bash", detail: "rm -rf build\nsudo reboot")
        m.asks = [ask]; m.post(note(Agent.claude.waits))
        check(m.mode == .compact, "Rückfrage klappt trotz „Nur Licht“ auf")
        check(NotchWings.of(m) == NotchWings(kind: "Freigabe", project: "lotse", matter: "rm -rf build"), "Seiten zeigen die Freigabe falsch")
        check(m.visibleAsk == nil, "Freigabe gilt als gesehen, obwohl nur die Seiten zu sehen sind")
        ask.risk = "löscht"; m.asks = [ask]; check(NotchWings.of(m)?.kind == "Riskante Freigabe", "Seiten verschweigen das Risiko")
        m.meetingSetting = .on
        check(NotchWings.of(m).map { !($0.kind + $0.project + $0.matter).contains("lotse") && !$0.matter.contains("rm") } == true, "Seiten zeigen in der Besprechung Inhalte")
        m.meetingSetting = .off
        ask.later = true; m.asks = [ask]; check(NotchWings.of(m) == nil && NotchState.of(m) == .waiting, "„Später“ lässt die Seiten offen oder löscht das Gold")
        ask.later = false; m.asks = [ask]; m.resurfaceAsk()
        check(m.mode == .peek && m.visibleAsk?.id == "w", "Kürzel holt die Freigabe nicht hervor")
        m.mode = .compact; m.asks = []; m.sessions[0].status = .done; m.sessions[0].doneAt = Date(); m.post(note(Agent.claude.finished))
        check(m.mode == .compact, "Fertig klappt trotz „Nur Licht“ auf")
        m.claudeOpens = true; m.post(note(Agent.claude.finished)); check(m.mode == .peek, "Schalter „von selbst aufklappen“ wirkt nicht")
        m.mode = .compact; m.claudeOpens = false; m.wave = .off; m.post(note(Agent.claude.finished)); check(m.mode == .peek, "Ohne Licht verschwindet „fertig“ spurlos")
        m.mode = .compact; m.wave = .fine; m.islandSize = .wide; m.post(note(Agent.claude.finished)); check(m.mode == .peek, "Breite Insel klappt nicht mehr auf")
        m.mode = .compact

        // The layers in a window that never reaches the screen.
        let size = CGSize(width: 185 + 2 * beside, height: 33 + below), v = GlowLayerView(frame: CGRect(origin: .zero, size: size)), p = RunningLayerView(frame: v.frame), holder = NSView(frame: v.frame)
        let win = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = holder; holder.addSubview(v); holder.addSubview(p)
        v.set(.working(.read), share: nil, edge: edge, running: true); check(v.tally == (1, 0), "Licht am Anfang: \(v.tally)")
        v.set(.working(.run), share: nil, edge: edge, running: true); check(v.tally == (1, 0), "Farbe wechselt zu schnell: \(v.tally)")
        v.set(.waiting, share: nil, edge: edge, running: true); check(v.tally == (1, 1), "„Braucht dich“ kommt nicht sofort: \(v.tally)")
        p.set(a(2, 5), look: .working(.read), edge: edge, running: true); check(p.growing == 1, "laufendes Stück füllt sich nicht")
        check(p.ink == NSColor(RunningPiece.ink(a(2, 5), look: .working(.read), edge: edge)).cgColor && RunningPiece.ink(a(2, 5), look: .working(.read), edge: edge) != RunningPiece.ink(a(2, 5), look: .working(.write), edge: edge), "laufendes Stück hat nicht die Farbe des Zustands")
        p.set(a(5, 5), look: .working(.read), edge: edge, running: true); check(p.growing == 0, "am Ende füllt sich noch ein Stück")
        holder.subviews.forEach { $0.removeFromSuperview() }; win.close()
        return out
    }
}
