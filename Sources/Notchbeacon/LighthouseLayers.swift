import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Der lebende Leuchtturm aus Core-Animation-Lagen. Was von selbst läuft (die Lichtstrahlen, die Wellen, der Atem des Lichts), bewegt der
/// Fensterserver in der vollen Bildrate des Bildschirms, ohne dass Notchbeacon ein Bild zeichnet. Was sich beim Wechsel oder beim Aufbau
/// ändert, führt SwiftUI an sein Ziel (`Lighthouse.animatableData`) und setzt es hier je Bild an denselben Lagen. So gibt es keine
/// Übergabe zwischen zwei Zeichnungen. Maße und Farben kommen aus `LighthouseLook` wie beim gemalten Turm.
struct LighthouseLayers: NSViewRepresentable {
    var tower: Lighthouse
    /// Aus, wo niemand die Insel sieht (`RingSight`).
    var running: Bool

    func makeNSView(context: Context) -> LighthouseView { LighthouseView() }
    func updateNSView(_ v: LighthouseView, context: Context) { v.show(tower, running: running) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LighthouseView, context: Context) -> CGSize? { CGSize(width: tower.size, height: tower.size) }
}

/// Light around the lamp: brightness by direction (`around`), times brightness by distance (`fade`). It turns and stretches around its middle.
private final class Shine {
    let layer = CALayer(), around = CAGradientLayer(), fade = CAGradientLayer()
    init() {
        around.type = .conic; around.startPoint = CGPoint(x: 0.5, y: 0.5); around.endPoint = CGPoint(x: 1, y: 0.5)
        fade.type = .radial; fade.startPoint = CGPoint(x: 0.5, y: 0.5); fade.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(around); layer.mask = fade
    }
    func place(_ at: CGPoint, _ r: Double, _ stops: [(alpha: Double, at: Double)]) {
        let box = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
        layer.bounds = box; layer.position = at
        for l in [around, fade] { l.frame = box }
        fade.colors = grays(stops.map(\.alpha)); fade.locations = stops.map { NSNumber(value: $0.at) }
    }
}

final class LighthouseView: NSView {
    private let root = CALayer()
    private let lens = CALayer(), lensTone = CAGradientLayer(), warn = CAGradientLayer()
    private let halo = CAGradientLayer(), pulse = CAGradientLayer()
    private let waveHost = CALayer(), waveLayers = [CAShapeLayer(), CAShapeLayer()]
    private let beamHost = CALayer(), beams = [Shine(), Shine()], fan = Shine()
    /// Aufdeckung beim Aufbau → Turm.
    private let reveal = CALayer(), revealMask = CAGradientLayer()
    private let body = CALayer(), pieces = (0...LighthouseLook.most + 1).map { _ in CAShapeLayer() }, gallery = CAShapeLayer(), roof = CAShapeLayer(), lamp = CALayer()
    private let flareHost = CALayer(), flare = CAGradientLayer()

