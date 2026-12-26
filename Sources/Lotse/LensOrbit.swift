import AppKit
import QuartzCore
import SwiftUI

/// Der Lichtpunkt an der Glaslinse von Mail und Kopfhörer: Er geht oben rechts an, läuft einmal im Uhrzeigersinn um die Glaskante und bleibt
/// oben rechts stehen. Hinter ihm läuft ein Schweif, so lang wie das Tempo, am Ziel ist er weg. Danach ruht alles; Dauerkreisen heißt beim
/// Leuchtfeuer „Claude arbeitet“. Den Lauf bewegt der Fensterserver, Lotse zeichnet dabei kein Bild.
struct LensOrbit: NSViewRepresentable {
    var size: CGFloat

    func makeNSView(context: Context) -> LensOrbitView { LensOrbitView(size: size) }
    func updateNSView(_ v: LensOrbitView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LensOrbitView, context: Context) -> CGSize? { CGSize(width: size, height: size) }

    // MARK: Rechnung, gemeinsam für Lagen, Standbild und Selbsttest
    static let core = 1.9, glow = 5.0
    static let rest = -Double.pi / 4            // oben rechts (Winkel im Uhrzeigersinn, y nach unten)
    static let longest = 1.9                    // Schweif in rad
    private static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.42, y: 0), endControlPoint: UnitPoint(x: 0.58, y: 1))

    /// Radius der Glaskante, siehe `LightRing.glass`.
    static func radius(_ size: Double) -> Double { size / 2 - 0.5 }
    static func spot(_ size: Double, turn: Double = 1) -> CGPoint {
        let a = rest + 2 * .pi * turn
        return CGPoint(x: size / 2 + radius(size) * cos(a), y: size / 2 + radius(size) * sin(a))
    }
    /// Anteil des Umlaufs (0…1) und Länge des Schweifs in rad zum Anteil `p` der Dauer.
    static func at(_ p: Double) -> (turn: Double, tail: Double) {
        let turn = min(1, max(0, curve.value(at: p)))
        let speed = p <= 0 || p >= 1 ? 0 : curve.velocity(at: p) / curve.velocity(at: 0.5)
        return (turn, min(longest * min(1, max(0, speed)), 2 * .pi * turn))      // nie länger als der Weg bisher
    }
}

final class LensOrbitView: NSView {
    static let pieces = 16, samples = 96
    private let size: Double, spot = CAGradientLayer(), tail: [CAShapeLayer]
    private var ran = false

    init(size: CGFloat) {
        self.size = Double(size)
        let s = Double(size), box = CGRect(x: 0, y: 0, width: s, height: s)
        let ring = CGMutablePath()
        ring.addArc(center: CGPoint(x: s / 2, y: s / 2), radius: LensOrbit.radius(s), startAngle: LensOrbit.rest, endAngle: LensOrbit.rest + 2 * .pi, clockwise: false)
        tail = (0..<Self.pieces).map { i in
            let near = 1 - (Double(i) + 0.5) / Double(Self.pieces), l = CAShapeLayer()       // 1 am Punkt, 0 am Ende
            l.frame = box; l.path = ring; l.fillColor = nil; l.lineCap = .butt
            l.strokeColor = RGB.cream.cg(0.85 * near * near); l.lineWidth = 0.6 + 1.1 * near
            l.strokeStart = 0; l.strokeEnd = 0
            return l
        }
        super.init(frame: box)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false
        spot.type = .radial; spot.startPoint = CGPoint(x: 0.5, y: 0.5); spot.endPoint = CGPoint(x: 1, y: 1)
        RingLayerView.spark(spot, LensOrbit.spot(s), core: LensOrbit.core, glow: LensOrbit.glow)
        (tail + [spot]).forEach { layer?.addSublayer($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); sharpen() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); sharpen()
        guard window != nil, !ran else { return }
        ran = true; run()
    }
    private func sharpen() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in tail + [spot] { l.contentsScale = window?.backingScaleFactor ?? 2 }
        CATransaction.commit()
    }

    /// Ein Umlauf. Die Lagen selbst stehen schon am Ziel: Endet der Lauf oder bricht er ab, springt nichts.
    private func run() {
        guard let layer else { return }
        let start = layer.convertTime(CACurrentMediaTime(), from: nil) + Motion.drawDelay
        let steps = (0...Self.samples).map { LensOrbit.at(Double($0) / Double(Self.samples)) }
        func play(_ l: CALayer, _ key: String, _ values: [Any], _ times: [NSNumber]? = nil) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; a.keyTimes = times; a.calculationMode = .linear
            a.beginTime = start; a.duration = Motion.orbit; a.fillMode = .backwards
            l.add(a, forKey: key)
        }
        play(spot, "position", steps.map { NSValue(point: LensOrbit.spot(size, turn: $0.turn)) })
        play(spot, "opacity", [0, 1, 1], [0, 0.125, 1])
        for (i, l) in tail.enumerated() {
            func edge(_ k: Int) -> [Double] { steps.map { max(0, $0.turn - $0.tail / (2 * .pi) * Double(k) / Double(Self.pieces)) } }
            play(l, "strokeStart", edge(i + 1)); play(l, "strokeEnd", edge(i))
        }
    }
}

