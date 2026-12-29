import AppKit
import ScreenCaptureKit
import SwiftUI

/// `Notchbeacon --ring-film <modus> <ordner> <sekunden> [x y w h]`: zeigt eine Ansicht der Probebilder in einem eigenen Fenster oben links,
/// lässt sie wie in der App aufgehen (nach 1 s) und nimmt nur dieses Fenster in der vollen Bildrate des Bildschirms auf.
/// Ergebnis: `bilder.raw` (BGRA, nur der Ausschnitt), `bilder.csv` (Zeit je Bild) und `masse.txt` (Breite, Höhe, Bildrate, Zeitpunkt des Öffnens).
/// `BEACON_FILM_NOTCH=0` zeigt die Insel ohne Notch.
/// Modus `lippe-tausch`: dieselbe Bewegung mit den echten Fenstern der App (`DockMusicWindow`) samt allem, was nach dem Schließen geschieht;
/// braucht `BEACON_FILM_BACK` und zählt mit, welches Fenster einen Klick auf die Lippe und ins leere Menüfeld bekäme.
/// `BEACON_FILM_BACK=1` (oder `ruhig` für eine einfarbige, `bewegt` für eine laufende Fläche) legt ein Muster dahinter und nimmt beides zusammen auf: Nur so ist zu sehen, was das Systemglas durchlässt.
/// `weiss`, `schwarz` und `bunt` sind die Hintergründe für den Kontrast der offenen Lippe, `BEACON_FILM_LIGHT=1` zeigt alles im hellen Modus.
/// `BEACON_FILM_RAW=1` nimmt den Ausschnitt so auf, wie er auf dem Bildschirm steht: Eine Aufnahme nur einzelner Fenster zeigt schwarze Bilder, die es dort nie gab.
/// `BEACON_FILM_LIP=leer|hinweis|gelandet` zeigt die anderen Zustände des Menüs.
/// Modus `nutzung`: die echte Nutzungs-Pille (`DockUsageWindow`) neben einem gedachten Dock unten links, wechselt alle 1,5 s den Text (kurz, lang,
/// kurz mit Abbruch, Wert fehlt, Anmelden, lang); braucht `BEACON_FILM_BACK`. `BEACON_FILM_DOCK=1` lässt das gedachte Dock bei jedem Wechsel fahren.
/// `lage.csv` hält je Bild Dockkante und Fenster fest.
/// Modus `lippe`: statt der Insel die Musik-Lippe, geht alle 1,5 s auf oder zu. `BEACON_FILM_STEPS=ruht,working,waiting,…` schaltet die
/// Sessions der kleinen Insel alle 1,5 s weiter (`BEACON_FILM_PACE` in Sekunden, für den Abbruch mitten in der Bewegung).
/// `BEACON_FILM_SWITCH=<status>` wechselt nach 3 s den Zustand der ersten Session (working, waiting, done).
@MainActor final class RingFilm: NSObject, SCStreamOutput {
    private let window: NSWindow, model: IslandModel, target: IslandMode, dir: URL, crop: CGRect?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "notchbeacon.ringfilm")
    nonisolated(unsafe) private var out: FileHandle?
    nonisolated(unsafe) private var rows: [String] = []
    private let lip: LipMorphView?
    private var swap: DockMusicWindow?, clicks: [String: Int] = [:], watch: Timer?
    private var usage: DockUsageWindow?, dockX: CGFloat = 0, places: [String] = [], drive: Timer?
    private var extra: NSWindow?, back: NSWindow?

    init(mode: String, dir: URL, crop: CGRect?) {
        self.dir = dir; self.crop = crop
        model = Demo.build(mode: mode.hasPrefix("lippe") || mode == "nutzung" ? "compact" : mode, notch: ProcessInfo.processInfo.environment["BEACON_FILM_NOTCH"] != "0").0
        StagedMascot.instant = false
        target = model.mode
        model.mode = .compact
        window = RingLoad.window(IslandView(model: model))
        if ProcessInfo.processInfo.environment["BEACON_FILM_ROW"] != nil {      // so hoch wie in der App, sonst rutscht die volle Insel im Fenster
            window.setFrame(CGRect(x: window.frame.minX, y: window.frame.maxY - 800, width: window.frame.width, height: 800), display: false)
        }
        lip = mode.hasPrefix("lippe") ? LipMorphView(model: model) : nil
        super.init()
        if mode == "nutzung" { stageUsage() }
        if let lip {
            // Wie in der App: durchsichtiges Fenster, darin nur Lippe und Menü.
            var t = LipRun.track("Beispieltitel", at: 40); t.artist = "Beispielinterpret"; model.track = t
            model.room.demo(.init(level: 0.35, muted: false))
            switch ProcessInfo.processInfo.environment["BEACON_FILM_LIP"] {
            case "leer": model.track = nil
            case "hinweis": model.track = nil; model.musicHint = "Spotify antwortet gerade nicht"
            case "gelandet": model.landed = Landed(title: "Musik läuft hier weiter", target: "Beispielraum", place: .lip)
            default: break
            }
            let size = CGSize(width: LipSpot.menuSize.width, height: LipSpot.menuSize.height + 2 * LipSpot.ear)
            window.setFrame(CGRect(x: window.frame.minX, y: window.frame.maxY - size.height, width: size.width, height: size.height), display: false)
            window.backgroundColor = .clear; window.isOpaque = false; window.hasShadow = false
            window.contentView = lip
            if mode == "lippe-tausch" { swap = DockMusicWindow(model: model, probe: window.frame) }
        }
    }

    /// Fenster unten links über dem echten Dock: `DockPill` zeigt eine Pille nur am unteren Bildschirmrand.
    private func stageUsage() {
        guard let s = NSScreen.main?.frame else { return }
        window.setFrame(CGRect(x: s.minX + 40, y: s.minY + 90, width: 560, height: 90), display: false)
        window.contentView = nil; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        dockX = window.frame.minX + 12
        let start = DockCheck.usage(days: [0, 0, 0]); model.limits = start.limits; model.now = start.now; model.usageHint = ""; model.dockUsageOn = true
        usage = DockUsageWindow(model: model) { [weak self, window] in
            (CGRect(x: s.minX, y: window.frame.minY + 15, width: (self?.dockX ?? 100) - s.minX, height: 70), s, 5)
        }
        usage?.update()
    }

    private func playUsage() {
        let moves = ProcessInfo.processInfo.environment["BEACON_FILM_DOCK"] == "1", home = dockX, open = CACurrentMediaTime()
        let short = DockCheck.usage(days: [0, 0, 0]), long = DockCheck.usage(days: [1, 1, 1]), gone = DockCheck.usage(days: [nil, 3, 3]), login = DockCheck.usage([], login: true)
        var plan = [(0.0, long), (1.5, short), (3, long), (3.15, short), (4.5, gone), (6, login), (7.5, long)]
        // Wie `DockTracker`: 120-mal je Sekunde melden, solange sich die Kante bewegt.
        drive = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self, let usage = self.usage else { return }
            let t = CACurrentMediaTime() - open, phase = t.truncatingRemainder(dividingBy: 3)
            // Der Wechsel hängt am selben Takt: `asyncAfter` darf um ein Zehntel der Wartezeit zu spät kommen.
            var turned = 0
            if let next = plan.first, t >= next.0 {
                plan.removeFirst(); turned = 1
                self.model.limits = next.1.limits; self.model.usageHint = next.1.usageHint; self.model.now = next.1.now; usage.update()
            }
            if moves {      // 54 pt in 0,25 s hinaus, 1,5 s später zurück
                let x = home + 54 * (phase < 1.5 ? min(1, phase / 0.25) : max(0, 1 - (phase - 1.5) / 0.25))
                if x != self.dockX { self.dockX = x.rounded(); usage.update() }
            }
            let f = usage.filmWindow.frame
            self.places.append(String(format: "%.4f;%.1f;%.1f;%.1f;%d", t, self.dockX, f.minX, f.width, turned))
        } }
    }

    func run(_ seconds: Double) {
        if let first = steps.first { model.track = nil; model.events = []; model.notices = []; model.unread = 0; set(first) }
        let env = ProcessInfo.processInfo.environment
        if env["BEACON_FILM_LIGHT"] == "1" { NSApp.appearance = NSAppearance(named: .aqua) }
        if let look = env["BEACON_FILM_BACK"] {
            let b = NSWindow(contentRect: window.frame, styleMask: .borderless, backing: .buffered, defer: false)
            b.isReleasedWhenClosed = false; b.level = window.level; b.ignoresMouseEvents = true
            let plain = ["ruhig": 0.5, "weiss": 1, "schwarz": 0][look]
            b.contentView = plain != nil ? NSHostingView(rootView: Canvas { c, size in c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: plain!))) })
                : look == "bunt" ? NSHostingView(rootView: LinearGradient(colors: [.blue, .orange, .white], startPoint: .topLeading, endPoint: .bottomTrailing))
                : look == "bewegt" ? NSHostingView(rootView: TimelineView(.animation) { t in
                    LinearGradient(colors: [.blue, .orange, .white], startPoint: .leading, endPoint: .trailing)
                        .hueRotation(.degrees(t.date.timeIntervalSinceReferenceDate * 40))
                })
                : NSHostingView(rootView: Canvas { c, size in
                c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [.blue, .orange, .white]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                for x in stride(from: 0, to: size.width, by: 24) { c.fill(Path(CGRect(x: x, y: 0, width: 6, height: size.height)), with: .color(.black.opacity(0.6))) }
            })
            b.orderFrontRegardless(); back = b
        }
        if swap == nil, usage == nil { window.orderFrontRegardless() }
        usage?.filmWindow.orderFrontRegardless()
        Task { @MainActor in
            do {
                if let swap {     // einmal auf und zu: Gemessen wird ab dem Zustand, in dem die App die meiste Zeit steht
                    swap.update()
                    for on in [true, false] { try await Task.sleep(for: .seconds(0.5)); swap.film(on) }
                }
                try await Task.sleep(for: .seconds(1))
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: swap == nil)
                let ids = (swap?.filmWindows ?? usage.map { [$0.filmWindow] } ?? [window]).map { CGWindowID($0.windowNumber) }
                let ours = content.windows.filter { ids.contains($0.windowID) }
                guard ours.count == ids.count, let own = ours.first else { throw CocoaError(.fileNoSuchFile) }
                let scale = window.backingScaleFactor, rate = window.screen?.maximumFramesPerSecond ?? 60
                let area = crop ?? CGRect(origin: .zero, size: window.frame.size)
                let cfg = SCStreamConfiguration()
                cfg.sourceRect = area
                cfg.width = Int(area.width * scale); cfg.height = Int(area.height * scale)
                cfg.minimumFrameInterval = .zero          // jedes Bild, das der Bildschirm zeigt
                cfg.pixelFormat = kCVPixelFormatType_32BGRA
                cfg.showsCursor = false; cfg.queueDepth = 8; cfg.ignoreShadowsSingleWindow = true
                let raw = dir.appendingPathComponent("bilder.raw")
                FileManager.default.createFile(atPath: raw.path, contents: nil)
                out = try FileHandle(forWritingTo: raw)
                var filter = SCContentFilter(desktopIndependentWindow: own)
                if let back, let under = content.windows.first(where: { $0.windowID == CGWindowID(back.windowNumber) }),
                   let shown = content.displays.first(where: { $0.frame.intersects(under.frame) }) {
                    filter = env["BEACON_FILM_RAW"] == "1" ? SCContentFilter(display: shown, excludingWindows: []) : SCContentFilter(display: shown, including: [under] + ours)
                    cfg.sourceRect = area.offsetBy(dx: under.frame.minX - shown.frame.minX, dy: under.frame.minY - shown.frame.minY)
                }
                let st = SCStream(filter: filter, configuration: cfg, delegate: nil)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await st.startCapture()
                stream = st
                try await Task.sleep(for: .seconds(1))
                let open = CACurrentMediaTime()
                if ProcessInfo.processInfo.environment["BEACON_FILM_BUSY"] != nil { Self.busy(since: open) }
                if usage != nil { playUsage() } else { show() }
                if swap != nil { countClicks() }
                if let lip {
                    // `BEACON_FILM_APP=sofort|danach`: dazu die kleine Insel am selben Modell und die Meldungen der App beim Umschalten
                    // (Menü sichtbar, frische Lautstärke), gleich oder erst nach der Bewegung.
                    let app = ProcessInfo.processInfo.environment["BEACON_FILM_APP"]
                    if app != nil {
                        let w = RingLoad.window(IslandView(model: model)); w.setFrameOrigin(CGPoint(x: w.frame.minX, y: w.frame.minY - 300))
                        w.orderFrontRegardless(); extra = w
                    }
                    // `BEACON_FILM_TRACK=<s>`: Dann endet die Musik, eine Sekunde später läuft sie wieder.
                    if let at = Double(env["BEACON_FILM_TRACK"] ?? "") {
                        let t = model.track
                        for (d, v) in [(at, nil), (at + 1, t)] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { [model] in model.track = v } }
                    }
                    let pace = Double(env["BEACON_FILM_PACE"] ?? "") ?? 1.5
                    for k in 0..<Int(seconds / pace) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + pace * Double(k)) { [model, swap] in
                            let on = k % 2 == 0
                            if app == "sofort" { model.dockMusicShown = on }
                            if let swap { swap.film(on) } else { DispatchQueue.main.async { lip.setOpen(on) } }
                            guard app != nil else { return }
                            let wait = app == "danach" ? LipSpot.motionDuration + 0.05 : 0
                            if app == "danach" { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { model.dockMusicShown = on } }
                            for n in 1...3 where on {
                                DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.06 * Double(n)) {
                                    model.room.demo(.init(level: 0.35 + 0.01 * Double(n), muted: false)); model.objectWillChange.send()
                                }
                            }
                        }
                    }
                }
                let pace = Double(ProcessInfo.processInfo.environment["BEACON_FILM_PACE"] ?? "") ?? 1.5
                for (k, s) in steps.dropFirst().enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + pace * Double(k)) { [weak self] in self?.set(s) } }
                // `BEACON_FILM_ACTS=hint-later,solve,question-free`: Knöpfe der Freigabe-Hinweise, Claude stellt die Frage selbst; der erste nach 1,5 s, dann im selben Abstand (`BEACON_FILM_PACE`).
                for (k, a) in (env["BEACON_FILM_ACTS"] ?? "").split(separator: ",").map(String.init).enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + pace * Double(k + 1)) { [weak self] in self?.act(a) }
                }
                // `BEACON_FILM_ROW=<s>`: Vorhersage in der großen Insel in diesem Takt auf- und zuklappen; die Karten darunter wandern dabei.
                if let row = Double(env["BEACON_FILM_ROW"] ?? "") {
                    for k in 1...max(1, Int(seconds / row)) { DispatchQueue.main.asyncAfter(deadline: .now() + 1 + row * Double(k)) { [model] in model.toggleForecast() } }
                }
                // `BEACON_FILM_TOGGLE=1.5,3,3.15`: zu diesen Zeiten (Sekunden nach dem Öffnen) abwechselnd schließen und öffnen, wie per Maus
                // (`BEACON_FILM_HOVER=1`) oder wie per Hinweis und Kürzel. Kurze Abstände brechen mitten in der Bewegung ab.
                for (k, at) in (env["BEACON_FILM_TOGGLE"] ?? "").split(separator: ",").compactMap({ Double($0) }).enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + at) { [weak self] in self?.toggle(open: k % 2 == 1, hover: env["BEACON_FILM_HOVER"] == "1") }
                }
                // `BEACON_FILM_REOPEN=0.5,0.6`: Hinweis nach 0,5 s schließen (mitten im Lauf des Lichtpunkts), nach 0,6 s kommt ein neuer.
                let again = (env["BEACON_FILM_REOPEN"] ?? "").split(separator: ",").compactMap { Double($0) }
                if again.count == 2, let n = model.peekNotice {
                    DispatchQueue.main.asyncAfter(deadline: .now() + again[0]) { [model] in model.dismissPeek() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + again[1]) { [model] in
                        model.post(Notice(kind: n.kind, appID: n.appID, appName: n.appName, title: n.title, body: n.body, card: n.card))
                    }
                }
                if let next = ProcessInfo.processInfo.environment["BEACON_FILM_SWITCH"] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [model] in
                        model.sessions[0].status = next == "waiting" ? .waiting : next == "done" ? .done : .working
                    }
                }
                try await Task.sleep(for: .seconds(seconds))
                try await st.stopCapture()
                queue.sync {}
                try rows.joined(separator: "\n").write(to: dir.appendingPathComponent("bilder.csv"), atomically: true, encoding: .utf8)
                try "\(cfg.width) \(cfg.height) \(rate) \(open)".write(to: dir.appendingPathComponent("masse.txt"), atomically: true, encoding: .utf8)
                if usage != nil {
                    drive?.invalidate()
                    try (["t;dock;links;breite;wechsel"] + places).joined(separator: "\n").write(to: dir.appendingPathComponent("lage.csv"), atomically: true, encoding: .utf8)
                }
                print("\(rows.count) neue Bilder, Bildschirm \(rate) Hz, Maßstab \(scale)")
                print("Klicks landen bei:", swap == nil ? hits().sorted().joined(separator: ", ") : clicks.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
                exit(0)
            } catch { print("FEHLER:", error); exit(1) }
        }
    }

    /// Fragt alle 30 ms, welches Fenster einen Klick auf die Mitte der Lippe und links ins Menüfeld bekäme (ohne zu klicken).
    private func countClicks() {
        guard let swap else { return }
        let f = window.frame, spots = [("Lippe", CGPoint(x: f.maxX - 4, y: f.midY)), ("Feld", CGPoint(x: f.minX + 60, y: f.midY))]
        let t = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                for (name, p) in spots {
                    let n = NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0)
                    let who = n == swap.filmWindows[0].windowNumber ? "Lippenfenster" : n == swap.filmWindows[1].windowNumber ? "Menüfenster" : "darunter"
                    self?.clicks["\(name)→\(who)", default: 0] += 1
                }
            }
        }
        RunLoop.main.add(t, forMode: .common); watch = t
    }

    /// Welche Ansichten einen Klick irgendwo im Fenster bekämen: Die Lagen des Lichts dürfen nicht darunter sein.
    private func hits() -> Set<String> {
        guard let v = window.contentView else { return [] }
        var found = Set<String>()
        for x in stride(from: 2, to: v.bounds.width, by: 6) {
            for y in stride(from: 2, to: v.bounds.height, by: 6) {
                if let h = v.hitTest(v.convert(CGPoint(x: x, y: y), to: v.superview)) { found.insert(String(String(describing: type(of: h)).prefix(40))) }
            }
        }
        return found
    }

    /// `BEACON_FILM_BUSY=1`: schreibt jede Strecke über 8 ms auf, in der der Hauptfaden am Stück beschäftigt war (Beginn, Dauer).
    private static func busy(since open: CFTimeInterval) {
        var woke = CACurrentMediaTime()
        let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, .max) { _, what in
            let now = CACurrentMediaTime()
            if what == .afterWaiting { woke = now }
            if what == .beforeWaiting, now - woke > 0.008 { print(String(format: "beschäftigt %.3f %3.0f ms", woke - open, (now - woke) * 1000)) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
    }

    private var steps: [String] { (ProcessInfo.processInfo.environment["BEACON_FILM_STEPS"] ?? "").split(separator: ",").map(String.init) }

    private lazy var all = model.sessions
    private func set(_ what: String) {
        let one = all.first
        guard what != "ruht", var s = one else { model.sessions = []; return }
        s.status = what == "waiting" ? .waiting : .working
        model.sessions = [s]
    }

    private func act(_ what: String) {
        switch what {
        case "hint-later": if let g = model.hint { model.hintLater(g) }
        case "solve": if let g = model.mode == .peek ? model.cardGaps.first : model.hint { model.gapSolved(g) }
        case "date": model.toggleWeek()
        case "question-free": if !model.asks.isEmpty { withAnimation(Motion.content) { model.asks[0].live = false } }      // wie `ClaudeSource.freeAsk`
        default: print("unbekannter Schritt \(what)")
        }
    }

    /// Den Hinweis oder die Insel mit derselben Bewegung öffnen wie die App (siehe `Stage.show`).
    private func show() {
        switch target {
        case .peek: if let n = model.peekNotice { model.post(n) }
        case .expanded: withAnimation(Motion.size(IslandModel.spring)) { model.mode = .expanded }
        default: break
        }
    }

    private func toggle(open: Bool, hover: Bool) {
        if hover { model.setHover(open); return }
        if open { show() } else { withAnimation(Motion.size(IslandModel.closeSpring)) { model.mode = .compact } }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete, let px = sb.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(px, .readOnly); defer { CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(px) else { return }
        let w = CVPixelBufferGetWidth(px) * 4, h = CVPixelBufferGetHeight(px), stride = CVPixelBufferGetBytesPerRow(px)
        var data = Data(capacity: w * h)
        for y in 0..<h { data.append(Data(bytes: base + y * stride, count: w)) }
        out?.write(data)
        rows.append(String(format: "%.5f", sb.presentationTimeStamp.seconds))
    }
}
