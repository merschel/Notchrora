#!/bin/sh
# Nimmt die laufende, installierte Notchbeacon-App am echten Bildschirm auf: je Zustand ein Standbild, dazu Filme der Bewegungen.
# Die Zustände stellt der Testtreiber „BeaconDrive“ ein (nur Testinhalte), aufgenommen wird mit scripts/live-werkzeug.swift.
# Kein Klick, keine Taste, keine zweite App. Am Ende, auch bei Abbruch, steht alles wieder wie vorher.
#
#   scripts/live.sh [Filter]          alle Zustände, oder nur die, deren Name den Filter enthält
#   LIVE_ZIEL=ordner scripts/live.sh  anderer Zielordner (Vorgabe: preview/live/teilbar im Haupt-Checkout)
#
# Zustände mit „bühne“ brauchen eine App mit Testbühne (Stage.swift). Fehlt sie, werden sie ausgelassen und genannt.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
haupt=$(dirname "$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)")
ziel="${LIVE_ZIEL:-$haupt/preview/live/teilbar}"; filter="${1:-}"
basis="$HOME/Library/Application Support/Notchbeacon"; ein="$basis/events"; aus="$basis/e2e"
w="$here/.build/live-werkzeug"
command -v jq >/dev/null || { echo "jq fehlt"; exit 2; }
pid=$(pgrep -x Notchbeacon | head -1); [ -n "$pid" ] || { echo "Notchbeacon läuft nicht"; exit 2; }
app=$(ps -o comm= -p "$pid")
mkdir -p "$ziel" "$here/.build"
[ "$w" -nt "$here/scripts/live-werkzeug.swift" ] || swiftc -O "$here/scripts/live-werkzeug.swift" -o "$w" || exit 2
buehne=nein; grep -aq "Insel ist gerade in Benutzung" "$app" && buehne=ja
mess="$ziel/messwerte.jsonl"; [ -n "$filter" ] || : > "$mess"
n=0; lauf=""; film=""; offen=""; fehlt=""; schlecht=0

sende() { f="$ein/live-$$-$(date +%s)-$((n = n + 1))"; printf '%s' "$1" > "$f.tmp" && mv "$f.tmp" "$f.json"; }
warte() { t=0; while [ ! -s "$1" ] && [ "$t" -lt "$2" ]; do sleep 0.05; t=$((t + 1)); done; [ -s "$1" ]; }
# shellcheck disable=SC2329  # läuft über trap
zurueck() {
  trap - EXIT INT TERM HUP
  [ -n "$film" ] && kill "$film" 2>/dev/null
  if [ -n "$lauf" ]; then sende '{"hook_event_name":"BeaconDrive","cancel":true}'; warte "$aus/$lauf/result.json" 400 || echo "Achtung: Lauf $lauf hat sich nicht beendet"; fi
  [ -n "$offen" ] && rm -f "$offen" "${offen%.*}.csv"
  [ -n "$schalter" ] && defaults delete local.notchbeacon.app testbefehle 2>/dev/null
}
# Testbefehle nur für diesen Lauf einschalten (ab Werk aus). Waren sie schon an, bleiben sie an.
schalter=""
[ "$(defaults read local.notchbeacon.app testbefehle 2>/dev/null)" = 1 ] || { schalter=1; defaults write local.notchbeacon.app testbefehle -bool true; sleep 1; }
trap zurueck EXIT; trap 'zurueck; exit 130' INT TERM HUP

lage=$("$w" lage)
printf '%s' "$lage" | jq -r '.bildschirme[0] | "Bildschirm: \(.name) \(.breite)×\(.hoehe) pt, Skalierung \(.skalierung)×, \(.hz) Hz"'
echo "App: $app, Testbühne: $buehne"
breite=$(printf '%s' "$lage" | jq '.bildschirme[0].breite'); hoehe=$(printf '%s' "$lage" | jq '.bildschirme[0].hoehe')

