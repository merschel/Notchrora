import SwiftUI

/// The tab with the to-dos of a week: what was left over, today in full, the next six days in short.
struct TodoView: View {
    @ObservedObject var model: IslandModel
    static let width: CGFloat = 1120
    static let height: CGFloat = 356
    /// A to-do on its way to another day.
    @State private var drag: (todo: Todo, at: CGPoint)?
    @State private var days: [String: CGRect] = [:]

    private var target: String? { drag.flatMap { d in days.first { $0.value.contains(d.at) }?.key } }

    var body: some View {
        let b = TodoBoard(model.todos, today: model.todoToday)
        HStack(alignment: .top, spacing: Raster.gap) {
            if !b.old.isEmpty { OldTodos(model: model, todos: b.old, move: move).frame(width: 150) }
            Group {
                if model.todoDraft != nil { TodoForm(model: model).id(model.todoDraft?.id) } else { TodayTodos(model: model, board: b, move: move) }
            }
            .frame(width: 348)
            .modifier(DayFrame(day: b.today, lit: target == b.today && drag?.todo.day != b.today, radius: Raster.cardRadius, outset: 0))
            WeekTodos(model: model, board: b, target: target, move: move)
        }
        .frame(height: Self.height)
        .coordinateSpace(name: DayFrame.space)
        .onPreferenceChange(DayFrame.Key.self) { days = $0 }
        .overlay {
            if let d = drag {
                Text(d.todo.title).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.onIce).lineLimit(1)
                    .padding(.horizontal, 10).frame(maxWidth: 180).fixedSize(horizontal: true, vertical: false).frame(height: 24)
                    .background(Capsule().fill(Theme.ice)).shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    .position(x: d.at.x, y: d.at.y - 4).allowsHitTesting(false)
            }
        }
    }

    private func move(_ t: Todo, _ at: CGPoint?) {
        if let at { model.todoDragging = true; drag = (t, at); return }
        if let day = target { model.moveTodo(t.id, to: day) }
        drag = nil; model.todoDragging = false
    }
}

/// Reports where a day lies, as a target for dragging, and lights up under the to-do.
private struct DayFrame: ViewModifier {
    static let space = "todo"
    struct Key: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
    }
    var day: String
    var lit: Bool
    var radius: CGFloat = 9
    var outset: CGFloat = 4
    func body(content: Content) -> some View {
        content
            .background(GeometryReader { g in Color.clear.preference(key: Key.self, value: [day: g.frame(in: .named(Self.space))]) })
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5).padding(-outset).opacity(lit ? 1 : 0).allowsHitTesting(false))
    }
}

/// What every to-do can do wherever it stands: open on a click, be dragged to another day, take files, and a menu.
private struct TodoItem: ViewModifier {
    @ObservedObject var model: IslandModel
    var todo: Todo
    var move: ((Todo, CGPoint?) -> Void)?
    private var dropping: Bool { model.dropTarget == todo.id.uuidString }

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { model.editTodo(todo.id) }
            .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .named(DayFrame.space))
                .onChanged { move?(todo, $0.location) }.onEnded { _ in move?(todo, nil) }, isEnabled: move != nil && todo.done == nil)
            .background(GeometryReader { g in
                Color.clear.onAppear { model.todoFrames[todo.id] = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { _, f in model.todoFrames[todo.id] = f }
                    .onDisappear { model.todoFrames[todo.id] = nil }
            })
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5).padding(-3).opacity(dropping ? 1 : 0).allowsHitTesting(false))
            .contextMenu {
                Button(todo.done == nil ? L("Tick off") : L("Not done yet")) { model.toggleTodo(todo.id) }
                Button(L("Edit …")) { model.editTodo(todo.id) }
                Menu(L("Move to")) {
                    ForEach(0..<7, id: \.self) { n in
                        let d = TodoDay.add(n, to: model.todoToday)
                        Button(TodoDate.name(d, today: model.todoToday)) { model.moveTodo(todo.id, to: d) }
                    }
                }
                Button(L("Give to Claude")) { model.giveTodo(todo.id) }
                Divider()
                Button(L("Delete")) { model.deleteTodo(todo.id) }
            }
            .help(todo.note.isEmpty ? todo.title : todo.title + "\n\n" + String(todo.note.prefix(600)))
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: L("Edit …")) { model.editTodo(todo.id) }
    }
}

