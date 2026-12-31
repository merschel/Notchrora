import AppKit
import Metal
import QuartzCore
import SwiftUI

/// The living northern lights made of Core Animation layers. The strips of light (`AuroraBand`) are drawn once; the window server pushes them
/// against each other, lets them swing and grow, in the full rate of the screen and without Notchbeacon drawing a single picture. What changes
/// with a new state or while it is being built up SwiftUI leads to its goal (`Aurora.animatableData`) and sets it here on the same layers.
/// So nothing is handed over between two drawings. Measures and colours come from `AuroraLook`, as for the painted one.
struct AuroraLayers: NSViewRepresentable {
    var sky: Aurora
    /// Aus, wo niemand die Insel sieht (`RingSight`).
    var running: Bool

    func makeNSView(context: Context) -> AuroraView { AuroraView() }
    func updateNSView(_ v: AuroraView, context: Context) { v.show(sky, running: running) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AuroraView, context: Context) -> CGSize? { CGSize(width: sky.size, height: sky.size) }
}

/// The three strips in one colour.
private final class Curtain {
    let layer = CALayer(), tint: AuroraBand.Tint
    private let bands = AuroraBand.all.map { _ in CALayer() }
    private var box = CGRect.zero, drawn = 0
    init(_ tint: AuroraBand.Tint) {
        self.tint = tint
        for b in bands {
            b.anchorPoint = CGPoint(x: 0, y: 1)
            for _ in 0...1 { let half = CALayer(); half.contentsGravity = .resize; half.minificationFilter = .linear; b.addSublayer(half) }
            layer.addSublayer(b)
        }
    }
    /// `d`: diameter of the round window. The pictures are drawn when the colour is needed for the first time.
    func fit(_ d: Double, px: Int, needed: Bool) {
        layer.isHidden = !needed
        guard needed, box.width != d || drawn != px else { return }
        box = CGRect(x: 0, y: 0, width: d, height: d); drawn = px
        layer.frame = box
        for (i, b) in AuroraBand.all.enumerated() {
            let w = b.tile * d, h = AuroraBand.tall * d, image = AuroraBand.image(i, tint, px: px)
            bands[i].bounds = CGRect(x: 0, y: 0, width: 2 * w, height: h)
            for (n, half) in (bands[i].sublayers ?? []).enumerated() { half.frame = CGRect(x: Double(n) * w, y: 0, width: w, height: h); half.contents = image }
        }
    }
    /// Stands still, as at `time`.
    func stand(_ time: Double) {
        for (i, b) in AuroraBand.all.enumerated() {
            let p = b.place(time)
            bands[i].removeAllAnimations()
            bands[i].setAffineTransform(CGAffineTransform(scaleX: 1, y: p.grow))
            bands[i].position = CGPoint(x: p.x * box.width, y: (AuroraBand.low + p.y) * box.width)
        }
    }
    /// Endless movement on the clock of the layer around it, exactly as `AuroraBand.place` says.
    func drift() {
        for (i, b) in AuroraBand.all.enumerated() {
            func run(_ key: String, _ period: Double, _ values: [Double]) {
                let a = CAKeyframeAnimation(keyPath: key)
                a.values = values; AuroraView.loop(a, period); bands[i].add(a, forKey: key)
            }
            let d = box.width, wave = (0...48).map { sin(Double($0) / 48 * 2 * .pi) }
            run("position.x", b.tile / abs(b.speed), b.speed > 0 ? [-b.tile * d, 0] : [0, -b.tile * d])
            run("position.y", b.swing.time, wave.map { (AuroraBand.low + b.swing.far * $0) * d })
            run("transform.scale.y", b.grow.time, wave.map { 1 + b.grow.far * $0 })
        }
    }
}

final class AuroraView: NSView {
    private let root = CALayer()
    private let halo = CAGradientLayer(), haloClock = CALayer(), haloHost = CALayer(), warn = CAGradientLayer()
    private let disc = CALayer(), night = CAGradientLayer(), far = CAShapeLayer(), near = CAShapeLayer(), edge = CALayer()
    /// Revealed while building up → brightness from left to right → the clock all movement runs on.
    private let reveal = CALayer(), revealMask = CAGradientLayer(), across = CALayer(), acrossMask = CAGradientLayer(), clock = CALayer()
    private let nordic = Curtain(.nordic), gold = Curtain(.gold), rainbow = Curtain(.rainbow)
    private let goldHost = CALayer()
    private let lens = CALayer(), lensTone = CAGradientLayer()

