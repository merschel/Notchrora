import Foundation

/// Text eines Werkzeugaufrufs für Freigabe und Statuszeile.
enum ToolText {
    private static func texts(_ input: [String: Any]) -> [String] {
        (input["questions"] as? [[String: Any]] ?? []).compactMap { $0["question"] as? String }.filter { !$0.isEmpty }
    }

    /// Claude stops at these until they are answered, there is only ever one of them.
    static let blocking: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
    /// What the event hook leaves out (`HookScripts.event`), but the request still has.
    private static let left: Set<String> = ["content", "new_string", "old_string", "edits", "new_source", "prompt", "answers", "annotations"]
    /// The same for a request and for the finished call it belongs to, although both name different details.
    static func key(_ tool: String, _ input: [String: Any]) -> String { blocking.contains(tool) ? tool : argument(tool, input.filter { !left.contains($0.key) }) }

    /// Was genau freigegeben wird – vollständig, damit vor dem Erlauben nichts verborgen bleibt.
    static func argument(_ tool: String, _ input: [String: Any]) -> String {
        func path(_ key: String) -> String {
            (input[key] as? String ?? "").replacingOccurrences(of: NSHomeDirectory(), with: "~")
        }
        switch tool {
        case "Bash": return (input["command"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        case "Edit", "Write", "MultiEdit", "Read": return path("file_path")
        case "NotebookEdit": return path("notebook_path")
        case "Grep", "Glob": return input["pattern"] as? String ?? ""
        case "WebFetch": return input["url"] as? String ?? ""
        case "WebSearch": return input["query"] as? String ?? ""
        case "Task", "Agent": return input["description"] as? String ?? ""
        // Nach der Antwort stehen auch die Antworten in den Angaben: Vergleichen lässt sich nur der Wortlaut der Fragen.
        case "AskUserQuestion" where !texts(input).isEmpty: return texts(input).joined(separator: "\n")
        default:
            // Unbekannte und externe Werkzeuge: alle Parameter als „Name: Wert"-Zeilen.
            return input.keys.sorted().map { key -> String in
                let v = input[key]!
                let s = v as? String ?? ((try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed, .sortedKeys]))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "\(v)")
                return "\(key): \(s)"
            }.joined(separator: "\n")
        }
    }
}