/// Scrolls only when there is more than fits.
private struct Fitting<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView(.vertical, showsIndicators: false) { content }
        }
    }
}

private struct TodoCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding([.horizontal, .bottom], Raster.cardPad).padding(.top, Raster.cardTextTop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }
}

/// When it has to be finished. Red from the day itself on, never gold: gold means "Claude needs you".
struct DueBadge: View {
    var due: String
    var today: String
    private var left: Int { TodoDay.between(today, due) }
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: left <= 0 ? "flag.fill" : "flag").font(.system(size: 9, weight: .semibold))
            Text(text).font(Theme.font(TypeScale.small, .medium)).lineLimit(1)
        }
        .foregroundStyle(left <= 0 ? UsageTone.redText : left == 1 ? Theme.text : Theme.muted)
        .fixedSize()
        .help(L("Deadline: \(TodoDate.long(due))"))
    }
    private var text: String { left < 0 ? L("overdue") : left == 0 ? L("due today") : left == 1 ? L("due tomorrow") : L("by \(TodoDate.short(due, today: today))") }
}

enum TodoDate {
    private static func form(_ format: String) -> DateFormatter { let f = DateFormatter(); f.locale = Lang.locale; f.dateFormat = format; return f }
    private static let far = form(L("d MMM")), month = form("LLLL yyyy"), week = form("EEEEEE")
    /// „Mo. 4.“ within a week, „4. Feb.“ beyond.
    static func short(_ day: String, today: String) -> String {
        guard let d = TodoDay.date(day) else { return day }
        return (abs(TodoDay.between(today, day)) < 7 ? Fmt.shortDay : far).string(from: d)
    }
    static func long(_ day: String) -> String { TodoDay.date(day).map { Fmt.day.string(from: $0) } ?? day }
    static func name(_ day: String, today: String) -> String { day == today ? L("Today") : day == TodoDay.add(1, to: today) ? L("Tomorrow") : long(day) }
    static func weekday(_ day: String) -> String { TodoDay.date(day).map { week.string(from: $0).replacingOccurrences(of: ".", with: "") } ?? "" }
    static func month(_ d: Date) -> String { month.string(from: d) }
}

private struct Check: View {
    @ObservedObject var model: IslandModel
    var todo: Todo
    private let size: CGFloat = 16
    var body: some View {
        Button { model.toggleTodo(todo.id) } label: {
            ZStack {
                Circle().strokeBorder(todo.done != nil ? Theme.accent : Theme.faint, lineWidth: 1.3)
                if todo.done != nil {
                    Circle().fill(Theme.accent)
                    Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(Theme.onIce)
                }
            }
            .frame(width: size, height: size).padding(4).contentShape(Rectangle())
        }
        .buttonStyle(.press).padding(-4)
        .help(todo.done == nil ? L("Tick off") : L("Not done yet")).accessibilityLabel(todo.done == nil ? L("Tick off") : L("Not done yet"))
    }
}

/// A link or file. In the form it can be taken out again.
private struct Chip: View {
    var icon: String
    var text: String
    var tip: String
    var open: () -> Void
    var remove: (() -> Void)?
    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 4) {
                    Image(systemName: icon).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(text).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.middle)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press).help(tip)
            if let remove {
                Button(action: remove) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint).padding(3).contentShape(Rectangle()) }
                    .buttonStyle(.press).padding(-3).accessibilityLabel(L("Leave out \(text)"))
            }
        }
        .padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(Color.white.opacity(0.09)))
        .modifier(HoverGlow())
    }
}

/// All links and files of a to-do.
private struct Chips: View {
    @ObservedObject var model: IslandModel
    var todo: Todo
    var body: some View {
        FlowRow(gap: 4) {
            ForEach(todo.links, id: \.self) { l in Chip(icon: "link", text: Todo.label(link: l), tip: l, open: { model.openTodoLink(l) }) }
            ForEach(todo.files, id: \.self) { f in
                Chip(icon: f.symbol, text: f.name, tip: f.path, open: { model.openTodoFile(f) })
                    .contextMenu { Button(L("Show in Finder")) { model.openTodoFile(f, reveal: true) } }
            }
        }
    }
}

private extension Todo.File { var symbol: String { folder == true ? "folder.fill" : "doc.fill" } }

