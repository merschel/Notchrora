import SwiftUI

/// Vorführung aller Zustände des Nordlichts mit einer Probe-Session (Einstellungen → „Zustände vorführen").
/// Die echten Sessions und Nutzungsstände bleiben unberührt und stehen danach wieder da.
extension IslandModel {
    func runTour() {
        guard !sessions.contains(where: { $0.id == "tour" }) else { return }
        let realLimits = limits
        let wasPinned = pinnedOpen
        var demo = ClaudeSession(id: "tour", project: L("Demo"), status: .working, message: "", updated: Date())
        demo.model = L("Sample")
        demo.startedAt = Date()
        withAnimation(Motion.content) { sessions.insert(demo, at: 0) }
        // Light only: everything happens around the notch, so the island stays closed.
        let closed = hasNotch
        if pinnedOpen == closed { togglePinned() }
        tab = .home

        func change(_ edit: (inout ClaudeSession) -> Void) {
            guard let i = sessions.firstIndex(where: { $0.id == "tour" }) else { return }
            var s = sessions.remove(at: i)
            edit(&s); s.updated = Date()
            withAnimation(Motion.content) { sessions.insert(s, at: 0) }
        }
        func limit(_ percent: Double) {
            limits = [UsageLimit(label: "5 Stunden", percent: percent, resets: Date().addingTimeInterval(3600))]
                + realLimits.filter { $0.label != "5 Stunden" }
        }
        var at = 0.0
        func step(_ pause: Double, _ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { action() }
            at += pause
        }

        // 1 · Arbeiten ohne Plan: das Nordlicht wandert
        step(4) { limit(12); change { $0.detail = L("1 of 6 · Claude is working, the northern lights travel") } }
        // Light only: one colour after the other, first of all thinking (above).
        if closed { for a in Activity.allCases { step(2.6) { change { $0.activity = a } } } }
        // 2 · Plan: fünf Schritte, das Licht reicht jedes Mal weiter nach rechts
        for done in 0...5 {
            step(done == 5 ? 3 : 1.8) {
                change {
                    $0.planTotal = 5; $0.planDone = done; $0.activity = Activity.allCases[done % 4]
                    $0.planStep = done < 5 ? L("Step \(done + 1) of 5") : L("all steps done")
                    $0.detail = L("2 of 6 · With a plan, they light up from left to right, step by step")
                }
            }
        }
        // 3 · Warten: das Licht wird golden und pulsiert
        step(5) { change { $0.planTotal = 0; $0.planDone = 0; $0.planStep = ""; $0.status = .waiting
                           $0.message = L("3 of 6 · Claude needs you, the light swells in gold") } }
        if !closed {
        // 4 · Limit ab 80 %: der Balken wird gelb
        step(5) { limit(86); change { $0.status = .working; $0.message = ""; $0.detail = L("4 of 6 · Limit at 86%, the bar turns yellow") } }
        // 5 · Limit ab 95 %: roter Schein
        step(6) { limit(97); change { $0.detail = L("5 of 6 · Limit at 97%, it’s getting tight") } }
        }
        // 6 · Fertig: das Licht flammt in allen Farben auf
        step(5) {
            self.limits = realLimits
            change { $0.status = .done; $0.detail = ""; $0.summary = L("6 of 6 · Claude is done, the light flares up once in all colours.")
                     $0.tookSeconds = 42; $0.doneAt = Date(); $0.startedAt = nil }
        }
        step(0) {
            withAnimation(Motion.content) { self.sessions.removeAll { $0.id == "tour" } }
            self.limits = realLimits
            if wasPinned != self.pinnedOpen { self.togglePinned() }
        }
    }
}

