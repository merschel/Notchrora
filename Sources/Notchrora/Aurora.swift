import AppKit
import SwiftUI

/// One curtain of the northern lights as a strip that repeats without a seam. It is calculated once per size and colour; what moves later is only
/// its place. Light stands on a folded lower edge and fades upwards, and where the edge turns back on itself it gets bright, as in the sky.
/// All lengths are parts of the diameter of the round window.
struct AuroraBand {
    /// Length of the strip, and how far it travels per second. Neighbours run against each other, so the picture never repeats visibly.
    var tile: Double, speed: Double
    /// Folds along the strip: how many, and how far they reach.
    var folds: [(count: Double, reach: Double, phase: Double)]
    /// Height of the lower edge from the top, its waves, and how high the light reaches.
    var hem: Double, wave: Double, waves: Double, high: Double
    var rays: Double, power: Double
    /// The strip swings up and down and its light grows and sinks: how far and in which time (seconds).
    var swing: (far: Double, time: Double), grow: (far: Double, time: Double)

    static let all = [
        AuroraBand(tile: 2.3, speed: 0.080, folds: [(3, 0.055, 0.4), (7, 0.016, 2.0)], hem: 0.62, wave: 0.024, waves: 2, high: 0.80, rays: 34, power: 1.00, swing: (0.014, 7), grow: (0.12, 8)),
        AuroraBand(tile: 1.9, speed: -0.125, folds: [(3, 0.075, 1.1), (5, 0.030, 0.2)], hem: 0.69, wave: 0.040, waves: 2, high: 0.86, rays: 46, power: 1.70, swing: (0.024, 5), grow: (0.18, 4.6)),
        AuroraBand(tile: 1.6, speed: 0.170, folds: [(2, 0.050, 2.6), (5, 0.022, 1.0)], hem: 0.66, wave: 0.028, waves: 1, high: 0.70, rays: 30, power: 0.70, swing: (0.020, 3.8), grow: (0.26, 3.4))]
    /// The pictures reach this far below the upper end of the window: the lower edge with its waves and its soft end has room in them.
    static let low = 0.86
    /// And this far above it, so that no upper end shows when a strip shrinks or swings down.
    static let above = 0.34
    static let tall = low + above

    enum Tint: Int { case nordic, gold, rainbow }
    private static let tints: [[(at: Double, c: SIMD3<Double>)]] = [
        [(0, [0.62, 1, 0.76]), (0.07, [0.20, 1.0, 0.52]), (0.28, [0.10, 0.80, 0.68]), (0.5, [0.18, 0.45, 1.0]), (0.75, [0.55, 0.28, 1.0]), (1, [1.0, 0.30, 0.68])],
        [(0, [1, 0.88, 0.58]), (0.1, [1, 0.78, 0.38]), (0.5, [1, 0.62, 0.25]), (1, [0.78, 0.35, 0.14])],
        [(0, [1, 1, 0.90]), (0.08, [0.30, 1, 0.50]), (0.3, [0.10, 0.70, 1]), (0.5, [0.55, 0.35, 1]), (0.72, [1, 0.30, 0.75]), (1, [1, 0.50, 0.40])]]
    private static func tone(_ t: Tint, _ u: Double) -> SIMD3<Double> {
        let p = tints[t.rawValue]
        for i in 1..<p.count where u <= p[i].at { let f = (u - p[i - 1].at) / (p[i].at - p[i - 1].at); return p[i - 1].c * (1 - f) + p[i].c * f }
        return p[p.count - 1].c
    }
    /// The same "chance" on every run, repeating after `n`.
    private static func chance(_ x: Double, _ n: Int, _ seed: Int) -> Double {
        func at(_ i: Int) -> Double { let v = sin(Double((i % n + n) % n + seed * 131) * 127.1 + 11.7) * 43758.5453; return v - v.rounded(.down) }
        let i = Int(x.rounded(.down)), f = x - Double(i)
        return mix(at(i), at(i + 1), f * f * (3 - 2 * f))
    }

