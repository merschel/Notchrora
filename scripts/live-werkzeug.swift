// Werkzeug zu scripts/live.sh: nimmt einen Ausschnitt des echten Bildschirms auf (ScreenCaptureKit, ohne Mauszeiger).
// Es klickt nichts, tippt nichts und ändert nichts – nur lesen und Bilder schreiben. Koordinaten: Punkt, Ursprung oben links.
//
//   lage                                  Bildschirme, Notchbeacon-Fenster und fremde Fenster als JSON
//   ausschnitt x y w h rand               Rand je Seite, soweit dort kein fremdes Fenster liegt (JSON)
//   bild  x y w h datei.png [x y w h]     Standbild in Bildschirmauflösung ohne fremde Fenster; mit Kernfläche: Echtheitsprobe als JSON
//   form                                  wirklich gezeichnete Fläche der Insel aus der Deckkraft ihres Fensters (x y w h)
//   vergleich live.png probe.png aus.png x y w h   Probebild im selben Ausschnitt daneben; Versatz, Farben, Elemente als JSON
//   film  x y w h sekunden datei.mp4      Film; daneben datei.csv (Zeit und Änderung je Bild)
import AppKit
import AVFoundation
import ScreenCaptureKit

func fehler(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }
func json(_ o: Any) { print(String(data: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), encoding: .utf8)!) }

struct Fenster { let nr: Int, name: String, ebene: Int, r: CGRect }

/// Sichtbare Fenster von vorn nach hinten. Bildschirmfüllende Systemflächen (Schreibtisch, Dock-Bühne, Menüleiste) sind Hintergrund.
func fenster() -> [Fenster] {
    let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return l.compactMap { w in
        guard let b = w["kCGWindowBounds"] as? [String: Double], let nr = w["kCGWindowNumber"] as? Int,
              (w["kCGWindowAlpha"] as? Double ?? 1) > 0 else { return nil }
        return Fenster(nr: nr, name: w["kCGWindowOwnerName"] as? String ?? "?", ebene: w["kCGWindowLayer"] as? Int ?? 0,
                       r: CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!))
    }
}
/// Fremd ist alles außer Notchbeacon, dem Schreibtisch und den Flächen von Window Server und Dock.
func fremde() -> [Fenster] {
    fenster().filter { $0.name != "Notchbeacon" && $0.ebene > -1000 && !["Window Server", "Dock", "loginwindow"].contains($0.name) && $0.r.width > 1 && $0.r.height > 1 }
}

/// Was im Bild bleiben darf: Notchbeacon, Dock (samt Hintergrundbild) und die Menüleiste. Fremde Fenster und Dateien auf dem Schreibtisch nicht.
func eigen(_ w: SCWindow) -> Bool {
    let id = w.owningApplication?.bundleIdentifier ?? ""
    return id == "local.notchbeacon.app" || id == "com.apple.dock" || (w.windowLayer == 24 && id != "com.apple.controlcenter") || w.windowLayer < -2_147_483_610
}

let a = CommandLine.arguments
guard a.count > 1 else { fehler("Aufruf: lage | ausschnitt | bild | film") }
func zahl(_ i: Int) -> CGFloat { guard a.count > i, let d = Double(a[i]) else { fehler("Zahl fehlt an Stelle \(i)") }; return CGFloat(d) }
func rahmen() -> CGRect { CGRect(x: zahl(2), y: zahl(3), width: zahl(4), height: zahl(5)) }