private struct GiveButton: View {
    @ObservedObject var model: IslandModel
    var todo: Todo
    var body: some View {
        Button { model.giveTodo(todo.id) } label: {
            Image(systemName: "sparkle").font(.system(size: 10, weight: .semibold)).foregroundStyle(todo.given == nil ? Theme.soft : Theme.accent)
                .frame(width: 20, height: 20).background(Circle().fill(Theme.raised)).contentShape(Circle())
        }
        .buttonStyle(.press).modifier(HoverGlow())
        .help(tip).accessibilityLabel(L("Give to Claude"))
    }
    private var tip: String {
        let to = model.todoFolder(todo).map { ($0 as NSString).lastPathComponent }
        return (to.map { L("Give to Claude: opens a new session in “\($0)”") } ?? L("Give to Claude: opens a new session"))
            + (todo.given.map { "\n" + L("Last given on \(TodoDate.long(TodoDay.key($0)))") } ?? "")
    }
}

// MARK: - Columns

private struct OldTodos: View {
    @ObservedObject var model: IslandModel
    var todos: [Todo]
    var move: (Todo, CGPoint?) -> Void
    var body: some View {
        TodoCard {
            HStack {
                Text(L("Earlier")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(todos.count)").font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
            }
            Fitting {
                VStack(alignment: .leading, spacing: 8) { ForEach(todos) { row($0) } }
            }
            Spacer(minLength: 0)
            Button(L("All to today")) { model.takeOverTodos() }.buttonStyle(CapsuleStyle(compact: true, fill: true)).lineLimit(1)
        }
    }

    private func row(_ t: Todo) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(t.title).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let d = t.due, d <= model.todoToday { DueBadge(due: d, today: model.todoToday) }
                else { Text(TodoDate.short(t.day, today: model.todoToday)).font(Theme.font(TypeScale.caption)).foregroundStyle(Theme.faint) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(TodoItem(model: model, todo: t, move: move))
            Button { model.moveTodo(t.id, to: model.todoToday) } label: {
                Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.soft)
                    .frame(width: 20, height: 20).background(Circle().fill(Theme.raised)).contentShape(Circle())
            }
            .buttonStyle(.press).modifier(HoverGlow()).help(L("Move to today")).accessibilityLabel(L("Move to today"))
        }
    }
}

private struct TodayTodos: View {
    @ObservedObject var model: IslandModel
    var board: TodoBoard
    var move: (Todo, CGPoint?) -> Void
    @State private var line = ""

    var body: some View {
        TodoCard {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L("Today")).font(Theme.font(TypeScale.title, .semibold)).foregroundStyle(Theme.text)
                Text(TodoDate.long(board.today)).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 4)
                if model.todoDeleted != nil {
                    Text(L("Deleted")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                    Button(L("Undo")) { model.restoreTodo() }.buttonStyle(.plain).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.accent)
                } else if !board.now.isEmpty {
                    Text(L("\(board.now.filter { $0.done != nil }.count) of \(board.now.count) done")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                }
            }
            .lineLimit(1)
            if board.now.isEmpty {
                Text(L("Nothing planned for today.")).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.muted)
                Text(L("Type below what you want to get done, or drag something here from another day.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Fitting {
                    VStack(alignment: .leading, spacing: 12) { ForEach(board.now) { row($0) } }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                TodoField(hint: L("New to-do for today …"), text: $line, font: Theme.font(TypeScale.body)) { model.addTodo(line); line = "" }
                    .onExitCommand { line = ""; model.releaseKeyboard?() }
                    .modifier(Spot(name: "line"))
            }
            .padding(.horizontal, 10).frame(height: 30).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.09)))
        }
    }

    private func row(_ t: Todo) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Check(model: model, todo: t)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(t.title).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(t.done == nil ? Theme.text : Theme.faint)
                        .strikethrough(t.done != nil).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if t.done == nil, let d = t.due { DueBadge(due: d, today: board.today) }
                }
                if t.done == nil {
                    if !t.note.isEmpty {
                        Text(t.note).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    }
                    if !t.links.isEmpty || !t.files.isEmpty { Chips(model: model, todo: t) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(TodoItem(model: model, todo: t, move: move))
            if t.done == nil { GiveButton(model: model, todo: t).padding(.top, -2) }
        }
    }
}

