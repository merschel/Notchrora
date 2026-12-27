import AppKit
import QuartzCore
import SwiftUI

/// Die Arbeitsanzeige an der Ruhe-Pille als Core-Animation-Lagen: Sie läuft über Stunden, deshalb bewegt sie der Fensterserver in der
/// vollen Bildrate, ohne dass Lotse Bilder zeichnet. Formen und Zeiten wie im gemalten Bild (`WorkWave`, `OutlineGlow`).
struct WaveLayers: NSViewRepresentable {
    var style: WaveStyle
    var radius: CGFloat = 0
    var running: Bool
    func makeNSView(context: Context) -> WaveLayerView { WaveLayerView() }
    func updateNSView(_ v: WaveLayerView, context: Context) { v.set(style, radius: radius, running: running) }
}

final class WaveLayerView: NSView {
    let root = CALayer()
    private var style = WaveStyle.fine, radius: CGFloat = 0, running = true
    private var built: (WaveStyle, CGFloat, CGSize, CGFloat, Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(root)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); rebuild() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); built = nil; rebuild() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); rebuild() }

    func set(_ s: WaveStyle, radius r: CGFloat, running on: Bool) { style = s; radius = r; running = on; rebuild() }

    private func rebuild() {
        guard let scale = window?.backingScaleFactor else { return }
        build(bounds.size, scale)
    }

    /// Alle Läufe hängen an derselben Uhr: Nach einer neuen Größe geht es an derselben Stelle weiter.
    func build(_ size: CGSize, _ scale: CGFloat) {
        guard size.width > 20, size.height > 4 else { return }
        if let b = built, b == (style, radius, size, scale, running) { return }
        built = (style, radius, size, scale, running)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.frame = CGRect(origin: .zero, size: size)
        root.mask = nil; root.masksToBounds = false
        switch style {
        case .outline: outline(size, scale)
        case .breath: edge(size); breath(size, scale)
        case .comet: edge(size); comet(size)
        default: edge(size); wave(size, bold: style == .bold)
        }
        func set(_ l: CALayer) { l.contentsScale = scale; l.mask.map(set); l.sublayers?.forEach(set) }
        set(root)
        if !running { root.speed = 0; root.timeOffset = CACurrentMediaTime() } else { root.speed = 1; root.timeOffset = 0 }
    }

    // MARK: Teile

    /// Zu den Enden hin ausblenden, damit die Linie aus der Pille herauswächst.
    private func edge(_ size: CGSize) {
        let m = CAGradientLayer()
        m.frame = CGRect(origin: .zero, size: size)
        m.startPoint = CGPoint(x: 0, y: 0.5); m.endPoint = CGPoint(x: 1, y: 0.5)
        let e = Double(WorkWave.fade(size.width))
        m.colors = grays([0, 1, 1, 0]); m.locations = [0, NSNumber(value: e), NSNumber(value: 1 - e), 1]
        root.mask = m; root.masksToBounds = true
    }

    private static func loop(_ a: CAPropertyAnimation, _ period: Double) {
        let now = CACurrentMediaTime()
        a.duration = period; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.beginTime = now - now.truncatingRemainder(dividingBy: period)
    }

    private static func keys(_ path: String, _ period: Double, _ n: Int, _ value: (Double) -> Any) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: path)
        a.values = (0...n).map { value(Double($0) / Double(n) * period) }
        loop(a, period)
        return a
    }

    private static let colors = WorkWave.colors.map { (NSColor($0).usingColorSpace(.sRGB) ?? .white).cgColor }

    /// Farbverlauf, der in 8,3 s um eine Breite nach rechts wandert, sichtbar nur durch `mask`.
    private func shade(_ size: CGSize, mask: CALayer) -> CALayer {
        let host = CALayer(), g = CAGradientLayer(), w = size.width
        host.frame = CGRect(origin: .zero, size: size)
        g.bounds = CGRect(x: 0, y: 0, width: 2 * w, height: size.height)
        g.startPoint = CGPoint(x: 0, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5)
        g.colors = Self.colors + Self.colors
        g.position = CGPoint(x: 0, y: size.height / 2)
        let a = CABasicAnimation(keyPath: "position.x")
        a.fromValue = 0; a.toValue = w
        Self.loop(a, 1 / 0.12)
        g.add(a, forKey: "shift")
        host.addSublayer(g); host.mask = mask
        return host
    }

    /// Einmal gemaltes Bild als Lage.
    @MainActor private static func picture<V: View>(_ v: V, _ size: CGSize, _ scale: CGFloat) -> CALayer {
        let l = CALayer(), r = ImageRenderer(content: v.frame(width: size.width, height: size.height))
        r.scale = scale
        l.frame = CGRect(origin: .zero, size: size); l.contents = r.cgImage
        return l
    }

    @MainActor private func breath(_ size: CGSize, _ scale: CGFloat) {
        func line(_ width: CGFloat, blur: CGFloat) -> CALayer {
            Self.picture(Canvas { g, sz in
                var g = g
                if blur > 0 { g.addFilter(.blur(radius: blur)) }
                g.stroke(Path { $0.move(to: CGPoint(x: 0, y: 3)); $0.addLine(to: CGPoint(x: sz.width, y: 3)) }, with: .color(.white), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }, size, scale)
        }
        let period = 2 * Double.pi / WorkWave.breathSpeed
        let glow = shade(size, mask: line(9, blur: 7)), sharp = shade(size, mask: line(1.4, blur: 0))
        glow.add(Self.keys("opacity", period, 32) { WorkWave.breath($0) }, forKey: "breath")
        sharp.add(Self.keys("opacity", period, 32) { 0.4 + 0.6 * WorkWave.breath($0) }, forKey: "breath")
        [glow, sharp].forEach(root.addSublayer)
    }

    private func comet(_ size: CGSize) {
        let base = CALayer(), w = size.width, reach: CGFloat = 70
        base.frame = CGRect(x: 0, y: 2.5, width: w, height: 1); base.backgroundColor = NSColor(Theme.accent.opacity(0.18)).cgColor
        root.addSublayer(base)
        let head = CALayer()
        head.position = CGPoint(x: w / 2, y: 3)
        // Schein und Kern: Lagen des Schweifs, außen breit und blass, innen schmal und hell.
        for (width, a) in Self.soft(half: 3, sigma: 5) + [(1.8, 1)] {
            let t = CAGradientLayer()
            t.bounds = CGRect(x: 0, y: 0, width: reach + width, height: width)
            t.anchorPoint = CGPoint(x: reach / (reach + width) + (width / 2) / (reach + width), y: 0.5)
            t.position = .zero; t.cornerRadius = width / 2
            t.startPoint = CGPoint(x: 0, y: 0.5); t.endPoint = CGPoint(x: 1, y: 0.5)
            t.colors = [Self.colors[1].copy(alpha: 0)!, Self.colors[1], CGColor.white]; t.opacity = Float(a)
            // Der Schweif wird vor der Umkehr kürzer und wächst danach auf der anderen Seite: Er klappt nicht um.
            t.add(Self.keys("transform.scale.x", 2 * .pi / WorkWave.cometSpeed, 64) { WorkWave.tail($0) }, forKey: "tail")
            head.addSublayer(t)
        }
        head.add(Self.keys("position.x", 2 * .pi / WorkWave.cometSpeed, 64) { Double(w) * (0.5 + 0.46 * sin($0 * WorkWave.cometSpeed)) }, forKey: "run")
        root.addSublayer(head)
    }

    private func wave(_ size: CGSize, bold: Bool) {
        let paths = Self.keys("path", WorkWave.wavePeriod, 210) { WorkWave.line(size, t: $0, bold: bold).cgPath }
        let mask = CALayer()
        mask.frame = CGRect(origin: .zero, size: size)
        for (width, a) in Self.soft(half: bold ? 4 : 2.5, sigma: bold ? 8 : 5) + [(bold ? 2.2 : 1.4, 1)] {
            let s = CAShapeLayer()
            s.frame = mask.bounds; s.fillColor = nil; s.strokeColor = CGColor(gray: 0, alpha: a)
            s.lineWidth = width; s.lineCap = .round; s.lineJoin = .round
            s.add(paths, forKey: "path")
            mask.addSublayer(s)
        }
        root.addSublayer(shade(size, mask: mask))
    }

    @MainActor private func outline(_ size: CGSize, _ scale: CGFloat) {
        let pad: CGFloat = 16, box = CGSize(width: size.width + 2 * pad, height: size.height + 2 * pad), shape = NotchShape(bottomRadius: radius)
        let drawn = ZStack {
            shape.stroke(Color.white, lineWidth: 5).blur(radius: 5)
            shape.stroke(Color.white, lineWidth: 1.5)
        }
            .frame(width: size.width, height: size.height)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)], startPoint: .top, endPoint: .bottom).padding(-12))
        let host = CALayer(), g = CAGradientLayer(), side = hypot(box.width, box.height)
        host.frame = CGRect(x: -pad, y: -pad, width: box.width, height: box.height)
        host.mask = Self.picture(drawn, box, scale)
        g.type = .conic; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5)
        g.bounds = CGRect(x: 0, y: 0, width: side, height: side); g.position = CGPoint(x: box.width / 2, y: box.height / 2)
        let c = Self.colors
        g.colors = [c[0].copy(alpha: 0)!, c[0], c[1], c[2], c[2].copy(alpha: 0)!]
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0; a.toValue = 2 * Double.pi
        Self.loop(a, 4.5)
        g.add(a, forKey: "turn")
        host.addSublayer(g); root.addSublayer(host)
    }

    /// Weichgezeichneter Strich als Stapel: Breiten und Deckkräfte, die übereinander eine Glockenkurve ergeben.
    private static func soft(half: Double, sigma: Double) -> [(CGFloat, Double)] {
        func level(_ d: Double) -> Double { (erf((d + half) / (sqrt(2) * sigma)) - erf((d - half) / (sqrt(2) * sigma))) / 2 }
        let n = 20, most = half + 2.4 * sigma
        var below = 0.0
        return (0..<n).map { i in
            let d = most * (1 - Double(i) / Double(n)), want = level(d - most / Double(2 * n)), a = (want - below) / (1 - below)
            below = want
            return (2 * d, max(0, a))
        }
    }

    /// `--ring-compare`: gemalt (oben) gegen Lagen (unten) auf Schwarz, je Spielart ein Bild.
    @MainActor static func compare(_ dir: URL) {
        let size = CGSize(width: 260, height: 22), scale: CGFloat = 2
        for s in [WaveStyle.fine, .bold, .comet, .breath] {
            let v = WaveLayerView(frame: .zero)
            v.style = s; v.build(size, scale)
            let at = CACurrentMediaTime() + 1
            let p = ImageRenderer(content: WorkWave(style: s, at: at).frame(width: size.width, height: size.height).background(Color.black)); p.scale = scale
            guard let live = LayerPicture.take(v.root, size, at: at, scale: scale), let drawn = p.cgImage,
                  let g = CGContext(data: nil, width: drawn.width, height: drawn.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { print("kein Bild: \(s)"); continue }
            g.draw(drawn, in: CGRect(x: 0, y: drawn.height, width: drawn.width, height: drawn.height)); g.draw(live, in: CGRect(x: 0, y: 0, width: live.width, height: live.height))
            if let image = g.makeImage() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("welle-\(s.rawValue).png")) }
        }
    }
}