    private var tower: Lighthouse?
    private var running = true
    private var waving = false, turning = false
    /// Wann sich die erste Welle löst.
    private(set) var waveStart = 0.0
    /// Beginn des Aufbaus, sobald der Turm das erste Mal erscheint.
    private var buildStart: Double?
    private var buildEnd: Double { (buildStart ?? -.infinity) + Motion.draw }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(root)
        for g in [lensTone, warn, halo, pulse, flare] { g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1) }
        revealMask.startPoint = CGPoint(x: 0.5, y: 1); revealMask.endPoint = CGPoint(x: 0.5, y: 0)
        for w in waveLayers { w.fillColor = nil; w.opacity = 0; waveHost.addSublayer(w) }
        beams.forEach { beamHost.addSublayer($0.layer) }
        (pieces + [gallery, roof]).forEach(body.addSublayer)
        body.allowsGroupOpacity = true
        reveal.mask = revealMask; reveal.addSublayer(body); reveal.addSublayer(lamp)
        flareHost.addSublayer(flare); flare.opacity = 0
        [lens, lensTone, warn, halo, pulse, waveHost, beamHost, fan.layer, reveal, flareHost].forEach(root.addSublayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); restart() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); restart() }

    /// Neues Fenster oder neue Auflösung: Endlosläufe neu anmelden, alles neu setzen.
    private func restart() {
        guard let scale = window?.backingScaleFactor else { return }
        rescale(scale)
    }
    private var scale: CGFloat = 2
    private func rescale(_ scale: CGFloat) {
        self.scale = scale
        func set(_ l: CALayer) { l.contentsScale = scale; l.mask.map(set); l.sublayers?.forEach(set) }
        set(root)
        lens.rasterizationScale = scale
        stopTurn(); stopWaves()
        if let tower { self.tower = nil; show(tower, running: running) }
    }

    func show(_ r: Lighthouse, running on: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let first = tower == nil || tower?.size != r.size
        if r.building, buildStart == nil { buildStart = CACurrentMediaTime() + Motion.drawDelay }
        let building = CACurrentMediaTime() < buildEnd
        tower = r
        let k = LighthouseLook(r), side = 2 * k.u, box = CGRect(x: 0, y: 0, width: side, height: side), mid = CGPoint(x: k.u, y: k.u)
        if first {
            for l in [root, lens, waveHost, beamHost, reveal, revealMask, body, flareHost] + waveLayers + pieces + [gallery, roof] { l.bounds = box; l.position = mid }
            for g in [halo, pulse] { g.bounds = CGRect(x: 0, y: 0, width: 2 * k.above, height: 2 * k.above); g.position = k.lampAt }
            if !k.small { buildLens(k.u) }
            warn.frame = k.warnBox; lamp.frame = k.lampBox
            gallery.path = k.gallery; roof.path = k.roof
            for b in beams { b.place(k.lampAt, k.reach, k.beamFade); b.around.locations = LighthouseLook.places.map { NSNumber(value: $0) } }
            fan.place(k.lampAt, k.above, k.fanFade)
            let c = LighthouseLook.fanColors
            fan.around.colors = c.map { $0.color.cg($0.alpha) }; fan.around.locations = c.indices.map { NSNumber(value: Double($0) / Double(c.count - 1)) }
            Self.spark(flare, k.lampAt, core: k.u * (k.small ? 0.2 : 0.11), glow: k.u * (k.small ? 0.52 : 0.34))
        }

        if !k.small { lensTone.colors = [k.tone.cg(0), k.tone.cg(0.10 + 0.08 * k.power)] }
        warn.isHidden = k.storm < 0.005
        if !warn.isHidden { warn.colors = k.warnStops.map { k.warn.cg($0.alpha) }; warn.locations = k.warnStops.map { NSNumber(value: $0.at) } }

        // Schein der Lampe: ruhiger Anteil und der Anteil, der im Takt der Wellen atmet.
        halo.isHidden = k.haloLow < 0.005; pulse.isHidden = k.haloSwing < 0.005
        if !halo.isHidden { paint(halo, k, k.haloLow) }
        if !pulse.isHidden { paint(pulse, k, k.haloSwing) }

        // Turm: Stockwerke, Galerie, Dach und Lampe.
        let shade = k.shade.cg(1), parts = k.pieces
        body.opacity = Float(k.tower)
        for (i, l) in pieces.enumerated() {
            l.isHidden = i >= parts.count || parts[i].alpha < 0.004
            if !l.isHidden { l.path = parts[i].path; l.fillColor = shade; l.opacity = Float(parts[i].alpha) }
        }
        gallery.fillColor = shade; roof.fillColor = shade
        lamp.backgroundColor = k.lampTone.cg(k.lamp)

        beamHost.opacity = Float(k.beams); beamHost.isHidden = k.beams < 0.005
        flareHost.opacity = Float(k.beams); flareHost.isHidden = beamHost.isHidden
        if !beamHost.isHidden {
            let c = RGB.cream.mix(k.tone, 0.35), colors = LighthouseLook.places.map { c.cg(LighthouseLook.beam($0)) }
            beams.forEach { $0.around.colors = colors }
        }
        fan.layer.isHidden = k.fan < 0.005
        if !fan.layer.isHidden { fan.layer.opacity = Float(k.fan); fan.layer.setAffineTransform(CGAffineTransform(scaleX: k.open, y: k.open)) }

        // Aufbau: Der Turm wächst mit weichem Ende von unten.
        if r.printing < 1 || building {
            if reveal.mask == nil { reveal.mask = revealMask }
            revealMask.colors = Self.shown(r.printing); revealMask.locations = Self.stops.map { NSNumber(value: $0) }
        } else if reveal.mask != nil { reveal.mask = nil }

        waveHost.opacity = Float(r.wait)
        let turn = on && k.beams > 0.005
        if turn != turning { turn ? startTurn() : stopTurn() }
        let wave = on && r.wait > 0.001
        if wave != waving { wave ? startWaves(k, after: building ? buildEnd - CACurrentMediaTime() : r.printing < 1 ? Motion.drawDelay + Motion.draw : 0.35) : stopWaves() }
        running = on
        if first, building { addBuild(r) }
    }

    /// Der Aufbau als Bewegung im Fensterserver: Von SwiftUI je Bild geführt, bliebe er in fast jedem Lauf für ein Bild stehen.
    /// Dieselbe Rechnung wie sonst, an 80 Stellen der Kurve abgetastet.
    private func addBuild(_ r: Lighthouse) {
        let n = 80
        let looks = (0...n).map { i -> (p: Double, k: LighthouseLook) in
            var s = r; s.printing = Self.eased(Double(i) / Double(n)); return (s.printing, LighthouseLook(s))
        }
        func run(_ l: CALayer, _ key: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; a.duration = Motion.draw; a.beginTime = buildStart ?? 0; a.fillMode = .backwards
            l.add(a, forKey: "build." + key)
        }
        // Feste Stützstellen, nur ihre Deckkraft wandert: Bewegte `locations` stehen in einer Maske still.
        run(revealMask, "colors", looks.map { Self.shown($0.p) })
        for (l, part) in [(halo, \LighthouseLook.haloLow), (pulse, \LighthouseLook.haloSwing)] as [(CAGradientLayer, KeyPath<LighthouseLook, Double>)] {
            run(l, "colors", looks.map { x in x.k.haloStops(x.k[keyPath: part]).map { $0.color.cg($0.alpha) } })
        }
        if !looks[n].k.small { run(lensTone, "colors", looks.map { [$0.k.tone.cg(0), $0.k.tone.cg((0.10 + 0.08 * looks[n].k.power) * $0.k.here)] }) }
        run(lamp, "backgroundColor", looks.map { $0.k.lampTone.cg($0.k.lamp) })
        for l in [warn, beamHost, flareHost] where !l.isHidden { run(l, "opacity", looks.map { Double(l.opacity) * $0.k.here }) }
    }

    private static let stops = (0...60).map { Double($0) / 60 }
    private static func shown(_ printing: Double) -> [CGColor] { grays(stops.map { min(1, max(0, (printing * (1 + Lighthouse.tip) - $0) / Lighthouse.tip)) }) }

    /// `easeInOut` wie `Motion.build`: Bézier (0,42 · 0) (0,58 · 1), nach der Zeit aufgelöst.
    static func eased(_ x: Double) -> Double {
        func b(_ a: Double, _ c: Double, _ t: Double) -> Double { 3 * a * t * (1 - t) * (1 - t) + 3 * c * t * t * (1 - t) + t * t * t }
        var lo = 0.0, hi = 1.0
        for _ in 0..<30 { let m = (lo + hi) / 2; if b(0.42, 0.58, m) < x { lo = m } else { hi = m } }
        return b(0, 1, (lo + hi) / 2)
    }

    // MARK: Teile

    private func paint(_ g: CAGradientLayer, _ k: LighthouseLook, _ strength: Double) {
        let s = k.haloStops(strength)
        g.colors = s.map { $0.color.cg($0.alpha) }
        g.locations = s.map { NSNumber(value: $0.at) }
    }

    private func buildLens(_ u: Double) {
        lens.sublayers?.forEach { $0.removeFromSuperlayer() }
        let r = 0.74 * u, disc = CGRect(x: u - r, y: u - r, width: 2 * r, height: 2 * r)
        let glass = CAGradientLayer()
        glass.type = .radial; glass.startPoint = CGPoint(x: 0.5, y: 0.5); glass.endPoint = CGPoint(x: 1, y: 1)
        glass.frame = disc; glass.cornerRadius = r; glass.masksToBounds = true
        glass.colors = grays([0.03, 0.05, 0], white: 1); glass.locations = [0, 0.7, 1]
        lens.addSublayer(glass)
        for (inset, a, w) in [(0.5, 0.85, max(0.75, u * 0.022)), (u * 0.075, 0.22, max(0.5, u * 0.025))] {
            let rim = CAGradientLayer(), line = CAShapeLayer()
            rim.type = .conic; rim.startPoint = CGPoint(x: 0.5, y: 0.5); rim.endPoint = CGPoint(x: 1, y: 0.5)
            rim.frame = CGRect(x: 0, y: 0, width: 2 * u, height: 2 * u)
            rim.colors = LighthouseLook.rim.map { RGB.cream.cg($0.1 * a) }; rim.locations = LighthouseLook.rim.map { NSNumber(value: $0.0) }
            line.frame = rim.bounds; line.fillColor = nil; line.strokeColor = .black; line.lineWidth = w
            line.path = CGPath(ellipseIn: disc.insetBy(dx: inset, dy: inset), transform: nil)
            rim.mask = line
            lens.addSublayer(rim)
        }
        lens.shouldRasterize = true
        lensTone.frame = disc; lensTone.cornerRadius = r; lensTone.masksToBounds = true
        lensTone.locations = [0.7, 1]
        lens.rasterizationScale = scale
        func set(_ l: CALayer) { l.contentsScale = scale; l.mask.map(set); l.sublayers?.forEach(set) }
        set(lens)
    }

    static func spark(_ g: CAGradientLayer, _ p: CGPoint, core: Double, glow: Double) {
        g.bounds = CGRect(x: 0, y: 0, width: 2 * glow, height: 2 * glow); g.position = p
        g.colors = [1, 1, 0.25, 0].map { RGB.cream.cg($0) }
        g.locations = [0, core / glow * 0.7, min(0.95, core / glow * 1.3), 1].map { NSNumber(value: $0) }
    }

    // MARK: Endlosläufe

    private static func loop(_ a: CAPropertyAnimation, _ period: Double, begin: Double) {
        a.duration = period; a.repeatCount = .infinity; a.beginTime = begin; a.isRemovedOnCompletion = false
    }

    /// Die Strahlen kreisen um den Turm (`LighthouseLook.swing`). Alle Türme laufen nach derselben Uhr.
    private func startTurn() {
        turning = true
        let period = LighthouseLook.turn, now = CACurrentMediaTime(), begin = now - now.truncatingRemainder(dividingBy: period)
        func run(_ l: CALayer, _ key: String, _ values: [Double]) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; Self.loop(a, period, begin: begin); l.add(a, forKey: "turn." + key)
        }
        for (i, b) in beams.enumerated() {
            let s = (0...120).map { LighthouseLook.swing(Double($0) / 120, back: i == 1) }
            run(b.layer, "transform.scale.x", s.map(\.x)); run(b.layer, "transform.scale.y", s.map(\.y)); run(b.layer, "opacity", s.map(\.alpha))
        }
        run(flare, "opacity", (0...120).map { LighthouseLook.flare(Double($0) / 120) })
    }
    /// Stehen die Strahlen, zeigen sie zur Seite.
    private func stopTurn() {
        turning = false
        for (i, b) in beams.enumerated() {
            b.layer.removeAllAnimations()
            let s = LighthouseLook.swing(0.04, back: i == 1)
            b.layer.setAffineTransform(CGAffineTransform(scaleX: s.x, y: s.y)); b.layer.opacity = Float(s.alpha)
        }
        flare.removeAllAnimations()
    }

    /// Die erste Welle löst sich, wenn der Turm steht, die zweite einen halben Umlauf später. Vorher ist keine zu sehen.
    private func startWaves(_ k: LighthouseLook, after delay: Double) {
        waving = true
        waveStart = CACurrentMediaTime() + delay
        let start = waveStart, period = Lighthouse.wavePeriod, n = 24
        for (i, l) in waveLayers.enumerated() {
            l.strokeColor = RGB.gold.mix(.cream, 0.25).cg(1)
            let steps = (0...n).map { k.wave(Double($0) / Double(n)) }
            let path = CAKeyframeAnimation(keyPath: "path"), width = CAKeyframeAnimation(keyPath: "lineWidth"), alpha = CAKeyframeAnimation(keyPath: "opacity")
            path.values = steps.map { CGPath(ellipseIn: CGRect(x: k.lampAt.x - $0.r, y: k.lampAt.y - $0.r, width: 2 * $0.r, height: 2 * $0.r), transform: nil) }
            width.values = steps.map(\.width); alpha.values = steps.map(\.alpha)
            for a in [path, width, alpha] { Self.loop(a, period, begin: start + Double(i) * period / 2); l.add(a, forKey: a.keyPath) }
        }
        // Der Schein atmet doppelt so schnell und ist am hellsten, wenn sich eine Welle löst. Er beginnt in der Talsohle.
        let breath = CAKeyframeAnimation(keyPath: "opacity")
        breath.values = (0...n).map { 0.5 - 0.5 * cos(Double($0) / Double(n) * 2 * .pi) }
        Self.loop(breath, period / 2, begin: start - period / 4)
        pulse.opacity = 0
        pulse.add(breath, forKey: "breath")
    }
    private func stopWaves() {
        waving = false
        waveLayers.forEach { $0.removeAllAnimations() }
        pulse.removeAnimation(forKey: "breath")
    }
}

