import AppKit
import Darwin
import SwiftUI

/// `Notchbeacon --ring-load <modus> <sekunden>`: zeigt eine Ansicht der Probebilder in einem Fenster oben links und misst, was der Prozess dafür
/// tut: ausgeführte Befehle und Energie je Sekunde (`proc_pid_rusage`). Die CPU-Prozente taugen dafür nicht, siehe CLAUDE.md.
@MainActor final class RingLoad {
    private let window: NSWindow

    init(mode: String) {
        window = Self.window(IslandView(model: Demo.build(mode: mode, notch: true).0))
    }

    /// Eigenes Fenster oben links, ohne Klicks und Fokus (auch für `RingFilm`).
    static func window(_ view: IslandView) -> NSWindow {
        Lighthouse.live = true
        let top = NSScreen.main?.visibleFrame ?? .zero, size = CGSize(width: 900, height: 560)
        let w = NSWindow(contentRect: CGRect(x: top.minX + 20, y: top.maxY - size.height - 20, width: size.width, height: size.height),
                         styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .darkGray
        w.level = .floating
        w.ignoresMouseEvents = true
        w.contentView = ProcessInfo.processInfo.environment["BEACON_FILM_OLD"] == "1" ? NSHostingView(rootView: view) : IslandStage(model: view.model)
        return w
    }

    private static func used() -> (instructions: Double, energy: Double) {
        var info = rusage_info_v6()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
        }
        return (Double(info.ri_instructions), Double(info.ri_energy_nj))
    }

    func run(_ seconds: Double) {
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [self] in
            let a = Self.used(), t = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in
                let b = Self.used(), s = Date().timeIntervalSince(t)
                print(String(format: "%.1f Mio. Befehle/s\t%.2f mW\tMaßstab %.0f\tsichtbar %@", (b.instructions - a.instructions) / s / 1e6,
                             (b.energy - a.energy) / s / 1e6, window.backingScaleFactor, window.occlusionState.contains(.visible) ? "ja" : "nein"))
                exit(0)
            }
        }
    }
}