    nonisolated(unsafe) private static var drawn: [String: CGImage] = [:]
    /// The strip `i` for a window of `px` pixels. In small windows it has fewer, broader rays.
    static func image(_ i: Int, _ tint: Tint, px: Int) -> CGImage? {
        let key = "\(i) \(tint.rawValue) \(px)"
        if let have = drawn[key] { return have }
        let b = all[i], q = Double(px), w = Int((b.tile * q).rounded()), h = Int((tall * q).rounded()), coarse = px < 70
        var light = [SIMD3<Double>](repeating: .zero, count: w * h)
        let count = w * 8, soft = max(0.9, (coarse ? 0.022 : 0.012) * q), turn = 2 * Double.pi, rays = Int(b.rays * (coarse ? 0.55 : 1))
        let share = b.power * Double(w) / Double(count) / (soft * Double.pi.squareRoot()), hemSoft = max(0.6, 0.018 * q)
        for n in 0..<count {
            let t = Double(n) / Double(count)
            let x = (t * b.tile + b.folds.reduce(0) { $0 + $1.reach * sin(turn * $1.count * t + $1.phase) }) * q
            let y = (above + b.hem + b.wave * sin(turn * b.waves * t + Double(i)) + b.wave * 0.5 * sin(turn * (b.waves * 2 + 1) * t + 2)) * q
            let ray = 0.35 + 1.5 * pow(chance(t * Double(rays), rays, i + 1), 1.6), long = b.high * (0.55 + 0.6 * chance(t * Double(rays / 2), rays / 2, i + 5)) * q
            let columns = (Int((x - 2.2 * soft).rounded(.down))...Int((x + 2.2 * soft).rounded(.up))).map { c in (at: ((c % w) + w) % w, k: exp(-pow((Double(c) - x) / soft, 2))) }
            for row in max(0, Int(y - long))...min(h - 1, Int(y + 3 * hemSoft)) {
                let up = y - Double(row), u = max(0, up / long)
                let a = up < 0 ? exp(-pow(up / hemSoft, 2)) : exp(-2.0 * u) * (1 - smooth(0.6, 1, u)), c = tone(tint, u) * (a * ray * share * smooth(0, 0.12, Double(row) / Double(h)))
                for col in columns { light[row * w + col.at] += c * col.k }
            }
        }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for k in 0..<w * h {
            let v = light[k], m = SIMD3(1 - exp(-v.x), 1 - exp(-v.y), 1 - exp(-v.z))
            for c in 0..<3 { bytes[k * 4 + c] = UInt8(m[c] * 255) }
            bytes[k * 4 + 3] = UInt8(m.max() * 255)
        }
        let out = CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        drawn[key] = out
        return out
    }

    /// Where the strip stands at `time`: its left end (−`tile`…0), its height and its stretch.
    func place(_ time: Double) -> (x: Double, y: Double, grow: Double) {
        let way = (time * speed / tile), part = way - way.rounded(.down)
        return ((part - 1) * tile, swing.far * sin(time / swing.time * 2 * .pi), 1 + grow.far * sin(time / grow.time * 2 * .pi))
    }
}

/// Measures, colours and strengths of the northern lights from their controls: one calculation for the painted ones (`Aurora`) and the living ones
/// (`AuroraLayers`).
struct AuroraLook {
    let u: Double, small: Bool
    /// While it is being built up, everything around it comes with the light (0…1).
    let here: Double
    /// Last moment of „fertig“: how strongly all colours flare up.
    let fan: Double
    let tone: RGB, power: Double
    /// Opacity of the curtains in their own colours and in gold.
    let nordic: Double, gold: Double
    /// How far the plan shows, and the place of its front from the left (0…1).
    let steps: Double, front: Double
    let halo: Double
    let warn: RGB, storm: Double
    /// Speed of all movement.
    let speed: Double
    /// Radius of the round window.
    let radius: Double