private struct WeekTodos: View {
    @ObservedObject var model: IslandModel
    var board: TodoBoard
    var target: String?
    var move: (Todo, CGPoint?) -> Void

    var body: some View {
        TodoCard {
            HStack {
                Text(model.todoShowLater ? L("Later##todos") : L("The next days")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                if model.todoShowLater || !board.later.isEmpty {
                    Button(model.todoShowLater ? L("Back to the week") : L("Later: \(board.later.count)")) { withAnimation(Motion.content) { model.todoShowLater.toggle() } }
                        .buttonStyle(.plain).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.accent)
                }
            }
            if model.todoShowLater {
                Fitting { VStack(alignment: .leading, spacing: 4) { ForEach(board.later) { later($0) } } }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(board.week.enumerated()), id: \.element.day) { i, d in column(d.day, d.todos, d.due, tomorrow: i == 0) }
                }
            }
        }
    }

    private func later(_ t: Todo) -> some View {
        HStack(spacing: 8) {
            Text(TodoDate.short(t.day, today: board.today)).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.muted).frame(width: 60, alignment: .leading)
            Text(t.title).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 4)
            if let d = t.due { DueBadge(due: d, today: board.today) }
        }
        .padding(.horizontal, 8).frame(height: 26).background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
        .modifier(TodoItem(model: model, todo: t, move: move))
    }

    private func column(_ day: String, _ todos: [Todo], _ due: [Todo], tomorrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text((tomorrow ? L("Tomorrow") : TodoDate.short(day, today: board.today)).uppercased(with: Lang.locale))
                .font(Theme.font(TypeScale.caption, .semibold)).foregroundStyle(tomorrow ? Theme.soft : Theme.muted).lineLimit(1)
            Rectangle().fill(Theme.line).frame(height: 1)
            Fitting {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(due) { t in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "flag.fill").font(.system(size: 8, weight: .semibold)).foregroundStyle(UsageTone.redText)
                            Text(t.title).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .contentShape(Rectangle()).onTapGesture { model.editTodo(t.id) }
                        .help(L("Has to be finished on this day: \(t.title)"))
                    }
                    ForEach(todos) { t in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            if t.due == day { Image(systemName: "flag.fill").font(.system(size: 8, weight: .semibold)).foregroundStyle(UsageTone.redText) }
                            Text(t.title).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.soft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
                        .modifier(TodoItem(model: model, todo: t, move: move))
                    }
                    Button { model.newTodo(day) } label: {
                        Image(systemName: "plus").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.faint).frame(maxWidth: .infinity).frame(height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.press).modifier(HoverGlow())
                    .help(L("New to-do for \(TodoDate.long(day))")).accessibilityLabel(L("New to-do for \(TodoDate.long(day))"))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(DayFrame(day: day, lit: target == day))
    }
}

// MARK: - Form

/// Everything about one to-do, in the place of today's list.
private struct TodoForm: View {
    @ObservedObject var model: IslandModel
    enum Pick { case day, due }
    @State private var pick: Pick? = ProcessInfo.processInfo.environment["AURORA_PICK"] == "1" ? .day : nil
    @State private var linking = false
    @State private var link = ""
    @FocusState private var focus: Bool
    @FocusState private var linkFocus: Bool

    /// The form goes away a moment after the draft is saved; until then it shows nothing new.
    private var t: Todo { model.todoDraft ?? Todo(title: "", day: model.todoToday) }
    private func bind(_ k: WritableKeyPath<Todo, String>) -> Binding<String> {
        Binding(get: { t[keyPath: k] }, set: { model.todoDraft?[keyPath: k] = $0 })
    }
    private var known: Bool { model.todos.contains { $0.id == t.id } }

