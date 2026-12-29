import AppKit
import SwiftUI
import Combine

/// Testbühne in der laufenden App (`LotseDrive`, Schritt `stage <modus>`): Insel, Dock-Pillen und Musik-Lippe zeigen
/// vorübergehend ein eigenes Modell mit den Beispieldaten der Probebilder (`Demo.build`). Das echte Modell läuft daneben
/// unberührt weiter und wird nur beobachtet: Kommt eine echte Freigabe, Mitteilung oder ein Hinweis, geht die Bühne sofort
/// ab und der echte Inhalt steht da. Nichts wird gespeichert, nichts geht nach außen (die Knöpfe sind nicht angeschlossen).
final class Stage {
    /// Fenster melden sich hier an; `nil` heißt zurück zum echten Modell.
    static var windows: [(IslandModel?) -> Void] = []
    /// Lippe auf der Bühne: offen, zu, oder `nil` = die echte Maus entscheidet.
    static var lip: Bool?
    static private(set) var active = false

    let model: IslandModel
    /// Was der Modus zeigt, wenn er „aufgeht“ (`show`): Hinweis oder große Insel.
    private let target: IslandMode
    private var bag: Set<AnyCancellable> = []

    /// `values`: `usage=80,18,14` (Prozent der drei Fenster).
    @MainActor init(mode: String, values: [String: String], real: IslandModel, interrupted: @escaping (String) -> Void) {
        let instant = StagedMascot.instant
        let m = Demo.build(mode: mode, notch: false).0
        StagedMascot.instant = instant
        Demo.music(m)
        if let u = values["usage"]?.split(separator: ",").compactMap({ Double($0) }) {
            for (i, p) in u.enumerated() where i < m.limits.count { m.limits[i].percent = p }
        }
        m.shelf = []
        m.glass = real.glass; m.hasNotch = real.hasNotch; m.notchWidth = real.notchWidth; m.notchHeight = real.notchHeight; m.notchRoom = real.notchRoom; m.topInset = real.topInset
        m.islandSize = real.islandSize
        m.dockEventHint = real.dockEventHint; m.dockMusicHint = real.dockMusicHint; m.islandVisible = real.islandVisible
        target = m.mode
        m.mode = .compact
        model = m
        Self.active = true
        Self.lip = false
        Self.windows.forEach { $0(m) }
        // Nur echte Ereignisse, die man sehen will, beenden die Bühne – nicht jede Änderung einer Session.
        real.$asks.dropFirst().filter { !$0.isEmpty }.sink { _ in interrupted("echte Freigabe") }.store(in: &bag)
        real.$mode.dropFirst().filter { $0 != .compact }.sink { _ in interrupted("echter Hinweis") }.store(in: &bag)
        let count = real.notices.count
        real.$notices.dropFirst().filter { $0.count > count }.sink { _ in interrupted("echte Mitteilung") }.store(in: &bag)
    }

    /// Den Hinweis des Modus so zeigen, wie ihn die App zeigt (mit derselben Bewegung).
    func show() {
        switch target {
        case .peek: if let n = model.peekNotice { model.post(n) }
        case .expanded: withAnimation(Motion.size(IslandModel.spring)) { model.mode = .expanded }
        default: break
        }
    }

    func end() {
        guard Self.active else { return }
        bag.removeAll()
        Self.active = false
        Self.lip = nil
        Self.windows.forEach { $0(nil) }
    }
}