final class Aufnahme: NSObject, SCStreamOutput {
    let schreiber: AVAssetWriter, eingang: AVAssetWriterInput
    var erstes: CMTime?, zeilen = ["zeit_s,geaendert"], alt: [UInt8] = [], bilder = 0
    init(_ url: URL, _ w: Int, _ h: Int) throws {
        try? FileManager.default.removeItem(at: url)
        schreiber = try AVAssetWriter(outputURL: url, fileType: .mp4)
        eingang = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(6_000_000, w * h * 25)]])
        eingang.expectsMediaDataInRealTime = true
        schreiber.add(eingang)
    }
    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, sb.isValid, let px = sb.imageBuffer,
              let i = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = i[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let z = CMSampleBufferGetPresentationTimeStamp(sb)
        if erstes == nil { erstes = z; schreiber.startWriting(); schreiber.startSession(atSourceTime: z) }
        if eingang.isReadyForMoreMediaData { eingang.append(sb) }
        // Anteil der Bildpunkte, die sich gegenüber dem letzten Bild merklich geändert haben (jeder 4. Punkt, Grünkanal).
        CVPixelBufferLockBaseAddress(px, .readOnly); defer { CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px), zl = CVPixelBufferGetBytesPerRow(px)
        let p = CVPixelBufferGetBaseAddress(px)!.assumingMemoryBound(to: UInt8.self)
        var neu: [UInt8] = []; neu.reserveCapacity(w * h / 4)
        for y in stride(from: 0, to: h, by: 2) { for x in stride(from: 0, to: w, by: 2) { neu.append(p[y * zl + x * 4 + 1]) } }
        var n = 0
        if alt.count == neu.count { for k in 0..<neu.count where abs(Int(neu[k]) - Int(alt[k])) > 3 { n += 1 } }
        alt = neu; bilder += 1
        zeilen.append(String(format: "%.4f,%.5f", (z - erstes!).seconds, Double(n) / Double(max(1, neu.count))))
    }
}

