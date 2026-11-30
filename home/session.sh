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
# Vorhang über den Übergängen (nativ-curtain): Fensterwechsel und Bildschirmdrehung bleiben unsichtbar
CURTAIN=${NATIV_CURTAIN_BIN:-$(dirname "$DASH")/nativ-curtain}
CREADY=/tmp/nativ-curtain.ready CSTOP=/tmp/nativ-curtain.stop
curtain_up() {   # Vorhang sicherstellen (das Dashboard öffnet ihn beim Spielstart selbst) und warten, bis er steht
  pgrep -x nativ-curtain >/dev/null && return
  [ -x "$CURTAIN" ] || return
  rm -f "$CREADY"
  "$CURTAIN" --ready-file "$CREADY" --stop-file "$CSTOP" >/dev/null 2>&1 &
  n=0; while [ $n -lt 30 ] && [ ! -f "$CREADY" ]; do usleep 40000; n=$((n+1)); done
}
export DISPLAY=${DISPLAY:-:0} XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
mkdir -p "$H"
# gemeinsame Spiel-Einstellungen: Vollbild ohne Fensterrahmen, Touch statt Maus (Nativ: RECOMP_SETTINGS_SHARED)
[ -f "$H/settings.ini" ] || printf '%s\n' '# NATIV: Einstellungen für alle Spiele (runtime/core/settings.h)' 'fullscreen = 1' 'input_mode = auto' 'mouse_look = 0' 'touch_intro_shown = 1' > "$H/settings.ini"
grep -q '^fullscreen' "$H/settings.ini" || echo 'fullscreen = 1' >> "$H/settings.ini"
# Bumper = Vita L/R, Trigger = Touch-Cursor (Steam Controller und Handy-Gamepad: die Schultertasten sitzen wie bei der Vita)
grep -q '^shoulder_buttons' "$H/settings.ini" || echo 'shoulder_buttons = bumpers' >> "$H/settings.ini"
export RECOMP_SETTINGS_SHARED=$H/settings.ini
log() { echo "[$(date +%H:%M:%S)] $*" >> "$H/session.log"; }
PAUSE=/tmp/auto-rotate-$(id -u).pause   # (auto-rotate.sh dreht nichts, solange sie da ist)
rm -f "$PAUSE" /tmp/nativ-game-rotate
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

  curtain_up
  log "Start $id ($script)"
  # Drehung: X bleibt während des Spiels ungedreht, das Spiel dreht sein Bild selbst (RECOMP_WINDOW_ROTATE) -- die
  # Drehung des X-Servers (glamor) kostete auf der Mali-G71 die halbe GPU (Rayman 15 -> 25-31 fps, 2026-11-29)
  rot=$(xrandr --query 2>/dev/null | awk '$1 == "DSI-1" && $2 == "connected" { r = "normal"; for (k = 3; k <= NF; k++) { if ($k ~ /^\(/) break; if ($k ~ /^(left|right)$/) r = $k } print r; exit }')
  case $rot in left|right)
    touch "$PAUSE"
    echo "$rot" > /tmp/nativ-game-rotate   # (vor dem Drehen: Vorhang und nativ-notify zeichnen dann passend gedreht)
    xrandr --output DSI-1 --rotate normal
    xinput set-prop "pointer:fts1ba90a" "Coordinate Transformation Matrix" 1 0 0 0 1 0 0 0 1 2>/dev/null
    export RECOMP_WINDOW_ROTATE=$rot VITA_ROTATE=$rot
    log "Drehung $rot: X ungedreht, das Spiel dreht selbst" ;;
  esac
  echo "$id" > "$H/last-game.id"   # (das Dashboard zeigt last-game.log nur beim Spiel, zu dem es gehört)
  t0=$(date +%s)
  ( cd "$G" && exec "./$script" ) > "$H/last-game.log" 2>&1 &
  game=$!
  # Vorhang weg, sobald das Spiel sein Fenster samt Swapchain hat (Zeile "window: present mode") und die ersten
  # Bilder ausgibt; endet das Spiel vorher, bleibt er für die Rückkehr stehen
  ( n=0; while [ $n -lt 600 ] && kill -0 "$game" 2>/dev/null && ! grep -q "window: present mode" "$H/last-game.log"; do usleep 100000; n=$((n+1)); done
    kill -0 "$game" 2>/dev/null && { usleep 900000; : > "$CSTOP"; } ) &
  watcher=$!
  guard=
  if [ -x "$GUARD" ] && [ -x "$RUN32" ]; then "$RUN32" "$GUARD" "$game" >> "$H/session.log" 2>&1 & guard=$!; fi
  wait "$game"; rc=$?
  [ -n "$guard" ] && { kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null; }
  kill "$watcher" 2>/dev/null
  curtain_up   # schwarz, bevor zurückgedreht wird; das Dashboard nimmt den Vorhang nach seinem ersten Bild weg
  t1=$(date +%s)
  case $rot in left|right)   # Drehung zurück (auto-rotate übernimmt danach wieder)
    xrandr --output DSI-1 --rotate "$rot"
    if [ "$rot" = left ]; then m="0 -1 1 1 0 0 0 0 1"; else m="0 1 0 -1 0 1 0 0 1"; fi
    xinput set-prop "pointer:fts1ba90a" "Coordinate Transformation Matrix" $m 2>/dev/null
    rm -f /tmp/nativ-game-rotate
    unset RECOMP_WINDOW_ROTATE VITA_ROTATE ;;
  esac
  rm -f "$PAUSE"
  log "Ende $id (Exit $rc, $((t1 - t0)) s)"
  echo "$id $((t1 - t0))" >> "$H/playtime.log"
  { echo "$id"; echo "$rc"; tail -n 12 "$H/last-game.log"; } > "$H/last-run"
done
