#!/bin/sh
# Entfernt Notchrora: beendet die App, nimmt die Hooks aus Claude Code und den anderen Coding-KIs und löscht die App.
# Einstellungen, Protokoll und Mitschnitte bleiben liegen – die Pfade stehen am Ende.
# Meldungen in der Sprache des Macs: Deutsch oder Englisch. Von Hand: AURORA_LANG=de|en
case "${AURORA_LANG:-$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' "()\n' | cut -c1-2)}" in de) DE=1 ;; *) DE=0 ;; esac
t() { if [ "$DE" = 1 ]; then printf '%s\n' "$1"; else printf '%s\n' "$2"; fi; }
APP=/Applications/Notchrora.app
[ -d "$APP" ] && { osascript -e 'quit app "Notchrora"' 2>/dev/null || true; }
sleep 1
if [ -x "$APP/Contents/MacOS/Notchrora" ]; then
    # Alles in einem Aufruf: Eine ältere Notchrora-Fassung kennt nur den ersten Schalter und übergeht den Rest.
    "$APP/Contents/MacOS/Notchrora" --disconnect-claude --disconnect-codex --disconnect-copilot --disconnect-grok --disconnect-antigravity \
        || t "Hinweis: Hooks aus der oben genannten Datei bitte von Hand entfernen." "Note: please remove the hooks from the file named above by hand."
fi
rm -rf "$APP"
if [ "$DE" = 1 ]; then cat <<'TXT'
Notchrora ist entfernt. Liegen geblieben (bei Bedarf selbst löschen):
  ~/Library/Application Support/Notchrora      Hook-Skripte, Filterregeln, Spotify-Anmeldung
  ~/Library/Logs/Notchrora.log           Protokoll (dazu Notchrora.log.1)
  ~/.claude/settings.json.vor-notchrora        Sicherung von vor dem Verbinden
  ~/Documents/Notchrora Mitschnitte            deine Aufnahmen
  Einstellungen:  defaults delete local.notchrora.app
  Zertifikat „Notchrora Dev“ in der Schlüsselbundverwaltung (Anmeldung)
TXT
else cat <<'TXT'
Notchrora has been removed. Left in place (delete yourself if you like):
  ~/Library/Application Support/Notchrora      hook scripts, filter rules, Spotify sign-in
  ~/Library/Logs/Notchrora.log, Notchrora.log.1    log
  ~/.claude/settings.json.vor-notchrora        backup from before connecting
  ~/Documents/Notchrora Mitschnitte            your recordings
  Settings:  defaults delete local.notchrora.app
  Certificate “Notchrora Dev” in Keychain Access (login)
TXT
fi
