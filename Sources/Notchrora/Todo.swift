import AppKit
import SwiftUI

/// Something to get done. It belongs to a day; what was not done by then is offered again under "Earlier".
struct Todo: Codable, Identifiable, Equatable {
    /// A file or folder needed for the work.
    struct File: Codable, Equatable, Hashable {
        var path: String
        /// Finds the file again after it was moved or renamed.
        var bookmark: Data?
        var folder: Bool?
        var name: String { (path as NSString).lastPathComponent }

        init(path: String, bookmark: Data? = nil, folder: Bool? = nil) { self.path = path; self.bookmark = bookmark; self.folder = folder }
        init(_ url: URL) {
            var folder: ObjCBool = false      // follows symbolic links, `isDirectoryKey` does not
            FileManager.default.fileExists(atPath: url.path, isDirectory: &folder)
            self.init(path: url.path, bookmark: try? url.bookmarkData(), folder: folder.boolValue)
        }
        /// Where the file is now, nil if it is gone.
        var found: URL? {
            if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
            var stale = false
            guard let b = bookmark, let u = try? URL(resolvingBookmarkData: b, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: u.path) else { return nil }
            return u
        }
    }

    var id = UUID()
    var title: String
    var note = ""
    var links: [String] = []
    var files: [File] = []
    /// The planned day as „2027-01-31“: a day, not a point in time, so it stays the same day in another time zone.
    var day: String
    /// The day it has to be finished, written the same way.
    var due: String?
    var done: Date?
    /// Folder Claude works in, if one was chosen.
    var folder: String?
    /// When it was handed to Claude.
    var given: Date?