    init(_ r: Aurora) {
        u = Double(r.size) / 2; small = r.size < Aurora.lensFrom
        here = smooth(0.35, 1, r.printing)
        fan = r.flash > 0 ? bump(r.flash, 0, 0.2, 1) * r.strength : 0
        tone = RGB.accent.mix(.gold, r.wait)
        power = (0.55 + 0.25 * r.work + 0.75 * r.wait + 0.9 * fan) * here
        nordic = mix(0.40, 1, min(1, max(r.work, max(0.82 * r.lit, fan)))) * (1 - r.wait); gold = r.wait
        steps = r.planned * r.work * (1 - r.wait)
        // The front stands in the middle of the step Claude is working on; with all of them done it has left on the right.
        front = mix(0.10, 0.90, max(0, r.plan + (r.steps > 0 ? 0.5 / Double(r.steps) : 0)) + 0.4 * smooth(0.99, 1, r.plan))
        halo = (0.10 * r.work * (1 - r.wait) + 0.30 * r.wait + 0.35 * fan) * here
        // „Braucht dich“ hat Vorrang: Die Warnung tritt zurück.
        warn = RGB.yellow.mix(.red, r.sea - 1); storm = min(1, max(0, r.sea)) * (1 - 0.7 * r.wait) * here
        speed = mix(0.3, 1, min(1, max(r.work, max(Self.waiting * r.wait, fan))))
        radius = (small ? 0.90 : 0.74) * u
    }
    /// Speed while Claude needs you.
    static let waiting = 0.6
    /// The gold light swells once in this time (of the clock that `speed` drives).
    static let beat = Aurora.pulse * mix(0.3, 1, waiting)
    /// Brightness of the gold light in its beat.
    static func breath(_ time: Double) -> Double { 0.80 + 0.20 * cos(time / beat * 2 * .pi) }

    var disc: CGRect { CGRect(x: u - radius, y: u - radius, width: 2 * radius, height: 2 * radius) }
    /// Pixels of the round window; the strips are drawn for it.
    func pixels(_ scale: Double) -> Int { max(16, Int((2 * radius * scale).rounded())) }

    /// Sky from top to bottom and the range behind. Golden light warms both: on blue its pale parts would look grey.
    var sky: [RGB] { [RGB(r: 0.024, g: 0.035, b: 0.095).mix(RGB(r: 0.050, g: 0.034, b: 0.040), gold), RGB(r: 0.070, g: 0.115, b: 0.260).mix(RGB(r: 0.190, g: 0.110, b: 0.060), gold)] }
    var far: RGB { RGB(r: 0.050, g: 0.095, b: 0.250).mix(RGB(r: 0.160, g: 0.095, b: 0.070), gold) }
    static let near = RGB(r: 0.010, g: 0.018, b: 0.070)
    /// Brightness of the curtains from left to right: brightest above the gap. With a plan everything left of the front is done, right of it still dark.
    static let places = (0...48).map { Double($0) / 48 }
    func across(_ x: Double) -> Double {
        let wide = 0.62 + 0.38 * exp(-pow((x - 0.5) / 0.30, 2)), d = x - front
        let base = mix(0.72, 1, smooth(1, 1.25, front)), plan = d < 0 ? base + (1 - base) * exp(-pow(d / 0.14, 2)) : 0.10 + 0.90 * exp(-pow(d / 0.045, 2))
        return mix(wide, max(wide, 0.85) * plan, steps)
    }