    var body: some View {
        TodoCard {
            box { TodoField(hint: L("What has to be done?"), text: bind(\.title), font: Theme.font(TypeScale.body, .medium)) { model.saveTodo() }.focused($focus) }
            line(L("When"), top: true) {
                let week = (0..<7).map { TodoDay.add($0, to: model.todoToday) }
                FlowRow(gap: 3) {      // in some languages the names of the days need a second row
                    ForEach(week, id: \.self) { d in
                        pill(d == model.todoToday ? L("Today") : TodoDate.weekday(d), on: d == t.day, tip: TodoDate.long(d)) { pick = nil; model.todoDraft?.day = d }
                    }
                    pill(week.contains(t.day) ? "…" : TodoDate.short(t.day, today: model.todoToday), on: !week.contains(t.day), tip: L("Another day")) { toggle(.day) }
                }
            }
            line(L("Deadline")) {
                pill(t.due.map { TodoDate.short($0, today: model.todoToday) } ?? L("none##deadline"), on: t.due != nil, tip: L("Choose the deadline")) { toggle(.due) }
                if let d = t.due {
                    Button { pick = nil; model.todoDraft?.due = nil } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint).frame(width: 18, height: 18).contentShape(Rectangle()) }
                        .buttonStyle(.press).help(L("No deadline")).accessibilityLabel(L("No deadline"))
                    if t.day > d { Text(L("planned after the deadline")).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(UsageTone.redText).lineLimit(1) }
                    else { DueBadge(due: d, today: model.todoToday) }
                }
            }
            if let p = pick {
                MonthPicker(chosen: p == .day ? t.day : t.due, today: model.todoToday) { d in
                    if p == .day { model.todoDraft?.day = d } else { model.todoDraft?.due = d }
                    withAnimation(Motion.content) { pick = nil }
                }
            } else {
                TodoNote(hint: L("Notes"), text: bind(\.note)).frame(height: 62)
                Fitting { VStack(alignment: .leading, spacing: 8) { links; files; claude } }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if known { Button(L("Delete")) { model.deleteTodo(t.id) }.buttonStyle(CapsuleStyle(compact: true)) }
                Spacer()
                Button(L("Cancel")) { model.cancelTodo() }.buttonStyle(CapsuleStyle(compact: true))
                Button(L("Save##todo")) { model.saveTodo() }.buttonStyle(CapsuleStyle(primary: true, compact: true)).keyboardShortcut(.return, modifiers: .command)
            }
        }
        .onAppear { if t.title.isEmpty, t.files.isEmpty { focus = true } }
        .onExitCommand { model.cancelTodo() }
    }

    private var links: some View {
        line("Links", top: true) {
            FlowRow(gap: 4) {
                ForEach(t.links, id: \.self) { l in
                    Chip(icon: "link", text: Todo.label(link: l), tip: l, open: { model.openTodoLink(l) }, remove: { model.todoDraft?.links.removeAll { $0 == l } })
                }
                if linking {
                    TodoField(hint: "https://…", text: $link, font: Theme.font(TypeScale.small)) { addLink() }.focused($linkFocus)
                        .padding(.horizontal, 8).frame(width: 190, height: 20).background(Capsule().fill(Color.white.opacity(0.09)))
                }
                plus(linking ? "checkmark" : "plus", L("Add a link")) { if linking { addLink() } else { linking = true; model.takeKeyboard?(); DispatchQueue.main.async { linkFocus = true } } }.modifier(Spot(name: "link"))
            }
        }
    }
    private func addLink() {
        if let u = Guard.todoLink(link)?.absoluteString, !t.links.contains(u) { model.todoDraft?.links.append(u) }
        link = ""; linking = false
    }

    private var files: some View {
        line(L("Files"), top: true) {
            FlowRow(gap: 4) {
                ForEach(t.files, id: \.self) { f in
                    Chip(icon: f.symbol, text: f.name, tip: f.path, open: { model.openTodoFile(f) }, remove: { model.todoDraft?.files.removeAll { $0 == f } })
                }
                plus("plus", L("Add files or folders")) { model.chooseForTodo() }.modifier(Spot(name: "files"))
            }
        }
    }

    private var claude: some View {
        line("Claude", top: true) {
            FlowRow(gap: 4) {
                Button { model.giveTodo(t.id) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkle").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.accent)
                        Text(L("Give to Claude")).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    }
                    .padding(.horizontal, 8).frame(height: 22).background(Capsule().fill(Theme.raised)).contentShape(Capsule())
                }
                .buttonStyle(.press).modifier(HoverGlow()).help(L("Saves the to-do and opens a new session with it in the Claude app"))
                folder
            }
        }
    }
    /// A button, not a menu of known folders: right after installing there are none, and an empty menu does not open (1.1.2027).
    private var folder: some View {
        let path = model.todoFolder(t)
        return HStack(spacing: 4) {
            Button { model.chooseForTodo(folder: true) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "folder.fill").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(path.map { ($0 as NSString).lastPathComponent } ?? L("Choose folder …")).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 110)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press).modifier(Spot(name: "folder"))
            .help(path.map { L("Claude works in \(($0 as NSString).abbreviatingWithTildeInPath)") } ?? L("Folder for the session"))
            if t.folder != nil {
                Button { model.todoDraft?.folder = nil } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint).padding(3).contentShape(Rectangle()) }
                    .buttonStyle(.press).padding(-3).accessibilityLabel(L("Leave out \(path ?? "")"))
            }
        }
        .padding(.horizontal, 8).frame(height: 22).background(Capsule().fill(Theme.raised)).modifier(HoverGlow()).fixedSize()
    }

    private func toggle(_ p: Pick) { withAnimation(Motion.content) { pick = pick == p ? nil : p } }

    private func box(@ViewBuilder _ c: () -> some View) -> some View {
        c().padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.09)))
            .padding(.top, Raster.cardPad - Raster.cardTextTop)      // a box, not text, starts the card
    }
    private func line(_ name: String, top: Bool = false, @ViewBuilder _ c: () -> some View) -> some View {
        HStack(alignment: top ? .top : .center, spacing: 4) {
            Text(name).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1).minimumScaleFactor(0.8).frame(width: 52, height: 20, alignment: .leading)
            c()
            Spacer(minLength: 0)
        }
    }
    private func pill(_ text: String, on: Bool, tip: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(on ? Theme.onIce : Theme.soft).lineLimit(1).fixedSize()
                .padding(.horizontal, 6).frame(height: 22).background(Capsule().fill(on ? Theme.ice : Color.white.opacity(0.09))).contentShape(Capsule())
        }
        .buttonStyle(.press).help(tip).accessibilityLabel(tip).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func plus(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.soft).frame(width: 20, height: 20).background(Circle().fill(Theme.raised)).contentShape(Circle())
        }
        .buttonStyle(.press).modifier(HoverGlow()).help(name).accessibilityLabel(name)
    }
}