# Rahmen in Punkt, Ursprung oben links: Insel gemessen (die gemeldete Größe kann falsch sein, siehe Meldung unten), Pillen und Lippe aus ihren Fenstern (ohne Luft für den Schatten).
flaeche() { # art schritt.json
  [ "$1" = insel ] && { "$w" form; return; }
  jq -r --arg a "$1" --argjson b "$breite" --argjson h "$hoehe" '
    def f($n; $i): [.fenster[] | select(.fenster == $n and .sichtbar and (.inhalt | test($i)))][0].rahmen // empty | [.[0], $h - .[1] - .[3], .[2], .[3]];
    if $a == "unten" then [($b - 820) / 2, 31, 820, 439]
    elif $a == "gross" then [($b - 820) / 2, 0, 820, 470]
    elif $a == "nutzung" then f("UsagePanel"; "")
    elif $a == "termin" then f("EventPanel"; "")
    elif $a == "lippe" then (f("LipPanel"; "LipView") | [.[0] + 2, .[1], .[2] - 2, .[3]])
    else f("LipPanel"; "Morph") end | map(floor) | join(" ")' "$2"
}

# zustand name bühne|heute art rand film-sekunden schritte…   Der vorletzte Schritt lässt den Zustand zur Ruhe kommen,
# während des letzten (ein „wait“) wird aufgenommen; danach muss der Zustand noch derselbe sein, sonst wird das Bild verworfen.
zustand() {
  name=$1; braucht=$2; art=$3; rand=$4; sek=$5; shift 5
  case "$name" in *"$filter"*) ;; *) return ;; esac
  if [ "$braucht" = "bühne" ] && [ "$buehne" = nein ]; then fehlt="$fehlt $name"; return; fi
  versuch=1
  while [ "$versuch" -le 3 ]; do
    lauf="live-$name"; rm -rf "${aus:?}/$lauf"
    sende "$(printf '%s\n' "$@" | jq -Rn --arg r "$lauf" '{hook_event_name: "BeaconDrive", run: $r, steps: [inputs]}')"
    vor=$(printf '%s/%s/%02d.json' "$aus" "$lauf" $(($# - 1))); nach=$(printf '%s/%s/%02d.json' "$aus" "$lauf" $#)
    if [ "$sek" != 0 ]; then vor=$(printf '%s/%s/01.json' "$aus" "$lauf"); fi
    gut=nein
    if warte "$vor" 200 && [ ! -s "$aus/$lauf/result.json" ]; then
      r=$(flaeche "$art" "$vor")
      if [ -n "$r" ]; then
        # shellcheck disable=SC2086
        k=$("$w" ausschnitt $r "$rand" | jq -r '"\(.x) \(.y) \(.b) \(.h)"')
        if [ "$sek" = 0 ]; then
          offen="$ziel/$name.png"
          # shellcheck disable=SC2086
          echt=$("$w" bild $k "$offen" $r) && gut=ja
        else
          offen="$ziel/$name.mp4"; echt='{}'
          # shellcheck disable=SC2086
          "$w" film $k "$sek" "$offen" > /dev/null & film=$!
          wait "$film" && gut=ja; film=""
        fi
      fi
    fi
    warte "$aus/$lauf/result.json" 600 || { echo "✗ $name: Treiber antwortet nicht"; schlecht=1; return; }
    ende="$aus/$lauf/result.json"; lauf=""
    grund=$(jq -r '[(.abbruch // "" | select(. != "")), .fehler[]] | join("; ")' "$ende")
    z='.zustand | [.mode, .asks, .peek, .pill] | join("|")'
    [ "$sek" = 0 ] && [ "$gut" = ja ] && [ "$(jq -r "$z" "$vor")" != "$(jq -r "$z" "$nach" 2>/dev/null)" ] && grund="$grund Zustand hat sich während der Aufnahme geändert"
    if [ "$gut" = ja ] && [ -z "$grund" ]; then
      offen=""
      jq -cn --arg n "$name" --arg r "$r" --arg k "$k" --argjson e "$echt" --slurpfile s "$vor" '{name: $n, flaeche: $r, ausschnitt: $k, echtheit: $e, pille: $s[0].zustand.pill}' >> "$mess"
      p=$(jq -r .zustand.pill "$vor"); q=$(echo "$r" | awk '{print $3 "x" $4}')
      # Die schmalen Ohren oben zählen beim Messen nur teilweise mit, daher 10 pt Spielraum.
      [ "$art" = insel ] && echo "$p $q" | awk -F'[x ]' '{exit !($1 - $3 > 10 || $3 - $1 > 10 || $2 - $4 > 10 || $4 - $2 > 10)}' && echo "  Auffällig bei $name: Die App hält ihre Insel für $p, gezeichnet ist $q"
      echo "✓ $name  Fläche $r  Ausschnitt $k  $echt"; return
    fi
    [ -n "$offen" ] && rm -f "$offen" "${offen%.*}.csv"; offen=""
    echo "  $name, Versuch $versuch verworfen: ${grund:-keine Aufnahme}"; versuch=$((versuch + 1)); sleep 3
  done
  echo "✗ $name"; schlecht=1
}

# „unten“: Filme ohne Bühne zeigen den Streifen der kleinen Insel nicht, denn dort steht der Titel einer echten Session.
# Ohne Bühne möglich: Der Treiber schickt dieselben Hook-Meldungen wie Claude, mit Testsession „notchbeacon-e2e“.
zustand rueckfrage-freigabe  heute insel 24 0 "hover-out" "wait 0.5" "hook ask 1" "wait 1.6" "expect mode=peek asks=1" "wait 1.6"
zustand claude-braucht-dich  heute insel 24 0 "hover-out" "wait 0.5" "hook notification n1" "wait 1.6" "expect mode=peek asks=0" "wait 1.6"
zustand claude-fertig        heute insel 24 0 "hover-out" "wait 0.5" "hook ask f1" "wait 5.5" "hook stop f1" "wait 1.2" "expect mode=peek asks=0" "wait 1.6"
zustand lippe-zu-echt        heute lippe 24 0 "hover-out" "wait 0.5" "wait 1.6"
zustand film-rueckfrage      heute unten 0 4.5 "hover-out" "wait 0.8" "hook ask 2" "wait 5"

# Mit Testbühne: alles mit den Beispieldaten der Probebilder.
zustand insel-klein-ruhe     bühne insel 24 0 "stage compact-calm" "wait 1.5" "wait 1.6"
zustand insel-klein-arbeitet bühne insel 24 0 "stage compact-work" "wait 1.5" "wait 1.6"
zustand insel-gross-arbeitet bühne insel 24 0 "stage home-work" "wait 0.5" "show" "wait 1.8" "wait 1.6"
zustand insel-rueckfrage     bühne insel 24 0 "stage ask" "wait 0.5" "show" "wait 1.8" "wait 1.6"
zustand insel-fertig         bühne insel 24 0 "stage done" "wait 0.5" "show" "wait 1.2" "wait 1.6"
zustand insel-gelandet       bühne insel 24 0 "stage compact-work" "wait 0.5" "land" "wait 0.7" "wait 1.2"
zustand nutzung-79           bühne nutzung 10 0 "stage compact-calm usage=79,34,18" "wait 1.5" "wait 1.6"
zustand nutzung-95           bühne nutzung 10 0 "stage compact-calm usage=95,34,18" "wait 1.5" "wait 1.6"
zustand termin-pille         bühne termin 10 0 "stage compact-calm" "wait 1.5" "wait 1.6"
zustand lippe-zu             bühne lippe 24 0 "stage compact-calm" "wait 1.5" "wait 1.6"
zustand lippe-offen          bühne morph 0 0 "stage compact-calm" "wait 0.5" "lip open" "wait 1.5" "wait 1.6"
zustand film-oeffnen-schliessen bühne gross 0 4.5 "stage home-work" "wait 0.8" "show" "wait 1.6" "collapse-direct" "wait 2.6"
zustand film-ring-arbeitet   bühne gross 0 6 "stage home-work" "show" "wait 6.6"
zustand film-wellen          bühne nutzung 0 5 "stage compact-calm usage=79,34,18" "wait 5.6"

[ -n "$fehlt" ] && echo "Ausgelassen, die laufende App hat keine Testbühne:$fehlt"
exit $schlecht