@MainActor func los() async throws {
    switch a[1] {
    case "lage":
        json(["bildschirme": NSScreen.screens.map { ["name": $0.localizedName, "breite": $0.frame.width, "hoehe": $0.frame.height, "skalierung": $0.backingScaleFactor, "hz": $0.maximumFramesPerSecond, "notch": $0.safeAreaInsets.top] as [String: Any] },
              "notchbeacon": fenster().filter { $0.name == "Notchbeacon" }.map { ["nr": $0.nr, "ebene": $0.ebene, "x": $0.r.minX, "y": $0.r.minY, "b": $0.r.width, "h": $0.r.height] as [String: Any] },
              "fremde": fremde().map { ["ebene": $0.ebene, "x": $0.r.minX, "y": $0.r.minY, "b": $0.r.width, "h": $0.r.height] as [String: Any] }])
    case "ausschnitt":
        let k = rahmen(), s = NSScreen.screens[0].frame.size
        func frei(_ r: CGRect) -> Bool { !fremde().contains { $0.r.intersects(r) } }
        // Seite für Seite: Liegt im Streifen ein fremdes Fenster, bleibt diese Seite ohne Rand.
        let rand = zahl(6)
        let l = min(rand, k.minX), r = min(rand, s.width - k.maxX), o = min(rand, k.minY), u = min(rand, s.height - k.maxY)
        let ml = frei(CGRect(x: k.minX - l, y: k.minY, width: l, height: k.height)) ? l : 0
        let mr = frei(CGRect(x: k.maxX, y: k.minY, width: r, height: k.height)) ? r : 0
        let mo = frei(CGRect(x: k.minX - ml, y: k.minY - o, width: k.width + ml + mr, height: o)) ? o : 0
        let mu = frei(CGRect(x: k.minX - ml, y: k.maxY, width: k.width + ml + mr, height: u)) ? u : 0
        json(["x": k.minX - ml, "y": k.minY - mo, "b": k.width + ml + mr, "h": k.height + mo + mu,
              "rand": ["links": ml, "rechts": mr, "oben": mo, "unten": mu], "dahinter_fremd": !frei(k)])
    case "form":
        let inhalt = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        // Die Insel ist das größte Notchbeacon-Fenster.
        guard let f = inhalt.windows.filter({ $0.owningApplication?.bundleIdentifier == "local.notchbeacon.app" }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { fehler("Inselfenster nicht gefunden") }
        let c = SCStreamConfiguration(), m = NSScreen.screens[0].backingScaleFactor
        c.width = Int(f.frame.width * m); c.height = Int(f.frame.height * m); c.showsCursor = false; c.ignoreShadowsSingleWindow = true
        let b = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: f), configuration: c), (p, _) = pixel(b)
        var x0 = Int.max, x1 = -1, y1 = -1, y0 = Int.max       // ab 200 von 255: die Fläche ist deckend, ihr Schatten nicht
        for y in 0..<b.height { for x in 0..<b.width where p[(y * b.width + x) * 4 + 3] >= 200 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= 0 else { fehler("Insel ist nicht zu sehen") }
        print("\(Int((f.frame.minX + CGFloat(x0) / m).rounded(.down))) \(Int((f.frame.minY + CGFloat(y0) / m).rounded(.down))) \(Int((CGFloat(x1 - x0 + 1) / m).rounded(.up))) \(Int((CGFloat(y1 - y0 + 1) / m).rounded(.up)))")
    case "bild", "film":
        guard CGPreflightScreenCaptureAccess() else { fehler("Bildschirmaufnahme ist für dieses Programm nicht freigegeben") }
        let inhalt = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let k = rahmen(), id = CGMainDisplayID()
        guard let schirm = inhalt.displays.first(where: { $0.displayID == id }) else { fehler("Hauptbildschirm nicht gefunden") }
        // Fremde Fenster lässt der Bildschirm-Compositor weg; Schreibtisch, Dock, Menüleiste und Notchbeacon bleiben, wie sie sind.
        let sauber = SCContentFilter(display: schirm, including: inhalt.windows.filter(eigen)), echt = SCContentFilter(display: schirm, excludingWindows: [])
        let c = SCStreamConfiguration(), m = NSScreen.screens[0].backingScaleFactor
        c.sourceRect = k; c.width = Int(k.width * m); c.height = Int(k.height * m)
        c.showsCursor = false; c.captureResolution = .best; c.colorSpaceName = CGColorSpace.sRGB
        if a[1] == "bild" {
            var bild = try await SCScreenshotManager.captureImage(contentFilter: sauber, configuration: c)
            // Echtheitsprobe: dasselbe ohne Filter, sofort danach; verglichen wird innerhalb der Notchbeacon-Fläche, gespeichert wird es nicht.
            let voll = try await SCScreenshotManager.captureImage(contentFilter: echt, configuration: c)
            if a.count > 10 {
                let kern = CGRect(x: (zahl(7) - k.minX) * m, y: (zahl(8) - k.minY) * m, width: zahl(9) * m, height: zahl(10) * m)
                var e = echtheit(bild, voll, kern)
                // Durchscheinendes Glas über einem fremden Fenster sieht ohne dieses anders aus. Dann gilt das echte Bild, ohne Rand.
                let glas = e["anteil_ueber_6"] as! Double > 0.5
                if glas, let nur = voll.cropping(to: kern) { bild = nur }
                e["quelle"] = glas ? "ungefiltert, nur Notchbeacon-Fläche" : "ohne fremde Fenster"
                json(e)
            }
            guard let d = NSBitmapImageRep(cgImage: bild).representation(using: .png, properties: [:]) else { fehler("PNG nicht erzeugt") }
            try d.write(to: URL(fileURLWithPath: a[6]))
        } else {
            let ziel = URL(fileURLWithPath: a[7]), w = c.width & ~1, h = c.height & ~1
            c.width = w; c.height = h; c.sourceRect = CGRect(x: k.minX, y: k.minY, width: CGFloat(w) / m, height: CGFloat(h) / m)
            c.minimumFrameInterval = CMTime(value: 1, timescale: 120); c.queueDepth = 8; c.pixelFormat = kCVPixelFormatType_32BGRA
            let auf = try Aufnahme(ziel, w, h), q = DispatchQueue(label: "live")
            let st = SCStream(filter: sauber, configuration: c, delegate: nil)
            try st.addStreamOutput(auf, type: .screen, sampleHandlerQueue: q)
            try await st.startCapture()
            print("läuft"); fflush(stdout)
            try await Task.sleep(nanoseconds: UInt64(zahl(6) * 1e9))
            try await st.stopCapture()
            q.sync { auf.eingang.markAsFinished() }
            guard auf.bilder > 0 else { fehler("kein Bild aufgenommen") }
            await auf.schreiber.finishWriting()
            try (auf.zeilen.joined(separator: "\n") + "\n").write(to: ziel.deletingPathExtension().appendingPathExtension("csv"), atomically: true, encoding: .utf8)
        }
    case "vergleich":
        func lade(_ p: String) -> CGImage { guard let i = NSImage(contentsOfFile: p), let c = i.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fehler("Bild fehlt: \(p)") }; return c }
        let live = lade(a[2]), probe = lade(a[3]), r = CGRect(x: zahl(5), y: zahl(6), width: zahl(7), height: zahl(8))
        guard let q = probe.cropping(to: r), q.width == live.width, q.height == live.height else { fehler("Ausschnitt passt nicht zum Livebild") }
        vergleich(live, q, a[4])
    default: fehler("unbekannt: \(a[1])")
    }
}

