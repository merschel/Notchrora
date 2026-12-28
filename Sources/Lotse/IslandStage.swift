import AppKit
import QuartzCore
import SwiftUI

/// Auf- und Zuklappen der Insel, geführt vom Fensterserver (wie `LipMorphView` bei der Musik-Lippe). SwiftUI legte Fläche, Schatten und Inhalt
/// in jedem Bild neu aus; bei 120 Hz sind dafür 8,3 ms Zeit, und auf den Sparkernen fehlte so jedes zweite Bild (gemessen am 27.12.2026).
/// Jetzt springt der Aufbau in SwiftUI sofort auf die Endgröße, und nur der Ausschnitt wandert. Fläche, Notch-Streifen, Kante und Schatten malt
/// unterwegs diese Ansicht; in Ruhe malt sie wieder `IslandSurface`, hier gibt es dann keinen Ausschnitt und keine Lage.
/// Gilt für Wechsel von `IslandModel.mode`. Inhaltswechsel bei offener Insel (Reiter, Woche, Listen) führt weiter SwiftUI.
final class IslandStage: NSView {
    enum Curve {
        case ease(Double), spring(response: Double, damping: Double)
        /// Nach dieser Zeit steht die Form auf weniger als einen halben Pixel.
        var seconds: Double {
            switch self {
            case .ease(let d): return d
            case .spring(let r, let z): return r * (z < 1 ? 1.45 : 1.8)
            }
        }
        func animation(_ key: String) -> CABasicAnimation {
            switch self {
            case .ease(let d):
                let a = CABasicAnimation(keyPath: key)
                a.duration = d; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                return a
            case .spring(let r, let z):
                let a = CASpringAnimation(keyPath: key), w = 2 * Double.pi / r
                a.mass = 1; a.stiffness = w * w; a.damping = 2 * z * w; a.duration = seconds
                return a
            }
        }
    }
    /// Wie die Insel in Ruhe aussieht: Größe samt Ohren, Ecken, und ob sie die schwarze Pille am Notch ist.
    struct Look: Equatable { var size: CGSize, radius: CGFloat, bare: Bool, shadow: Bool }

    let host: HostView
    private final class Pane: NSView { override var isFlipped: Bool { true } }
    private let clip = Pane(), under = Pane(), over = Pane()
    private let cut = CAShapeLayer()
    private let shade = CALayer(), fill = CAGradientLayer(), fillCut = CAShapeLayer(), bare = CALayer(), band = CALayer()
    private let rim = CAGradientLayer(), rimCut = CAShapeLayer()
    /// Ab hier läuft die Bewegung: der Stand in Ruhe oder, beim Abbruch, der gerade gezeigte.
    private struct Start { var path: CGPath?, height: CGFloat, shadow: Float, bare: Float, rim: Float }
    private var turn = 0, from: Start?, target: Look?, curve = Curve.ease(0.35)

    init(model: IslandModel) {
        host = HostView(rootView: IslandView(model: model))
        super.init(frame: .zero)
        host.sizingOptions = []
        for v in [self, clip, under, over] { v.wantsLayer = true }
        for v in [under, clip, over] { v.autoresizingMask = [.width, .height]; addSubview(v) }
        host.autoresizingMask = [.width, .height]; clip.addSubview(host)
        under.isHidden = true; over.isHidden = true
        shade.shadowColor = .black; shade.shadowOffset = CGSize(width: 0, height: 10); shade.shadowRadius = 24
        fill.mask = fillCut; rim.mask = rimCut
        fill.startPoint = CGPoint(x: 0.5, y: 0); fill.endPoint = CGPoint(x: 0.5, y: 1)
        rim.startPoint = fill.startPoint; rim.endPoint = fill.endPoint
        rim.colors = [CGColor(gray: 1, alpha: 0.05), CGColor(gray: 1, alpha: 0.22)]
        rimCut.fillColor = nil; rimCut.strokeColor = .black; rimCut.lineWidth = 1
        bare.backgroundColor = .black; band.backgroundColor = .black
        under.layer?.addSublayer(shade); under.layer?.addSublayer(fill)
        fill.addSublayer(bare); fill.addSublayer(band)
        over.layer?.addSublayer(rim)
        show(model)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    /// Fläche und Kante sind nur Bild: Klicks gehen an den Inhalt oder ans Fenster darunter.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = clip.hitTest(superview.map { convert(point, from: $0) } ?? point)
        return hit === clip ? nil : hit
    }

