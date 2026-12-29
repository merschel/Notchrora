import AppKit

/// Where title and keys of the music widgets come from (Settings → Dock).
enum MusicFrom: String, CaseIterable {
    /// Spotify on this Mac, on other devices and on Sonos, as before.
    case spotify
    /// Whatever macOS reports as playing: a browser with YouTube Music, a podcast app, a video.
    case system

    var title: String { self == .spotify ? "Spotify" : L("Browser und andere Apps", "Browser and other apps") }
}

/// Reads what macOS reports as playing and sends the media keys to it.
///
/// Since macOS 15.4 only programs signed by Apple may read this. `osascript` is one, so a small script runs there, looks once a second
/// and prints a line when something changed. Nothing is stored, and titles never reach the log. This is no public interface:
/// if a macOS update closes it, the lip says so and Spotify still works.
final class NowPlayingSource {
    enum Reading { case track(Track), nothing, broken }

    /// Ends with Notchbeacon: a changed parent process means nobody reads the lines any more.
    static let script = """
    ObjC.import('Foundation'); ObjC.import('unistd');
    function run() {
      const out = $.NSFileHandle.fileHandleWithStandardOutput, parent = $.getppid();
      const say = s => out.writeData($(s + '\\n').dataUsingEncoding(4));
      $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
      const R = $.NSClassFromString('MRNowPlayingRequest');
      if (!R || !R.respondsToSelector('localNowPlayingItem') || !R.respondsToSelector('localNowPlayingPlayerPath')) { say('{"broken":true}'); return; }
      const read = () => {
        const path = R.localNowPlayingPlayerPath, item = R.localNowPlayingItem;
        if (!path || !item || path.isNil() || item.isNil()) return {};
        const info = item.nowPlayingInfo;
        if (!info || info.isNil()) return {};
        const get = k => { const v = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + k); return v && !v.isNil() ? v : null; };
        const num = k => { const v = get(k); return v ? Number(ObjC.unwrap(v)) : null; };
        const str = k => { const v = get(k); return v ? String(ObjC.unwrap(v)).slice(0, 300) : ''; };
        const at = get('Timestamp');
        return { app: String(ObjC.unwrap(path.client.bundleIdentifier) || ''), title: str('Title'), artist: str('Artist'), playing: !!R.localIsPlaying,
                 duration: num('Duration'), position: num('ElapsedTime'), at: at ? at.timeIntervalSince1970 : null };
      };
      let last = null;
      while ($.getppid() === parent) {
        let now;
        try { now = JSON.stringify(read()); } catch (e) { now = '{}'; }
        if (now !== last) { last = now; say(now); }
        $.NSThread.sleepForTimeInterval(1);
      }
    }
    """

    /// One line of the script. Titles come from web pages: control and direction characters are dropped.
    static func parse(_ line: Data, now: Date = Date()) -> Reading {
        guard let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return .nothing }
        if j["broken"] as? Bool == true { return .broken }
        func text(_ key: String) -> String {
            var s = String.UnicodeScalarView()
            for c in (j[key] as? String ?? "").unicodeScalars where Guard.isPlain(String(c)) { s.append(c) }
            return String(String(s).trimmingCharacters(in: .whitespaces).prefix(300))
        }
        func seconds(_ key: String) -> Double? { (j[key] as? Double).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        let app = text("app"), playing = j["playing"] as? Bool ?? false
        guard !app.isEmpty, playing || !text("title").isEmpty else { return .nothing }
        var t = Track(title: text("title").isEmpty ? Apps.name(app) : text("title"), artist: text("artist"), isPlaying: playing,
                      position: seconds("position"), duration: seconds("duration").flatMap { $0 > 0 ? $0 : nil })
        t.app = app
        t.positionAt = seconds("at").map { min(now, Date(timeIntervalSince1970: $0)) } ?? now
        return .track(t)
    }