/// Tells the self-test where a button of the form is, so that it can click it.
struct Spot: ViewModifier {
    @MainActor static var probe: ((String, CGRect) -> Void)?
    var name: String
    func body(content: Content) -> some View {
        content.background { if let probe = Self.probe { GeometryReader { g in let _ = probe(name, g.frame(in: .global)); Color.clear } } }
    }
}

/// One line to type in. Previews cannot draw text fields and show the text itself.
private struct TodoField: View {
    var hint: String
    @Binding var text: String
    var font: Font
    var submit: () -> Void
    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty { Text(hint).font(font).foregroundStyle(Theme.faint).lineLimit(1).allowsHitTesting(false) }
            if Aurora.live {
                TextField("", text: $text).textFieldStyle(.plain).font(font).foregroundStyle(Theme.text).onSubmit(submit).accessibilityLabel(hint)
            } else { Text(text).font(font).foregroundStyle(Theme.text).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Several lines: here Return begins a new one.
private struct TodoNote: View {
    var hint: String
    @Binding var text: String
    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty { Text(hint).foregroundStyle(Theme.faint).padding(.horizontal, 10).padding(.vertical, 7).allowsHitTesting(false) }
            if Aurora.live {
                TextEditor(text: $text).scrollContentBackground(.hidden).foregroundStyle(Theme.soft).padding(.horizontal, 5).padding(.vertical, 7).accessibilityLabel(hint)
            } else { Text(text).foregroundStyle(Theme.soft).padding(.horizontal, 10).padding(.vertical, 7) }
        }
        .font(Theme.font(TypeScale.small))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.09)))
    }
}

/// A month to choose a day from. Drawn here instead of the one from macOS, which opens a window of its own and lets the island close.
struct MonthPicker: View {
    var chosen: String?
    var today: String
    var choose: (String) -> Void
    @State private var shift = 0