extension LensOrbit {
    /// Der Weg stimmt (ein Umlauf, nur vorwärts, Schweif am Anfang und Ende weg), und die Lage in Ruhe liegt genau auf dem gemalten Punkt der Probebilder.
    @MainActor static func selfTest() -> [String] {
        var out: [String] = [], last = -1.0, most = 0.0
        for i in 0...200 {
            let s = at(Double(i) / 200)
            if s.turn < last { out.append("Lichtpunkt läuft bei \(i / 2) % rückwärts") }
            if s.tail > 2 * .pi * s.turn + 1e-9 { out.append("Schweif ist bei \(i / 2) % länger als der Weg") }
            last = s.turn; most = max(most, s.tail)
        }
        let a = at(0), b = at(1)
        if a.turn != 0 || abs(b.turn - 1) > 1e-6 || a.tail != 0 || b.tail != 0 || abs(most - longest) > 0.02 { out.append("Lichtpunkt: Umlauf \(a) bis \(b), längster Schweif \(most)") }

        let size = Double(LensIcon.large), k = 4, n = Int(size) * k
        func light(_ draw: (CGContext) -> Void) -> (CGPoint, Double)? {
            guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            draw(c)
            guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var sum = 0.0, x = 0.0, y = 0.0
            for j in 0..<n { for i in 0..<n { let v = Double(d[(j * n + i) * 4 + 3]); sum += v; x += v * (Double(i) + 0.5); y += v * (Double(j) + 0.5) } }
            return sum > 0 ? (CGPoint(x: x / sum / Double(k), y: y / sum / Double(k)), sum) : nil
        }
        let live = LensOrbitView(size: LensIcon.large)
        let r = ImageRenderer(content: LensSpot().frame(width: size, height: size)); r.scale = CGFloat(k)
        let painted = r.cgImage.flatMap { img in light { $0.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n)) } }
        // Die Lage rechnet von oben, der Kontext von unten.
        let layered = light { c in c.translateBy(x: 0, y: CGFloat(n)); c.scaleBy(x: CGFloat(k), y: -CGFloat(k)); live.layer?.sublayers?.forEach { $0.render(in: c.saved($0)); c.restoreGState() } }
        guard let painted, let layered else { return out + ["Lichtpunkt: nichts zu sehen"] }
        let off = hypot(painted.0.x - layered.0.x, painted.0.y - layered.0.y), power = layered.1 / painted.1
        if CommandLine.arguments.contains("--text-report") { print(String(format: "Lichtpunkt: Lage und Bild %.3f pt auseinander, Helligkeit %.2f", off, power)) }
        if off > 0.1 || abs(power - 1) > 0.1 { out.append(String(format: "Lichtpunkt: Lage und Bild %.2f pt auseinander, Helligkeit %.2f", off, power)) }
        return out
    }
}
private extension CGContext {
    /// Merkt den Stand und rückt an die Stelle der Lage: `CALayer.render` zeichnet ab der eigenen Ecke.
    func saved(_ l: CALayer) -> CGContext { saveGState(); translateBy(x: l.frame.minX, y: l.frame.minY); return self }
}

/// Der ruhende Punkt als Bild, für Probebilder und „Bewegung reduzieren“.
struct LensSpot: View {
    var body: some View {
        Canvas { g, sz in spark(g, LensOrbit.spot(Double(sz.width)), core: LensOrbit.core, glow: LensOrbit.glow) }
    }
}