    /// The mountains with their gap (`notch` in English): the range behind and the one in front. In small windows only two plain peaks.
    func range(far: Bool) -> CGPath {
        let p = CGMutablePath(), z = 2 * radius, o = u - radius
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o + x * z, y: o + y * z) }
        func line(_ q: [(Double, Double)]) { for c in q { p.isEmpty ? p.move(to: at(c.0, c.1)) : p.addLine(to: at(c.0, c.1)) } }
        if far {
            line([(-0.02, 0.70), (0.04, 0.67), (0.15, 0.58), (0.26, 0.68), (0.37, 0.785), (0.49, 0.83), (0.61, 0.787), (0.72, 0.70), (0.85, 0.60), (0.95, 0.66), (1.02, 0.62)])
        } else if small {
            line([(-0.02, 0.84), (0.21, 0.58), (0.33, 0.74)])
            p.addCurve(to: at(0.66, 0.70), control1: at(0.44, 0.95), control2: at(0.56, 0.95))
            line([(0.80, 0.52), (1.02, 0.78)])
        } else {
            line([(-0.02, 0.70), (0.085, 0.51), (0.134, 0.57), (0.169, 0.55), (0.25, 0.70), (0.281, 0.7125)])
            p.addCurve(to: at(0.50, 0.94), control1: at(0.3375, 0.86), control2: at(0.40, 0.94))
            p.addCurve(to: at(0.7156, 0.675), control1: at(0.603, 0.94), control2: at(0.6656, 0.844))
            line([(0.756, 0.647), (0.859, 0.453), (0.897, 0.494), (0.934, 0.469), (1.02, 0.64)])
        }
        line([(1.02, 1.05), (-0.02, 1.05)]); p.closeSubpath()
        return p
    }

    /// Light that leaves the round window.
    func haloStops(_ strength: Double) -> [(alpha: Double, at: Double)] { let r = radius / u; return [(0, 0), (0, r - 0.12), (strength, r - 0.02), (strength * 0.35, mix(r, 1, 0.4)), (0, 1)] }
    /// Limit nearly used up: a ring of light at the edge.
    var warnStops: [(alpha: Double, at: Double)] {
        (small ? [(0, 0), (0, 0.55), (0.35, 0.72), (0.95, 0.87), (0.45, 0.94), (0, 1)] : [(0, 0), (0, 0.44), (0.28, 0.6), (0.85, 0.72), (0.42, 0.79), (0, 0.98)]).map { ($0.0 * storm, $0.1) }
    }
    static let rim: [(Double, Double)] = [(0, 0.20), (0.125, 0.80), (0.25, 0.20), (0.5, 0.18), (0.625, 0.95), (0.75, 0.20), (1, 0.20)]
}

/// Northern lights behind a gap in the mountains, all states as continuous controls: SwiftUI leads them softly to their goal.
struct Aurora: View, Animatable {
    var size: CGFloat
    var time: Double = 0
    var flash: Double = 0
    /// Strength of the last moment (dies away if a new state cuts it off).
    var strength: Double = 1
    /// 0 in a still picture: the gold light then stands at its brightest.
    var glint: Double = 1
    var work: Double = 0
    var wait: Double = 0
    var sea: Double = 0
    var plan: Double = 0
    var planned: Double = 0
    /// Building up: how far the light has risen from behind the mountains.
    var printing: Double = 1
    /// The light stays on after „fertig“.
    var lit: Double = 0
    /// Steps of the plan.
    var steps = 0
    /// New in the window the light rises. The layers do that themselves (`AuroraView.addBuild`); `printing` is 1 already.
    var building = false
    /// Off where nobody sees the island.
    var running = true
    /// In the window it runs as layers (`AuroraLayers`). Preview pictures and „Bewegung reduzieren“ paint it, there it stands still.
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

    /// Ab dieser Größe sitzt das Nordlicht in einer Glaslinse; darunter in einem schlichten runden Fenster.
    static let lensFrom: CGFloat = 42
    /// So oft schwillt das goldene Licht bei „braucht dich“ an (Sekunden).
    static let pulse = 2.1
    /// The moment preview pictures show, so that two of them are the same.
    static let moment = 18.0
    /// Weiches Ende beim Aufbau, Anteil der Höhe.
    static let tip = 0.12