    private static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Lang.locale; return c }

    /// The weeks of the month that lies `shift` months from the one of `day`, each with seven days; days of other months are nil.
    static func weeks(_ day: String, shift: Int) -> (first: Date, weeks: [[String?]]) {
        let c = calendar, d = TodoDay.date(day) ?? Date()
        guard let start = c.dateInterval(of: .month, for: d)?.start, let first = c.date(byAdding: .month, value: shift, to: start),
              let n = c.range(of: .day, in: .month, for: first)?.count else { return (d, []) }
        let lead = (c.component(.weekday, from: first) - c.firstWeekday + 7) % 7, key = TodoDay.key(first)
        let cells: [String?] = Array(repeating: nil, count: lead) + (0..<n).map { TodoDay.add($0, to: key) }
        let full = cells + Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return (first, stride(from: 0, to: full.count, by: 7).map { Array(full[$0..<$0 + 7]) })
    }

    var body: some View {
        let m = Self.weeks(chosen ?? today, shift: shift)
        VStack(spacing: 2) {
            HStack {
                step("chevron.left", L("Previous month"), -1)
                Spacer()
                Text(TodoDate.month(m.first)).font(Theme.font(TypeScale.small, .semibold)).foregroundStyle(Theme.text)
                Spacer()
                step("chevron.right", L("Next month"), 1)
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(m.weeks.dropFirst().first?[i].map(TodoDate.weekday) ?? "").font(Theme.font(TypeScale.caption)).foregroundStyle(Theme.faint).frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(m.weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        if let d = week[i] { cell(d) } else { Color.clear.frame(maxWidth: .infinity).frame(height: 22) }
                    }
                }
            }
        }
    }

    private func cell(_ d: String) -> some View {
        let on = d == chosen, past = d < today
        return Button { choose(d) } label: {
            Text(String(Int(d.suffix(2)) ?? 0)).font(Theme.font(TypeScale.small, d == today || on ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(on ? Theme.onIce : past ? Theme.faint.opacity(0.6) : d == today ? Theme.accent : Theme.soft)
                .frame(width: 30, height: 22).background(Capsule().fill(on ? Theme.ice : .clear))
                .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.press).modifier(HoverGlow()).disabled(past).accessibilityLabel(TodoDate.long(d))
    }
    private func step(_ icon: String, _ name: String, _ n: Int) -> some View {
        Button { shift += n } label: { Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft).frame(width: 28, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.press).help(name).accessibilityLabel(name)
    }
}

extension Todo {
    /// Example data for the previews.
    static func samples(_ now: Date) -> [Todo] {
        let t = TodoDay.key(now)
        func day(_ n: Int) -> String { TodoDay.add(n, to: t) }
        func s(_ de: String, _ en: String) -> String { Lang.sample(de, en) }
        return [
            Todo(title: s("Testgerät zurückschicken", "Send back the test device"), day: day(-2)),
            Todo(title: s("Reisekosten einreichen", "Hand in travel costs"), day: day(-1), due: t),
            Todo(title: s("Rückruf Werkstatt", "Call the garage"), day: day(-1)),
            Todo(title: s("Release-Notizen schreiben", "Write the release notes"), note: s("Nur die Änderungen, die man sieht. Kurz halten, die Liste vom letzten Mal ist die Vorlage.", "Only the changes people can see. Keep it short, use last time’s list as a template."),
                 links: ["https://example.atlassian.net/browse/APP-142", "https://docs.example.org/release"],
                 files: [.init(path: "/tmp/Vorlage.docx"), .init(path: "/tmp/Screenshots", folder: true)], day: t, due: t),
            Todo(title: s("Folien für Montag durchgehen", "Go through Monday’s slides"), note: s("Zahlen auf Folie 4 prüfen.", "Check the numbers on slide 4."), files: [.init(path: "/tmp/Quartal.pptx")], day: t, due: day(3)),
            Todo(title: s("Blumen gießen", "Water the plants"), day: t, done: now),
            Todo(title: s("Einkaufen", "Groceries"), day: day(1)), Todo(title: s("Fahrrad reparieren", "Fix the bike"), day: day(1)),
            Todo(title: s("Team-Runde vorbereiten", "Prepare the team meeting"), day: day(3)), Todo(title: s("Angebot prüfen", "Check the offer"), day: day(3), due: day(5)),
            Todo(title: s("Arzttermin ausmachen", "Make a doctor’s appointment"), day: day(4)), Todo(title: s("Backup testen", "Test the backup"), day: day(6)),
            Todo(title: s("Steuer vorbereiten", "Prepare the taxes"), day: day(20)), Todo(title: s("TÜV", "Car inspection"), day: day(40)),
        ]
    }
}