    init(title: String, note: String = "", links: [String] = [], files: [File] = [], day: String, due: String? = nil, done: Date? = nil) {
        self.title = title; self.note = note; self.links = links; self.files = files; self.day = day; self.due = due; self.done = done
    }
    /// Everything but the essentials may be missing, so that a later version can add fields without losing the list.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); title = try c.decode(String.self, forKey: .title); day = try c.decode(String.self, forKey: .day)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        links = try c.decodeIfPresent([String].self, forKey: .links) ?? []
        files = try c.decodeIfPresent([File].self, forKey: .files) ?? []
        due = try c.decodeIfPresent(String.self, forKey: .due); done = try c.decodeIfPresent(Date.self, forKey: .done)
        folder = try c.decodeIfPresent(String.self, forKey: .folder); given = try c.decodeIfPresent(Date.self, forKey: .given)
    }

    /// One line as typed: links in it become links, the rest is the name.
    init(line: String, day: String) {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        let found = words.filter { $0.contains("://") }.compactMap { w in Guard.todoLink(w).map { (w, $0.absoluteString) } }
        self.init(title: words.filter { w in !found.contains { $0.0 == w } }.joined(separator: " "), links: found.map(\.1), day: day)
    }

    /// Ready for the list: with a name, taken from the rest if none was typed. Nil if there is nothing in it at all.
    var cleaned: Todo? {
        var t = self
        t.title = title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.title.isEmpty {
            t.title = t.links.first.map(Self.label(link:)) ?? t.files.first?.name ?? t.note.split(whereSeparator: \.isNewline).first.map { String($0.prefix(60)) } ?? ""
        }
        return t.title.isEmpty ? nil : t
    }

    /// „JIRA-123“ for a link to a ticket, otherwise the host of the page.
    static func label(link: String) -> String {
        guard let c = URLComponents(string: link), let host = c.host else { return link }
        let parts = [c.queryItems?.first { $0.name == "selectedIssue" }?.value, c.path.split(separator: "/").last.map(String.init)]
        if let key = parts.compactMap({ $0 }).first(where: { $0.range(of: #"^[A-Z][A-Z0-9]+-[0-9]+$"#, options: .regularExpression) != nil }) { return key }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// What Claude is told. The paths of the files follow in `ToClaude.prompt`.
    var task: String {
        var out = [title]
        if !note.isEmpty { out.append(note) }
        if let d = due { out.append(L("Deadline: \(TodoDate.long(d))")) }
        if !links.isEmpty { out.append(L("Links:\n") + links.map { "- \($0)" }.joined(separator: "\n")) }
        return out.joined(separator: "\n\n")
    }
}

/// The list on disk, readable only for this user. Names and notes never go into the log.
enum TodoFile {
    static let url = ClaudeSource.base.appendingPathComponent("todos.json")
    /// Done ones are kept this long. They are only shown on the day they were done.
    static let keep: TimeInterval = 30 * 86400

    /// Nil if there is a file that cannot be read. It is put aside then, never overwritten.
    static func load(_ url: URL = url, now: Date = Date()) -> [Todo]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        if let d = try? Data(contentsOf: url), let all = try? JSONDecoder().decode([Todo].self, from: d) {
            return all.filter { $0.done.map { now.timeIntervalSince($0) < keep } ?? true }
        }
        let aside = url.deletingPathExtension().appendingPathExtension("unlesbar-\(Int(now.timeIntervalSince1970)).json")
        do { try FileManager.default.moveItem(at: url, to: aside); return [] } catch { return nil }
    }

    @discardableResult
    static func save(_ todos: [Todo], to url: URL = url) -> Bool {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? e.encode(todos) else { return false }
        return PrivateFile.write(d, to: url)
    }
}

/// Days as text, in the calendar of this Mac.
enum TodoDay {
    private static let form: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func key(_ date: Date) -> String { form.string(from: date) }
    static func date(_ key: String) -> Date? { form.date(from: key) }
    static func add(_ n: Int, to key: String) -> String {
        guard let d = date(key), let e = Calendar.current.date(byAdding: .day, value: n, to: d) else { return key }
        return self.key(e)
    }
    /// Whole days from one to the other, negative when it is past.
    static func between(_ from: String, _ to: String) -> Int {
        guard let a = date(from), let b = date(to) else { return 0 }
        return Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

/// How the list falls into columns on a given day.
struct TodoBoard {
    var today: String
    var old: [Todo], now: [Todo], later: [Todo]
    /// The six days after today.
    var week: [(day: String, todos: [Todo], due: [Todo])]

    init(_ all: [Todo], today: String) {
        self.today = today
        let open = all.filter { $0.done == nil }
        // What is due first stands first, everything else keeps the order it was entered in.
        func sorted(_ l: [Todo]) -> [Todo] { l.enumerated().sorted { ($0.element.due ?? "9", $0.offset) < ($1.element.due ?? "9", $1.offset) }.map(\.element) }
        old = open.filter { $0.day < today }.sorted { $0.day < $1.day }
        now = sorted(open.filter { $0.day == today }) + all.filter { $0.done.map(TodoDay.key) == today }
        week = (1...6).map { n in
            let d = TodoDay.add(n, to: today)
            // A deadline also shows on its own day, if the work is planned for another one.
            return (d, sorted(open.filter { $0.day == d }), open.filter { $0.due == d && $0.day != d })
        }
        let last = TodoDay.add(6, to: today)
        later = open.filter { $0.day > last }.sorted { $0.day < $1.day }
    }
}

// MARK: - What the buttons do

extension IslandModel {
    static let todoCard = "todo"
    /// Key of the target „to-do“ while files are dragged, and prefix of the single ones.
    static let todoDrop = "todo"

    var todoToday: String { TodoDay.key(now) }

    private func index(_ id: UUID) -> Int? { todos.firstIndex { $0.id == id } }

    /// The line at the bottom of today.
    func addTodo(_ line: String) {
        guard let t = Todo(line: line, day: todoToday).cleaned else { return }
        withAnimation(Motion.content) { todos.append(t) }
        todoAdded = true
    }
    /// „+“ below a day, or files dropped on „To-do“: an empty form.
    func newTodo(_ day: String? = nil, files: [URL] = []) {
        saveTodo()
        withAnimation(Motion.content) { todoDraft = Todo(title: "", files: files.map(Todo.File.init), day: day ?? todoToday) }
        // The form begins with its name: typing works at once, without a click into the field.
        DispatchQueue.main.async { [weak self] in if self?.todoDraft != nil { self?.takeKeyboard?() } }
    }
    func editTodo(_ id: UUID) {
        saveTodo()
        guard let t = todos.first(where: { $0.id == id }) else { return }
        withAnimation(Motion.content) { todoDraft = t }
    }
    /// Also when the island closes: nothing typed gets lost. Esc and „Cancel“ leave everything as it was.
    func saveTodo() {
        guard let draft = todoDraft else { return }
        withAnimation(Motion.content) {
            todoDraft = nil
            guard let t = draft.cleaned else { return }
            if let i = index(t.id) { if todos[i] != t { todos[i] = t } } else { todos.append(t) }
        }
        releaseKeyboard?()
    }
    func cancelTodo() {
        withAnimation(Motion.content) { todoDraft = nil }
        releaseKeyboard?()
    }

    func toggleTodo(_ id: UUID) {
        guard let i = index(id) else { return }
        withAnimation(Motion.content) { todos[i].done = todos[i].done == nil ? Date() : nil }
    }
    func moveTodo(_ id: UUID, to day: String) {
        if todoDraft?.id == id { todoDraft?.day = day }
        guard let i = index(id), todos[i].day != day else { return }
        withAnimation(Motion.content) { todos[i].day = day }
    }
    func takeOverTodos() {
        let t = todoToday
        withAnimation(Motion.content) { todos = todos.map { var x = $0; if x.done == nil, x.day < t { x.day = t }; return x } }
    }
    func deleteTodo(_ id: UUID) {
        if todoDraft?.id == id { cancelTodo() }
        guard let i = index(id) else { return }
        let gone = todos[i]
        withAnimation(Motion.content) { todos.remove(at: i); todoDeleted = gone }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.todoDeleted == gone else { return }
            withAnimation(Motion.content) { self.todoDeleted = nil }
        }
    }
    func restoreTodo() {
        guard let t = todoDeleted else { return }
        withAnimation(Motion.content) { todoDeleted = nil; todos.append(t) }
    }

    // MARK: Links and files

    func openTodoLink(_ link: String) {
        guard let url = Guard.todoLink(link) else { return }
        log("To-do: Link geöffnet"); NSWorkspace.shared.open(url)
    }
    func openTodoFile(_ f: Todo.File, reveal: Bool = false) {
        guard let url = f.found else {
            log("To-do: Datei nicht gefunden")
            withAnimation(Motion.size(Self.spring)) { mode = .compact }
            post(Notice(kind: .info, appName: "Notchrora", title: L("File not found"), body: f.name, brief: true, symbol: "exclamationmark.triangle"))
            return
        }
        log("To-do: Datei geöffnet")
        if reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSWorkspace.shared.open(url) }
    }
    /// Files dropped on a to-do, or chosen for the one in the form.
    func attach(_ urls: [URL], to id: UUID?) {
        func add(_ t: inout Todo) { for u in urls where !t.files.contains(where: { $0.path == u.path }) { t.files.append(.init(u)) } }
        withAnimation(Motion.content) {
            if todoDraft != nil, id == nil || todoDraft?.id == id { add(&todoDraft!) } else if let id, let i = index(id) { add(&todos[i]) }
        }
    }
    /// Files for the to-do in the form, or the folder Claude works in. The island closes for the dialog (a modal one would keep SwiftUI
    /// from measuring) and comes back with the form.
    func chooseForTodo(folder: Bool = false) {
        guard let draft = todoDraft else { return }
        if let todoPicker { todoPicker(folder); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = !folder; panel.allowsMultipleSelection = !folder
        panel.prompt = folder ? L("Choose##button") : L("Add")
        panel.message = folder ? L("Choose the folder Claude works in for this to-do.") : L("Choose files or folders for this to-do.")
        if folder, let f = todoFolder(draft) { panel.directoryURL = URL(fileURLWithPath: f) }
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        releaseKeyboard?()
        if pinnedOpen { togglePinned() }
        withAnimation(Motion.size(Self.spring)) { mode = .compact }      // saves what is typed so far
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] answer in self?.chosen(answer == .OK ? panel.urls : [], folder: folder, for: draft) }
        panel.makeKeyAndOrderFront(nil)
    }
    func chosen(_ urls: [URL], folder: Bool, for draft: Todo) {
        showTodos()
        todoDraft = todos.first { $0.id == draft.id } ?? draft
        if folder { if let u = urls.first { todoDraft?.folder = u.path } } else { attach(urls, to: draft.id) }
    }

    /// Opens the week; the pointer is somewhere else, so the island closes again unless it comes.
    func showTodos() {
        withAnimation(Motion.size(Self.spring)) { tab = .todo; mode = .expanded }
        closeUnlessHovered(after: dockWeekTimeout)
    }

    // MARK: Claude

    /// Where Claude would work: the chosen folder, one that belongs to the to-do, otherwise the last one used.
    func todoFolder(_ t: Todo) -> String? {
        if let f = t.folder, FileManager.default.fileExists(atPath: f) { return f }
        return t.files.first { $0.folder == true }?.found?.path ?? ToClaude.folders(self, files: []).first
    }
    /// Hands everything about a to-do to a new session in the Claude app. There it waits for Enter.
    func giveTodo(_ id: UUID) {
        if todoDraft?.id == id { saveTodo() }
        guard let t = todos.first(where: { $0.id == id }) else { return }
        let files = t.files.map { $0.found ?? URL(fileURLWithPath: $0.path) }
        if ToClaude.start(self, task: t.task, folder: todoFolder(t), files: files), let i = index(id) { todos[i].given = Date() }
    }

    // MARK: Deadline

    /// On the day of a deadline one hint, as soon as somebody is there to see it: not while the screen is shared or in a call.
    func todoTick(_ date: Date = Date()) {
        let day = TodoDay.key(date)
        guard todoHinted != day, Calendar.current.component(.hour, from: date) >= 6, mode == .compact, !discreet, asks.isEmpty, peekGate == nil else { return }
        let due = todos.filter { $0.done == nil && $0.due == day }
        guard !due.isEmpty else { return }
        todoHinted = day
        log("To-do: Hinweis auf \(due.count) Deadline(s)")
        post(Notice(kind: .info, appName: L("Deadline"), title: due.count == 1 ? due[0].title : L("\(count: due.count) to-dos have to be finished today"),
                    body: due.count == 1 ? L("has to be finished today") : due.map(\.title).joined(separator: ", "), card: Self.todoCard, hold: 12))
    }
}

// MARK: - Self-test

extension TodoBoard {
    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("To-dos: \(what)") } }
        let t = "2027-01-01"
        func todo(_ title: String, _ day: String, due: String? = nil, done: Date? = nil) -> Todo { Todo(title: title, day: day, due: due, done: done) }

        // Days, across the end of the month and the change to summer time.
        check(TodoDay.add(1, to: "2026-12-31") == t && TodoDay.add(-1, to: "2027-03-01") == "2027-02-28", "Tag gerechnet")
        check((0..<366).allSatisfy { TodoDay.between(t, TodoDay.add($0, to: t)) == $0 }, "Tage gezählt")

        // Columns.
        let noon = TodoDay.date(t)!.addingTimeInterval(12 * 3600)
        let all = [todo("alt", "2026-12-30"), todo("alt fertig", "2026-12-30", done: noon.addingTimeInterval(-86400)), todo("heute", t), todo("eilig", t, due: t),
                   todo("fertig", "2026-12-31", done: noon), todo("morgen", "2027-01-02", due: "2027-01-04"), todo("letzter", "2027-01-07"), todo("später", "2027-01-08")]
        let b = TodoBoard(all, today: t)
        check(b.old.map(\.title) == ["alt"], "Früher: \(b.old.map(\.title))")
        check(b.now.map(\.title) == ["eilig", "heute", "fertig"], "Heute: \(b.now.map(\.title))")
        check(b.week.map(\.day) == (2...7).map { "2027-01-0\($0)" } && b.week[0].todos.map(\.title) == ["morgen"] && b.week[5].todos.map(\.title) == ["letzter"], "Woche falsch")
        check(b.week[2].due.map(\.title) == ["morgen"] && b.week[2].todos.isEmpty && b.week[0].due.isEmpty, "Deadline steht nicht an ihrem Tag")
        check(b.later.map(\.title) == ["später"], "Später: \(b.later.map(\.title))")
        check(TodoBoard(all, today: "2027-01-02").old.map(\.title) == ["alt", "heute", "eilig"], "Nicht Geschafftes fehlt am nächsten Tag")

        // Typed lines and links.
        let l = Todo(line: " APP-142 prüfen https://x.atlassian.net/browse/APP-142 ", day: t)
        check(l.title == "APP-142 prüfen" && l.links == ["https://x.atlassian.net/browse/APP-142"], "Zeile mit Link: \(l.title) \(l.links)")
        check(Todo(line: "https://x.atlassian.net/browse/APP-142", day: t).cleaned?.title == "APP-142" && Todo(line: "  ", day: t).cleaned == nil, "Zeile nur mit Link oder leer")
        check(Todo.label(link: "https://x.atlassian.net/jira/boards/1?selectedIssue=AB2-7") == "AB2-7" && Todo.label(link: "https://www.example.org/a") == "example.org", "Name eines Links")
        check(Guard.todoLink("example.org/a")?.absoluteString == "https://example.org/a" && Guard.todoLink("http://wiki/x") != nil, "Link abgelehnt")
        for bad in ["", "hallo", "file:///etc/hosts", "javascript:alert(1)", "https://a@b.de", "https://a.de/\u{202E}x", "ssh://x.de"] { check(Guard.todoLink(bad) == nil, "Link angenommen: \(bad)") }

        // On disk: everything comes back, only for this user, an old file without the newer fields too; a broken one is kept.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchrora-todo-\(UUID().uuidString)")
        let file = dir.appendingPathComponent("todos.json"), fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        check(TodoFile.load(file) == [], "ohne Datei nicht leer")
        var full = todo("voll", t, due: "2027-01-09"); full.note = "a\nb"; full.links = ["https://a.de/"]; full.files = [.init(path: "/etc", folder: true)]; full.folder = "/tmp"; full.given = noon
        check(TodoFile.save([full], to: file) && TodoFile.load(file, now: noon) == [full], "Speichern verliert etwas")
        check((try? fm.attributesOfItem(atPath: file.path))?[.posixPermissions] as? Int == 0o600, "Datei für andere lesbar")
        check(TodoFile.save([todo("x", t, done: noon)], to: file) && TodoFile.load(file, now: noon.addingTimeInterval(31 * 86400)) == [], "Fertiges bleibt ewig")
        try? Data(#"[{"id":"7B0C7B60-0000-4000-8000-000000000000","title":"alt","day":"2027-01-01"}]"#.utf8).write(to: file)
        check(TodoFile.load(file)?.first?.title == "alt", "alte Fassung nicht lesbar")
        try? Data("kaputt".utf8).write(to: file)
        check(TodoFile.load(file) == [] && !fm.fileExists(atPath: file.path) && (try? fm.contentsOfDirectory(atPath: dir.path))?.count == 1, "kaputte Datei nicht beiseitegelegt")

        // A moved file is found again.
        let a = dir.appendingPathComponent("a.txt"), moved = dir.appendingPathComponent("b.txt")
        try? Data("x".utf8).write(to: a)
        let ref = Todo.File(a)
        try? fm.moveItem(at: a, to: moved)
        check(ref.found?.lastPathComponent == "b.txt", "verschobene Datei nicht gefunden")
        try? fm.removeItem(at: moved)
        check(ref.found == nil, "gelöschte Datei gefunden")

        // The buttons.
        let m = IslandModel(persist: false)
        m.now = noon; m.meetingSetting = .off; m.asks = []; m.todos = all
        m.takeOverTodos()
        check(TodoBoard(m.todos, today: t).old.isEmpty && TodoBoard(m.todos, today: t).now.count == 4 && m.todos[1].day == "2026-12-30", "„Alle auf heute“")
        m.addTodo("neu"); let new = m.todos.last!
        check(new.title == "neu" && new.day == t, "Eintragen")
        m.moveTodo(new.id, to: "2027-02-01"); check(m.todos.last?.day == "2027-02-01", "Verschieben")
        m.toggleTodo(new.id); check(m.todos.last?.done != nil, "Abhaken"); m.toggleTodo(new.id); check(m.todos.last?.done == nil, "Haken zurücknehmen")
        m.deleteTodo(new.id); check(!m.todos.contains { $0.id == new.id } && m.todoDeleted == new.moved("2027-02-01"), "Löschen")
        m.restoreTodo(); check(m.todos.contains { $0.id == new.id } && m.todoDeleted == nil, "Löschen zurücknehmen")
        m.tab = .todo; m.mode = .expanded
        m.editTodo(new.id); m.todoDraft?.title = "anders"; m.cancelTodo(); check(m.todos.last?.title == "neu", "Abbrechen ändert etwas")
        m.editTodo(new.id); m.todoDraft?.title = "anders"; m.attach([URL(fileURLWithPath: "/etc")], to: nil)
        m.mode = .compact
        check(m.todoDraft == nil && m.todos.last?.title == "anders" && m.todos.last?.files.first?.folder == true, "Zuklappen verliert Getipptes")
        let n = m.todos.count
        m.newTodo("2027-01-03"); m.saveTodo(); check(m.todos.count == n, "leeres To-do gespeichert")
        m.newTodo("2027-01-03", files: [URL(fileURLWithPath: "/etc/hosts")]); m.saveTodo(); check(m.todos.last?.title == "hosts" && m.todos.last?.day == "2027-01-03", "To-do aus einer Datei")

        // Files over the island: „To-do“ makes a new one, resting there opens the week, a single one takes them.
        m.mode = .drop; m.dropOver(IslandModel.todoDrop, at: noon); m.dropOver(IslandModel.todoDrop, at: noon.addingTimeInterval(0.3))
        check(m.mode == .drop && m.dropTarget == IslandModel.todoDrop, "Woche geht zu früh auf")
        m.dropOver(nil, at: noon.addingTimeInterval(0.4)); m.dropOver(IslandModel.todoDrop, at: noon.addingTimeInterval(0.9)); check(m.mode == .drop, "Verweilen zählt über eine Pause hinweg")
        m.dropOver(IslandModel.todoDrop, at: noon.addingTimeInterval(1.6)); check(m.mode == .expanded && m.tab == .todo, "Woche geht beim Verweilen nicht auf")
        let hosts = URL(fileURLWithPath: "/etc/hosts")
        check(m.dropOnTodo([hosts], key: new.id.uuidString) && m.todos.first { $0.id == new.id }?.files.count == 2, "Datei landet nicht am To-do")
        check(m.dropOnTodo([hosts], key: new.id.uuidString) && m.todos.first { $0.id == new.id }?.files.count == 2, "Datei doppelt am To-do")
        check(m.dropOnTodo([hosts], key: nil) && m.todoDraft?.files.count == 1, "Datei daneben beginnt kein To-do"); m.cancelTodo()
        m.tab = .home; check(!m.dropOnTodo([hosts], key: nil), "Datei landet im Überblick bei den To-dos"); m.mode = .compact

        // ⌘V and the others work without an Edit menu.
        func key(_ c: String, _ f: NSEvent.ModifierFlags) -> Selector? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: 0).flatMap(IslandPanel.editing)
        }
        check(key("v", .command) == #selector(NSText.paste(_:)) && key("a", .command) == #selector(NSText.selectAll(_:)) && key("v", []) == nil && key("v", [.command, .option]) == nil, "⌘V im Textfeld")

        // The month to choose from: complete, beginning on the right weekday.
        for n in -14...14 {
            let w = MonthPicker.weeks(t, shift: n), days = w.weeks.flatMap { $0 }.compactMap { $0 }
            check(w.weeks.allSatisfy { $0.count == 7 } && days.first?.hasSuffix("-01") == true && TodoDay.add(1, to: days.last!).hasSuffix("-01") && Set(days).count == days.count, "Monat \(n) unvollständig")
            let wd = Set(w.weeks.compactMap { $0[0] }.compactMap(TodoDay.date).map { Calendar(identifier: .gregorian).component(.weekday, from: $0) })
            check(wd.count == 1, "Monat \(n): Wochentage verrutscht")
        }

        // Back from the dialog: the form stands there again with what was chosen, also for one that has no name yet.
        m.newTodo(); let fresh = m.todoDraft!; m.todoDraft = nil; m.mode = .compact
        m.chosen([hosts], folder: false, for: fresh); m.chosen([URL(fileURLWithPath: "/etc")], folder: true, for: m.todoDraft ?? fresh)
        check(m.mode == .expanded && m.todoDraft?.id == fresh.id && m.todoDraft?.files.count == 1 && m.todoDraft?.folder == "/etc", "Auswahl kommt nicht ins Formular")
        m.chosen([], folder: true, for: m.todoDraft ?? fresh); check(m.todoDraft?.folder == "/etc", "Abbrechen der Auswahl löscht den Ordner")
        m.cancelTodo(); m.mode = .compact

        // What Claude gets.
        full.note = "Genau so."
        let text = ToClaude.prompt(full.task, files: [URL(fileURLWithPath: "/etc")])
        check(["voll", "Genau so.", TodoDate.long("2027-01-09"), "- https://a.de/", "- /etc"].allSatisfy(text.contains), "Auftrag an Claude unvollständig: \(text)")
        check(ToClaude.prompt("Nur das", files: []) == "Nur das", "Auftrag ohne Dateien nennt Dateien")
        check(m.todoFolder(full) == "/tmp", "gewählter Ordner gilt nicht")
        full.folder = nil; check(m.todoFolder(full) == "/etc", "Ordner des To-dos gilt nicht")

        // The hint on the day of the deadline: once, never while sharing.
        m.todos = [todo("eilig", "2026-12-31", due: t), todo("nicht", t, due: "2027-01-02")]; m.todoDraft = nil; m.mode = .compact; m.peekNotice = nil; m.todoHinted = ""
        m.meetingSetting = .on; m.todoTick(noon); check(m.mode == .compact && m.todoHinted != t, "Hinweis beim Teilen")
        m.meetingSetting = .off; m.todoTick(noon); check(m.mode == .peek && m.peekNotice?.title == "eilig" && m.peekNotice?.card == IslandModel.todoCard, "Hinweis auf die Deadline fehlt")
        m.dismissPeek(); m.todoTick(noon); check(m.mode == .compact, "Hinweis kommt zweimal")
        m.todoTick(noon.addingTimeInterval(86400)); check(m.peekNotice?.title == "nicht", "kein Hinweis am nächsten Tag")
        if let hint = m.peekNotice { m.open(hint); m.dismissPeek() }
        check(m.mode == .expanded && m.tab == .todo, "Klick auf den Hinweis öffnet die Liste nicht")
        return out
    }
}

private extension Todo {
    func moved(_ day: String) -> Todo { var t = self; t.day = day; return t }
}
