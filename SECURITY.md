# Sicherheit

Notchbeacon liest Mitteilungen und Termine und beantwortet Freigaben für Claude Code. Fehler an diesen Stellen nehmen wir ernst.

**Bitte melde Sicherheitslücken nicht als öffentliches Issue**, sondern vertraulich über [Report a vulnerability](https://github.com/merschel/notchbeacon/security/advisories/new). Hilfreich sind die Version (Commit), die macOS-Version und die Schritte zum Nachstellen. Schick keine echten Termine, Mitteilungen oder Tokens mit.

Gepflegt wird der aktuelle Stand von `main`. Das Projekt ist ein Freizeitprojekt, feste Antwortzeiten gibt es nicht.

## Besonders interessant

- Befehle, die Notchbeacon in einer Freigabe unvollständig oder falsch anzeigt
- Prompts, Dateiinhalte oder Zugangsdaten in Ablage oder Protokoll
- Wege, wie ein anderes Benutzerkonto oder ein Gerät im Netz Notchbeacon steuern kann

## Bekannte Grenzen

- Programme, die unter deinem Benutzerkonto laufen, können Notchbeacons Ereignis-Ordner beschreiben. macOS trennt sie dort nicht voneinander. Ein solches Programm könnte auch eine wartende Freigabe oder Frage selbst beantworten, bei einer Frage nur mit einer der angebotenen Antworten. Es hat dann aber bereits Zugriff auf deinen Mac und deine Claude-Einstellungen.
- Die Risiko-Erkennung arbeitet mit Mustern und kann Befehle übersehen.
- Die App ist mit einem selbst erzeugten Zertifikat signiert und nicht von Apple beglaubigt. Deshalb wird sie auf deinem Mac gebaut und nicht als fertiger Download angeboten.
