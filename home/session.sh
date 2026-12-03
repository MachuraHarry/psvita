#!/bin/sh
# Phoenix-Sitzung auf dem Tablet: Dashboard zeigen -> Startanfrage lesen -> Spiel starten -> Spielzeit und Ergebnis
# festhalten -> Dashboard wieder öffnen. Dashboard und Spiel laufen nie gleichzeitig (Speicher, GPU).
#
#   ~/vita/home/session.sh            (vom .desktop-Eintrag oder Autostart; per SSH mit DISPLAY=:0)
# Dateien in ~/vita/home: .launch (Anfrage des Dashboards), playtime.log ("<id> <sekunden>" je Lauf),
# last-run (id, Exit-Code, Protokollende des letzten Laufs), session.log
set -u
H=$HOME/vita/home
GAMES=$HOME/vita/games
DASH=${PHOENIX_HOME_BIN:-${NATIV_HOME_BIN:-/data/vita/src/phoenix-home/build/phoenix-home}}
# Notbremse neben dem Spiel: Guide 3 s halten oder F12 (kein Fenster; ersetzt das Touch-Kreuz vita-guard)
WATCHDOG=${PHOENIX_WATCHDOG_BIN:-${NATIV_WATCHDOG_BIN:-$(dirname "$DASH")/phoenix-watchdog}}
# Vorhang über den Übergängen (phoenix-curtain): Fensterwechsel und Bildschirmdrehung bleiben unsichtbar
CURTAIN=${PHOENIX_CURTAIN_BIN:-${NATIV_CURTAIN_BIN:-$(dirname "$DASH")/phoenix-curtain}}
CREADY=/tmp/phoenix-curtain.ready CSTOP=/tmp/phoenix-curtain.stop
WM=${PHOENIX_WM_BIN:-${NATIV_WM_BIN:-$(dirname "$DASH")/phoenix-wm}}   # Fenstermanager der Sitzung (phoenix-wm --hold 1|0)
GREADY=/tmp/phoenix-game.ready   # legt die Runtime nach den ersten Bildern des Spiels an (RECOMP_READY_FILE)
curtain_up() {   # Vorhang sicherstellen (das Dashboard öffnet ihn beim Spielstart selbst), warten, bis er steht, und
                 # "Halten" im Fenstermanager: neue Fenster (Spiel, Dashboard) entstehen unter ihm; er nimmt es beim Gehen weg
  if ! pgrep -x phoenix-curtain >/dev/null && [ -x "$CURTAIN" ]; then
    rm -f "$CREADY"
    "$CURTAIN" --ready-file "$CREADY" --stop-file "$CSTOP" >/dev/null 2>&1 &
    n=0; while [ $n -lt 30 ] && [ ! -f "$CREADY" ]; do usleep 40000; n=$((n+1)); done
  fi
  [ -x "$WM" ] && "$WM" --hold 1
}
curtain_down() {   # Vorhang weg (er blendet ab und nimmt "Halten" weg); ohne Vorhang "Halten" direkt weg
  if pgrep -x phoenix-curtain >/dev/null; then : > "$CSTOP"; elif [ -x "$WM" ]; then "$WM" --hold 0; fi
}
export DISPLAY=${DISPLAY:-:0} XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
mkdir -p "$H"
# gemeinsame Spiel-Einstellungen: Vollbild ohne Fensterrahmen, Touch statt Maus (Nativ: RECOMP_SETTINGS_SHARED)
[ -f "$H/settings.ini" ] || printf '%s\n' '# Phoenix: Einstellungen für alle Spiele (runtime/core/settings.h)' 'fullscreen = 1' 'input_mode = auto' 'mouse_look = 0' 'touch_intro_shown = 1' > "$H/settings.ini"
grep -q '^fullscreen' "$H/settings.ini" || echo 'fullscreen = 1' >> "$H/settings.ini"
# Bumper = Vita L/R, Trigger = Touch-Cursor (Steam Controller und Handy-Gamepad: die Schultertasten sitzen wie bei der Vita)
grep -q '^shoulder_buttons' "$H/settings.ini" || echo 'shoulder_buttons = bumpers' >> "$H/settings.ini"
# Vorgaben der Konsole für die Mali-G71 (Einstellungen > Spiele ändert sie): kein FXAA, keine Anisotropie
grep -q '^post_aa' "$H/settings.ini" || echo 'post_aa = 0' >> "$H/settings.ini"
grep -q '^anisotropy' "$H/settings.ini" || echo 'anisotropy = 1' >> "$H/settings.ini"
export RECOMP_SETTINGS_SHARED=$H/settings.ini
# Konsole: das schlanke deutsche Spielmenü der Runtime (Guide, Back+Start oder Finger in der oberen rechten Ecke:
# Fortsetzen / Spiel beenden) statt Menüleiste und Reitern, in derselben Schrift wie das Dashboard
export RECOMP_CONSOLE_MENU=1
[ -f /data/vita/src/phoenix-home/assets/fonts/NotoSans-Medium.ttf ] && export RECOMP_UI_FONT=/data/vita/src/phoenix-home/assets/fonts/NotoSans-Medium.ttf
log() { echo "[$(date +%H:%M:%S)] $*" >> "$H/session.log"; }
PAUSE=/tmp/auto-rotate-$(id -u).pause   # (auto-rotate.sh dreht nichts, solange sie da ist)
rm -f "$PAUSE" /tmp/phoenix-game-rotate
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
  # Phoenix-Sitzung: X steht ohnehin hochkant (auto-rotate.sh --self), die Lage kommt aus /tmp/phoenix-orientation -- kein
  # Modeset. Steht X quer (XFCE-Desktop, ältere Sitzung), wird wie früher für die Dauer des Spiels auf hochkant gestellt.
  rot=$(xrandr --query 2>/dev/null | awk '$1 == "DSI-1" && $2 == "connected" { r = "normal"; for (k = 3; k <= NF; k++) { if ($k ~ /^\(/) break; if ($k ~ /^(left|right)$/) r = $k } print r; exit }')
  xrot=$rot
  if [ "$rot" = normal ]; then rot=$(cat /tmp/phoenix-orientation 2>/dev/null); case $rot in left|right) ;; *) rot=right ;; esac; fi
  case $rot in left|right)
    touch "$PAUSE"   # (auto-rotate meldet während des Spiels keine neue Lage: das Spiel dreht nur beim Start)
    echo "$rot" > /tmp/phoenix-game-rotate   # (Vorhang und phoenix-notify zeichnen passend gedreht)
    if [ "$xrot" != normal ]; then
      xrandr --output DSI-1 --rotate normal
      xinput set-prop "pointer:fts1ba90a" "Coordinate Transformation Matrix" 1 0 0 0 1 0 0 0 1 2>/dev/null
    fi
    export RECOMP_WINDOW_ROTATE=$rot
    log "Drehung $rot: das Spiel dreht selbst (X $xrot)" ;;
  esac
  echo "$id" > "$H/last-game.id"   # (das Dashboard zeigt last-game.log nur beim Spiel, zu dem es gehört)
  t0=$(date +%s)
  # Entwicklermodus (~/vita/home/devmode): Spielmenü mit Schalter für die Leistungsanzeige, Systemwerte in der Anzeige;
  # ist die Leistungsanzeige an (~/vita/home/perf-overlay), läuft sie vom Start an (RECOMP_OSD=2, core/metrics.c)
  if [ -f "$H/devmode" ]; then
    export RECOMP_CONSOLE_DEV=1 RECOMP_OSD_SYSTEM=1
    if [ -f "$H/perf-overlay" ]; then export RECOMP_OSD=2; else unset RECOMP_OSD; fi
  else
    unset RECOMP_CONSOLE_DEV RECOMP_OSD_SYSTEM RECOMP_OSD
  fi   # (ohne RECOMP_OSD gilt "osd" aus settings.ini: Einstellungen > Spiele > Leistung > Leistungsanzeige im Spiel)
  rm -f "$GREADY"
  ( cd "$G" && RECOMP_READY_FILE=$GREADY exec "./$script" ) > "$H/last-game.log" 2>&1 &
  game=$!
  # Vorhang weg, sobald das Spiel seine ersten Bilder im Fenster hat (die Runtime legt $GREADY an, RECOMP_READY_FILE);
  # kommt die Datei nicht, 10 s nach "window: present mode". Endet das Spiel vorher, bleibt er für die Rückkehr stehen
  ( n=0; pm=0
    while [ $n -lt 600 ] && kill -0 "$game" 2>/dev/null && [ ! -f "$GREADY" ]; do
      [ $pm = 0 ] && grep -q "window: present mode" "$H/last-game.log" && pm=$n
      [ $pm != 0 ] && [ $((n - pm)) -ge 100 ] && break   # (ohne Bereit-Datei: 10 s nach der Swapchain)
      usleep 100000; n=$((n+1))
    done
    kill -0 "$game" 2>/dev/null && curtain_down ) &
  watcher=$!
  guard=
  if [ -x "$WATCHDOG" ]; then "$WATCHDOG" "$game" >> "$H/session.log" 2>&1 & guard=$!; fi
  wait "$game"; rc=$?
  [ -n "$guard" ] && { kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null; }
  kill "$watcher" 2>/dev/null
  curtain_up   # sofort der Vorhang (kein Blick auf den Hintergrund); das Dashboard nimmt ihn nach seinem ersten Bild weg
  t1=$(date +%s)
  case $xrot in left|right)   # (nur wenn X vorher quer stand) Drehung zurück, auto-rotate übernimmt danach wieder
    xrandr --output DSI-1 --rotate "$xrot"
    if [ "$xrot" = left ]; then m="0 -1 1 1 0 0 0 0 1"; else m="0 1 0 -1 0 1 0 0 1"; fi
    xinput set-prop "pointer:fts1ba90a" "Coordinate Transformation Matrix" $m 2>/dev/null ;;
  esac
  rm -f /tmp/phoenix-game-rotate
  unset RECOMP_WINDOW_ROTATE
  rm -f "$PAUSE"
  log "Ende $id (Exit $rc, $((t1 - t0)) s)"
  echo "$id $((t1 - t0))" >> "$H/playtime.log"
  { echo "$id"; echo "$rc"; tail -n 12 "$H/last-game.log"; } > "$H/last-run"
done
