#!/bin/sh
# NATIV-Sitzung auf dem Tablet: Dashboard zeigen -> Startanfrage lesen -> Spiel starten -> Spielzeit und Ergebnis
# festhalten -> Dashboard wieder öffnen. Dashboard und Spiel laufen nie gleichzeitig (Speicher, GPU).
#
#   ~/vita/home/session.sh            (vom .desktop-Eintrag oder Autostart; per SSH mit DISPLAY=:0)
# Dateien in ~/vita/home: .launch (Anfrage des Dashboards), playtime.log ("<id> <sekunden>" je Lauf),
# last-run (id, Exit-Code, Protokollende des letzten Laufs), session.log
set -u
H=$HOME/vita/home
GAMES=$HOME/vita/games
DASH=${NATIV_HOME_BIN:-/data/vita/src/nativ-home/build/nativ-home}
GUARD=$HOME/vita/menu/vita-guard          # Touch-Exit oben rechts (aus dem ersten Dashboard), 32 Bit
RUN32=$HOME/vita/rt32/run32
export DISPLAY=${DISPLAY:-:0} XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
mkdir -p "$H"
# gemeinsame Spiel-Einstellungen: Vollbild ohne Fensterrahmen, Touch statt Maus (Nativ: RECOMP_SETTINGS_SHARED)
[ -f "$H/settings.ini" ] || printf '%s\n' '# NATIV: Einstellungen für alle Spiele (runtime/core/settings.h)' 'fullscreen = 1' 'input_mode = auto' 'mouse_look = 0' 'touch_intro_shown = 1' > "$H/settings.ini"
grep -q '^fullscreen' "$H/settings.ini" || echo 'fullscreen = 1' >> "$H/settings.ini"
export RECOMP_SETTINGS_SHARED=$H/settings.ini
log() { echo "[$(date +%H:%M:%S)] $*" >> "$H/session.log"; }
: > "$H/session.log"

# nur eine Sitzung zur Zeit
LOCK=$H/.session.pid
if [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK")" 2>/dev/null; then echo "Sitzung läuft schon (PID $(cat "$LOCK"))"; exit 1; fi
echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT

while :; do
  rm -f "$H/.launch"
  log "Dashboard"
  "$DASH" >> "$H/session.log" 2>&1
  [ -f "$H/.launch" ] || { log "Dashboard beendet ohne Spielstart: Sitzung endet"; break; }
  read -r id < "$H/.launch"; rm -f "$H/.launch"
  G=$GAMES/$id
  if [ -x "$G/start-native.sh" ]; then script=start-native.sh
  elif [ -x "$G/start.sh" ]; then script=start.sh
  else log "kein Startskript in $G"; printf '%s\n%s\n%s\n' "$id" 127 "kein Startskript gefunden" > "$H/last-run"; continue; fi

  log "Start $id ($script)"
  t0=$(date +%s)
  ( cd "$G" && exec "./$script" ) > "$H/last-game.log" 2>&1 &
  game=$!
  guard=
  if [ -x "$GUARD" ] && [ -x "$RUN32" ]; then "$RUN32" "$GUARD" "$game" >> "$H/session.log" 2>&1 & guard=$!; fi
  wait "$game"; rc=$?
  [ -n "$guard" ] && { kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null; }
  t1=$(date +%s)
  log "Ende $id (Exit $rc, $((t1 - t0)) s)"
  echo "$id $((t1 - t0))" >> "$H/playtime.log"
  { echo "$id"; echo "$rc"; tail -n 12 "$H/last-game.log"; } > "$H/last-run"
done
