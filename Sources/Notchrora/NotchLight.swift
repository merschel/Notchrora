import AppKit
import QuartzCore
import SwiftUI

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
        case .read: return L("is reading")
        case .write: return L("is writing")
        case .run: return L("is running something##spoken")
        case .web: return L("is on the web##spoken")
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
        case .read: return L("Claude is reading")
        case .write: return L("Claude is writing")
        case .run: return L("runs something")
        case .web: return L("is on the web")
        case .think: return L("is thinking")
        case .need: return L("needs you")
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

    /// The tone the light takes on far from the notch: a little further towards violet and richer, as in real northern lights. Warm colours
    /// only deepen to amber and pink turns away from red: that would be a warning. White stays almost white.
    static func deep(_ c: Color) -> Color {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return c }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        n.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        guard s > 0.02 else { return c }
        if h < 0.2 { h = min(h, max(0.085, h - 0.025)) } else { h += min(0.07, max(-0.07, 0.78 - h)) }
        return Color(nsColor: NSColor(hue: h, saturation: min(1, s + (s < 0.3 ? 0.14 : 0.12)), brightness: b * 0.96, alpha: 1))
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

/// Claude's plan as light that wanders along the lower edge of the notch, from left to right. Its front is where Claude is working: brightest
/// there, calm where the plan is finished, faint where it is still open. Pure arithmetic, shared by the painted picture and the layers.
struct PlanSteps: Equatable {
    var done: Int
    var total: Int
    /// Since when the running step is being worked on.
    var since: Date

    /// So many steps are shown as single pieces. More cannot be counted at a glance; they are one line without gaps.
    static let single = 8
    /// Between two pieces.
    static let gap: CGFloat = 3
    /// After `pace` seconds the running step has 63 % of its way behind it, after two minutes two thirds.
    static let pace = 110.0

    var count: Int { max(total, 1) }
    var filled: Int { min(max(done, 0), count) }
    var over: Bool { filled == count }
    static func gap(of n: Int) -> CGFloat { n <= single ? gap : 0 }

    /// How much of the running step is lit after `t` seconds (0…1). Never quite full: that means finished.
    static func fill(after t: Double) -> Double { 0.1 + 0.75 * (1 - exp(-max(0, t) / pace)) }
    /// How much of the whole line is lit after `t` seconds in this step (0…1).
    func share(after t: Double) -> Double { over ? 1 : (Double(filled) + Self.fill(after: t)) / Double(count) }

    /// Where piece `i` of `n` lies on the edge. Only the straight lower edge carries steps: in the corners they looked chopped, beside the menu bar they got lost.
    static func piece(_ i: Int, of n: Int, _ edge: NotchEdge) -> ClosedRange<CGFloat> {
        let w = edge.flat / CGFloat(n), a = edge.side + edge.arc + CGFloat(i) * w, half = gap(of: n) / 2
        return a + half...a + w - half
    }
    /// Where the front of the light is (x in the picture). Once all is finished it has left the notch on the right.
    func front(after t: Double, _ edge: NotchEdge) -> CGFloat {
        if over { return edge.left + edge.width + PlanMask.beyond }
        let r = Self.piece(filled, of: count, edge)
        return edge.at(r.lowerBound + (r.upperBound - r.lowerBound) * Self.fill(after: t)).p.x
    }

    @MainActor static func of(_ m: IslandModel) -> PlanSteps? {
        guard !m.discreet, m.workLight else { return nil }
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
        guard !m.discreet, m.workLight else { return .none }
        // A colour just chosen in the settings is shown for a moment, even while Claude works.
        if let p = m.colorPreview { return p.state }
        if let at = sessions.filter({ $0.status == .done }).compactMap(\.doneAt).max() {
            let t = now.timeIntervalSince(at), stays = !sessions.contains { $0.status == .working }
            if (0..<(stays ? glow : flash)).contains(t), !stays || at > m.lastSeen { return .done(at, stays: stays) }
        }
        // The session whose steps are shown also gives the colour.
        if let s = sessions.first(where: { $0.status == .working && $0.planTotal > 0 }) ?? sessions.first(where: { $0.status == .working }) { return .working(s.activity) }
        return m.now < m.lightPreviewUntil ? .working(nil) : .none
    }

    var look: NotchLight.Look? {
        switch self {
        case .none: return nil
        case .waiting: return .waiting
        case .done(_, let stays): return stays ? .finished : .done
        case .working(let a): return .working(a)
        }
    }

    /// How many sessions work side by side; 0 for a single one, and wherever the light does not show either. Not while the island has grown to
    /// the sides: there is text then.
    @MainActor static func parallel(_ m: IslandModel) -> Int {
        guard m.hasNotch, !m.discreet, m.workLight, NotchWings.width(m) == 0 else { return 0 }
        let tour = m.sessions.filter { $0.id == "tour" }, n = (tour.isEmpty ? m.sessions : tour).filter { $0.status == .working }.count
        return n > 1 ? n : 0
    }

    /// For VoiceOver; the light itself says nothing to it.
    @MainActor static func spoken(_ m: IslandModel) -> String {
        var parts: [String] = []
        if case .recording = m.recState { parts.append(L("Recording##running")) }
        let state = of(m)
        switch state {
        case .none: break
        case .waiting:
            let who = m.asks.first?.agent ?? m.sessions.first { $0.status == .waiting }?.agent ?? .claude
            parts.append(L("\(who.name) needs you"))
            if let w = NotchWings.of(m), !m.asks.isEmpty { parts.append(([w.kind, w.project, w.matter].filter { !$0.isEmpty }).joined(separator: ", ")) }
        case .done: parts.append(L("done"))
        case .working(let a):
            let who = TopRow.workingForTrail(m)?.agent ?? .claude
            parts.append("\(who.name) \(a?.said ?? L("is working"))")
        }
        if state != .none, let d = PlanSteps.of(m) { parts.append(d.done >= d.total ? L("all steps done") : L("Step \(d.done + 1) of \(d.total)")) }
        let n = parallel(m)
        if n > 0 { parts.append(L("\(count: n) sessions working")) }
        return parts.isEmpty ? "Notchrora" : parts.joined(separator: ", ")
    }
}

/// Claude needs you: the island grows out of the notch to both sides and says what it is about, left the kind, right the matter. There are no
/// buttons here on purpose. Whoever allows something must see all of it, and that needs the open island (pointer on the notch, or ⌃⌥Y).
struct NotchWings: Equatable {
    var kind: String
    var project = ""
    var matter = ""
    /// Long text runs across the notch: its first words stand on the left behind the kind, the rest on the right. Empty: it fits on the right.
    var lead = "", rest = ""

    /// Air at the outer end and next to the notch.
    static let outer: CGFloat = 12, inner: CGFloat = 10
    /// Room for light and wings. The window itself is wider, for the week of to-dos.
    static let window: CGFloat = 920
    /// The widest a wing may become: up to half of the menu bar on its side, as far as the light still fits into the window.
    @MainActor static func most(_ m: IslandModel) -> CGFloat {
        max(190, min(m.notchRoom / 2, (Self.window - m.notchWidth) / 2 - NotchLight.beside).rounded(.down))
    }

    @MainActor static func of(_ m: IslandModel) -> NotchWings? {
        guard let w = said(m) else { return nil }
        let room = most(m)
        if let l = last, l.0 == w, l.1 == room { return l.2 }      // asked for with every movement of the pointer
        let f = w.flowing(room)
        last = (w, room, f)
        return f
    }
    @MainActor private static var last: (NotchWings, CGFloat, NotchWings)?

    /// Up to this width the project stays on the left and the matter on the right.
    static let calm: CGFloat = 220
    private static let chrome = NotchShape.earWidth + outer + 2 + inner

    /// Split between two words, so that both sides become as narrow as possible; the left one is never cut.
    private func flowing(_ most: CGFloat) -> NotchWings {
        let one = Self.chrome + max(Self.measure(left), Self.measure(matter)), words = matter.prefix(200).split(separator: " ").map(String.init)
        guard one > Self.calm, words.count > 1 else { return self }
        var best = self, width = one
        for i in 1..<words.count {
            var w = self
            w.lead = words[..<i].joined(separator: " "); w.rest = words[i...].joined(separator: " ")
            let l = Self.chrome + Self.measure(w.left), both = max(l, Self.chrome + Self.measure(w.rest))
            if l > most { break }
            if both < width { best = w; width = both }
        }
        return best
    }
    /// All of the text on the left, behind the kind what follows it.
    private var after: String { lead.isEmpty ? project : lead }
    private var left: String { kind + (after.isEmpty ? "" : " · " + after) }

    @MainActor private static func said(_ m: IslandModel) -> NotchWings? {
        guard m.hasNotch, NotchState.of(m) == .waiting else { return nil }
        if m.sessions.contains(where: { $0.id == "tour" }) { return NotchWings(kind: L("Permission"), project: L("Demo"), matter: L("Rebuild the app")) }
        guard let a = m.asks.first(where: { !$0.later }) else {
            // Put off with „Später“: the golden light alone remains.
            guard m.asks.isEmpty, let s = m.sessions.first(where: { $0.status == .waiting }) else { return nil }
            return NotchWings(kind: L("\(s.agent.name) is waiting"), matter: m.discreet ? L("for you") : s.project)
        }
        let kind = a.isQuestion ? L("Question") : a.risk.isEmpty ? L("Permission") : L("Risky permission")
        // In a call or while the screen is shared neither project nor contents.
        if m.discreet { return NotchWings(kind: kind, matter: L("from \(a.agent.name)##asker")) }
        // Of a question only the question: an example behind it is in the open island.
        func question(_ s: String) -> String { s.firstIndex(of: "?").map { String(s[...$0]) } ?? s }
        let first = (a.isQuestion ? question(a.questions[0].text) : a.summary.isEmpty ? a.detail : a.summary).components(separatedBy: "\n").first ?? ""
        return NotchWings(kind: kind, project: a.project, matter: first.isEmpty ? ClaudeSource.readable(a.tool) : a.isQuestion ? first : ClaudeSource.shorten(first))
    }

