import Foundation

/// Die beiden Skripte, die Lotse in Claude Code als Hooks einträgt, mit Namen als Argument auch in die anderen Coding-KIs (`Agent`). Sie legen nur ab, was die Insel zeigt.
enum HookScripts {
    /// Legt Ereignisse für die Insel ab. Blockiert nie.
    static let event = """
    #!/bin/sh
    # Lotse: legt Hook-Ereignisse von Claude Code und, mit Namen als Argument, von anderen Coding-KIs fuer die Insel ab. Blockiert nie.
    umask 077
    a="$1"
    b="$HOME/Library/Application Support/Lotse"
    d="$b/events"
    # Antigravity erwartet auf jeden Hook eine Antwort. Leer heisst: nichts einzuwenden.
    [ "$a" = antigravity ] && printf '{}'
    [ -d "$d" ] || exit 0
    pgrep -xq Lotse || exit 0
    f="$d/$(date +%s)-$$-$RANDOM"
    in=$(cat)
    # Grok Build (frueher Cursor) ruft auch die Hooks von Claude Code auf. Ist es selbst verbunden, kaeme alles doppelt.
    case "$a:$in" in
        :*'"cursor_version"'*) grep -q Lotse/claude-hook.sh "$HOME/.cursor/hooks.json" 2>/dev/null && exit 0; a=grok ;;
    esac
    if [ -n "$a" ]; then
        printf '%s' "$in" | /usr/bin/jq -c --arg agent "$a" --arg b "$__CFBundleIdentifier" -f "$b/agents.jq" > "$f.tmp" 2>/dev/null
        if [ -s "$f.tmp" ]; then mv "$f.tmp" "$f.json" 2>/dev/null; else rm -f "$f.tmp"; fi
        exit 0
    fi
    # Nur das Nötige behalten (keine Dateiinhalte/Tool-Ausgaben) und merken, wo die Session läuft.
    printf '%s' "$in" | /usr/bin/jq -c --arg h "$CLAUDE_CODE_HOST_SESSION_ID" --arg e "$CLAUDE_CODE_ENTRYPOINT" --arg b "$__CFBundleIdentifier" \
        'del(.tool_response, .tool_input.content, .tool_input.new_string, .tool_input.old_string, .tool_input.edits, .tool_input.new_source, .tool_input.prompt, .prompt) | (if (.last_assistant_message | type) == "string" then .last_assistant_message |= .[0:600] else . end) + {lotse_host:$h, lotse_entry:$e, lotse_bundle:$b}' \
        > "$f.tmp" 2>/dev/null || { rm -f "$f.tmp"; exit 0; }
    mv "$f.tmp" "$f.json" 2>/dev/null
    exit 0
    """

    /// Meldet eine Freigabe-Anfrage und wartet kurz auf die Antwort aus der Insel.
    /// Ohne Antwort endet das Skript ohne Entscheidung, dann fragt Claude (oder Codex) ganz normal selbst.
    static let ask = """
    #!/bin/sh
    umask 077
    b="$HOME/Library/Application Support/Lotse"
    [ -d "$b/events" ] || exit 0
    pgrep -xq Lotse || exit 0
    id="ask-$(date +%s)-$$"
    in=$(cat)
    tool=$(printf '%s' "$in" | /usr/bin/jq -r '.tool_name // ""' 2>/dev/null)
    if [ -n "$1" ]; then
        printf '%s' "$in" | /usr/bin/jq -c --arg agent "$1" --arg b "$__CFBundleIdentifier" -f "$b/agents.jq" > "$b/events/$id.tmp" 2>/dev/null
        [ -s "$b/events/$id.tmp" ] || { rm -f "$b/events/$id.tmp"; exit 0; }
    else
        printf '%s' "$in" | /usr/bin/jq -c --arg h "$CLAUDE_CODE_HOST_SESSION_ID" --arg e "$CLAUDE_CODE_ENTRYPOINT" --arg b "$__CFBundleIdentifier" \
            '(if ((.tool_name // "") | test("^(Edit|Write|MultiEdit|NotebookEdit)$")) then del(.tool_input.content, .tool_input.new_string, .tool_input.old_string, .tool_input.edits, .tool_input.new_source) elif ((.tool_name // "") | test("^(Task|Agent)$")) then del(.tool_input.prompt) else . end) + {lotse_host:$h, lotse_entry:$e, lotse_bundle:$b}' \
            > "$b/events/$id.tmp" 2>/dev/null || { rm -f "$b/events/$id.tmp"; exit 0; }
    fi
    mv "$b/events/$id.tmp" "$b/events/$id.json" 2>/dev/null || exit 0
    # Eine Frage an dich ist keine Freigabe: nur melden, beantwortet wird sie in Claude.
    [ "$tool" = "AskUserQuestion" ] && exit 0
    a="$b/answers/$id"
    finish() { rm -f "$a"; : > "$b/events/$id.end"; }
    trap 'finish; exit 0' TERM INT HUP
    i=0
    while [ $i -lt 225 ]; do
        if [ -f "$a" ]; then
            r=$(cat "$a"); finish
            case "$r" in
                allow) printf '%s' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
                deny) printf '%s' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"In Lotse abgelehnt."}}}' ;;
            esac
            exit 0
        fi
        sleep 0.2
        i=$((i+1))
    done
    finish
    exit 0
    """