    private var sky: Aurora?
    private var running = true
    private var moving = false, beating = false
    /// The clock: since `began` it runs with `speed`, before that it stood at `offset`. It only ever changes its speed, never jumps.
    private var began = 0.0, offset = 0.0, speed = 0.0
    /// Beginn des Aufbaus, sobald das Nordlicht das erste Mal erscheint.
    private var buildStart: Double?
    private var buildEnd: Double { (buildStart ?? -.infinity) + Motion.draw }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(root)
        for g in [lensTone, warn, halo] { g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1) }
        revealMask.startPoint = CGPoint(x: 0.5, y: 1); revealMask.endPoint = CGPoint(x: 0.5, y: 0)
        acrossMask.startPoint = CGPoint(x: 0, y: 0.5); acrossMask.endPoint = CGPoint(x: 1, y: 0.5)
        night.startPoint = CGPoint(x: 0.5, y: 0); night.endPoint = CGPoint(x: 0.5, y: 1)
        near.fillColor = AuroraLook.near.cg(1)
        disc.masksToBounds = true
        goldHost.addSublayer(gold.layer)
        [nordic.layer, goldHost, rainbow.layer].forEach(clock.addSublayer)
        across.mask = acrossMask; across.addSublayer(clock)
        reveal.addSublayer(across)
        [night, reveal, far, near].forEach(disc.addSublayer)
        haloClock.addSublayer(halo); haloHost.addSublayer(haloClock)
        edge.borderWidth = 1; edge.borderColor = RGB.cream.cg(Aurora.edge)
        [haloHost, disc, edge, lens, lensTone, warn].forEach(root.addSublayer)
        // Not every one starts with the same picture.
        offset = 1000 + CACurrentMediaTime().truncatingRemainder(dividingBy: 1000)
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
        moving = false; beating = false
        if let sky { self.sky = nil; show(sky, running: running) }
    }

    /// What the clock says at a moment of the real one.
    private func phase(_ at: Double) -> Double { offset + (at - began) * speed }
    private func run(_ wanted: Double) {
        guard abs(wanted - speed) > 0.0001 || began == 0 else { return }
        let now = CACurrentMediaTime()
        offset = began == 0 ? offset : phase(now)
        began = now; speed = wanted
        for c in [clock, haloClock] { c.speed = Float(speed); c.timeOffset = offset; c.beginTime = began }
    }

    func show(_ r: Aurora, running on: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let first = sky == nil || sky?.size != r.size
        if r.building, buildStart == nil { buildStart = CACurrentMediaTime() + Motion.drawDelay }
        let building = CACurrentMediaTime() < buildEnd
        sky = r
        let k = AuroraLook(r), box = CGRect(x: 0, y: 0, width: 2 * k.u, height: 2 * k.u), d = k.disc, inner = CGRect(origin: .zero, size: d.size)
        if first {
            root.bounds = box; root.position = CGPoint(x: k.u, y: k.u)
            for l in [haloHost, haloClock, halo, warn] { l.frame = box }
            disc.frame = d; disc.cornerRadius = k.radius
            for l in [night, reveal, revealMask, across, acrossMask, clock, goldHost] { l.frame = inner }
            var shift = CGAffineTransform(translationX: -d.minX, y: -d.minY)
            far.path = k.range(far: true).copy(using: &shift); near.path = k.range(far: false).copy(using: &shift)
            far.isHidden = k.small; edge.isHidden = !k.small
            edge.frame = d; edge.cornerRadius = k.radius
            if !k.small { buildLens(k.u) }
            acrossMask.locations = AuroraLook.places.map { NSNumber(value: $0) }
        }
        let px = k.pixels(Double(scale))
        for (c, alpha) in [(nordic, k.nordic), (gold, k.gold), (rainbow, k.fan)] { c.fit(2 * k.radius, px: px, needed: alpha > 0.004); c.layer.opacity = Float(alpha) }
        night.colors = k.sky.map { $0.cg(1) }; far.fillColor = k.far.cg(1)
        acrossMask.colors = grays(AuroraLook.places.map(k.across))

        if !k.small { lensTone.colors = [k.tone.cg(0), k.tone.cg(0.10 + 0.08 * k.power)] }
        warn.isHidden = k.storm < 0.005
        if !warn.isHidden { warn.colors = k.warnStops.map { k.warn.cg($0.alpha) }; warn.locations = k.warnStops.map { NSNumber(value: $0.at) } }
        halo.isHidden = k.halo < 0.005
        if !halo.isHidden { let s = k.haloStops(k.halo); halo.colors = s.map { k.tone.cg($0.alpha) }; halo.locations = s.map { NSNumber(value: $0.at) } }

        // Aufbau: Das Licht steigt mit weichem Ende hinter den Bergen auf.
        if r.printing < 1 || building {
            if reveal.mask == nil { reveal.mask = revealMask }
            revealMask.colors = Self.shown(r.printing); revealMask.locations = Self.stops.map { NSNumber(value: $0) }
        } else if reveal.mask != nil { reveal.mask = nil }

        // The small one stands still while nothing is going on: it is on the screen all day.
        // The clock stops with it, otherwise the light would jump to another place as soon as it moves again.
        let move = on && (!k.small || r.work > 0.001 || r.wait > 0.001 || k.fan > 0.001)
        run(move ? k.speed : 0)
        let curtains = [nordic, gold, rainbow]
        if move, !moving || first { curtains.forEach { $0.fit(2 * k.radius, px: px, needed: true); $0.drift() }; for (c, a) in zip(curtains, [k.nordic, k.gold, k.fan]) { c.layer.isHidden = a <= 0.004 } }
        if !move, moving || first {
            let now = phase(CACurrentMediaTime())
            for c in curtains { let hidden = c.layer.isHidden; c.fit(2 * k.radius, px: px, needed: true); c.stand(now); c.layer.isHidden = hidden }
        }
        moving = move
        let beat = move && r.wait > 0.001
        if beat != beating || first { beat ? startBeat() : stopBeat() }
        running = on
        if first, building { addBuild(r) }
    }

    /// Der Aufbau als Bewegung im Fensterserver: Von SwiftUI je Bild geführt, bliebe er in fast jedem Lauf für ein Bild stehen.
    /// Dieselbe Rechnung wie sonst, an 80 Stellen der Kurve abgetastet.
    private func addBuild(_ r: Aurora) {
        let n = 80
        let looks = (0...n).map { i -> (p: Double, k: AuroraLook) in
            var s = r; s.printing = Self.eased(Double(i) / Double(n)); return (s.printing, AuroraLook(s))
        }
        func run(_ l: CALayer, _ key: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; a.duration = Motion.draw; a.beginTime = buildStart ?? 0; a.fillMode = .backwards
            l.add(a, forKey: "build." + key)
        }
        // Feste Stützstellen, nur ihre Deckkraft wandert: Bewegte `locations` stehen in einer Maske still.
        run(revealMask, "colors", looks.map { Self.shown($0.p) })
        if !looks[n].k.small { run(lensTone, "colors", looks.map { [$0.k.tone.cg(0), $0.k.tone.cg((0.10 + 0.08 * looks[n].k.power) * $0.k.here)] }) }
        for l in [warn, haloHost] where !l.isHidden { run(l, "opacity", looks.map { $0.k.here }) }
    }

    private static let stops = (0...60).map { Double($0) / 60 }
    private static func shown(_ printing: Double) -> [CGColor] { grays(stops.map { min(1, max(0, (printing * (1 + Aurora.tip) - $0) / Aurora.tip)) }) }

    /// `easeInOut` wie `Motion.build`: Bézier (0,42 · 0) (0,58 · 1), nach der Zeit aufgelöst.
    static func eased(_ x: Double) -> Double {
        func b(_ a: Double, _ c: Double, _ t: Double) -> Double { 3 * a * t * (1 - t) * (1 - t) + 3 * c * t * t * (1 - t) + t * t * t }
        var lo = 0.0, hi = 1.0
        for _ in 0..<30 { let m = (lo + hi) / 2; if b(0.42, 0.58, m) < x { lo = m } else { hi = m } }
        return b(0, 1, (lo + hi) / 2)
    }

    // MARK: Teile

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
            rim.colors = AuroraLook.rim.map { RGB.cream.cg($0.1 * a) }; rim.locations = AuroraLook.rim.map { NSNumber(value: $0.0) }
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

    /// Endless on the clock of the layer around it, counted from its zero.
    static func loop(_ a: CAPropertyAnimation, _ period: Double) {
        a.duration = period; a.repeatCount = .infinity; a.beginTime = 1e-9; a.isRemovedOnCompletion = false
    }
    /// The gold light swells and sinks.
    private func startBeat() {
        beating = true
        for l in [goldHost, halo] {
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = (0...32).map { AuroraLook.breath(Double($0) / 32 * AuroraLook.beat) }
            Self.loop(a, AuroraLook.beat); l.add(a, forKey: "beat")
        }
    }
    private func stopBeat() {
        beating = false
        for l in [goldHost, halo] { l.removeAnimation(forKey: "beat") }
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

extension AuroraView {
    /// Bild der Lagen zu einem Zeitpunkt, auf Schwarz.
    func picture(at time: Double, scale: CGFloat) -> CGImage? {
        guard let size = sky?.size else { return nil }
        rescale(scale)
        return LayerPicture.take(root, CGSize(width: size, height: size), at: time, scale: scale)
    }
    /// The layers of `r` and the painted one at the same moment, `wait` seconds from now, both on black.
    @MainActor private static func pair(_ r: Aurora, after wait: Double) -> (live: CGImage, drawn: CGImage)? {
        let v = AuroraView(frame: .zero), at = CACurrentMediaTime() + wait
        v.sky = r
        guard let live = v.picture(at: at, scale: 2) else { return nil }
        var p = r
        p.time = v.moving ? v.phase(at) : v.phase(v.began)
        if !v.beating { p.glint = 0 }
        let drawn = ImageRenderer(content: p.background(Color.black)); drawn.scale = 2
        return drawn.cgImage.map { (live, $0) }
    }
    private static let states: [(String, Aurora)] = [
        ("ruht", Aurora(size: 1)), ("arbeitet", Aurora(size: 1, work: 1)), ("plan", Aurora(size: 1, work: 1, plan: 0.4, planned: 1, steps: 5)),
        ("plan0", Aurora(size: 1, work: 1, planned: 1, steps: 5)), ("plan viele", Aurora(size: 1, work: 1, plan: 0.55, planned: 1, steps: 30)),
        ("braucht", Aurora(size: 1, wait: 1)), ("wechsel", Aurora(size: 1, work: 0.6, wait: 0.4)),
        ("planwechsel", Aurora(size: 1, work: 0.5, wait: 0.5, plan: 0.4, planned: 0.5, steps: 5)), ("fertig", Aurora(size: 1, flash: 0.3, lit: 1)),
        ("aufbau", Aurora(size: 1, wait: 1, printing: 0.6)), ("arbeitet95", Aurora(size: 1, work: 1, sea: 2)), ("braucht95", Aurora(size: 1, wait: 1, sea: 2))]

    /// `--ring-compare <ordner>`: je Zustand gemalt (oben) und als Lagen (unten), in 92, 46 und 25 pt, doppelte Auflösung.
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

    /// Selbsttest: Die Lagen sehen aus wie das gemalte Nordlicht, es wandert wirklich, jeder Zustand ist auch klein zu unterscheiden, der Aufbau wächst stetig.
    @MainActor static func selfTest() -> [String] {
        guard MTLCreateSystemDefaultDevice() != nil else { return [] }
        var bad: [String] = []
        for (name, state) in states { for size in [46, 25] as [CGFloat] {
            var r = state; r.size = size
            guard let (a, b) = pair(r, after: 3), let live = LayoutCheck.Pixels(a), let drawn = LayoutCheck.Pixels(b) else { bad.append("Nordlicht: „\(name)“ ergibt kein Bild"); continue }
            var sum = 0
            for y in 0..<live.h { for x in 0..<live.w { sum += abs(live.lum(x, y) - drawn.lum(x, y)) } }
            let mean = Double(sum) / Double(live.w * live.h)
            if mean > 3 { bad.append("Nordlicht: Lagen „\(name)“ (\(Int(size)) pt) weichen vom gemalten ab (Mittel \(String(format: "%.1f", mean)) Stufen)") }
        } }
        func painted(_ r: Aurora) -> LayoutCheck.Pixels? { let p = ImageRenderer(content: r.background(Color.black)); p.scale = 2; return p.cgImage.flatMap(LayoutCheck.Pixels.init) }
        /// Pixels that differ clearly.
        func apart(_ a: LayoutCheck.Pixels, _ b: LayoutCheck.Pixels, by limit: Int) -> Int {
            var n = 0
            for y in 0..<a.h { for x in 0..<a.w { let (p, q) = (a.rgb(x, y), b.rgb(x, y)); if max(abs(p.0 - q.0), abs(p.1 - q.1), abs(p.2 - q.2)) > limit { n += 1 } } }
            return n
        }
        // At 25 pt nobody reads details: every pair of states has to differ clearly.
        let small = [("ruht", Aurora(size: 25)), ("arbeitet", Aurora(size: 25, work: 1)), ("Plan", Aurora(size: 25, work: 1, plan: 0.2, planned: 1, steps: 5)),
                     ("braucht dich", Aurora(size: 25, glint: 0, wait: 1)), ("fertig", Aurora(size: 25, flash: 0.3, lit: 1))].map { ($0.0, painted($0.1)) }
        for i in small.indices { for j in small.indices where j > i {
            guard let a = small[i].1, let b = small[j].1 else { continue }
            let n = apart(a, b, by: 40)
            if n < 60 { bad.append("Nordlicht: „\(small[i].0)“ und „\(small[j].0)“ sind in 25 pt kaum zu unterscheiden (\(n) Pixel)") }
        } }
        // The light travels: two seconds later the picture is another one, in every state and not only in its colour. The small one rests while nothing is going on.
        for (name, r, moves) in [("arbeitet", Aurora(size: 92, work: 1), true), ("braucht dich", Aurora(size: 92, wait: 1), true), ("ruht", Aurora(size: 92), true),
                                 ("arbeitet klein", Aurora(size: 25, work: 1), true), ("ruht klein", Aurora(size: 25), false)] {
            let v = AuroraView(frame: .zero), now = CACurrentMediaTime()
            v.sky = r
            guard let a = v.picture(at: now + 1, scale: 2).flatMap(LayoutCheck.Pixels.init), let b = v.picture(at: now + 1 + 2 * Aurora.pulse, scale: 2).flatMap(LayoutCheck.Pixels.init) else { continue }
            let share = Double(apart(a, b, by: 12)) / Double(a.w * a.h)
            if moves ? share < 0.05 : share > 0.001 { bad.append("Nordlicht: „\(name)“ \(moves ? "wandert nicht" : "steht nicht still") (\(Int(share * 100)) % der Pixel ändern sich)") }
        }
        // After a rest the light goes on from where it stood, however long that was.
        do {
            let v = AuroraView(frame: .zero)
            v.sky = Aurora(size: 25); v.rescale(2)
            let now = CACurrentMediaTime(), stood = v.phase(now), later = v.phase(now + 600)
            v.show(Aurora(size: 25, work: 1), running: true)
            let resumed = v.phase(v.began)
            if abs(later - stood) > 0.001 || abs(resumed - stood) > 0.001 { bad.append("Nordlicht: springt nach der Ruhe (steht bei \(stood), später \(later), läuft weiter bei \(resumed))") }
            if v.speed <= 0 { bad.append("Nordlicht: läuft nach der Ruhe nicht weiter") }
        }
        // The strips repeat without a seam: across it they change no more than elsewhere.
        for i in AuroraBand.all.indices {
            guard let p = AuroraBand.image(i, .nordic, px: 138).flatMap(LayoutCheck.Pixels.init) else { continue }
            func step(_ a: Int, _ b: Int) -> Int { (0..<p.h).reduce(0) { $0 + abs(p.lum(a, $1) - p.lum(b, $1)) } }
            let most = (1..<p.w).map { step($0 - 1, $0) }.max() ?? 0
            if step(p.w - 1, 0) > most { bad.append("Nordlicht: Band \(i) hat eine Naht") }
        }
        // No strip ever shows its upper end: even shrunk and swung down it reaches above the window.
        for (i, b) in AuroraBand.all.enumerated() where AuroraBand.tall * (1 - b.grow.far) - AuroraBand.low < b.swing.far { bad.append("Nordlicht: Band \(i) endet sichtbar im Fenster") }
        // With a plan the light reaches further to the right with every step.
        var before = -1.0
        for done in 0...5 {
            guard let p = painted(Aurora(size: 92, time: 20, work: 1, plan: Double(done) / 5, planned: 1, steps: 5)) else { continue }
            let sum = Double((0..<p.h).reduce(0) { s, y in s + (0..<p.w).reduce(0) { $0 + p.lum($1, y) } })
            if sum <= before { bad.append("Nordlicht: nach Schritt \(done) leuchtet nicht mehr als davor") }
            before = sum
        }
        // Der Aufbau in 20 Schritten: Das Licht steigt, nie ruckweise und nie zurück.
        var light: [Double] = []
        for i in 0...20 {
            guard let p = painted(Aurora(size: 92, work: 1, printing: Double(i) / 20)) else { return bad }
            light.append(Double((0..<p.h).reduce(0) { s, y in s + (0..<p.w).reduce(0) { $0 + p.lum($1, y) } }))
        }
        let span = light[20] - light[0], steps = zip(light.dropFirst(), light).map { ($0 - $1) / max(span, 1) }
        if span < 1000 || steps.contains(where: { $0 < -0.005 || $0 > 0.16 }) { bad.append("Nordlicht: Aufbau wächst nicht stetig (\(steps.map { String(format: "%.2f", $0) }.joined(separator: " ")))") }
        return bad
    }
}
