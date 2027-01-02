<h1 align="center">Notchrora</h1>

<p align="center">Eine Insel am Notch deines Macs. Sie zeigt, woran Claude Code arbeitet, wann der nächste Termin ist, welche Musik läuft und was andere Apps melden.</p>

<p align="center"><a href="README.md">English</a> · <b>Deutsch</b></p>

<p align="center"><img src="docs/bilder/ueberblick.webp" width="840" alt="Die aufgeklappte Insel: Musik, Wetter und nächster Termin oben, darunter eine Claude-Session bei Schritt 3 von 5 mit Nutzungsständen, unten zwei Mitteilungen"></p>

Notchrora sitzt oben in der Mitte des Bildschirms, am Notch des MacBooks oder als Pille auf einem externen Monitor. Ruht der Zeiger darauf, klappt die Insel auf. Die App spricht Deutsch, Englisch, Russisch und Türkisch und folgt der Sprache deines Macs, [weitere Sprachen](docs/translating.md) sind willkommen.

## Was Notchrora kann

- **Claude Code im Blick:** laufende Sessions mit Status, Fortschritt und Dauer, dazu die Nutzung der letzten fünf Stunden und der Woche. Am Notch verdeckt Notchrora nichts in der Menüleiste: Um ihn leuchtet ein Nordlicht, dessen Farbe zeigt, was Claude gerade tut, und das mit jedem fertigen Planschritt ein Stück weiter nach rechts wandert. Arbeiten mehrere Sessions zugleich, zeigen das weiße Punkte am linken Rand. Braucht Claude dich, wächst der Notch zur Seite und nennt den Grund.
- **Fragen aus der Insel beantworten:** Stellt Claude Code eine Frage mit einer Antwort, klickst du sie direkt an, auch wenn Claude gerade vorn ist. Im Chat erscheint sie erst mit „In Claude beantworten“ oder nach 45 Sekunden. „Später“ hält sie bis zu zehn Minuten in der kleinen Insel offen.
- **Freigaben aus der Insel:** erlauben oder ablehnen, ohne das Fenster zu wechseln. Bei riskanten Befehlen nennt Notchrora den Grund und sperrt das Tastenkürzel zum Erlauben.
- **Andere Coding-KIs:** Codex, GitHub Copilot in VS Code, Grok Build (früher Cursor) und Antigravity erscheinen auf Wunsch genauso. Was dabei geht, steht [weiter unten](#andere-coding-kis).
- **Kalender:** nächster Termin, Wochenübersicht, Erinnerungen, „Beitreten“ für Zoom, Teams und Meet. Auf Wunsch sagt Notchrora, wann du losgehen musst.
- **Mitteilungen:** spiegelt, was andere Apps melden (Mail, Slack, Chrome und andere). Ein Filter legt fest, was die Insel aufklappen darf.
- **Musik:** steuert Spotify von einer schmalen Lippe am rechten Bildschirmrand, auf Wunsch auch auf anderen Geräten im Haus. Oder das, was sonst gerade läuft, zum Beispiel YouTube Music im Browser (Einstellungen → Dock → „Musik kommt von“).
- **Unten am Bildschirm:** der nächste Termin in der linken und die Claude-Nutzung in der rechten Ecke, auf Wunsch neben dem Dock. Dazu eine Ablage für Dateien.
- **Zahlungen:** legt Claude eine geprüfte Rechnung bereit, zeigt die Insel den GiroCode zum Scannen mit der Banking-App. Notchrora zahlt nichts und schickt nichts weg.
- **Arbeitsplatz:** Fokus-Timer, Verlauf der Zwischenablage, Mitschnitt von Calls (nur Ton) mit Transkript auf dem Gerät.
- **To-dos:** deine Woche in Spalten, heute mit allen Angaben: Beschreibung, Links (ein Jira-Link zeigt die Ticketnummer), Dateien und Ordner, Deadline. Zieh ein To-do auf einen anderen Tag, übernimm, was von gestern übrig ist, oder gib es als neue Session an Claude. Am Tag einer Deadline meldet sich die Insel einmal. Die Liste liegt nur auf deinem Mac.
- **Kleinigkeiten:** Wetter, Besprechungsmodus.

<p align="center"><img src="docs/bilder/freigabe.webp" width="840" alt="Claude bittet um eine Freigabe: Das Nordlicht leuchtet golden, darunter stehen der Befehl npm test und die Knöpfe Ablehnen und Erlauben"></p>

## Voraussetzungen

- macOS 26 (Tahoe) oder neuer
- die Claude-App für den Mac mit dem Reiter „Code“ oder Claude Code im Terminal
- Apples Command Line Tools; fehlen sie, öffnet das Installationsskript den Dialog dafür

## Installieren

Am einfachsten über Claude. Im Reiter „Code“ der Claude-App einen Ordner wählen und schreiben:

> Installiere Notchrora aus dem Repo `merschel/notchrora` und führe mich durch die Einrichtung. Halte dich an die CLAUDE.md im Repo.

Von Hand:

```bash
git clone https://github.com/merschel/notchrora.git ~/Notchrora
~/Notchrora/install.sh
```

Das Skript prüft die Voraussetzungen, legt einmalig ein eigenes Signatur-Zertifikat an, baut die App nach `/Programme` und startet sie. Danach öffnet sich der Einrichtungsassistent.

## Einrichten

Alles ist freiwillig und lässt sich später nachholen: Zahnrad oben rechts in der offenen Insel → Hilfe → „Einrichtung erneut öffnen“.

| Schritt | Wozu | Was du tust |
|---|---|---|
| Claude verbinden | Sessions, Status und Freigaben in der Insel | ein Klick, danach Claude-Sessions neu starten |
| Weitere KIs | Codex, Copilot, Grok Build, Antigravity in der Insel | „Verbinden“ klicken, bei Codex danach die Hooks bestätigen |
| Kalender | Termine und Erinnerungen | „Vollzugriff erlauben“ im Dialog von macOS |
| Mitteilungen | Mitteilungen anderer Apps | Festplattenvollzugriff für Notchrora einschalten, Notchrora neu starten |
| Extras | Wetter-Ort, Farben | nach Geschmack |

Weitere Freigaben (Standort, Mikrofon, Systemaudio, Steuerung von Spotify) fragt macOS erst ab, wenn du die Funktion benutzt.

## Andere Coding-KIs

Notchrora hört überall auf die Hooks, die das Werkzeug selbst anbietet. Deshalb geht nicht bei jedem gleich viel:

| | arbeitet / fertig | braucht dich | Freigabe aus der Insel | Nutzungsstände |
|---|---|---|---|---|
| Claude Code | ja | ja | ja | ja |
| Codex (ChatGPT-App, Terminal, VS Code) | ja | bei Freigaben | ja | nein |
| GitHub Copilot (VS Code, Terminal) | ja | bei Fragen; bei Freigaben sicher nur im Terminal | nein | nein |
| Grok Build, früher Cursor | ja | nur bei Fehlern | nein | nein |
| Antigravity | ja | bei Fragen und Fehlern | nein | nein |

Codex fragt nach dem Verbinden einmal, ob es Notchroras Hooks vertrauen soll: in der ChatGPT-App unter Einstellungen → Hooks, im Terminal mit `/hooks`. Wartet dort eine Freigabe, erscheint sie zuerst in der Insel; nach 45 Sekunden ohne Antwort oder mit „In Codex ansehen“ fragt Codex selbst. Aufgaben in der Cloud laufen nicht auf deinem Mac und erscheinen deshalb nicht.

Die vier Anbindungen sind neu. Codex ist mit der ChatGPT-App getestet, die anderen drei folgen bisher nur der Dokumentation der Hersteller (Stand Dezember 2026).

## Datenschutz

Notchrora hat keinen eigenen Server, kein Konto und keine Nutzungsstatistik. Diese Funktionen sprechen mit der Außenwelt:

| Funktion | Wohin | Was |
|---|---|---|
| Wetter | Open-Meteo | der Ort, den du einträgst, und seine gerundeten Koordinaten |
| Losgehen | Apple Karten | Adresse des Termins und dein Standort |
| Route öffnen | Google Maps im Browser | Adresse des Termins, erst nach deinem Klick |
| Spotify-Geräte | Spotify | Anmeldung mit deiner eigenen Client-ID, Steuerbefehle |
| Cover | Bild-Server von Spotify | Abruf des Bildes zum laufenden Titel |
| Sonos | dein WLAN | Suche nach Lautsprechern, Steuerbefehle |
| Transkript | Apple | lädt einmalig das Sprachmodell, die Aufnahme bleibt auf dem Mac |
| Claude-Nutzung | Anthropic, über das installierte Claude Code | Abfrage deiner Nutzungsstände, läuft von selbst, sobald Claude Code da ist |
| Datei, Auftrag oder To-do an Claude | Claude-App | was du selbst übergibst |

Das liegt auf deinem Mac:

- `~/.claude/settings.json`: Beim Verbinden mit Claude kommen Hook-Einträge dazu. Vorher entsteht einmalig die Sicherung `settings.json.vor-notchrora`, fremde Einträge bleiben stehen.
- `~/Library/Application Support/Notchrora/todos.json`: deine To-dos, nur für deinen Benutzer lesbar.
- Ebenso, nur wenn du sie verbindest: `~/.codex/hooks.json`, `~/.copilot/hooks/notchrora.json`, `~/.cursor/hooks.json` und `~/.gemini/config/hooks.json`.
- `~/Library/Application Support/Notchrora/`: Hook-Skripte, kurzlebige Ereignisse, Filterregeln und die Spotify-Anmeldung (nur für dein Benutzerkonto lesbar). Prompts, Dateiinhalte und Ausgaben von Werkzeugen lassen die Hooks weg. Bei einer Freigabe steht dort kurz, was du erlauben sollst, also der Befehl oder die Angaben des Werkzeugs, bei einer Frage von Claude ihr Wortlaut und die Antworten zur Auswahl. Notchrora löscht diese Dateien, sobald es sie gelesen hat.
- `~/Claude/Notchrora/Zahlungen/`: offene Zahlungen als JSON-Dateien, nur wenn du sie dort ablegst oder ablegen lässt. „Erledigt“ verschiebt sie in den Papierkorb.
- `~/Library/Logs/Notchrora.log`: Protokoll ohne Termin-, Projekt- und Dateinamen, höchstens zweimal 1 MB.
- `~/Documents/Notchrora Mitschnitte/`: Aufnahmen und Transkripte, nur wenn du selbst aufnimmst.
- Anmelde-Schlüsselbund: das selbst erzeugte Zertifikat „Notchrora Dev“.

**Mitschnitte:** Nimm nur auf, wenn alle Beteiligten vorher zugestimmt haben. In Deutschland ist das heimliche Aufnehmen nicht öffentlicher Gespräche strafbar (§ 201 StGB).

## Gut zu wissen

Notchrora nutzt an drei Stellen Schnittstellen, die niemand zusichert: die Datenbank der Mitteilungszentrale, die Sitzungslinks der Claude-App und die Nutzungsabfrage von Claude Code. Ein Update von macOS oder Claude kann diese Funktionen vorübergehend lahmlegen. Die Risiko-Erkennung bei Freigaben ist eine Hilfe und ersetzt nicht den Blick auf den Befehl.

## Aktualisieren und entfernen

```bash
cd ~/Notchrora && git pull && ./install.sh
```

```bash
~/Notchrora/uninstall.sh
```

Das zweite Skript nimmt die Hooks aus Claude Code und den anderen Coding-KIs, löscht die App und nennt dir, was liegen bleibt.

## Mitmachen

Notchrora ist ein Swift Package mit AppKit und SwiftUI und wird ohne Xcode-Projekt gebaut. Wie du baust und testest, steht in [CONTRIBUTING.md](CONTRIBUTING.md) (auf Englisch), die Architektur und alle bekannten Fallstricke in [CLAUDE.md](CLAUDE.md). Fehlerberichte und Pull Requests bitte auf Englisch. Sicherheitslücken bitte vertraulich melden, siehe [SECURITY.md](SECURITY.md).

## Lizenz

Notchrora ist aus einem Projekt von Dennie Trost hervorgegangen und wird hier eigenständig weiterentwickelt. Es steht unter der [MIT-Lizenz](LICENSE). Die Schrift Geist steht unter der [SIL Open Font License](Resources/Geist-OFL.txt).

Notchrora ist ein unabhängiges Projekt und steht in keiner Verbindung zu Anthropic, Apple, Spotify, Sonos, Google, OpenAI, Microsoft, GitHub oder xAI. Alle Marken gehören ihren Inhabern.