/// Rechnet Lagen samt ihren Bewegungen zu einem beliebigen Zeitpunkt aus, ohne Fenster und Bildschirm (`CARenderer`).
enum LayerPicture {
    static func take(_ layer: CALayer, _ size: CGSize, at time: Double, scale: CGFloat) -> CGImage? {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else { return nil }
        let w = Int(size.width * scale), h = Int(size.height * scale), row = w * 4
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard let t = gpu.makeTexture(descriptor: d) else { return nil }
        let host = CALayer()
        host.backgroundColor = .black; host.isGeometryFlipped = true
        host.bounds = CGRect(x: 0, y: 0, width: w, height: h); host.position = CGPoint(x: w / 2, y: h / 2)
        layer.removeFromSuperlayer()
        layer.position = CGPoint(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        layer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        host.addSublayer(layer)
        let r = CARenderer(mtlTexture: t, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        r.layer = host; r.bounds = host.bounds
        CATransaction.flush()
        r.beginFrame(atTime: time, timeStamp: nil); r.addUpdate(r.bounds); r.render(); r.endFrame()
        queue.makeCommandBuffer().map { $0.commit(); $0.waitUntilCompleted() }
        var up = [UInt8](repeating: 0, count: row * h), bytes = up
        t.getBytes(&up, bytesPerRow: row, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for y in 0..<h { bytes.replaceSubrange(y * row..<(y + 1) * row, with: up[(h - 1 - y) * row..<(h - y) * row]) }     // die Textur beginnt unten
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}

extension LighthouseView {
    /// Bild der Lagen zu einem Zeitpunkt, auf Schwarz.
    func picture(at time: Double, scale: CGFloat) -> CGImage? {
        guard let size = tower?.size else { return nil }
        rescale(scale)
        return LayerPicture.take(root, CGSize(width: size, height: size), at: time, scale: scale)
    }
    /// The layers of `r` and the painted one at the same moment, `wait` seconds from now, both on black.
    @MainActor private static func pair(_ r: Lighthouse, after wait: Double) -> (live: CGImage, drawn: CGImage)? {
        let v = LighthouseView(frame: .zero), at = CACurrentMediaTime() + wait
        v.tower = r
        guard let live = v.picture(at: at, scale: 2) else { return nil }
        var p = r
        // Beams and waves follow two clocks, the painted one has only one: with both, take the turn at which the waves stand as well.
        let turn = LighthouseLook.turn, beat = Lighthouse.wavePeriod / 2, part = at.truncatingRemainder(dividingBy: turn), wave = at - v.waveStart
        func off(_ t: Double) -> Double { let d = abs(t - wave).truncatingRemainder(dividingBy: beat); return min(d, beat - d) }
        p.time = !v.waving ? part : r.work == 0 ? wave : (0..<40).map { part + Double($0) * turn }.min { off($0) < off($1) }!
        let drawn = ImageRenderer(content: p.background(Color.black)); drawn.scale = 2
        return drawn.cgImage.map { (live, $0) }
    }
    private static let states: [(String, Lighthouse)] = [
        ("ruht", Lighthouse(size: 1)), ("arbeitet", Lighthouse(size: 1, work: 1)), ("plan", Lighthouse(size: 1, work: 1, plan: 0.4, planned: 1, steps: 5)),
        ("plan0", Lighthouse(size: 1, work: 1, planned: 1, steps: 5)), ("plan viele", Lighthouse(size: 1, work: 1, plan: 0.55, planned: 1, steps: 30)),
        ("braucht", Lighthouse(size: 1, wait: 1)), ("wechsel", Lighthouse(size: 1, work: 0.6, wait: 0.4)),
        ("planwechsel", Lighthouse(size: 1, work: 0.5, wait: 0.5, plan: 0.4, planned: 0.5, steps: 5)), ("fertig", Lighthouse(size: 1, flash: 0.3, lit: 1)),
        ("aufbau", Lighthouse(size: 1, wait: 1, printing: 0.6)), ("arbeitet95", Lighthouse(size: 1, work: 1, sea: 2)), ("braucht95", Lighthouse(size: 1, wait: 1, sea: 2))]

    /// `--ring-compare <ordner>`: je Zustand gemalt (oben) und als Lagen (unten), in 92, 46 und 25 pt, doppelte Auflösung; dazu ein Umlauf der Strahlen.
    @MainActor static func compare(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for size in [92, 46, 25] as [CGFloat] {
            let px = Int(size * 2)
            guard let g = CGContext(data: nil, width: px * states.count, height: px * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            for (i, (name, cell)) in states.enumerated() {
                var r = cell; r.size = size
                guard let (live, drawn) = pair(r, after: 3) else { print("kein Bild"); return }
                g.draw(drawn, in: CGRect(x: i * px, y: px, width: px, height: px)); g.draw(live, in: CGRect(x: i * px, y: 0, width: px, height: px))
                let (a, b) = (LayoutCheck.Pixels(drawn), LayoutCheck.Pixels(live))
                var sum = 0, most = 0
                if let a, let b { for y in 0..<px { for x in 0..<px {
                    let (p, q) = (a.rgb(x, y), b.rgb(x, y)), e = max(abs(p.0 - q.0), abs(p.1 - q.1), abs(p.2 - q.2)); sum += e; most = max(most, e)
                } } }
                print(String(format: "%3.0f pt  %@  Mittel %.2f  größte %d (von 255)", size, name.padding(toLength: 12, withPad: " ", startingAt: 0), Double(sum) / Double(px * px), most))
            }
            if let image = g.makeImage() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("vergleich-\(Int(size)).png")) }
        }
    }

    /// Selbsttest: Die Lagen sehen aus wie der gemalte Turm, jeder Zustand ist auch klein zu unterscheiden, der Strahl kreist, der Aufbau wächst stetig.
    @MainActor static func selfTest() -> [String] {
        guard MTLCreateSystemDefaultDevice() != nil else { return [] }
        var bad: [String] = []
        for (name, state) in states { for size in [46, 25] as [CGFloat] {
            var r = state; r.size = size
            guard let (a, b) = pair(r, after: 3), let live = LayoutCheck.Pixels(a), let drawn = LayoutCheck.Pixels(b) else { bad.append("Leuchtturm: „\(name)“ ergibt kein Bild"); continue }
            var sum = 0
            for y in 0..<live.h { for x in 0..<live.w { sum += abs(live.lum(x, y) - drawn.lum(x, y)) } }
            let mean = Double(sum) / Double(live.w * live.h)
            if mean > 3 { bad.append("Leuchtturm: Lagen „\(name)“ (\(Int(size)) pt) weichen vom gemalten ab (Mittel \(String(format: "%.1f", mean)) Stufen)") }
        } }
        func painted(_ r: Lighthouse) -> LayoutCheck.Pixels? { let p = ImageRenderer(content: r.background(Color.black)); p.scale = 2; return p.cgImage.flatMap(LayoutCheck.Pixels.init) }
        // At 25 pt nobody reads details: every pair of states has to differ clearly.
        let small = [("ruht", Lighthouse(size: 25)), ("arbeitet", Lighthouse(size: 25, glint: 0, work: 1)), ("Plan", Lighthouse(size: 25, glint: 0, work: 1, plan: 0.2, planned: 1, steps: 5)),
                     ("braucht dich", Lighthouse(size: 25, glint: 0, wait: 1)), ("fertig", Lighthouse(size: 25, flash: 0.3, lit: 1))].map { ($0.0, painted($0.1)) }
        for i in small.indices { for j in small.indices where j > i {
            guard let a = small[i].1, let b = small[j].1 else { continue }
            var n = 0
            for y in 0..<a.h { for x in 0..<a.w { let (p, q) = (a.rgb(x, y), b.rgb(x, y)); if max(abs(p.0 - q.0), abs(p.1 - q.1), abs(p.2 - q.2)) > 40 { n += 1 } } }
            if n < 60 { bad.append("Leuchtturm: „\(small[i].0)“ und „\(small[j].0)“ sind in 25 pt kaum zu unterscheiden (\(n) Pixel)") }
        } }
        // Seen from the side the beam passes from the right to the left and back, never both at once in front.
        for i in 0..<24 {
            let part = Double(i) / 24, a = LighthouseLook.swing(part, back: false), b = LighthouseLook.swing(part, back: true)
            if abs(a.x + b.x) > 0.001 || a.alpha < 0 || a.alpha > 1 { bad.append("Leuchtturm: Strahlen stehen bei \(i)/24 nicht gegenüber") }
        }
        // Der Aufbau in 20 Schritten: Der Turm wächst, nie ruckweise und nie zurück.
        var light: [Double] = []
        for i in 0...20 {
            guard let p = painted(Lighthouse(size: 92, printing: Double(i) / 20)) else { return bad }
            light.append(Double((0..<p.h).reduce(0) { s, y in s + (0..<p.w).reduce(0) { $0 + p.lum($1, y) } }))
        }
        let span = light[20] - light[0], steps = zip(light.dropFirst(), light).map { ($0 - $1) / max(span, 1) }
        if span < 1000 || steps.contains(where: { $0 < -0.005 || $0 > 0.16 }) { bad.append("Leuchtturm: Aufbau wächst nicht stetig (\(steps.map { String(format: "%.2f", $0) }.joined(separator: " ")))") }
        return bad
    }
}