    var body: some View {
        Group {
            if Self.live && !Theme.calm { AuroraLayers(sky: self, running: running).allowsHitTesting(false) } else { Canvas { ctx, sz in draw(ctx, sz) } }
        }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private func draw(_ base: GraphicsContext, _ sz: CGSize) {
        let k = AuroraLook(self), u = k.u, mid = CGPoint(x: u, y: u), whole = Path(ellipseIn: CGRect(x: 0, y: 0, width: 2 * u, height: 2 * u))
        func around(_ c: RGB, _ stops: [(alpha: Double, at: Double)]) -> GraphicsContext.Shading {
            .radialGradient(Gradient(stops: stops.map { .init(color: c.color($0.alpha), location: $0.at) }), center: mid, startRadius: 0, endRadius: u)
        }
        let breath = glint > 0 ? AuroraLook.breath(time) : 1
        if k.halo > 0.005 { base.fill(whole, with: around(k.tone, k.haloStops(k.halo * mix(1, breath, wait)))) }

        base.drawLayer { g in
            let d = k.disc
            g.clip(to: Path(ellipseIn: d))
            g.fill(Path(d), with: .linearGradient(Gradient(colors: k.sky.map { $0.color() }), startPoint: CGPoint(x: u, y: d.minY), endPoint: CGPoint(x: u, y: d.maxY)))
            g.drawLayer { l in
                for (tint, alpha) in [(AuroraBand.Tint.nordic, k.nordic), (.gold, k.gold * breath), (.rainbow, k.fan)] where alpha > 0.004 {
                    var c = l; c.opacity = alpha
                    c.drawLayer { s in
                        for (i, b) in AuroraBand.all.enumerated() {
                            guard let image = AuroraBand.image(i, tint, px: k.pixels(2)) else { continue }
                            let p = b.place(time), high = AuroraBand.tall * d.height * p.grow, low = d.minY + (AuroraBand.low + p.y) * d.height
                            for n in 0...1 {
                                s.draw(Image(decorative: image, scale: 2), in: CGRect(x: d.minX + (p.x + Double(n) * b.tile) * d.width, y: low - high, width: b.tile * d.width, height: high))
                            }
                        }
                    }
                }
                l.blendMode = .destinationIn
                l.fill(Path(d), with: .linearGradient(Gradient(stops: AuroraLook.places.map { .init(color: .black.opacity(k.across($0)), location: $0) }), startPoint: CGPoint(x: d.minX, y: 0), endPoint: CGPoint(x: d.maxX, y: 0)))
                guard printing < 1 else { return }
                // The light rises, with a soft end.
                let end = printing * (1 + Self.tip)
                l.fill(Path(d), with: .linearGradient(Gradient(stops: (0...30).map { i in
                    let x = Double(i) / 30; return .init(color: .black.opacity(min(1, max(0, (end - x) / Self.tip))), location: x)
                }), startPoint: CGPoint(x: 0, y: d.maxY), endPoint: CGPoint(x: 0, y: d.minY)))
            }
            if !k.small { g.fill(Path(k.range(far: true)), with: .color(k.far.color())) }
            g.fill(Path(k.range(far: false)), with: .color(AuroraLook.near.color()))
        }
        if k.small { base.stroke(Path(ellipseIn: k.disc.insetBy(dx: 0.5, dy: 0.5)), with: .color(RGB.cream.color(Self.edge)), lineWidth: 1) }
        else { Self.glass(base, mid, u, k.tone, k.power) }
        if k.storm > 0.01 { base.fill(whole, with: around(k.warn, k.warnStops)) }
    }
    /// Edge of the small round window.
    static let edge = 0.13

    /// Glaslinse mit doppelter Kante, oben links und unten rechts am hellsten. `LensIcon` fasst damit auch Mail.
    static func glass(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ tone: RGB, _ power: Double) {
        let r = 0.74 * u
        func ring(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        func rim(_ a: Double) -> GraphicsContext.Shading {
            return .conicGradient(Gradient(stops: AuroraLook.rim.map { .init(color: RGB.cream.color($0.1 * a), location: $0.0) }), center: c)
        }
        g.fill(ring(r), with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.03), location: 0), .init(color: .white.opacity(0.05), location: 0.7),
                                                                    .init(color: tone.color(0.10 + 0.08 * power), location: 1)]), center: c, startRadius: 0, endRadius: r))
        g.stroke(ring(r - 0.5), with: rim(0.85), lineWidth: max(0.75, u * 0.022))
        g.stroke(ring(r - u * 0.075), with: rim(0.22), lineWidth: max(0.5, u * 0.025))
    }
}