/// Probedurchlauf „mehrere Sessions zugleich": drei Probe-Sessions arbeiten nebeneinander, eine braucht
/// dich zwischendurch, nacheinander werden sie fertig. Erst zugeklappt (die Pille), dann aufgeklappt.
/// Auslöser: Ereignis `AuroraFleet`. Echte Sessions bleiben unberührt.
extension IslandModel {
    func runFleet() {
        guard !sessions.contains(where: { $0.id.hasPrefix("fleet-") }) else { return }
        let wasPinned = pinnedOpen
        if pinnedOpen { togglePinned() }
        mode = .compact
        tab = .home
        let start = Date()
        func make(_ n: Int, _ project: String, _ detail: String, _ model: String, _ total: Int, ago: Double) -> ClaudeSession {
            var s = ClaudeSession(id: "fleet-\(n)", project: project, status: .working, message: "", updated: start)
            s.detail = detail; s.model = model; s.planTotal = total; s.startedAt = start.addingTimeInterval(-ago)
            if total > 0 { s.planStep = L("Step 1 of \(total)") }
            return s
        }
        func change(_ n: Int, _ edit: (inout ClaudeSession) -> Void) {
            guard let i = sessions.firstIndex(where: { $0.id == "fleet-\(n)" }) else { return }
            var s = sessions[i]
            edit(&s); s.updated = Date()
            withAnimation(Motion.content) { sessions[i] = s }
        }
        var at = 0.0
        func step(_ pause: Double, _ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { action() }
            at += pause
        }

        // Zugeklappt: erst eine, dann zwei, dann drei Sessions – die Pille zählt mit.
        step(3) { withAnimation(Motion.content) { self.sessions.insert(make(1, L("Sample · Website"), L("Rebuilding the home page"), "Fable 5.2", 5, ago: 190), at: 0) } }
        step(3) { withAnimation(Motion.content) { self.sessions.insert(make(2, L("Sample · Video"), L("Rendering the subtitles again"), "Opus 5.5", 4, ago: 75), at: 1) } }
        step(4) { withAnimation(Motion.content) { self.sessions.insert(make(3, L("Sample · Report"), L("Reading in the week’s figures"), "Sonnet 5.5", 0, ago: 5), at: 2) } }
        // Aufklappen: jede Session hat ihre Zeile, die Schritte laufen weiter.
        step(2.5) { if !self.pinnedOpen { self.togglePinned() } }
        step(2) { change(1) { $0.planDone = 1; $0.planStep = L("Step 2 of 5") }; change(2) { $0.planDone = 1; $0.planStep = L("Step 2 of 4") } }
        step(2) { change(1) { $0.planDone = 2; $0.planStep = L("Step 3 of 5") }; change(3) { $0.detail = L("Comparing with last week") } }
        // Eine braucht dich: sie rückt nach oben, das Nordlicht pulsiert golden.
        step(5) { change(2) { $0.status = .waiting; $0.message = L("Needs you, the others keep working") } }
        step(2.5) { change(2) { $0.status = .working; $0.message = ""; $0.planDone = 2; $0.planStep = L("Step 3 of 4") }
                    change(1) { $0.planDone = 3; $0.planStep = L("Step 4 of 5") } }
        // Nacheinander fertig.
        step(3) { change(3) { $0.status = .done; $0.detail = ""; $0.startedAt = nil; $0.doneAt = Date(); $0.tookSeconds = 31 } }
        step(3) { change(2) { $0.status = .done; $0.detail = ""; $0.planStep = ""; $0.startedAt = nil; $0.doneAt = Date(); $0.tookSeconds = 96 }
                  change(1) { $0.planDone = 4; $0.planStep = L("Step 5 of 5") } }
        step(3.5) { change(1) { $0.status = .done; $0.detail = ""; $0.planStep = ""; $0.startedAt = nil; $0.doneAt = Date(); $0.tookSeconds = 214 } }
        step(0) {
            withAnimation(Motion.content) { self.sessions.removeAll { $0.id.hasPrefix("fleet-") } }
            if self.pinnedOpen != wasPinned { self.togglePinned() }
        }
    }
}
