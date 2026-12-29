#!/bin/sh
# Spielt die Szenarien aus scripts/e2e-szenarien.json in der laufenden Notchbeacon-App ab (Testtreiber „BeaconDrive“)
# und prüft jede Erwartung. Ergebnisse: ~/Library/Application Support/Notchbeacon/e2e/<lauf>/ (JSON + Bild je Schritt).
# Aufruf: scripts/e2e.sh [Name-Filter]
set -u
here=$(cd "$(dirname "$0")" && pwd)
list="$here/e2e-szenarien.json"
base="$HOME/Library/Application Support/Notchbeacon"
ev="$base/events"; out="$base/e2e"
pgrep -xq Notchbeacon || { echo "Notchbeacon läuft nicht – erst ./build.sh"; exit 2; }
command -v jq >/dev/null || { echo "jq fehlt"; exit 2; }
filter="${1:-}"
# Testbefehle nur für diesen Lauf einschalten (ab Werk aus). Waren sie schon an, bleiben sie an.
if [ "$(defaults read local.notchbeacon.app testbefehle 2>/dev/null)" != 1 ]; then
  defaults write local.notchbeacon.app testbefehle -bool true
  sleep 1   # bis die laufende App den Wechsel sieht
  trap 'defaults delete local.notchbeacon.app testbefehle 2>/dev/null' EXIT
  trap 'exit 130' INT TERM HUP
fi
n=$(jq length "$list"); ok=0; bad=0; checks=0
mkdir -p "$out"; : > "$out/protokoll.txt"
i=0
while [ "$i" -lt "$n" ]; do
  item=$(jq -c ".[$i]" "$list"); i=$((i + 1))
  run=$(printf '%s' "$item" | jq -r .run)
  case "$run" in *"$filter"*) ;; *) continue ;; esac
  rm -f "$out/$run/result.json"
  # Wartezeit: Summe der wait-Schritte plus Luft.
  limit=$(printf '%s' "$item" | jq '[.steps[] | select(startswith("wait ")) | ltrimstr("wait ") | tonumber] | add // 0 | . + 10 | ceil')
  f="$ev/drive-$(date +%s)-$i"
  printf '%s' "$item" | jq -c '. + {hook_event_name: "BeaconDrive"}' > "$f.tmp" && mv "$f.tmp" "$f.json"
  t=0
  while [ ! -f "$out/$run/result.json" ] && [ "$t" -lt $((limit * 5)) ]; do sleep 0.2; t=$((t + 1)); done
  if [ ! -f "$out/$run/result.json" ]; then
    echo "✗ $run – kein Ergebnis nach ${limit}s" | tee -a "$out/protokoll.txt"; bad=$((bad + 1)); continue
  fi
  r="$out/$run/result.json"
  pass=$(jq .bestanden "$r"); fails=$(jq '.fehler | length' "$r"); checks=$((checks + pass + fails))
  if [ "$fails" -eq 0 ]; then
    echo "✓ $run ($pass Prüfungen)" | tee -a "$out/protokoll.txt"; ok=$((ok + 1))
  else
    echo "✗ $run" | tee -a "$out/protokoll.txt"; jq -r '.fehler[] | "    " + .' "$r" | tee -a "$out/protokoll.txt"; bad=$((bad + 1))
  fi
done
echo "Szenarien: $((ok + bad)), bestanden $ok, nicht bestanden $bad – $checks Einzelprüfungen" | tee -a "$out/protokoll.txt"
[ "$bad" -eq 0 ]
