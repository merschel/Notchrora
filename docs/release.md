# Release veröffentlichen

Ein Tag auf `main` genügt. GitHub baut daraus die App, prüft sie mit dem Selbsttest, signiert sie und legt einen **Entwurf** an. Sichtbar wird er erst, wenn du ihn veröffentlichst.

```bash
git switch main && git pull && git tag v1.1 && git push origin v1.1
```

Danach unter „Releases“ den Entwurf öffnen, den Text durchsehen, die App einmal herunterladen und starten, dann „Publish release“.

- Der Tag heißt `v1.2` oder `v1.2.3` und liegt auf `main`, sonst bricht die Pipeline ab.
- Die Versionsnummer der App kommt aus dem letzten Tag (`build.sh`), ohne Tag ist es 1.0. Nirgends sonst eintragen.
- Probelauf ohne Release: Actions → Release → „Run workflow“. Die App liegt danach 14 Tage beim Lauf. Sie ist nur ad hoc signiert, also nicht weitergeben.

## Einmalig: das Zertifikat

macOS merkt sich Freigaben (Kalender, Bedienungshilfen …) zusammen mit dem Zertifikat. Alle Releases brauchen deshalb dasselbe, sonst fragt jedes Update alles neu ab. Ohne Zertifikat entsteht kein Release.

1. `scripts/release-zertifikat.sh ~/notchbeacon-zertifikat`
2. Auf GitHub unter Settings → Secrets and variables → Actions zwei Secrets anlegen, `RELEASE_P12` und `RELEASE_P12_PASSWORD`, jeweils mit dem Inhalt der gleichnamigen Datei. Kopieren geht mit `pbcopy < ~/notchbeacon-zertifikat/RELEASE_P12`.
3. Den Ordner sicher verwahren, zum Beispiel im Passwort-Manager, und vom Mac löschen. GitHub zeigt Secrets nie wieder an. Geht das Zertifikat verloren, müssen alle Nutzer ihre Freigaben neu erteilen.

Es ist nicht das Zertifikat aus `install.sh`; das bleibt auf dem jeweiligen Mac. Wer von einer selbst gebauten App auf ein Release wechselt oder umgekehrt, erteilt die Freigaben deshalb einmal neu.

## Was fehlt

Die App ist nicht von Apple beglaubigt (notarisiert). Dafür braucht es ein kostenpflichtiges Apple-Entwicklerkonto. Bis dahin blockiert macOS den ersten Start, und man erlaubt ihn unter Datenschutz & Sicherheit mit „Dennoch öffnen“. Gebaut wird nur für Apple-Chips.
