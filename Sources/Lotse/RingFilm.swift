import AppKit
import ScreenCaptureKit
import SwiftUI

/// `Lotse --ring-film <modus> <ordner> <sekunden> [x y w h]`: zeigt eine Ansicht der Probebilder in einem eigenen Fenster oben links,
/// lässt sie wie in der App aufgehen (nach 1 s) und nimmt nur dieses Fenster in der vollen Bildrate des Bildschirms auf.
/// Ergebnis: `bilder.raw` (BGRA, nur der Ausschnitt), `bilder.csv` (Zeit je Bild) und `masse.txt` (Breite, Höhe, Bildrate, Zeitpunkt des Öffnens).
/// `LOTSE_FILM_NOTCH=0` zeigt die Insel ohne Notch.
/// `LOTSE_FILM_SWITCH=<status>` wechselt nach 3 s den Zustand der ersten Session (working, waiting, done).
@MainActor final class RingFilm: NSObject, SCStreamOutput {
    private let window: NSWindow, model: IslandModel, target: IslandMode, dir: URL, crop: CGRect?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "lotse.ringfilm")
    nonisolated(unsafe) private var out: FileHandle?
    nonisolated(unsafe) private var rows: [String] = []

    init(mode: String, dir: URL, crop: CGRect?) {
        self.dir = dir; self.crop = crop
        model = Demo.build(mode: mode, notch: ProcessInfo.processInfo.environment["LOTSE_FILM_NOTCH"] != "0").0
        StagedMascot.instant = false
        target = model.mode
        model.mode = .compact
        window = RingLoad.window(IslandView(model: model))
    }

    func run(_ seconds: Double) {
        window.orderFrontRegardless()
        Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(1))
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { throw CocoaError(.fileNoSuchFile) }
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
                let st = SCStream(filter: SCContentFilter(desktopIndependentWindow: own), configuration: cfg, delegate: nil)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await st.startCapture()
                stream = st
                try await Task.sleep(for: .seconds(1))
                let open = CACurrentMediaTime()
                show()
                if let next = ProcessInfo.processInfo.environment["LOTSE_FILM_SWITCH"] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [model] in
                        model.sessions[0].status = next == "waiting" ? .waiting : next == "done" ? .done : .working
                    }
                }
                try await Task.sleep(for: .seconds(seconds))
                try await st.stopCapture()
                queue.sync {}
                try rows.joined(separator: "\n").write(to: dir.appendingPathComponent("bilder.csv"), atomically: true, encoding: .utf8)
                try "\(cfg.width) \(cfg.height) \(rate) \(open)".write(to: dir.appendingPathComponent("masse.txt"), atomically: true, encoding: .utf8)
                print("\(rows.count) neue Bilder, Bildschirm \(rate) Hz, Maßstab \(scale)")
                exit(0)
            } catch { print("FEHLER:", error); exit(1) }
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