    /// Command numbers of macOS. The widget has already switched when the key arrives (`musicCommand`), so its state is the wish.
    static func code(_ cmd: String, playing: Bool) -> Int32? {
        switch cmd {
        case "playpause": return playing ? 0 : 1
        case "next track": return 4
        case "previous track": return 5
        default: return nil
        }
    }

    private let model: IslandModel
    /// Replaced in the self-test, which must not touch real playback.
    var send: (Int32) -> Bool = NowPlayingSource.sendToSystem
    private var helper: Process?
    private var turn = 0, fails = 0, wait: DispatchWorkItem?

    init(model: IslandModel) { self.model = model }

    func start() {
        guard helper == nil else { return }
        turn += 1
        let mine = turn, began = Date(), p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", "-e", Self.script]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        var rest = Data()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            rest.append(d)
            while let end = rest.firstIndex(of: 0x0A) {
                let line = Data(rest[rest.startIndex..<end])
                rest = Data(rest[rest.index(after: end)...])
                DispatchQueue.main.async { if let self, self.turn == mine { self.show(Self.parse(line)) } }
            }
            if rest.count > 100_000 { rest = Data() }
        }
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.ended(mine, after: Date().timeIntervalSince(began)) } }
        do { try p.run(); helper = p } catch { log("Musik: Abfrage startet nicht"); model.musicHint = Self.closed }
    }

    func stop() {
        turn += 1; fails = 0
        wait?.cancel()
        helper?.terminate(); helper = nil
    }

    static let closed = L("macOS verrät gerade nicht, was läuft.", "macOS isn’t telling what is playing right now.")

    private func ended(_ mine: Int, after seconds: Double) {
        guard turn == mine else { return }
        helper = nil
        model.track = nil
        guard model.musicHint != Self.closed else { return }
        fails = seconds > 60 ? 1 : fails + 1
        guard fails <= 3 else { log("Musik: Abfrage endet immer wieder"); model.musicHint = Self.closed; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5 * Double(fails)) { [weak self] in
            if let self, self.turn == mine { self.start() }
        }
    }

    func show(_ r: Reading) {
        switch r {
        case .broken:
            log("Musik: macOS gibt die Wiedergabe nicht her")
            model.track = nil; model.musicHint = Self.closed
        case .nothing:
            model.settleMusic(nil)
            if model.track != nil { model.track = nil }
        case .track(var t):
            wait?.cancel()
            model.settleMusic(t.isPlaying)
            model.musicHint = nil
            // macOS hands out no cover for browsers: the icon of the app shows where the music comes from.
            t.artwork = Apps.icon(t.app)
            model.track = t
        }
    }

    func command(_ cmd: String) {
        // Without anything to control, "play" would make macOS open its Music app.
        guard let t = model.track, let n = Self.code(cmd, playing: t.isPlaying), send(n) else { model.settleMusic(nil); return }
        guard cmd == "playpause" else { return }
        // The script reports the change within a second. If nothing comes, the app did not follow and the key goes back.
        wait?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.model.settleMusic(nil) }
        wait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }

    private typealias SendCommand = @convention(c) (Int32, NSDictionary?) -> Bool
    private static let sendCommand: SendCommand? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let f = dlsym(lib, "MRMediaRemoteSendCommand") else { log("Musik: Tasten nicht verfügbar"); return nil }
        return unsafeBitCast(f, to: SendCommand.self)
    }()
    private static func sendToSystem(_ n: Int32) -> Bool { sendCommand?(n, nil) ?? false }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Musik aus anderen Apps: \(what)") } }
        let now = Date(timeIntervalSince1970: 1_000_000)
        func read(_ s: String) -> Track? { if case .track(let t) = parse(Data(s.utf8), now: now) { return t }; return nil }
        let t = read(#"{"app":"org.mozilla.firefox","title":"Lied\u202E\n","artist":"A","playing":true,"duration":200,"position":30,"at":999990}"#)
        check(t?.title == "Lied" && t?.artist == "A" && t?.isPlaying == true && t?.duration == 200 && t?.app == "org.mozilla.firefox", "Zeile falsch gelesen")
        check(t?.seconds(at: now) == 40, "Stelle im Titel falsch: \(String(describing: t?.seconds(at: now)))")
        check(read(#"{"app":"x.y","title":"Radio","artist":"","playing":true,"duration":null,"position":null,"at":null}"#)?.duration == nil, "Sender ohne Länge")
        check(read(#"{"app":"x.y","title":"L","playing":true,"position":5,"at":2000000}"#)?.positionAt == now, "Zeitpunkt in der Zukunft")
        check(read("{}") == nil && read("kein json") == nil && read(#"{"app":"x.y","title":"","playing":false}"#) == nil, "zeigt etwas, obwohl nichts läuft")
        if case .broken = parse(Data(#"{"broken":true}"#.utf8)) {} else { check(false, "gesperrte Abfrage nicht erkannt") }
        check(code("playpause", playing: true) == 0 && code("playpause", playing: false) == 1 && code("next track", playing: true) == 4
              && code("previous track", playing: true) == 5 && code("quit", playing: true) == nil, "falscher Befehl")

        let m = IslandModel(persist: false), s = NowPlayingSource(model: m)
        var sent: [Int32] = []
        s.send = { sent.append($0); return true }
        m.musicFrom = .system
        m.musicAction = { s.command($0) }
        m.track = nil
        s.command("next track"); m.musicCommand("playpause")
        check(sent.isEmpty, "ohne Musik geht ein Befehl hinaus, macOS öffnete dann „Musik“")
        if let t { s.show(.track(t)) }
        check(m.track?.title == "Lied" && m.track?.artwork != nil, "Titel oder Symbol fehlt")
        check(m.volumeTarget == .mac, "Lautstärke gehört nicht dem Mac")
        m.musicCommand("playpause")
        check(sent == [1] && m.track?.isPlaying == false, "Pause kommt nicht an: \(sent)")
        m.musicCommand("playpause")
        check(sent == [1, 0] && m.track?.isPlaying == true, "Weiterspielen kommt nicht an: \(sent)")
        s.send = { _ in false }
        if let t { s.show(.track(t)) }
        m.musicCommand("playpause")
        check(m.track?.isPlaying == true, "Taste springt nicht zurück, wenn macOS ablehnt")
        s.show(.nothing)
        check(m.track == nil, "Titel bleibt stehen, obwohl nichts mehr läuft")
        check(!m.islandCover, "Insel zeigt das Symbol der App")
        // In a window that never reaches the screen: without one, Core Animation drops the animations at once.
        let v = LipMorphView(model: m, apart: true)
        let win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: v.frame.size), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = v
        defer { win.contentView = nil; win.close() }
        v.setOpen(true)
        // With "Reduce motion" the lip does not grow, so its colour has nothing to fade along with. GitHub's Macs run that way.
        check(v.toneState.moving != Motion.reduced && v.toneState.rest == 0, "Farbe der Lippe blendet beim Öffnen nicht aus")
        v.setOpen(false, animated: false)
        check(!v.toneState.moving && v.toneState.rest == 0, "Farbe der Lippe bleibt am Menü stehen")
        s.show(.broken)
        check(m.musicHint == closed, "gesperrte Abfrage wird verschwiegen")
        return out
    }
}

extension IslandModel {
    /// The app behind the title: Spotify, or the one macOS names.
    var musicApp: String { musicFrom == .spotify ? Apps.spotify : track?.app ?? "" }
    /// Covers belong into the island, the icon of a browser does not: it says nothing about the music. The lip still shows it.
    var islandCover: Bool { musicFrom == .spotify }
    func openMusicApp() { if !musicApp.isEmpty { Apps.activate(musicApp) } }
    func openYouTubeMusic() { NSWorkspace.shared.open(URL(string: "https://music.youtube.com")!) }
}