    private static func measure(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width) }
    /// Both sides are equally wide, the notch stays in the middle.
    @MainActor static func width(_ m: IslandModel) -> CGFloat {
        guard let w = of(m) else { return 0 }
        return min(most(m), chrome + max(measure(w.left), measure(w.lead.isEmpty ? w.matter : w.rest)))
    }

    struct Row: View {
        var wings: NotchWings
        var notch: CGFloat
        var body: some View {
            // Running across the notch both halves lean against it, so that they read as one.
            let runs = !wings.lead.isEmpty
            HStack(spacing: 0) {
                (Text(wings.kind).foregroundColor(LightColor.need.ink) + Text(wings.after.isEmpty ? "" : " · " + wings.after).foregroundColor(runs ? Theme.text : Theme.soft))
                    .truncationMode(.tail).frame(maxWidth: .infinity, alignment: runs ? .trailing : .leading)
                Color.clear.frame(width: notch + 2 * inner)
                Text(runs ? wings.rest : wings.matter).foregroundColor(Theme.text).truncationMode(.tail).frame(maxWidth: .infinity, alignment: runs ? .leading : .trailing)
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

    /// The edge the light of `m` sits on. With wings the island itself is the edge; its black is narrower than its frame by the ears of `NotchShape`.
    @MainActor static func of(_ m: IslandModel) -> NotchEdge {
        let wide = NotchWings.width(m) > 0, recording = if case .recording = m.recState { true } else { false }
        return NotchEdge(left: NotchLight.beside, width: wide ? IslandView.compactWidth(m) - 2 * NotchShape.earWidth : m.notchWidth, strip: IslandView.strip(m),
                         radius: wide ? 11 : 10, spare: recording ? 14 : 0, strength: NotchState.of(m) == .waiting ? 1 : m.auroraStrength, paint: m.lightPaint)
    }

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
        let edge = NotchEdge.of(model), width = edge.width
        ZStack(alignment: .topLeading) {
            if let look = state.look { Glow(look: look, plan: plan, edge: edge).transition(.opacity.animation(Motion.fade)) }
            if let plan, let look = state.look { PlanLine(plan: plan, look: look, edge: edge).transition(.opacity.animation(Motion.fade)) }
            SessionDots(count: NotchState.parallel(model), edge: edge)
            // A running recording must never go unnoticed, whatever else is shown.
            if recording { RecordTab(edge: edge) }
        }
        .frame(width: width + 2 * Self.beside, height: edge.strip + Self.below, alignment: .topLeading)
        .background(alignment: .top) { // In the app the big light has its own window (`FlareWindow`); here only for previews.
            if !Aurora.live, let f = model.flare { FlareLight.picture(f.look, edge, screen: 982).fixedSize() } }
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

    /// One dot per session on the left side, from the top down, if at least two work side by side. White with a dark rim, so that they stand out
    /// from every colour of the light and on white windows. They lie on the line at the edge and are no part of `NotchEdge`: every change of
    /// that draws the whole light anew.
    struct SessionDots: View {
        var count: Int
        var edge: NotchEdge

        static let size: CGFloat = 3.6, gap: CGFloat = 1.6, rim: CGFloat = 0.9, top: CGFloat = 1.2, out: CGFloat = 1.9
        /// More do not fit on the straight side: four mean „four or more“.
        static let most = 4
        static func shown(_ n: Int) -> Int { n > 1 ? min(n, most) : 0 }
        static func place(_ i: Int, _ edge: NotchEdge) -> CGPoint { CGPoint(x: edge.left - out, y: top + size / 2 + CGFloat(i) * (size + gap)) }

        var body: some View {
            ZStack(alignment: .topLeading) {
                ForEach(0..<Self.shown(count), id: \.self) { i in
                    Circle().fill(.white).frame(width: Self.size, height: Self.size)
                        .background { Circle().fill(.black.opacity(0.75)).padding(-Self.rim) }
                        .position(Self.place(i, edge))
                        .transition(.opacity.animation(Motion.fade))
                }
            }
            .frame(width: edge.room.width, height: edge.room.height, alignment: .topLeading)
        }
    }

    // MARK: Light

    /// One picture of the light. It consists of a still wash, of veils that stand around the corners, and of three bands that drift past below
    /// the notch: broad folds, veils and fine rays, each at its own speed. Where they meet, the light gathers and its lower edge sinks.
    struct Veils: View {
        enum Part: Hashable {
            /// The wash with the bright line at the edge.
            case wash
            /// Every second veil around the corners and up the sides; they only grow stronger and fainter.
            case ends(Int)
            case band(Int)
            static let all: [Part] = [.wash, .ends(0), .ends(1)] + Band.all.indices.map { .band($0) }
        }
        /// A strip of veils that repeats after `tile` and drifts by `speed` points a second (to the right, if positive).
        struct Band {
            var tile: CGFloat, count: Int, speed: Double
            /// Narrowest and widest veil, softness, length and strength of them.
            var thin: CGFloat, wide: CGFloat, blur: CGFloat, long: CGFloat, power: Double
            var period: Double { Double(tile) / abs(speed) }
            /// Where the strip begins at the time `t`, seen from the left side of the notch.
            func start(_ t: Double) -> CGFloat {
                let p = CGFloat((t / period).truncatingRemainder(dividingBy: 1))
                return speed > 0 ? -tile * (1 - p) : -tile * p
            }
            static let all = [Band(tile: 164, count: 11, speed: 4.5, thin: 14, wide: 30, blur: 3.5, long: 0.94, power: 0.62),
                              Band(tile: 134, count: 11, speed: -3, thin: 5, wide: 20, blur: 2.4, long: 1, power: 0.68),
                              Band(tile: 118, count: 9, speed: 8, thin: 1.6, wide: 4, blur: 1, long: 0.95, power: 0.6)]
        }

        var part: Part
        var look: Look
        /// With a plan the light is a little longer and stronger, `PlanMask` takes away from it; the line at the edge is drawn by `PlanLine`.
        var steps = false
        var edge: NotchEdge

        static let period = 7.0
        /// With a plan: so much longer and stronger is the light at its front than the usual one.
        static let more: CGFloat = 1.15, power = 1.7
        /// So far behind the edge of the notch the veils begin.
        static let behind: CGFloat = 4
        /// How strong a part is at the time `t`; parts take turns.
        static func strength(_ p: Part, _ x: Double) -> Double { if case .band = p { return 0.82 + 0.18 * x } else { return 0.62 + 0.38 * x } }
        static func phase(_ p: Part) -> Double {
            switch p { case .wash: return 0; case .ends(let k): return -Double(k) / 2; case .band(let k): return 0.2 - Double(k) / 3 }
        }

        static func noise(_ a: Int, _ b: Int) -> Double { let x = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453; return x - x.rounded(.down) }
        /// A slow wave (0…1) that repeats after 1 and does not look regular.
        static func wave(_ x: Double, _ phase: Double) -> Double { 0.5 + 0.32 * sin((x + phase) * 2 * .pi) + 0.18 * sin((2 * x + phase * 3.7) * 2 * .pi) }

        /// The place the bands drift in, and their share of the light at `x`: they come and go softly in front of the corners.
        static func place(_ edge: NotchEdge) -> CGRect { CGRect(x: edge.left, y: edge.strip - behind, width: edge.width, height: NotchLight.below + behind) }
        static func share(_ x: CGFloat, _ edge: NotchEdge) -> Double {
            let a = min(1, max(0, (min(x - edge.left, edge.left + edge.width - x) - 3) / (edge.radius + 12)))
            return Double(a * a * (3 - 2 * a))
        }
        /// The same as stops of a gradient over `place`.
        static func stops(_ edge: NotchEdge) -> [(at: CGFloat, k: Double)] {
            let w = edge.width, end = min(w / 2, edge.radius + 15), left = (0...8).map { end * CGFloat($0) / 8 }
            return (left + left.reversed().map { w - $0 }).map { ($0 / w, share(edge.left + $0, edge)) }
        }

        /// How far the light reaches at `s`.
        private func reach(_ s: CGFloat) -> CGFloat {
            (look.side + (look.full - look.side) * edge.bottom(s)) * (steps ? Self.more : 1) * edge.stretch
        }
        private func weight(_ s: CGFloat) -> Double {
            // The sides fade out upwards, so that the light belongs to the rounding and does not end at the edge of the screen.
            let up = max(0, edge.side - min(s, edge.length - s))
            return Double(max(0, 1 - up / (look == .waiting ? 40 : 17))) * (steps ? Self.power : 1)
        }
        /// Light over its own length: bright and pale at the notch, then its colour, at the far end the deep tone.
        static func fading(_ c: Color, _ k: Double) -> Gradient {
            let deep = LightColor.deep(c)
            func stop(_ c: Color, _ k: Double, _ at: CGFloat) -> Gradient.Stop { .init(color: c.opacity(min(1, k)), location: at) }
            return Gradient(stops: [stop(tone([c, .white], 0.18), k, 0), stop(c, k * 0.8, 0.26), stop(tone([c, deep], 0.7), k * 0.55, 0.55), stop(deep, k * 0.27, 0.8), stop(deep, 0, 1)])
        }

        @ViewBuilder var body: some View {
            if case .band(let k) = part { band(Self.Band.all[k], k) } else { around }
        }

        /// One strip, long enough to drift by a whole `tile` without an end coming into sight.
        private func band(_ b: Band, _ k: Int) -> some View {
            let full = look.full * (steps ? Self.more : 1) * edge.stretch, power = (steps ? Self.power : 1) * edge.strength * b.power
            return Canvas { g, size in
                var soft = g; soft.addFilter(.blur(radius: b.blur))
                let step = b.tile / CGFloat(b.count), times = Int((size.width / b.tile).rounded(.up))
                for i in 0..<b.count {
                    func noise(_ n: Int) -> Double { Self.noise(i, 40 + 10 * k + n) }
                    let x = (CGFloat(i) + 0.5 + 1.3 * CGFloat(noise(1) - 0.5)) * step, at = Double(x / b.tile), phase = Double(k) * 0.37
                    let w = b.thin + (b.wide - b.thin) * CGFloat(noise(2) * noise(2))
                    // Folds: where the curtain hangs low it is also brighter. Neighbours belong together, only a little is chance.
                    let low = Self.wave(at, phase), fold = low * low * (3 - 2 * low), h = full * b.long * CGFloat(0.3 + 0.62 * fold + 0.08 * noise(3))
                    let light = Self.fading(Self.tone(look.tones, Self.wave(at, phase + 0.45)), (0.5 + 0.4 * fold + 0.2 * (noise(4) - 0.5)) * power)
                    for r in -1...times {
                        let x = x + CGFloat(r) * b.tile
                        soft.fill(Path(CGRect(x: x - w / 2, y: 0, width: w, height: h + Self.behind)),
                                  with: .linearGradient(light, startPoint: CGPoint(x: 0, y: Self.behind), endPoint: CGPoint(x: 0, y: h + Self.behind)))
                    }
                }
            }
            .frame(width: edge.width + b.tile, height: Self.place(edge).height)
        }

        private var around: some View {
            Canvas { g, _ in
                // Whole pieces of about 4.4 pt, so that the light does not stop short of the top right.
                let n = max(1, Int((edge.length / 4.4).rounded())), step = edge.length / CGFloat(n)
                /// The piece of light between `a` and `b`, `h` long. In the corners it opens like a fan.
                func veil(_ c: GraphicsContext, _ a: CGFloat, _ b: CGFloat, _ h: CGFloat, _ light: Gradient) {
                    let p = edge.at(a), q = edge.at(b), m = edge.at((a + b) / 2)
                    func out(_ e: (p: CGPoint, n: CGVector), _ d: CGFloat) -> CGPoint { CGPoint(x: e.p.x + e.n.dx * d, y: e.p.y + e.n.dy * d) }
                    var path = Path()
                    path.move(to: out(p, -3)); path.addLine(to: out(p, h)); path.addLine(to: out(q, h)); path.addLine(to: out(q, -3)); path.closeSubpath()
                    c.fill(path, with: .linearGradient(light, startPoint: m.p, endPoint: out(m, h)))
                }
                let tones = look.tones
                if case .ends(let fold) = part {
                    var soft = g; soft.addFilter(.blur(radius: 1.6))
                    for i in 0..<n where (i / 2) % 2 == fold {
                        let s = (CGFloat(i) + 0.5) * step, w = step * (0.45 + 0.75 * CGFloat(Self.noise(i, 5))), x = s + CGFloat(Self.noise(i, 1) - 0.5) * step * 0.6
                        let own = 1 - Self.share(edge.at(x).p.x, edge)
                        guard own > 0 else { continue }
                        veil(soft, max(0, x - w / 2), min(edge.length, x + w / 2), reach(s) * (0.62 + 0.38 * CGFloat(Self.noise(i, 7))),
                             Self.fading(Self.tone(tones, Double(s / edge.length)), (0.45 + 0.5 * Self.noise(i, 3)) * weight(s) * own * edge.strength))
                    }
                } else {
                    // A soft shadow of the same shape: on a white window or menu bar pale colours would not be seen at all.
                    var dark = g; dark.addFilter(.blur(radius: 2.5))
                    var wash = g; wash.addFilter(.blur(radius: 2))
                    /// Below the notch the wash hangs in shallow folds too.
                    func hang(_ s: CGFloat) -> CGFloat { reach(s) * (1 - edge.bottom(s) * CGFloat(0.28 + 0.22 * Self.wave(Double(s / edge.length) * 2, 0.1))) }
                    let shadow = Gradient(stops: [(1, 0), (0.6, 0.4), (0.2, 0.75), (0, 1)].map { .init(color: .black.opacity(0.28 * $0.0), location: $0.1) })
                    for i in 0..<n {
                        let s = (CGFloat(i) + 0.5) * step
                        var c = dark; c.opacity = weight(s) / (steps ? Self.power : 1)
                        veil(c, s - step / 2 - 0.3, s + step / 2 + 0.3, hang(s), shadow)
                    }
                    for i in 0..<n {
                        let s = (CGFloat(i) + 0.5) * step
                        veil(wash, s - step / 2 - 0.3, s + step / 2 + 0.3, hang(s) * 0.85, Self.fading(Self.tone(tones, Double(s / edge.length)), 0.45 * weight(s) * edge.strength))
                    }
                    if steps {
                        dark.stroke(Path(edge.path(0...edge.length - edge.spare, out: 1)), with: .color(.black.opacity(0.5)), lineWidth: 3.5)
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

        /// Size of the picture of a part.
        static func size(_ p: Part, _ edge: NotchEdge) -> CGSize {
            if case .band(let k) = p { return CGSize(width: edge.width + Band.all[k].tile, height: place(edge).height) }
            return edge.room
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
        var plan: PlanSteps?
        var edge: NotchEdge
        @ObservedObject private var sight = RingSight.shared
        @State private var over = false

        /// Period of the golden pulse, as in the island.
        static let pulse = 2.1

        var body: some View {
            if Aurora.live && !Theme.calm {
                GlowLayers(look: look, plan: plan, edge: edge, running: sight.visible)
            } else {
                Self.picture(look, plan: plan, edge: edge, t: 0).opacity(over ? 0 : 1).id(look).transition(.opacity.animation(Motion.fade))
                    .onAppear {
                        guard look == .done, Aurora.live else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + NotchState.flash) { over = true }
                    }
            }
        }

        static func picture(_ look: Look, plan: PlanSteps?, edge: NotchEdge, t: Double) -> some View {
            func veils(_ p: Veils.Part) -> some View {
                Veils(part: p, look: look, steps: plan != nil, edge: edge).opacity(p == .wash ? 1 : Veils.strength(p, sin((t / Veils.period + Veils.phase(p)) * 2 * .pi)))
            }
            let place = Veils.place(edge)
            let light = ZStack(alignment: .topLeading) {
                ForEach([Veils.Part.wash, .ends(0), .ends(1)], id: \.self) { veils($0) }
                ZStack(alignment: .topLeading) {
                    ForEach(Veils.Band.all.indices, id: \.self) { k in veils(.band(k)).offset(x: Veils.Band.all[k].start(t)) }
                }
                .frame(width: place.width, height: place.height, alignment: .topLeading)
                .mask { LinearGradient(stops: Veils.stops(edge).map { .init(color: .black.opacity($0.k), location: $0.at) }, startPoint: .leading, endPoint: .trailing) }
                .offset(x: place.minX, y: place.minY)
            }
            .frame(width: edge.room.width, height: edge.room.height, alignment: .topLeading)
            return Group { if let plan { light.mask(alignment: .topLeading) { PlanMask.picture(front: plan.front(after: PlanLine.elapsed(plan), edge), edge) } } else { light } }
        }
    }

    // MARK: Plan

    /// The line at the edge while there is a plan: calm at the sides and around the corners, below one piece per step (or one line for many).
    /// Finished is thick and coloured, open is thin and faint, and a bright tip marks the place where Claude is working.
    struct PlanLine: View {
        var plan: PlanSteps
        var look: Look
        var edge: NotchEdge
        @ObservedObject private var sight = RingSight.shared
        var body: some View {
            if Aurora.live && !Theme.calm {
                PlanLineLayers(plan: plan, look: look, edge: edge, running: sight.visible)
            } else {
                Self.picture(plan, look: look, edge: edge, t: Self.elapsed(plan))
            }
        }

        /// For previews: `AURORA_STEP_T=60` shows the running step after a minute.
        private static let fixed = ProcessInfo.processInfo.environment["AURORA_STEP_T"].flatMap(Double.init)
        static func elapsed(_ d: PlanSteps) -> Double { fixed ?? Date().timeIntervalSince(d.since) }

        static let thick: CGFloat = 2.6, thin: CGFloat = 1.5, out: CGFloat = 1.1
        static let calm = 0.8, open = 0.45
        /// The tip becomes brighter over this length.
        static let tip: CGFloat = 26

        static func inks(_ look: Look) -> [Color] { look.tones.map { Veils.tone([$0, .white], 0.1) } }
        static func bright(_ look: Look) -> Color { Veils.tone([look.tones[0], .white], 0.85) }

        /// Both sides with their corners.
        static func sides(_ edge: NotchEdge) -> CGPath {
            let p = CGMutablePath(), a = edge.side + edge.arc
            p.addPath(edge.path(0...a, out: 0.7)); p.addPath(edge.path(a + edge.flat...edge.length - edge.spare, out: 0.7))
            return p
        }
        /// All steps, equally long: the lit share of the path is the lit share of the plan.
        static func steps(_ n: Int, _ edge: NotchEdge) -> CGPath {
            let p = CGMutablePath(), d = PlanSteps.gap(of: n) > 0 ? n : 1
            for i in 0..<d {
                let r = PlanSteps.piece(i, of: d, edge), whole = d == n ? r : edge.side + edge.arc...edge.side + edge.arc + edge.flat
                p.move(to: CGPoint(x: edge.at(whole.lowerBound).p.x, y: edge.strip + out)); p.addLine(to: CGPoint(x: edge.at(whole.upperBound).p.x, y: edge.strip + out))
            }
            return p
        }
        static func tipFrame(_ front: CGFloat, _ edge: NotchEdge) -> CGRect { CGRect(x: front - tip, y: edge.strip + out - thick / 2, width: tip, height: thick) }

        static func picture(_ d: PlanSteps, look: Look, edge: NotchEdge, t: Double) -> some View {
            Canvas { g, _ in
                let ink = GraphicsContext.Shading.linearGradient(Gradient(colors: inks(look)), startPoint: CGPoint(x: edge.left, y: 0), endPoint: CGPoint(x: edge.left + edge.width, y: 0))
                let all = Path(steps(d.count, edge))
                var faint = g; faint.opacity = open; faint.stroke(all, with: ink, lineWidth: thin)
                var still = g; still.opacity = calm; still.stroke(Path(sides(edge)), with: ink, lineWidth: 1.8)
                g.stroke(all.trimmedPath(from: 0, to: d.share(after: t)), with: ink, lineWidth: thick)
                var top = g; top.clip(to: all.strokedPath(StrokeStyle(lineWidth: thick)))
                let r = tipFrame(d.front(after: t, edge), edge)
                top.fill(Path(r), with: .linearGradient(Gradient(colors: [bright(look).opacity(0), bright(look)]), startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.minY)))
            }
            .frame(width: edge.room.width, height: edge.room.height)
        }
    }

    /// What the colours mean, and the choice of them, for the settings.
    struct Colors: View {
        @ObservedObject var model: IslandModel
        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("Colours of the northern lights"))
                    Spacer()
                    if !model.lightColors.isEmpty { Button(L("Reset")) { model.resetLightColors() }.controlSize(.small) }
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
                Text(L("Click a field to change its colour. The notch shows it for a few seconds so you can try it. When Claude is done, the four colours of the work glow together."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Plan in the light

/// What a plan takes away from the light: a still picture, faint everywhere, and one that moves with the front. That one is calm behind the
/// front, full at it, and runs out softly ahead. Less light is also shorter light. Only the moving picture changes from step to step.
struct PlanMask: View {
    /// The one that moves with the front, or the still one.
    var moving: Bool
    var edge: NotchEdge

    /// The light rises to the front over `rise` and runs out ahead of it over `fall`; `beyond` the notch nothing of the front is left to see.
    static let rise: CGFloat = 34, fall: CGFloat = 38, beyond: CGFloat = NotchLight.beside + rise
    static let open = 0.23, sides = 0.31, done = 0.21

    /// In the moving picture the front lies here; it reaches back over the whole notch from anywhere.
    static func origin(_ edge: NotchEdge) -> CGFloat { (edge.room.width + beyond).rounded(.up) }
    static func size(_ edge: NotchEdge) -> CGSize { CGSize(width: origin(edge) + fall, height: edge.room.height) }

    private static func soft(_ x: CGFloat) -> CGFloat { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
    /// Strength and length of the light (0…1), `x` ahead of the front.
    static func ahead(_ x: CGFloat) -> (k: Double, long: CGFloat) {
        if x > 0 { let a = soft(1 - x / fall); return (Double(a), 0.62 + 0.88 * a) }
        let a = soft(1 + x / rise)
        return (done + (1 - done) * Double(a), 0.85 + 0.65 * a)
    }

    var body: some View {
        Canvas { g, size in
            let whole = NotchLight.Look.working(nil).full * NotchLight.Veils.more * edge.stretch, right = edge.left + edge.width
            for i in 0..<Int(size.width.rounded(.up)) {
                let x = CGFloat(i) + 0.5
                let (k, long): (Double, CGFloat) = if moving { Self.ahead(x - Self.origin(edge)) } else {
                    // The sides and corners are a little stronger than the open steps between them.
                    { let a = Self.soft((min(x - edge.left, right - x) - edge.radius) / 24); return (Self.sides + (Self.open - Self.sides) * Double(a), 0.85 - 0.23 * a) }()
                }
                guard k > 0 else { continue }
                // Full down to the edge, then gone at `long` times the length of the light.
                let end = whole * long, from = max(0, end - whole * 0.6), h = size.height - edge.strip
                g.fill(Path(CGRect(x: CGFloat(i), y: 0, width: 1, height: edge.strip)), with: .color(.black.opacity(k * Double(min(1, end / (whole * 0.6))))))
                g.fill(Path(CGRect(x: CGFloat(i), y: edge.strip, width: 1, height: h)), with: .linearGradient(
                    Gradient(colors: [.black.opacity(k), .black.opacity(0)]), startPoint: CGPoint(x: 0, y: edge.strip + from), endPoint: CGPoint(x: 0, y: edge.strip + end)))
            }
        }
        .frame(width: moving ? Self.size(edge).width : edge.room.width, height: edge.room.height)
    }

    static func picture(front: CGFloat, _ edge: NotchEdge) -> some View {
        ZStack(alignment: .topLeading) {
            PlanMask(moving: false, edge: edge)
            PlanMask(moving: true, edge: edge).offset(x: front - origin(edge))
        }
        .frame(width: edge.room.width, height: edge.room.height, alignment: .topLeading).clipped()
    }
}

// MARK: - Flare

/// When Claude is done or needs you, the light flares up once, down to a quarter of the screen, so that nobody misses it. Then the usual light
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
            guard m.hasNotch, !m.discreet else { return nil }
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
}

/// The light around the notch, only much larger: it stands upright on the same edge at every place, so it falls straight down below the notch,
/// opens like a fan around the corners and points sideways at the sides.
struct FlareLight: View {
    /// −1: the broad glow with its shadow; otherwise every third veil.
    var fold: Int
    var look: NotchLight.Look
    /// The edge of the small light, moved to the right by the room this one needs.
    var edge: NotchEdge
    /// How far it reaches below the notch. At the sides it reaches as far as `edge.left`, in the same proportion as the small light.
    var down: CGFloat
    static let folds = 3

    init(fold: Int, look: NotchLight.Look, edge e: NotchEdge, screen height: CGFloat) {
        self.fold = fold; self.look = look; edge = e
        down = (height / 4).rounded() - e.strip
        edge.left = (down * look.side / look.full).rounded()
    }

    var size: CGSize { CGSize(width: edge.width + 2 * edge.left, height: edge.strip + down) }

    /// All of it on top of each other, at its brightest.
    static func picture(_ look: NotchLight.Look, _ edge: NotchEdge, screen: CGFloat) -> some View {
        ZStack { ForEach(-1..<folds, id: \.self) { FlareLight(fold: $0, look: look, edge: edge, screen: screen) } }
    }

    /// Walking along the edge in even steps would leave the fan at the corners with a handful of broad beams. So the way (0…1) is measured
    /// further out, where the light has opened.
    func place(_ way: CGFloat) -> CGFloat {
        let open = 1 + down * 0.6 / edge.radius
        let parts = [(edge.side, 1), (edge.arc, open), (edge.flat, 1), (edge.arc, open), (edge.side, 1)]
        var left = way * parts.reduce(0) { $0 + $1.0 * $1.1 }, s: CGFloat = 0
        for (long, k) in parts {
            if left <= long * k { return s + left / k }
            left -= long * k; s += long
        }
        return edge.length
    }
    /// How far the light reaches at `s`; two slow waves, so that its end hangs in folds.
    func reach(_ s: CGFloat, _ way: CGFloat) -> CGFloat {
        let u = Double(way) * 2 - 1
        return (edge.left + (down - edge.left) * edge.bottom(s)) * CGFloat(0.88 + 0.07 * sin(u * 8.3 + 0.9) + 0.04 * sin(u * 19 + 2.1))
    }

    var body: some View {
        Canvas { g, _ in
            typealias V = NotchLight.Veils
            let tones = look.tones, n = 110
            /// A piece of light between two places of the way, `long` parts of the reach there.
            func veil(_ c: GraphicsContext, _ a: CGFloat, _ b: CGFloat, _ long: CGFloat, _ light: Gradient) {
                let way = (a + b) / 2, s = place(way), m = edge.at(s), h = reach(s, way) * long
                func out(_ w: CGFloat, _ d: CGFloat) -> CGPoint { let e = edge.at(place(min(1, max(0, w)))); return CGPoint(x: e.p.x + e.n.dx * d, y: e.p.y + e.n.dy * d) }
                var path = Path()
                path.move(to: out(a, -6)); path.addLine(to: out(a, h)); path.addLine(to: out(b, h)); path.addLine(to: out(b, -6)); path.closeSubpath()
                c.fill(path, with: .linearGradient(light, startPoint: m.p, endPoint: out(way, h)))
            }
            var dark = g, glow = g, soft = g
            dark.addFilter(.blur(radius: 10)); glow.addFilter(.blur(radius: 6)); soft.addFilter(.blur(radius: 2.5))
            for i in 0..<n {
                let step = 1 / CGFloat(n), way = (CGFloat(i) + 0.5) * step, s = place(way)
                // As with the small light the sides grow fainter towards the edge of the screen.
                let k = Double(1 - max(0, edge.side - min(s, edge.length - s)) / 40), color = V.tone(tones, Double(way))
                if fold < 0 {
                    let a = way - step * 0.52, b = way + step * 0.52
                    veil(dark, a, b, 1, Gradient(stops: [(1, 0), (0.6, 0.4), (0, 1)].map { .init(color: .black.opacity(0.28 * k * $0.0), location: $0.1) }))
                    veil(glow, a, b, 0.96, V.fading(color, 0.8 * k))
                } else if i % Self.folds == fold {
                    let x = way + CGFloat(V.noise(i, 21) - 0.5) * step, w = step * (0.4 + 1.1 * CGFloat(V.noise(i, 23)))
                    veil(soft, x - w / 2, x + w / 2, 0.66 + 0.34 * CGFloat(V.noise(i, 25)), V.fading(V.tone([color, .white], 0.25), (0.35 + 0.65 * V.noise(i, 27)) * k))
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Runs once and is empty afterwards; like all light moved by the window server.
final class FlareLayerView: NotchLayerView {
    private let light: FlareLight, wait: Double
    let size: CGSize
    private var started = false
    override var wanted: CGSize? { size }

    /// `wait`: the island first has to grow to the sides, and a new window has to settle.
    init(look: NotchLight.Look, edge: NotchEdge, screen: CGFloat, wait: Double) {
        light = FlareLight(fold: -1, look: look, edge: edge, screen: screen); size = light.size; self.wait = wait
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
        for k in -1..<FlareLight.folds {
            // Large and soft: single resolution is enough.
            var part = light; part.fold = k
            let l = Self.layer(Self.image(part, size, 1), size, 1)
            l.anchorPoint = CGPoint(x: 0.5, y: 0); l.position = CGPoint(x: size.width / 2, y: 0); l.opacity = 0
            // It starts as large as the notch, hidden behind it, and grows out of it on all sides; then every picture grows on at its own speed.
            // Never larger than drawn: a gap would open between the notch and the light.
            let wide = CAKeyframeAnimation(keyPath: "transform.scale.x"), long = CAKeyframeAnimation(keyPath: "transform.scale.y"), shine = CAKeyframeAnimation(keyPath: "opacity")
            let grown = 1 - 0.02 * Double(k + 2)
            wide.values = [Double(light.edge.width / size.width), grown, (1 + grown) / 2, 1]; long.values = [Double(light.edge.strip / size.height), grown, (1 + grown) / 2, 1]
            shine.values = [0, 1, 0.9, 0]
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

    /// `--ring-compare`: the movement as pictures on black, around the notch and around the island grown to the sides.
    @MainActor static func film(_ dir: URL) {
        for (name, look, width) in [("gold", NotchLight.Look.waiting, CGFloat(520)), ("fertig", .finished, 185)] {
            for (i, t) in [0.12, 0.35, 0.7, 1.3, 2.0].enumerated() {
                let v = FlareLayerView(look: look, edge: NotchEdge(left: 0, width: width, strip: 33.7), screen: 982, wait: 0)
                v.build(v.size, 1)
                // The island in front of it.
                let island = CALayer(), e = v.light.edge
                island.frame = CGRect(x: e.left, y: -e.radius, width: e.width, height: e.strip + e.radius); island.cornerRadius = e.radius; island.backgroundColor = .black
                v.root.addSublayer(island)
                guard let image = LayerPicture.take(v.root, v.size, at: CACurrentMediaTime() + t, scale: 1) else { continue }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("aufleuchten-\(name)-\(i).png"))
            }
        }
    }
}

/// The big light has a window of its own right behind the island. It never takes a click. Once there it stays, empty:
/// macOS takes a new window off the screen again for about 0.13 s right after it has appeared, which made the light flicker (28.12.2026).
final class FlareWindow {
    private var panel: NSPanel?
    static let settle = 0.2

    func show(_ f: Flare, on screen: NSRect, middle: CGFloat, edge: NotchEdge, late: Bool, behind island: NSWindow) {
        let new = panel == nil, p = panel ?? IslandPanel()
        let light = FlareLayerView(look: f.look, edge: edge, screen: screen.height, wait: (late ? 0.25 : 0) + (new ? Self.settle : 0)), size = light.size
        p.setFrame(NSRect(x: middle - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height), display: false)
        p.contentView = light
        p.order(.below, relativeTo: island.windowNumber)
        panel = p
    }
    func clear() { panel?.contentView = NSView() }
}

// MARK: - Layers

/// The moving versions are Core Animation layers: the window server moves them at full frame rate and Notchrora draws nothing meanwhile.
/// Their contents are the painted views above, so both look the same.
private struct GlowLayers: NSViewRepresentable {
    var look: NotchLight.Look
    var plan: PlanSteps?
    var edge: NotchEdge
    var running: Bool
    func makeNSView(context: Context) -> GlowLayerView { GlowLayerView() }
    func updateNSView(_ v: GlowLayerView, context: Context) { v.set(look, plan: plan, edge: edge, running: running) }
}

private struct PlanLineLayers: NSViewRepresentable {
    var plan: PlanSteps
    var look: NotchLight.Look
    var edge: NotchEdge
    var running: Bool
    func makeNSView(context: Context) -> PlanLineView { PlanLineView() }
    func updateNSView(_ v: PlanLineView, context: Context) { v.set(plan, look: look, edge: edge, running: running) }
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

    /// Growing takes minutes; one animation carries it, Notchrora does not wake up for it. A new step wanders there from where the light is now.
    static let span = 900.0, wander = 0.9
    /// `value` for the seconds spent in the step; `before` is where it was if the layer has not been on the screen yet.
    static func grow(_ l: CALayer, _ path: String, _ d: PlanSteps, before: Double?, _ value: (Double) -> Double) {
        let now = CACurrentMediaTime(), spent = max(0, Date().timeIntervalSince(d.since)), at = value(min(spent, span))
        let old = before.map { (l.presentation()?.value(forKeyPath: path) as? NSNumber)?.doubleValue ?? $0 }
        l.removeAnimation(forKey: "grow"); l.removeAnimation(forKey: "wander")
        l.setValue(at, forKeyPath: path)
        if !d.over {
            // Close together at first, where it grows fastest.
            let g = CAKeyframeAnimation(keyPath: path), times = (0...60).map { pow(Double($0) / 60, 2) }
            g.values = times.map { value($0 * span) }; g.keyTimes = times.map { NSNumber(value: $0) }
            g.duration = span; g.fillMode = .both; g.isRemovedOnCompletion = false; g.beginTime = now - spent
            l.add(g, forKey: "grow")
        }
        guard let old, abs(old - at) > 0.0001 else { return }
        let w = CABasicAnimation(keyPath: path)
        w.fromValue = old - at; w.toValue = 0.0; w.isAdditive = true; w.duration = wander; w.beginTime = now; w.fillMode = .backwards
        w.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        l.add(w, forKey: "wander")
    }
}

final class GlowLayerView: NotchLayerView {
    private typealias Veils = NotchLight.Veils
    override var wanted: CGSize? { edge?.room }
    private struct Form: Hashable { var look: NotchLight.Look; var steps: Bool }
    private var form: Form?, plan: PlanSteps?, edge: NotchEdge?, running = true
    private var built: Form?, base: (NotchEdge, CGSize, CGFloat)?
    private var changed = 0.0, pending = false
    /// A picture is drawn once and kept, steps change nothing about it: Claude goes back and forth between the same few activities all the time.
    private var drawn: [Form: [CGImage?]] = [:]
    private var masks: (still: CGImage?, moving: CGImage?)?
    /// The plan the masks stand at.
    private var stands: PlanSteps?

    /// Calls follow each other within fractions of a second. A colour stays at least this long, otherwise the light would flicker.
    static let hold = 1.6, fade = 0.8

    func set(_ look: NotchLight.Look, plan d: PlanSteps?, edge e: NotchEdge, running on: Bool) { form = Form(look: look, steps: d != nil); plan = d; edge = e; running = on; redo() }

    /// Moves the light of every picture that shows a plan, also of one fading out. Independent of the colour: a finished step shows at once.
    private func move(_ d: PlanSteps, _ edge: NotchEdge) {
        guard stands != d else { return }
        let before = stands.map { Double($0.front(after: Date().timeIntervalSince($0.since), edge)) }
        for case let l? in (root.sublayers ?? []).map({ $0.mask?.sublayers?.last }) { Self.grow(l, "position.x", d, before: before) { Double(d.front(after: $0, edge)) } }
        stands = d
    }
    private func mask(_ d: PlanSteps, _ edge: NotchEdge, _ size: CGSize) -> CALayer {
        let m = masks ?? (Self.image(PlanMask(moving: false, edge: edge), edge.room, 1), Self.image(PlanMask(moving: true, edge: edge), PlanMask.size(edge), 1))
        masks = m
        // Soft everywhere, single resolution is enough.
        let all = CALayer(), moving = Self.layer(m.moving, PlanMask.size(edge), 1)
        all.frame = CGRect(origin: .zero, size: size)
        moving.anchorPoint = CGPoint(x: PlanMask.origin(edge) / PlanMask.size(edge).width, y: 0); moving.position = .zero
        all.addSublayer(Self.layer(m.still, edge.room, 1)); all.addSublayer(moving)
        Self.grow(moving, "position.x", d, before: nil) { Double(d.front(after: $0, edge)) }
        return all
    }

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard let form, let edge else { return }
        run(running)
        let fresh = base.map { $0 != (edge, size, scale) } ?? true
        if fresh { drawn = [:]; masks = nil; stands = nil } else {
            if let plan { CATransaction.begin(); CATransaction.setDisableActions(true); move(plan, edge); CATransaction.commit() }
            if built == form { return }
        }
        let now = CACurrentMediaTime()
        // Only colours of work wait; that Claude needs you or is done shows at once.
        if !fresh, case .working = form.look, case .working? = built?.look, now - changed < Self.hold {
            if !pending { pending = true; DispatchQueue.main.asyncAfter(deadline: .now() + Self.hold - (now - changed)) { [weak self] in self?.pending = false; self?.redo() } }
            return
        }
        var images: [CGImage?] = drawn[form] ?? []
        if images.isEmpty {
            images = Veils.Part.all.map { Self.image(Veils(part: $0, look: form.look, steps: form.steps, edge: edge), Veils.size($0, edge), scale) }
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
        // `group` crossfades, `inner` pulses or flashes, the bands in it drift.
        let group = CALayer(), inner = CALayer()
        group.frame = root.bounds; inner.frame = root.bounds
        group.addSublayer(inner); root.addSublayer(group)
        if form.steps, let plan { group.mask = mask(plan, edge, size); stands = plan } else { stands = nil }
        // The bands drift behind one common, still mask.
        let bands = CALayer(), ends = CAGradientLayer(), stops = Veils.stops(edge)
        bands.frame = Veils.place(edge); ends.frame = bands.bounds
        ends.startPoint = CGPoint(x: 0, y: 0.5); ends.endPoint = CGPoint(x: 1, y: 0.5)
        ends.colors = stops.map { CGColor(gray: 0, alpha: $0.k) }; ends.locations = stops.map { NSNumber(value: Double($0.at)) }
        bands.mask = ends
        for (part, image) in zip(Veils.Part.all, images) {
            let l = Self.layer(image, Veils.size(part, edge), scale)
            if part != .wash { l.add(Self.loop("opacity", Veils.period, Veils.phase(part)) { Veils.strength(part, $0) }, forKey: "breath") }
            guard case .band(let k) = part else { inner.addSublayer(l); continue }
            l.anchorPoint = .zero; l.position = .zero
            l.add(Self.drift(Veils.Band.all[k]), forKey: "drift")
            bands.addSublayer(l)
        }
        inner.addSublayer(bands)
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

    /// Once through the strip, then from the beginning; it looks the same there. On the same clock as `Band.start`.
    private static func drift(_ b: Veils.Band) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: "position.x"), now = CACurrentMediaTime()
        a.fromValue = b.start(0); a.toValue = b.start(0) + (b.speed > 0 ? b.tile : -b.tile)
        a.duration = b.period; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.beginTime = now - now.truncatingRemainder(dividingBy: b.period)
        return a
    }
    private static func fading(from: Double, to: Double) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from; a.toValue = to; a.duration = fade; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return a
    }

    /// For the self-test: bands on their way in the newest light.
    var drifting: Int { root.sublayers?.last?.sublayers?.first?.sublayers?.last?.sublayers?.filter { $0.animation(forKey: "drift") != nil }.count ?? 0 }
    /// For the self-test: lights that stay, and lights fading out.
    var tally: (stay: Int, go: Int) { let l = root.sublayers ?? []; return (l.filter { $0.name == nil }.count, l.filter { $0.name != nil }.count) }
}

/// `NotchLight.PlanLine` in layers. A new step only moves them, a new colour only blends them.
final class PlanLineView: NotchLayerView {
    override var wanted: CGSize? { edge?.room }
    private typealias Line = NotchLight.PlanLine
    private var plan: PlanSteps?, edge: NotchEdge?, running = true
    private var built: (total: Int, edge: NotchEdge, size: CGSize, scale: CGFloat)?, stands: PlanSteps?
    private let lit = CAShapeLayer(), tip = CAGradientLayer()
    private var inks: [CAGradientLayer] = []

    /// The colour follows the light: same hold, same fade (`GlowLayerView`).
    private var look = NotchLight.Look.working(nil), shown: NotchLight.Look?, changed = 0.0, pending = false

    func set(_ d: PlanSteps, look l: NotchLight.Look, edge e: NotchEdge, running on: Bool) { plan = d; look = l; edge = e; running = on; redo() }

    private func tint(_ again: Bool) {
        guard again || shown != look else { return }
        let now = CACurrentMediaTime()
        if !again, shown != nil, now - changed < GlowLayerView.hold {
            if !pending { pending = true; DispatchQueue.main.asyncAfter(deadline: .now() + GlowLayerView.hold - (now - changed)) { [weak self] in self?.pending = false; self?.redo() } }
            return
        }
        CATransaction.begin(); defer { CATransaction.commit() }
        if again || shown == nil { CATransaction.setDisableActions(true) } else { CATransaction.setAnimationDuration(GlowLayerView.fade) }
        shown = look; changed = now
        for l in inks { l.colors = Line.inks(look).map { NSColor($0).cgColor } }
        let c = NSColor(Line.bright(look))
        tip.colors = [c.withAlphaComponent(0).cgColor, c.cgColor]
    }

    override func build(_ size: CGSize, _ scale: CGFloat) {
        guard let d = plan, let edge else { return }
        run(running)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let same = built.map { $0 == (d.count, edge, size, scale) } ?? false
        // More or fewer steps than before: the line is new, but the light still wanders there.
        if let b = built, (b.edge, b.size, b.scale) != (edge, size, scale) { stands = nil }
        if !same { lines(d.count, edge, size, scale); built = (d.count, edge, size, scale) }
        if stands != d {
            let old = stands.map { ($0, Date().timeIntervalSince($0.since)) }
            Self.grow(lit, "strokeEnd", d, before: old.map { $0.share(after: $1) }) { d.share(after: $0) }
            Self.grow(tip, "position.x", d, before: old.map { Double($0.front(after: $1, edge)) }) { Double(d.front(after: $0, edge)) }
            stands = d
        }
        CATransaction.commit()
        tint(!same)
    }

    private func lines(_ n: Int, _ edge: NotchEdge, _ size: CGSize, _ scale: CGFloat) {
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.frame = CGRect(origin: .zero, size: size)
        let steps = Line.steps(n, edge)
        func stroke(_ l: CAShapeLayer, _ path: CGPath, _ width: CGFloat) -> CAShapeLayer {
            l.path = path; l.fillColor = nil; l.strokeColor = .black; l.lineWidth = width; l.contentsScale = scale
            return l
        }
        /// Coloured from the left of the notch to its right, visible where `shape` is.
        func ink(_ shape: CAShapeLayer, _ strength: Double) -> CAGradientLayer {
            let l = CAGradientLayer()
            l.frame = root.bounds; l.opacity = Float(strength); l.mask = shape
            l.startPoint = CGPoint(x: edge.left / size.width, y: 0.5); l.endPoint = CGPoint(x: (edge.left + edge.width) / size.width, y: 0.5)
            root.addSublayer(l)
            return l
        }
        inks = [ink(stroke(CAShapeLayer(), steps, Line.thin), Line.open), ink(stroke(CAShapeLayer(), Line.sides(edge), 1.8), Line.calm), ink(stroke(lit, steps, Line.thick), 1)]
        let top = CALayer()
        top.frame = root.bounds; top.mask = stroke(CAShapeLayer(), steps, Line.thick)
        tip.startPoint = CGPoint(x: 0, y: 0.5); tip.endPoint = CGPoint(x: 1, y: 0.5)
        tip.anchorPoint = CGPoint(x: 1, y: 0); tip.frame = Line.tipFrame(0, edge)
        tip.removeAllAnimations(); lit.removeAllAnimations()
        tip.add(Self.loop("opacity", 2.4) { 0.8 + 0.2 * $0 }, forKey: "breath")
        top.addSublayer(tip); root.addSublayer(top)
    }

    /// For the self-test.
    var ink: [CGColor] { inks.first?.colors as? [CGColor] ?? [] }
    var moves: (grow: Bool, wander: Bool) { (tip.animation(forKey: "grow") != nil && lit.animation(forKey: "grow") != nil, tip.animation(forKey: "wander") != nil && lit.animation(forKey: "wander") != nil) }
}

// MARK: - Checks

extension GlowLayerView {
    /// `--ring-compare`: painted (top) against layers (bottom) on black, some colours and plans.
    @MainActor static func compare(_ dir: URL) {
        let edge = NotchEdge(left: NotchLight.beside, width: 185, strip: 33.7), scale: CGFloat = 2
        let size = CGSize(width: edge.left + edge.width + NotchLight.beside, height: edge.strip + NotchLight.below)
        for (look, done, total): (NotchLight.Look, Int, Int) in [(NotchLight.Look.working(.read), 3, 5), (.working(.write), 6, 8), (.working(.run), 17, 30), (.working(.web), 5, 5), (.working(nil), 0, 0), (.waiting, 4, 8)] {
            let d = total > 0 ? PlanSteps(done: done, total: total, since: Date().addingTimeInterval(-60)) : nil
            let glow = GlowLayerView(frame: .zero), dots = PlanLineView(frame: .zero), both = CALayer()
            let shown = look.wanders ? d : nil
            glow.form = Form(look: look, steps: shown != nil); glow.plan = shown; glow.edge = edge; glow.build(size, scale)
            both.bounds = CGRect(origin: .zero, size: size)
            glow.root.removeFromSuperlayer(); both.addSublayer(glow.root)
            if let d = shown { dots.set(d, look: look, edge: edge, running: true); dots.build(size, scale); dots.root.removeFromSuperlayer(); both.addSublayer(dots.root) }
            let now = CACurrentMediaTime()
            let p = ImageRenderer(content: ZStack(alignment: .topLeading) {
                NotchLight.Glow.picture(look, plan: shown, edge: edge, t: now)
                if let d = shown { NotchLight.PlanLine.picture(d, look: look, edge: edge, t: 60) }
            }.background(Color.black)); p.scale = scale
            guard let live = LayerPicture.take(both, size, at: now, scale: scale), let drawn = p.cgImage,
                  let g = CGContext(data: nil, width: drawn.width, height: drawn.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { print("kein Bild: Nordlicht"); continue }
            g.draw(drawn, in: CGRect(x: 0, y: drawn.height, width: drawn.width, height: drawn.height)); g.draw(live, in: CGRect(x: 0, y: 0, width: live.width, height: live.height))
            if let image = g.makeImage() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("nordlicht-\(done)-\(total).png")) }
        }
        // From one step to the next, as a strip of pictures.
        let old = PlanSteps(done: 1, total: 5, since: Date().addingTimeInterval(-60)), new = PlanSteps(done: 2, total: 5, since: Date())
        for look in [NotchLight.Look.working(.write), .finished] {
            for i in 0..<6 {
                let r = ImageRenderer(content: NotchLight.Glow.picture(look, plan: nil, edge: edge, t: Double(i) * 1.5).background(Color.black)); r.scale = scale
                guard let image = r.cgImage else { continue }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("nordlicht-treibt-\(look == .finished ? "fertig" : "arbeit")-\(i).png"))
            }
        }
        for (i, t) in [0, 0.25, 0.45, 0.65, 1].enumerated() {
            let glow = GlowLayerView(frame: .zero), line = PlanLineView(frame: .zero), both = CALayer()
            both.bounds = CGRect(origin: .zero, size: size)
            for d in [old, new] {
                glow.form = Form(look: .working(.write), steps: true); glow.plan = d; glow.edge = edge; glow.build(size, scale)
                line.set(d, look: .working(.write), edge: edge, running: true); line.build(size, scale)
            }
            for r in [glow.root, line.root] { r.removeFromSuperlayer(); both.addSublayer(r) }
            guard let image = LayerPicture.take(both, size, at: CACurrentMediaTime() + t, scale: scale) else { continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("nordlicht-wandert-\(i).png"))
        }
    }
}

extension NotchLight {
    @MainActor static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Licht am Notch: \(what)") } }

        // Setting: the old switch counts until something new is chosen.
        let d = TestDefaults()
        check(IslandModel.storedWorkLight(d), "Nordlicht ist ab Werk aus")
        d.set("breath", forKey: "wave"); check(IslandModel.storedWorkLight(d), "eine alte Welle schaltet das Nordlicht aus")
        d.set("off", forKey: "wave"); check(!IslandModel.storedWorkLight(d), "die alte Einstellung „Aus“ geht verloren")
        d.set(true, forKey: "workLight"); check(IslandModel.storedWorkLight(d), "neue Einstellung gilt nicht")

        // Colours of one's own: kept as text, used at once, and gone after a reset. Nothing of it touches the real settings.
        let had = LightColor.chosen
        LightColor.chosen = [:]
        let cm = IslandModel(persist: false); cm.lightColors = [:]
        check(LightColor.color("3366CC").flatMap { LightColor.hex(Color(nsColor: $0)) } == "3366CC" && LightColor.color("blau") == nil && LightColor.color("12345G") == nil, "Farbe geht beim Speichern verloren")
        let was = Look.working(.read).tones, others = Look.working(.write).tones
        cm.choose(Color(red: 1, green: 0.5, blue: 0), for: .read)
        check(cm.lightColors == ["read": "FF8000"] && Look.working(.read).tones != was && Look.working(.write).tones == others && Look.finished.tones[1] == Look.working(.read).tones[0], "gewählte Farbe gilt nicht oder ändert andere mit")
        cm.hasNotch = true; cm.workLight = true; cm.meetingSetting = .off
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
        let edge = NotchEdge(left: beside, width: 185, strip: 33), start = edge.side + edge.arc, end = start + edge.flat
        check(abs(a(2, 5).share(after: 0) - 0.42) < 1e-9 && a(2, 5).share(after: 1e6) < 0.6, "laufender Schritt füllt sich falsch")
        check(a(5, 5).share(after: 0) == 1 && a(9, 5).over && a(0, 0).count == 1 && !a(0, 1).over, "Anfang oder Ende eines Plans falsch")
        check(a(12, 24).share(after: 0) > a(12, 25).share(after: 0) && a(20, 41).share(after: 60) != a(20, 40).share(after: 60), "viele Schritte sind nicht mehr zu unterscheiden")
        for n in [1, 2, 5, 8, 9, 24, 40, 100] {
            let all = (0..<n).map { PlanSteps.piece($0, of: n, edge) }, gap: CGFloat = n <= PlanSteps.single ? PlanSteps.gap : 0
            check(all[0].lowerBound >= start - 0.01 && all[n - 1].upperBound <= end + 0.01, "\(n) Schritte: reichen in die Ecken")
            check(zip(all, all.dropFirst()).allSatisfy { abs($1.lowerBound - $0.upperBound - gap) < 0.01 } && all.allSatisfy { $0.upperBound - $0.lowerBound > 2 * gap }, "\(n) Schritte: Stücke nicht zu unterscheiden")
            // The front only ever goes on, within a step and from one to the next, and the lit line ends exactly there.
            var last = -CGFloat.infinity
            for done in 0...n {
                for t in [0.0, 30, 120, 900] where done < n || t == 0 {
                    let d = a(done, n), x = d.front(after: t, edge)
                    check(x > last, "\(n) Schritte: Lichtkante läuft bei \(done) zurück"); last = x
                    let tipEnd = Path(PlanLine.steps(n, edge)).trimmedPath(from: 0, to: d.share(after: t)).boundingRect.maxX
                    if done < n { check(abs(tipEnd - x) < 0.05, "\(n) Schritte: Linie endet bei \(tipEnd), Licht bei \(x)") }
                }
            }
            check(last - PlanMask.rise >= edge.room.width - 0.01, "\(n) Schritte: fertig, aber die Lichtkante bleibt zu sehen")
        }
        // Brightest at the front, calm behind it, nothing far ahead, and no step anywhere.
        let glow = stride(from: CGFloat(-80), through: 60, by: 1).map { PlanMask.ahead($0).k }
        check(PlanMask.ahead(0).k == 1 && glow[0] == PlanMask.done && glow[140] == 0 && zip(glow, glow.dropFirst()).allSatisfy { abs($0 - $1) < 0.06 }, "Licht hat eine harte Kante")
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
            ("Anzeige aus", NotchState.none, false, { m in m.sessions.removeAll { $0.status != .working }; m.workLight = false }),
        ]
        for (name, want, steps, change) in states {
            for recording in [false, true] {
                let m = Demo.build(mode: "compact", notch: true).0
                m.meetingSetting = .auto; m.asks = []; m.workLight = true
                m.auroraStrength = 1
                change(m)
                if recording { m.recState = .recording(since: now) }
                let got = NotchState.of(m)
                if let want { check(got == want, "\(name): Zustand \(got)") }
                if name == "fertig" { check(got.look == .finished, "Fertig leuchtet nicht weiter") }
                let shown = got == .none ? nil : PlanSteps.of(m)
                check((shown != nil) == steps, "\(name): Schritte \(shown == nil ? "fehlen" : "zu viel")")
                if let shown { check(shown.done == 2 && shown.total == 5, "\(name): Plan falsch gelesen") }
                check(NotchState.spoken(m).contains(L("Recording##running")) == recording && NotchState.spoken(m).contains(L("Step \(3) of \(5)")) == steps, "\(name): VoiceOver sagt „\(NotchState.spoken(m))“")
                // Only when Claude needs you the island comes out of the notch, and then to both sides.
                let whole = IslandView.compactWidth(m), wide = got == .waiting, span = wide ? whole - 2 * NotchShape.earWidth : m.notchWidth
                check(wide ? whole > m.notchWidth + 80 && whole <= m.notchWidth + 2 * NotchWings.most(m) : whole == m.notchWidth, "\(name): \(whole) pt breit, Notch \(m.notchWidth)")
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
                // With a plan the light is strongest where Claude works (step 3 of 5: the middle); the finished left side shines clearly stronger than the open right one; gold shines everywhere.
                func shine(_ xs: Range<Int>) -> Int { (strip + 2..<strip + 16).reduce(0) { n, y in n + xs.reduce(0) { $0 + px.rgb($1, y).1 } } }
                let l = shine(from + 14..<from + 44), r = shine(to - 44..<to - 14)
                let here = shine((from + to) / 2 - 15..<(from + to) / 2 + 15)
                if name == "Plan" { check(Double(here) > 1.15 * Double(l), "\(tag): Laufender Schritt ist nicht am hellsten (\(here) gegen \(l))") }
                if name == "Plan" { check(Double(l) > 1.4 * Double(r) && r > 0, "\(tag): Fertiges leuchtet nicht stärker (\(l) gegen \(r))") }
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

        // A menu bar 1 pt higher than the notch, as on the MacBook: closed there is no black below the notch, the light begins right at it.
        for (mode, wide) in [("light-work", false), ("light-plan", false), ("light-done", false), ("light-rest", false), ("light-ask", true)] {
            let m = Demo.build(mode: mode, notch: true).0
            m.notchHeight = 32; m.topInset = 33
            guard let img = LayoutCheck.render(m), let px = LayoutCheck.Pixels(img) else { check(false, "\(mode): kein Bild"); continue }
            let xs = (px.w / 2 - 72)..<(px.w / 2 + 72), black = xs.filter { px.lum($0, 32) < 40 }.count
            check(wide ? black == xs.count : black == 0, "\(mode): Schwarz steht unter dem Notch \(wide ? "nicht über die ganze Breite" : "über") (\(black) von \(xs.count))")
            check(m.hasNotch && xs.allSatisfy { px.lum($0, 30) < 40 }, "\(mode): Insel endet schon über der Unterkante des Notch")
        }

        // Sessions side by side: one dot each on the left, from two on. Counted in the picture, as bright spots down the left side.
        func session(_ i: Int, _ status: ClaudeSession.Status) -> ClaudeSession {
            var s = ClaudeSession(id: "s\(i)", project: "p", status: status, message: "", updated: now); s.activity = .write
            if status == .done { s.doneAt = now.addingTimeInterval(-300) }
            return s
        }
        func island(_ working: Int, _ others: [ClaudeSession.Status] = []) -> IslandModel {
            let m = Demo.build(mode: "compact", notch: true).0
            m.asks = []; m.workLight = true; m.meetingSetting = .off; m.auroraStrength = 1
            m.sessions = (0..<working).map { session($0, .working) } + others.enumerated().map { session(100 + $0.offset, $0.element) }
            return m
        }
        func dots(_ m: IslandModel) -> (left: Int, right: Int) {
            let scale = 4, r = ImageRenderer(content: NotchLight(model: m).background(Color.black)); r.scale = CGFloat(scale)
            guard let image = r.cgImage, let px = LayoutCheck.Pixels(image) else { return (-1, -1) }
            func spots(_ x: CGFloat) -> Int {
                var n = 0, on = false
                for y in 0..<Int(IslandView.strip(m)) * scale { let lit = px.lum(Int(x * CGFloat(scale)), y) > 235; if lit, !on { n += 1 }; on = lit }
                return n
            }
            return (spots(beside - SessionDots.out), spots(CGFloat(px.w / scale) - beside + SessionDots.out))
        }
        for (n, want) in [(0, 0), (1, 0), (2, 2), (3, 3), (4, 4), (6, 4)] {
            let m = island(n, [.done]), got = dots(m)
            check(got == (want, 0), "\(n) Sessions zugleich: links \(got.left) Punkte statt \(want), rechts \(got.right)")
            check(NotchState.spoken(m).contains(L("\(count: n) sessions working")) == (n > 1), "\(n) Sessions zugleich: VoiceOver sagt „\(NotchState.spoken(m))“")
        }
        check(SessionDots.place(SessionDots.most - 1, edge).y + SessionDots.size / 2 <= NotchEdge(left: beside, width: 185, strip: 32).side, "Punkte reichen in die Rundung")
        let asking = island(2, [.waiting])
        asking.asks = [PermissionAsk(id: "d", sessionID: "s100", project: "p", tool: "Bash", detail: "ls")]
        check(NotchWings.width(asking) > 0 && dots(asking).left == 0, "Punkte liegen über dem Text der Rückfrage")
        asking.asks[0].later = true
        check(dots(asking).left == 2, "nach „Später“ fehlen die Punkte")
        let quiet = island(3); quiet.meetingSetting = .on; check(dots(quiet).left == 0, "Punkte in der Besprechung")
        let off = island(3); off.workLight = false; check(dots(off).left == 0, "Punkte trotz „Aus“")
        let taped = island(3); taped.recState = .recording(since: now); check(dots(taped).left == 3, "Mitschnitt verdrängt die Punkte")
        let pill = island(3); pill.hasNotch = false; check(NotchState.parallel(pill) == 0, "Punkte ohne Notch")
        // In a living window: one more session brings a dot and leaves the light as it is.
        do {
            let live = Aurora.live
            Aurora.live = true
            defer { Aurora.live = live }
            let m = island(2), host = NSHostingView(rootView: NotchLight(model: m)), win = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 300, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
            win.isReleasedWhenClosed = false; win.contentView = host
            func light(_ v: NSView) -> GlowLayerView? { v as? GlowLayerView ?? v.subviews.lazy.compactMap(light).first }
            func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }
            wait()
            if !Motion.reduced {
                let glow = light(host), was = glow?.root.sublayers?.first
                m.sessions.append(session(9, .working)); wait()
                check(was != nil && glow.map { $0.tally == (1, 0) && $0.root.sublayers?.first === was } == true, "neue Session zeichnet das Licht neu")
            }
            win.contentView = nil; win.close()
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

        // Answered in Claude: „wartet“ ends at once, even if the finished call names other details than the request did.
        fed.hasNotch = true; fed.notchWidth = 185; fed.meetingSetting = .off; fed.workLight = true; fed.claudeOpens = false; fed.islandVisible = true
        func waits() -> Bool { !fed.asks.isEmpty || fed.sessions.first?.status == .waiting || NotchWings.of(fed) != nil }
        func request(_ tool: String, _ input: [String: Any]) { send("PermissionRequest", ["tool_name": tool, "tool_input": input]) }
        let choice: [String: Any] = ["questions": [["question": "A?", "options": [["label": "x"]]]]]
        for (tool, before, after) in [("ExitPlanMode", ["plan": "p", "planFilePath": "/tmp/p"], ["plan": "p2"]), ("AskUserQuestion", choice, [:]),
                                      ("mcp__docs__write", ["content": "viel Text", "id": "1"], ["id": "1"])] as [(String, [String: Any], [String: Any])] {
            request(tool, before); check(waits(), "\(tool): Rückfrage kommt nicht an")
            send("PostToolUse", ["tool_name": tool, "tool_input": after]); check(!waits(), "\(tool): „wartet“ bleibt nach der Antwort stehen")
        }
        request("ExitPlanMode", ["plan": "p"])
        send("PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/tmp/x"]]); check(waits(), "gleichzeitig begonnener Aufruf räumt die Rückfrage weg")
        if !fed.asks.isEmpty { fed.asks[0].date = Date().addingTimeInterval(-5) }
        send("PreToolUse", ["tool_name": "Read", "agent_id": "a1", "tool_input": ["file_path": "/tmp/x"]]); check(waits(), "Unteragent räumt die Rückfrage weg")
        send("PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/tmp/x"]]); check(!waits(), "„wartet“ bleibt stehen, obwohl Claude weiterarbeitet")
        request("Bash", ["command": "ls"]); if !fed.asks.isEmpty { fed.asks[0].date = Date().addingTimeInterval(-5) }
        send("PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/tmp/x"]]); check(waits(), "fremder Aufruf räumt eine offene Freigabe weg")
        send("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"]]); check(!waits(), "Freigabe bleibt nach dem Befehl stehen")

        // While something else is still running, „fertig“ only flashes.
        let both = Demo.build(mode: "compact", notch: true).0
        both.asks = []; both.workLight = true; both.meetingSetting = .off
        both.sessions = [both.sessions[0], both.sessions[0]]; both.sessions[1].status = .done; both.sessions[1].doneAt = Date()
        check(NotchState.of(both).look == .done, "Fertig neben laufender Arbeit blitzt nicht nur auf")
        both.sessions[1].doneAt = Date().addingTimeInterval(-3)
        if case .working = NotchState.of(both) {} else { check(false, "Fertig verdeckt laufende Arbeit") }

        // The big flash: once per occasion, never in a call, never after it was seen.
        let f = Demo.build(mode: "compact", notch: true).0
        f.asks = []; f.workLight = true; f.meetingSetting = .off; f.sessions = [f.sessions[0]]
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
        // The big light is the small one, only larger: upright on the same edge, around the notch and around the island grown to the sides.
        for (look, width) in [(Look.waiting, CGFloat(520)), (.finished, 185)] {
            let small = NotchEdge(left: beside, width: width, strip: 33), big = FlareLight(fold: -1, look: look, edge: small, screen: 982), size = big.size, e = big.edge
            check(abs(size.height - 245.5) < 1 && size.width < 1512 && abs(e.left / big.down - look.side / look.full) < 0.01, "Aufleuchten hat nicht die Form des kleinen Lichts: \(size)")
            let r = ImageRenderer(content: FlareLight.picture(look, small, screen: 982).background(Color.black)); r.scale = 1
            guard let image = r.cgImage, let px = LayoutCheck.Pixels(image) else { check(false, "kein Bild vom Aufleuchten"); continue }
            func light(_ x: Int, _ y: Int) -> Int { let (r, g, b) = px.rgb(min(px.w - 1, max(0, x)), min(px.h - 1, max(0, y))); return max(r, g, b) }
            for s in [e.side * 0.8, e.side + e.arc / 2, e.length / 2, e.length - e.side - e.arc / 2, e.length - e.side * 0.8] {
                let q = e.at(s), far = (e.left + (big.down - e.left) * e.bottom(s)) * 0.35
                check(light(Int(q.p.x + q.n.dx * far), Int(q.p.y + q.n.dy * far)) > 70, "Aufleuchten strahlt bei \(Int(s)) von \(Int(e.length)) nicht vom Rand weg")
            }
            check((0..<px.w).allSatisfy { light($0, px.h - 1) < 8 } && (0..<px.h).allSatisfy { light(0, $0) < 8 && light(px.w - 1, $0) < 8 }, "Aufleuchten ist am Rand abgeschnitten")
            let v = FlareLayerView(look: look, edge: small, screen: 982, wait: 0.25); v.build(v.size, 1)
            let parts = v.root.sublayers ?? [], moves = parts.compactMap { ($0.animation(forKey: "flare") as? CAAnimationGroup)?.animations as? [CAKeyframeAnimation] }
            check(parts.count == FlareLight.folds + 1 && moves.count == parts.count && parts.allSatisfy { $0.opacity == 0 }, "Aufleuchten bewegt sich nicht oder bleibt stehen")
            let sizes = moves.joined().filter { $0.keyPath != "opacity" }.map { ($0.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue } }
            check(sizes.count == 2 * parts.count && sizes.allSatisfy { $0.count == 4 && $0.allSatisfy { $0 <= 1 } }, "zwischen Notch und Aufleuchten öffnet sich eine Lücke")
        }

        // Claude's notices stay closed, but nothing is ever answered unseen.
        let m = Demo.build(mode: "compact", notch: true).0
        m.asks = []; m.workLight = true; m.meetingSetting = .off; m.claudeOpens = false; m.islandVisible = true
        m.sessions = [m.sessions[0]]; m.sessions[0].status = .waiting
        let sid = m.sessions[0].id
        func note(_ title: String) -> Notice { Notice(kind: .claude, appID: nil, appName: "Claude", title: title, body: "x", sessionID: sid) }
        var ask = PermissionAsk(id: "w", sessionID: sid, project: "notchrora", tool: "Bash", detail: "rm -rf build\nsudo reboot")
        m.asks = [ask]; m.post(note(Agent.claude.waits))
        check(m.mode == .compact, "Rückfrage klappt am Notch von selbst auf")
        check(NotchWings.of(m) == NotchWings(kind: L("Permission"), project: "notchrora", matter: "rm -rf build"), "Seiten zeigen die Freigabe falsch")
        check(m.visibleAsk == nil, "Freigabe gilt als gesehen, obwohl nur die Seiten zu sehen sind")
        ask.risk = "löscht"; m.asks = [ask]; check(NotchWings.of(m)?.kind == L("Risky permission"), "Seiten verschweigen das Risiko")
        m.meetingSetting = .on
        check(NotchWings.of(m).map { !($0.kind + $0.project + $0.matter).contains("notchrora") && !$0.matter.contains("rm") } == true, "Seiten zeigen in der Besprechung Inhalte")
        m.meetingSetting = .off
        ask.later = true; m.asks = [ask]; check(NotchWings.of(m) == nil && NotchState.of(m) == .waiting, "„Später“ lässt die Seiten offen oder löscht das Gold")
        ask.later = false; m.asks = [ask]; m.resurfaceAsk()
        check(m.mode == .peek && m.visibleAsk?.id == "w", "Kürzel holt die Freigabe nicht hervor")
        m.mode = .compact; m.asks = []; m.sessions[0].status = .done; m.sessions[0].doneAt = Date(); m.post(note(Agent.claude.finished))
        check(m.mode == .compact, "Fertig klappt am Notch von selbst auf")
        m.claudeOpens = true; m.post(note(Agent.claude.finished)); check(m.mode == .peek, "Schalter „von selbst aufklappen“ wirkt nicht")
        m.mode = .compact; m.claudeOpens = false; m.workLight = false; m.post(note(Agent.claude.finished)); check(m.mode == .peek, "Ohne Licht verschwindet „fertig“ spurlos")
        m.mode = .compact; m.workLight = true; m.hasNotch = false; m.post(note(Agent.claude.finished)); check(m.mode == .peek, "Ohne Notch klappt „fertig“ nicht auf")
        m.mode = .compact

        // The light on black at some moments: how much green in each column below the notch, and how far down it reaches.
        func columns(_ look: Look, _ plan: PlanSteps?, _ t: Double) -> [(sum: Double, low: Int)] {
            let r = ImageRenderer(content: Glow.picture(look, plan: plan, edge: edge, t: t).background(Color.black))
            guard let image = r.cgImage, let px = LayoutCheck.Pixels(image) else { return [] }
            return (Int(beside)..<Int(beside + edge.width)).map { x in
                let g = (Int(edge.strip) + 3..<px.h).map { px.rgb(x, $0).1 }
                return (Double(g.reduce(0, +)), g.lastIndex { $0 > 40 } ?? 0)
            }
        }
        func mean(_ c: [(sum: Double, low: Int)], _ r: Range<Int>) -> Double { c[r].reduce(0) { $0 + $1.sum } / Double(r.count) }
        // The step Claude works on stays the brightest, wherever the bands have drifted to.
        for t in stride(from: 0.0, to: 200, by: 23) {
            let c = columns(.working(.write), PlanSteps(done: 2, total: 5, since: Date().addingTimeInterval(-60)), t)
            guard c.count > 180 else { check(false, "kein Bild vom Licht"); break }
            let front = mean(c, 78..<108), left = mean(c, 20..<50), right = mean(c, 135..<165)
            check(front > 1.3 * left && left > 1.1 * right, "nach \(Int(t)) s ist der laufende Schritt nicht am hellsten: \(Int(left)), \(Int(front)), \(Int(right))")
        }
        // The lower edge hangs in folds, and they move on.
        let one = columns(.working(.write), nil, 0), two = columns(.working(.write), nil, 6)
        if one.count > 180, two.count > 180 {
            let lows = one[25..<160].map(\.low)
            check(lows.max()! - lows.min()! >= 6, "Unterkante ist gerade: \(lows.min()!) bis \(lows.max()!)")
            check(zip(one[25..<160], two[25..<160]).filter { abs($0.sum - $1.sum) > 0.12 * $0.sum }.count > 40, "Schleier treiben nicht")
        } else { check(false, "kein Bild vom Licht") }
        // A strip looks the same after one round, so its return to the beginning is not seen, and it covers the notch all the time.
        for (k, b) in Veils.Band.all.enumerated() {
            let r = ImageRenderer(content: Veils(part: .band(k), look: .working(.write), edge: edge).background(Color.black))
            guard let image = r.cgImage, let px = LayoutCheck.Pixels(image) else { check(false, "kein Bild vom Band \(k)"); continue }
            let off = (12..<Int(edge.width) - 12).flatMap { x in (6..<24).map { y in abs(px.rgb(x, y).1 - px.rgb(x + Int(b.tile), y).1) } }.max() ?? 255
            check(off <= 6 && b.tile == b.tile.rounded(), "Band \(k) springt beim Neubeginn um \(off)")
            check([0, 0.3, 0.999].allSatisfy { let x = b.start($0 * b.period); return x <= 0 && x >= -b.tile }, "Band \(k) deckt den Notch nicht")
        }
        // Colour depth: every colour changes towards the outside, none turns into a warning, white stays pale.
        for c in LightColor.allCases {
            for tone in c.usual {
                let a = NSColor(tone).usingColorSpace(.sRGB)!, b = NSColor(LightColor.deep(tone)).usingColorSpace(.sRGB)!
                check(LightColor.hex(tone) != LightColor.hex(LightColor.deep(tone)) && (b.hueComponent > 0.08 && b.hueComponent < 0.9), "\(c.title): Ton außen ist \(LightColor.hex(LightColor.deep(tone)) ?? "–")")
                check(abs(a.hueComponent - b.hueComponent) < 0.09 && (c != .think || b.saturationComponent < 0.35), "\(c.title): außen eine andere Farbe")
            }
        }

        // Text beside the notch is cut only when the menu bar has no more room for it.
        let long = Demo.build(mode: "light-question", notch: true).0
        func wings(_ s: String) -> (width: CGFloat, needs: CGFloat, matter: String) {
            long.asks[0].questions[0].text = s
            let w = NotchWings.of(long)
            func wide(_ t: String) -> CGFloat { ceil((t as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width) + NotchShape.earWidth + NotchWings.outer + NotchWings.inner }
            // Without its split the text would read differently than it was asked.
            let whole = w.map { $0.lead.isEmpty ? $0.matter : $0.lead + " " + $0.rest } ?? ""
            return (NotchWings.width(long), w.map { $0.lead.isEmpty ? wide($0.matter) : max(wide($0.kind + " · " + $0.lead), wide($0.rest)) } ?? 0, whole)
        }
        let mid = wings("Soll ich die neue Fassung jetzt installieren? (Notchrora startet neu)"), huge = wings(String(repeating: "sehr lange Frage ", count: 20) + "?")
        check(mid.matter == "Soll ich die neue Fassung jetzt installieren?" && mid.width >= mid.needs && mid.width < 260, "Frage wird gekürzt, obwohl Platz ist: \(mid)")
        let real = wings("Wie soll die Anzahl der laufenden Sessions links am Notch aussehen? (Beispiel: 3 Sessions laufen)")
        check(real.width >= real.needs && real.matter.hasSuffix("aussehen?"), "lange Frage wird gekürzt: \(real)")
        let short = wings("Weiter?"); check(NotchWings.of(long)?.lead == "" && short.width <= NotchWings.calm, "kurze Frage läuft über den Notch")
        check(huge.width == NotchWings.most(long) && huge.width <= long.notchRoom / 2 && long.notchWidth + 2 * (huge.width + beside) <= NotchWings.window, "Seiten nehmen zu viel Platz: \(huge.width)")

        // The layers in a window that never reaches the screen.
        let size = CGSize(width: 185 + 2 * beside, height: 33 + below), v = GlowLayerView(frame: CGRect(origin: .zero, size: size)), p = PlanLineView(frame: v.frame), holder = NSView(frame: v.frame)
        let win = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = holder; holder.addSubview(v); holder.addSubview(p)
        v.set(.working(.read), plan: nil, edge: edge, running: true); check(v.tally == (1, 0), "Licht am Anfang: \(v.tally)")
        v.set(.working(.run), plan: nil, edge: edge, running: true); check(v.tally == (1, 0), "Farbe wechselt zu schnell: \(v.tally)")
        v.set(.waiting, plan: nil, edge: edge, running: true); check(v.tally == (1, 1), "„Braucht dich“ kommt nicht sofort: \(v.tally)")
        p.set(a(2, 5), look: .working(.read), edge: edge, running: true); check(p.moves == (true, false), "laufender Schritt füllt sich nicht: \(p.moves)")
        check(p.ink == PlanLine.inks(.working(.read)).map { NSColor($0).cgColor } && PlanLine.inks(.working(.read)) != PlanLine.inks(.working(.write)), "Linie hat nicht die Farbe des Zustands")
        p.set(a(3, 5), look: .working(.read), edge: edge, running: true); check(p.moves == (true, true), "Lichtkante springt zum nächsten Schritt: \(p.moves)")
        p.set(a(5, 5), look: .working(.read), edge: edge, running: true); check(p.moves == (false, true), "am Ende füllt sich noch ein Schritt: \(p.moves)")
        // A new step moves the light, it does not draw it anew.
        let w = GlowLayerView(frame: v.frame); holder.addSubview(w)
        w.set(.working(.read), plan: a(2, 5), edge: edge, running: true); w.set(.working(.read), plan: a(3, 5), edge: edge, running: true)
        check(w.tally == (1, 0) && w.root.sublayers?.first?.mask?.sublayers?.last?.animation(forKey: "wander") != nil, "Licht wandert nicht zum nächsten Schritt: \(w.tally)")
        check(w.drifting == Veils.Band.all.count, "nur \(w.drifting) Bänder treiben")
        holder.subviews.forEach { $0.removeFromSuperview() }; win.close()
        return out
    }
}