func pixel(_ c: CGImage) -> ([UInt8], CGContext) {
    let x = CGContext(data: nil, width: c.width, height: c.height, bitsPerComponent: 8, bytesPerRow: c.width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    x.draw(c, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
    return (Array(UnsafeBufferPointer(start: x.data!.assumingMemoryBound(to: UInt8.self), count: c.width * c.height * 4)), x)
}
/// Abweichung zweier Bilder in einem Rechteck (Pixel): Mittel, größte Stufe, Anteil der Punkte mit mehr als 6 von 255 Stufen.
func echtheit(_ p: CGImage, _ q: CGImage, _ r: CGRect) -> [String: Any] {
    let (u, _) = pixel(p), (v, _) = pixel(q)
    var summe = 0, groesste = 0, ueber = 0, n = 0
    for y in max(0, Int(r.minY))..<min(p.height, Int(r.maxY)) { for x in max(0, Int(r.minX))..<min(p.width, Int(r.maxX)) {
        let i = (y * p.width + x) * 4
        let d = max(abs(Int(u[i]) - Int(v[i])), abs(Int(u[i + 1]) - Int(v[i + 1])), abs(Int(u[i + 2]) - Int(v[i + 2])))
        summe += d; groesste = max(groesste, d); ueber += d > 6 ? 1 : 0; n += 1
    } }
    return ["mittel": Double(summe) / Double(max(1, n)), "groesste": groesste, "anteil_ueber_6": Double(ueber) / Double(max(1, n))]
}

/// Zusammenhängende helle Elemente (Text, Ring, Knöpfe, Karten) auf der dunklen Fläche, in Pixel; Lücken bis 7 px gehören zusammen.
func elemente(_ c: CGImage) -> [[String: Any]] {
    let (p, _) = pixel(c), w = c.width, h = c.height
    func hell(_ i: Int) -> Double { 0.2126 * Double(p[i * 4]) + 0.7152 * Double(p[i * 4 + 1]) + 0.0722 * Double(p[i * 4 + 2]) }
    // Rand (Ohren, Ecken) bleibt draußen: dort liegt der Schreibtisch.
    var an = [Bool](repeating: false, count: w * h)
    for y in 2..<max(3, h - 6) { for x in 10..<max(11, w - 10) where hell(y * w + x) > 38 { an[y * w + x] = true } }
    var weg = [Bool](repeating: false, count: w * h), aus: [[String: Any]] = []
    for s in 0..<(w * h) where an[s] && !weg[s] {
        var stapel = [s], teil: [Int] = []; weg[s] = true
        while let i = stapel.popLast() {
            teil.append(i)
            let x = i % w, y = i / w
            for dy in -3...3 { for dx in -7...7 {
                let nx = x + dx, ny = y + dy
                if nx >= 0, ny >= 0, nx < w, ny < h, an[ny * w + nx], !weg[ny * w + nx] { weg[ny * w + nx] = true; stapel.append(ny * w + nx) }
            } }
        }
        guard teil.count > 25 else { continue }
        let xs = teil.map { $0 % w }, ys = teil.map { $0 / w }, l = teil.map(hell).sorted()
        func kanal(_ k: Int) -> Int { teil.reduce(0) { $0 + Int(p[$1 * 4 + k]) } / teil.count }
        func lin(_ v: Double) -> Double { let c = v / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let oben = l[min(l.count - 1, l.count * 95 / 100)]
        aus.append(["x": xs.min()!, "y": ys.min()!, "b": xs.max()! - xs.min()! + 1, "h": ys.max()! - ys.min()! + 1,
                    "farbe": [kanal(0), kanal(1), kanal(2)], "hell95": Int(oben), "kontrast": ((lin(oben) + 0.05) / (lin(10) + 0.05) * 10).rounded() / 10])
    }
    return aus
}

/// Nebeneinander (links live, rechts Probebild) und Zahlen: Versatz, Abweichung, Elemente paarweise.
func vergleich(_ l: CGImage, _ q: CGImage, _ ziel: String) {
    let (u, _) = pixel(l), (v, _) = pixel(q), w = l.width, h = l.height
    var best = (d: Double.infinity, x: 0, y: 0)
    for dy in -4...4 { for dx in -4...4 {
        var s = 0, n = 0
        for y in stride(from: 10, to: h - 10, by: 1) { for x in stride(from: 12, to: w - 12, by: 1) {
            let i = (y * w + x) * 4, j = ((y + dy) * w + x + dx) * 4
            s += abs(Int(u[i + 1]) - Int(v[j + 1])); n += 1
        } }
        let d = Double(s) / Double(max(1, n)); if d < best.d { best = (d, dx, dy) }
    } }
    let e = elemente(l), f = elemente(q)
    func z(_ d: [String: Any], _ k: String) -> Int { d[k] as! Int }
    var frei = Set(f.indices), paare: [[String: Any]] = []
    for a in e {
        let i = frei.min { abs(z(f[$0], "x") - z(a, "x")) + 2 * abs(z(f[$0], "y") - z(a, "y")) < abs(z(f[$1], "x") - z(a, "x")) + 2 * abs(z(f[$1], "y") - z(a, "y")) }
        guard let i, abs(z(f[i], "x") - z(a, "x")) + abs(z(f[i], "y") - z(a, "y")) < 30 else { paare.append(["live": a]); continue }
        frei.remove(i); paare.append(["live": a, "probe": f[i]])
    }
    for i in frei.sorted() { paare.append(["probe": f[i]]) }
    json(["versatz_probe": [best.x, best.y], "mittel": best.d, "gesamt": echtheit(l, q, CGRect(x: 12, y: 2, width: w - 24, height: h - 10)), "elemente": paare])
    let abstand = 24, kopf = 28
    let x = CGContext(data: nil, width: 2 * w + 3 * abstand, height: h + kopf + abstand, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    x.setFillColor(CGColor(gray: 0.35, alpha: 1)); x.fill(CGRect(x: 0, y: 0, width: x.width, height: x.height))
    x.draw(l, in: CGRect(x: abstand, y: abstand, width: w, height: h)); x.draw(q, in: CGRect(x: 2 * abstand + w, y: abstand, width: w, height: h))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: x, flipped: false)
    for (t, px) in [("live, echter Bildschirm", abstand), ("Probebild", 2 * abstand + w)] {
        (t as NSString).draw(at: CGPoint(x: px, y: h + abstand + 6), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white])
    }
    try? NSBitmapImageRep(cgImage: x.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ziel))
}

let _ = NSApplication.shared
Task { @MainActor in
    do { try await los(); exit(0) } catch { fehler("Aufnahme: \(error.localizedDescription)") }
}
RunLoop.main.run()