    /// Führt die Skripte in einem Wegwerf-Ordner aus und prüft, was sie ablegen (`Lotse --selftest`).
    static func selfTest() -> [String] {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("lotse-hook-\(UUID().uuidString)")
        let events = home.appendingPathComponent("Library/Application Support/Lotse/events")
        defer { try? fm.removeItem(at: home) }
        do { try fm.createDirectory(at: events, withIntermediateDirectories: true) } catch { return ["Hook: Testordner – \(error)"] }
        // Die Skripte fragen mit `pgrep`, ob Lotse läuft. Den eigenen Vorfahren, also diesen Selbsttest, zeigt es nicht an:
        // Ein Stellvertreter antwortet, damit der Test nicht davon abhängt, ob nebenbei eine installierte App läuft.
        let bin = home.appendingPathComponent("bin")
        func running(_ yes: Bool) {
            let u = bin.appendingPathComponent("pgrep")
            try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
            try? "#!/bin/sh\nexit \(yes ? 0 : 1)\n".write(to: u, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        }
        running(true)

        /// Schickt `input` durch das Skript, gibt die neuen Dateien zurück und räumt sie weg.
        func run(_ input: String, _ script: String = event) -> [(name: String, text: String, rights: Int)] {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", script]
            p.environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "PATH": bin.path + ":/usr/bin:/bin"]) { $1 }
            p.standardInput = pipe
            guard (try? p.run()) != nil else { return [] }
            pipe.fileHandleForWriting.write(Data(input.utf8))
            try? pipe.fileHandleForWriting.close()
            p.waitUntilExit()
            return ((try? fm.contentsOfDirectory(atPath: events.path)) ?? []).map { name in
                let u = events.appendingPathComponent(name)
                let rights = ((try? fm.attributesOfItem(atPath: u.path))?[.posixPermissions] as? NSNumber)?.intValue ?? 0
                defer { try? fm.removeItem(at: u) }
                return (name, (try? String(contentsOf: u, encoding: .utf8)) ?? "", rights)
            }
        }

        var bad: [String] = []
        let good = run(#"{"hook_event_name":"PostToolUse","prompt":"GEHEIM","tool_response":"GEHEIM","tool_input":{"file_path":"/a","content":"GEHEIM","new_string":"GEHEIM","old_string":"GEHEIM","prompt":"GEHEIM","new_source":"GEHEIM","edits":[{"new_string":"GEHEIM"}]}}"#)
        if good.count != 1 || good.first?.name.hasSuffix(".json") != true { bad.append("Hook: Ereignis nicht abgelegt (\(good.map(\.name)))") }
        if good.contains(where: { $0.text.contains("GEHEIM") }) { bad.append("Hook: Prompt oder Dateiinhalt landet in der Ablage") }
        if good.contains(where: { $0.rights & 0o077 != 0 }) { bad.append("Hook: Ereignis ist für andere Benutzer lesbar") }
        // Was jq nicht lesen kann, lässt sich nicht bereinigen und darf deshalb nicht liegen bleiben.
        let broken = run(#"{"prompt":"GEHEIM""#)
        if !broken.isEmpty { bad.append("Hook: unlesbares Ereignis roh abgelegt (\(broken.map(\.name)))") }
        // Die Freigabe zeigt bei Dateien nur den Pfad, bei Agenten nur die Beschreibung. Hier ohne die Wartezeit auf eine Antwort.
        for (tool, fields) in [("Write", #""content":"GEHEIM""#), ("Edit", #""old_string":"GEHEIM","new_string":"GEHEIM""#),
                               ("MultiEdit", #""edits":[{"new_string":"GEHEIM"}]"#), ("NotebookEdit", #""new_source":"GEHEIM""#),
                               ("Agent", #""prompt":"GEHEIM""#)] {
            let asked = run(#"{"tool_name":"\#(tool)","tool_input":{\#(fields)}}"#, ask.replacingOccurrences(of: "-lt 225", with: "-lt 0"))
            if !asked.contains(where: { $0.name.hasSuffix(".json") }) { bad.append("Hook: Freigabe für \(tool) nicht abgelegt") }
            if asked.contains(where: { $0.text.contains("GEHEIM") }) { bad.append("Hook: Freigabe für \(tool) legt Inhalte ab") }
        }
        running(false)
        if !run(#"{"hook_event_name":"Stop"}"#).isEmpty || !run(#"{"tool_name":"Bash"}"#, ask).isEmpty { bad.append("Hook: legt etwas ab, obwohl Lotse nicht läuft") }
        return bad
    }
}