    /// Modell anschließen (auch das der Testbühne).
    func show(_ model: IslandModel) {
        if let old = host.model, old !== model { old.stage = nil; turn += 1; old.morphing = false; finish(); last = nil }
        host.model = model; model.stage = self
        host.rootView = IslandView(model: model)
    }

    /// Kann die Bewegung hier laufen? Sonst führt sie SwiftUI wie bisher (Probebilder, andere Glasarten, „Bewegung reduzieren“).
    private func able(_ m: IslandModel) -> Bool {
        guard #available(macOS 26.0, *), !UserDefaults.standard.bool(forKey: "inselSwiftUI") else { return false }
        // Niedriger als die Ohren hat die Form andere Stücke, Core Animation zöge die Punkte dann quer durch die Fläche.
        guard let last, last.size.height > 2 * NotchShape.earWidth else { return false }
        // The bubble (`IslandShape`) is led by SwiftUI: this view only knows the outline of `NotchShape`.
        return !m.bubble && m.glass == .liquid && !Motion.reduced && LightRing.live && window != nil && !LayoutProbe.active
    }

    /// Letzter gemeldeter Stand in Ruhe oder das Ziel der laufenden Bewegung.
    private(set) var last: Look?

    /// Der Zustand hat gewechselt, die neue Größe folgt mit dem nächsten Aufbau (`report`). Ab jetzt gilt der Ausschnitt in der alten Form.
    func begin(_ m: IslandModel, _ c: Curve) -> Bool {
        turn += 1
        guard able(m), let last else { finish(); return false }
        curve = c
        let mine = turn
        from = clip.layer?.mask == nil ? Start(path: path(last), height: last.size.height + 1, shadow: last.shadow ? 0.45 : 0, bare: last.bare ? 1 : 0, rim: last.bare ? 0 : 1) : shown()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if clip.layer?.mask == nil { rest(last, m) }
        clip.layer?.mask = cut; under.isHidden = false; over.isHidden = false
        CATransaction.commit()
        target = nil
        // Kommt keine neue Größe (der Aufbau blieb gleich), trotzdem aufräumen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.turn == mine, self.target == nil else { return }
            self.close(m, turn: mine)
        }
        return true
    }

    /// Aus dem Layout von `IslandView`: So groß ist die Insel jetzt.
    func report(_ look: Look, _ m: IslandModel) {
        guard m.morphing else { last = look; return }
        guard look != target else { return }
        let base = from ?? shown()
        let first = target == nil
        target = look; last = look
        turn += 1
        let mine = turn
        run(from: base, to: look, m) { [weak self, weak m] in self?.close(m, turn: mine) }
        // Mehrere Meldungen im selben Durchgang gehören zum selben Start; danach beginnt eine neue Größe dort, wo die Form steht.
        if first { DispatchQueue.main.async { [weak self] in self?.from = nil } }
        // Verdeckt oder im Vollbild meldet der Fensterserver das Ende nicht sicher.
        DispatchQueue.main.asyncAfter(deadline: .now() + curve.seconds + 0.4) { [weak self, weak m] in self?.close(m, turn: mine) }
    }

    private func shown() -> Start {
        func now(_ x: CALayer) -> CALayer { x.presentation() ?? x }
        return Start(path: cut.presentation()?.path ?? cut.path, height: now(fill).bounds.height, shadow: now(shade).shadowOpacity, bare: now(bare).opacity, rim: now(rim).opacity)
    }

    private func path(_ l: Look) -> CGPath {
        NotchShape(bottomRadius: l.radius).path(in: CGRect(x: (bounds.width - l.size.width) / 2, y: 0, width: l.size.width, height: l.size.height)).cgPath
    }

    /// Lagen ohne Bewegung auf diesen Stand setzen.
    private func rest(_ l: Look, _ m: IslandModel) {
        let p = path(l), all = bounds, scale = window?.backingScaleFactor ?? 2
        for s in [cut, fillCut, rimCut] { s.frame = all; s.path = p; s.contentsScale = scale }
        for g in [fill, rim] { g.anchorPoint = .zero; g.position = .zero; g.bounds = CGRect(x: 0, y: 0, width: all.width, height: l.size.height + 1); g.contentsScale = scale }
        // Der Verlauf ist so hoch wie die Insel; seine Maske darf er nicht beschneiden.
        fill.colors = Theme.tones.surface.map { (NSColor($0).usingColorSpace(.sRGB) ?? .black).cgColor }
        shade.frame = all; shade.shadowPath = p; shade.shadowOpacity = l.shadow ? 0.45 : 0
        bare.frame = all; bare.opacity = l.bare ? 1 : 0
        band.frame = CGRect(x: 0, y: 0, width: all.width, height: m.hasNotch ? m.topInset : 0)
        rim.opacity = l.bare ? 0 : 1
    }

    private func run(from start: Start, to l: Look, _ m: IslandModel, done: @escaping () -> Void) {
        let was: [(CALayer, String, Any?)] = [(cut, "path", start.path), (fillCut, "path", start.path), (rimCut, "path", start.path), (shade, "shadowPath", start.path),
            (shade, "shadowOpacity", start.shadow), (bare, "opacity", start.bare), (rim, "opacity", start.rim),
            (fill, "bounds.size.height", start.height), (rim, "bounds.size.height", start.height)]
        CATransaction.begin(); CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(done)
        rest(l, m)
        for (layer, key, value) in was {
            let a = curve.animation(key)
            a.fromValue = value
            layer.add(a, forKey: key)
        }
        CATransaction.commit()
    }

    /// Nach der Bewegung malt SwiftUI seine Fläche wieder. Der Aufbau wird sofort ausgeführt, damit beides im selben Bild wechselt: Ein Bild
    /// lang doppelt leuchtete die Kante auf, ein Bild ohne beides zeigte nur den Inhalt.
    private func close(_ m: IslandModel?, turn mine: Int) {
        guard turn == mine, let m else { return }
        turn += 1
        m.morphing = false
        host.needsLayout = true; host.layoutSubtreeIfNeeded()
        finish()
    }
    private func finish() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        clip.layer?.mask = nil; under.isHidden = true; over.isHidden = true
        for l in [cut, fillCut, rimCut, shade, bare, rim, fill] as [CALayer] { l.removeAllAnimations() }
        CATransaction.commit()
        target = nil; from = nil
    }

    /// Selbsttest in einem Fenster, das nie auf den Schirm kommt: Unterwegs gilt der Ausschnitt und SwiftUI malt keine Fläche, danach ist beides
    /// wieder wie in Ruhe, auch nach schnellem Hin und Her und nach einem Wechsel ohne neue Größe.
    static func selfTest() -> [String] {
        guard !Motion.reduced else { return [] }
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Bewegung der Insel: \(what)") } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        // Core Animation kann nur zwischen Pfaden aus denselben Stücken wandern.
        func parts(_ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> [Int32] {
            var n: [Int32] = []
            NotchShape(bottomRadius: r).path(in: CGRect(x: 0, y: 0, width: w, height: h)).cgPath.applyWithBlock { n.append($0.pointee.type.rawValue) }
            return n
        }
        for (w, h, r) in [(80, 26, 11), (425, 39, 11), (344, 66, 33), (560, 172, 29), (774, 512, 33)] as [(CGFloat, CGFloat, CGFloat)] {
            check(parts(w, h, r) == parts(120, 34, 11), "Form \(w) × \(h) hat andere Stücke")
        }
        let live = LightRing.live
        LightRing.live = true
        defer { LightRing.live = live }
        let m = Demo.build(mode: "expanded", notch: true).0
        m.mode = .compact; m.glass = .liquid
        let stage = IslandStage(model: m)
        let win = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 920, height: 800), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = stage
        wait(0.3)
        let small = stage.last
        check(small?.bare == true, "Ruhelage nicht gemeldet")
        func resting(_ when: String) {
            check(!m.morphing && stage.clip.layer?.mask == nil && stage.under.isHidden && stage.over.isHidden, "\(when): Ausschnitt oder Lagen bleiben stehen")
        }
        resting("vor dem ersten Öffnen")
        func go(_ to: IslandMode) { withAnimation(Motion.size(IslandModel.spring)) { m.mode = to } }
        check(stage.hitTest(CGPoint(x: 5, y: 5)) == nil, "Klick neben der Insel trifft sie")
        go(.expanded)
        check(m.morphing && stage.clip.layer?.mask != nil && !stage.under.isHidden, "Öffnen läuft nicht im Fensterserver")
        wait(0.1)
        check(stage.last?.size.width == 760 && (stage.last?.size.height ?? 0) > 300, "Aufbau springt nicht auf die Endgröße: \(String(describing: stage.last))")
        go(.compact); wait(0.05); go(.expanded); wait(0.05); go(.compact)
        check(m.morphing, "Abbruch beendet die Bewegung")
        wait(1.3)
        resting("nach Hin und Her")
        check(stage.last == small, "Nach Hin und Her nicht in der Ruhelage")
        go(.expanded); go(.compact); wait(1.3)
        resting("nach einem Wechsel ohne neue Größe")
        win.contentView = nil; win.close()
        return out
    }
}
