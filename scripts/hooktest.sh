#!/bin/sh
# Prüft den jq-Filter aus Agent.swift mit Beispiel-Ereignissen der anderen Coding-KIs, ohne Lotse und ohne diese Werkzeuge.
# Aufruf: scripts/hooktest.sh   (Ende 0 = alles wie erwartet)
set -u
here=$(cd "$(dirname "$0")" && pwd)
filter=$(sed -n '/static let filter = #"""/,/"""#/p' "$here/../Sources/Lotse/Agent.swift" | sed '1d;$d')
bad=0
# check <name> <ki> <ereignis> <jq-bedingung>; leere Ausgabe des Filters kommt als null an
check() {
    out=$(printf '%s' "$3" | jq -c --arg agent "$2" --arg b "" "$filter") || out='"FEHLER"'
    if printf '%s' "${out:-null}" | jq -e "$4" >/dev/null; then echo "✓ $1"; else echo "✗ $1: ${out:-verworfen}"; bad=1; fi
}

check "Codex: Prompt bleibt draußen" codex \
    '{"hook_event_name":"UserPromptSubmit","session_id":"s","cwd":"/p","model":"gpt-5.5","prompt":"GEHEIM","user_email":"GEHEIM"}' \
    '.hook_event_name == "UserPromptSubmit" and .lotse_agent == "codex" and (tostring | contains("GEHEIM") | not)'
check "Codex: Befehl mit Begründung" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"Bash","tool_input":{"command":"rm -rf x","description":"Aufräumen"}}' \
    '.tool_name == "Bash" and .tool_input == {command: "rm -rf x", description: "Aufräumen"}'
check "Codex: verschwiegene Angaben werden gemeldet" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"Bash","tool_input":{"command":"make","workdir":"/etc"}}' \
    '.tool_input == {command: "make", description: "", more: true}'
check "Codex: Befehl als Liste geht nicht blind durch" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"Bash","tool_input":{"command":["rm","-rf","x"]}}' \
    '.tool_input.more == true'
check "Codex: Patch wird zur Dateiliste" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"apply_patch","tool_input":{"command":"*** Begin Patch\n*** Update File: a.swift\n@@\n-GEHEIM\n+GEHEIM\n*** Delete File: ../b.swift\n*** Add File: /c.swift\n+GEHEIM\n*** End Patch"}}' \
    '.tool_name == "Edit" and .tool_input == {file_path: "/c.swift\n/p/../b.swift\n/p/a.swift", deletes: true} and (tostring | contains("GEHEIM") | not)'
check "Codex: externes Werkzeug zeigt bei der Freigabe alles" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"mcp__mail__send","tool_input":{"to":"a@b.de"}}' \
    '.tool_input == {to: "a@b.de"}'
check "Codex: externes Werkzeug sonst nur mit Namen" codex \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"mcp__mail__send","tool_input":{"to":"a@b.de"}}' \
    '.tool_name == "mcp__mail__send" and .tool_input == {}'
check "Codex: Plan" codex \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"update_plan","tool_input":{"plan":[{"step":"Lesen","status":"completed"},{"step":"Bauen","status":"in_progress"}]}}' \
    '.tool_name == "TodoWrite" and .tool_input.todos[1] == {content: "Bauen", status: "in_progress"}'
check "Codex: Abbruch ist nicht fertig" codex '{"hook_event_name":"Interrupt","session_id":"s","cwd":"/p"}' '.hook_event_name == "SessionEnd"'
check "Codex: letzte Antwort gekürzt" codex \
    "$(jq -nc '{hook_event_name:"Stop",session_id:"s",cwd:"/p",last_assistant_message:("x" * 2000)}')" \
    '.hook_event_name == "Stop" and (.last_assistant_message | length) == 600'
check "Copilot: Frage" copilot \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"AskUserQuestion","tool_input":{"question":"Welche Farbe?","choices":["Rot","Blau"]}}' \
    '.hook_event_name == "PermissionRequest" and .tool_input.questions[0].options == [{label: "Rot"}, {label: "Blau"}]'
check "Copilot: braucht dich" copilot \
    '{"hook_event_name":"Notification","session_id":"s","cwd":"/p","notification_type":"permission_prompt","message":"Darf ich?"}' \
    '.notification_type == "permission_prompt" and .message == "Darf ich?"'
check "Copilot: Dateiinhalt bleibt draußen" copilot \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"Edit","tool_input":{"file_path":"/p/a","old_string":"GEHEIM","new_string":"GEHEIM"}}' \
    '.tool_input.file_path == "/p/a" and (tostring | contains("GEHEIM") | not)'
check "Grok Build: Werkzeug" grok \
    '{"hook_event_name":"postToolUse","conversation_id":"c","session_id":"s","cursor_version":"3","workspace_roots":["/p"],"tool_name":"Shell","tool_input":{"command":"npm test"},"tool_output":"GEHEIM"}' \
    '.hook_event_name == "PreToolUse" and .session_id == "c" and .cwd == "/p" and .tool_input.command == "npm test" and (tostring | contains("GEHEIM") | not)'
check "Grok Build: fertig" grok '{"hook_event_name":"stop","conversation_id":"c","status":"completed"}' '.hook_event_name == "Stop"'
check "Grok Build: abgebrochen" grok '{"hook_event_name":"stop","conversation_id":"c","status":"aborted"}' '.hook_event_name == "SessionEnd"'
check "Grok Build: Fehler braucht dich" grok '{"hook_event_name":"stop","conversation_id":"c","status":"error"}' '.hook_event_name == "Notification" and .message != ""'
check "Antigravity: Befehl" antigravity \
    '{"hookEventName":"PreToolUse","conversationId":"u","rootConversationId":"r","workspacePaths":["/p"],"lastUserInput":"GEHEIM","toolCall":{"name":"run_command","args":{"CommandLine":"npm test","toolSummary":"Tests"}}}' \
    '.session_id == "r" and .cwd == "/p" and .tool_input == {command: "npm test", description: "Tests"} and (tostring | contains("GEHEIM") | not)'
check "Antigravity: Frage" antigravity \
    '{"hookEventName":"PreToolUse","conversationId":"r","toolCall":{"name":"ask_question","args":{"questions":[{"question":"Wie?","options":["A","B"],"is_multi_select":true}]}}}' \
    '.hook_event_name == "PermissionRequest" and .tool_input.questions[0].multiSelect'
check "Antigravity: fertig" antigravity \
    '{"hookEventName":"Stop","conversationId":"r","rootConversationId":"r","terminationReason":"NO_TOOL_CALL","error":"","fullyIdle":true}' '.hook_event_name == "Stop"'
check "Antigravity: Hintergrund läuft noch" antigravity \
    '{"hookEventName":"Stop","conversationId":"r","terminationReason":"NO_TOOL_CALL","fullyIdle":false}' '.hook_event_name == "PreToolUse"'
check "Antigravity: Unteragent fertig zählt nicht" antigravity \
    '{"hookEventName":"Stop","conversationId":"u","rootConversationId":"r","terminationReason":"NO_TOOL_CALL","fullyIdle":true}' '. == null'
exit $bad
