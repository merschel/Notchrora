# Mitmachen

Schön, dass du helfen willst. Fehlerberichte und Pull Requests sind auf Deutsch oder Englisch willkommen.

## Bauen und testen

Du brauchst macOS 26 und Apples Command Line Tools.

```bash
./build.sh --no-install            # baut nach build/Notchbeacon.app
.build/release/Notchbeacon --selftest    # Regeln, Abläufe, Hooks, Abstände
shellcheck ./*.sh scripts/*.sh     # Skripte (brew install shellcheck)
```

`./build.sh` ohne Zusatz ersetzt die installierte App und startet sie neu. Abläufe in der laufenden App prüft `scripts/e2e.sh`, was dabei abgedeckt ist, steht in [docs/e2e-matrix.md](docs/e2e-matrix.md).

## Bevor du etwas änderst

Lies den Abschnitt „Weiterbauen“ in der [CLAUDE.md](CLAUDE.md). Die Fallstricke dort sind alle echt vorgekommen.

- Zu einem Fehler gehört ein Fall im Selbsttest, der ohne die Korrektur scheitert.
- Texte in der Oberfläche sind deutsch und duzen.
- Ins Protokoll kommen keine Termin-, Projekt-, Datei- oder Kontonamen.
- Neue Verbindungen nach außen gehören in die Tabelle „Privacy“ der README.md und in „Datenschutz“ der README.de.md. Beide Fassungen sagen dasselbe.
- Bilder und Testdaten zeigen nie echte Termine, Namen oder Mitteilungen.

## Pull Requests

`main` ist geschützt, jede Änderung kommt über einen Pull Request. Ein Thema je Pull Request, mit einem Satz zum Warum. Ändert sich etwas Sichtbares, häng ein Probebild an (`Notchbeacon --snapshot <png> <modus> --notch`). Bei größeren Umbauten bitte zuerst ein Issue öffnen.
