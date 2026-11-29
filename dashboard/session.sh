#!/bin/sh
# Sitzung auf dem Tablet: Menü anzeigen, Auswahl lesen, Spiel starten, danach Menü neu öffnen.
# Wird vom .desktop-Eintrag (oder per SSH) gestartet. Das Menü schreibt ~/.vita/menu/.launch
# und beendet sich; erst dann läuft das Spiel. So teilen sich beide nie Fenster oder GPU-Speicher.
set -u
MENU=${VITA_MENU_DIR:-$HOME/vita/menu}
GAMES=${VITA_GAMES:-$HOME/vita/games}
RUN=$HOME/vita/rt32/run32
REQ=$MENU/.launch
export DISPLAY=${DISPLAY:-:0} XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
export PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1
export PANVK_DEBUG=linear
mkdir -p "$MENU"
: > "$MENU/menu.log"

# Tablet und Spiele immer im Querformat (xrandr kennt nur 1200x1920, gedreht 1920x1200).
if command -v xrandr >/dev/null 2>&1; then
  out=$(xrandr --query 2>/dev/null | awk '/ connected/{print $1; exit}')
  if [ -n "$out" ]; then
    xrandr --output "$out" --rotate left >>"$MENU/menu.log" 2>&1 || echo "[session] xrandr Drehung fehlgeschlagen" >>"$MENU/menu.log"
  fi
fi

# xrandr dreht nur das Bild, nicht den Touchscreen: libinput muss die Eingabe
# ebenfalls um 90° drehen, sonst tippt man neben die Kacheln.
if xrandr --query 2>/dev/null | grep -q ' left ' && command -v xinput >/dev/null 2>&1; then
  touch=$(xinput list --short 2>/dev/null | awk -F'id=' '/slave[[:space:]]+pointer/ && !/XTEST/ {split($2,a," "); print a[1]; exit}')
  if [ -n "$touch" ]; then
    if xinput list-props "$touch" 2>/dev/null | grep -q 'libinput Rotation Angle ('; then
      xinput set-prop "$touch" 'libinput Rotation Angle' 90 >>"$MENU/menu.log" 2>&1 || \
        echo "[session] Touch-Rotation fehlgeschlagen" >>"$MENU/menu.log"
    else
      # Fallback ohne libinput: CTM für 90°, mit dem Seitenverhältnis der Drehung.
      wh=$(xrandr --query 2>/dev/null | awk '/ connected/{print $3; exit}')   # z. B. 1920x1200
      nw=${wh%x*}; nh=${wh#*x}
      tx=$(awk -v h="$nh" -v w="$nw" 'BEGIN { if (w > 0) printf "%.6f", h / w; else print 1 }')
      xinput set-prop "$touch" 'Coordinate Transformation Matrix' 0 -1 "$tx" 1 0 0 0 0 1 >>"$MENU/menu.log" 2>&1 || true
    fi
  fi
fi

while :; do
  rm -f "$REQ"
  "$RUN" "$MENU/vita-dashboard" >>"$MENU/menu.log" 2>&1
  mrc=$?
  [ -f "$REQ" ] || { echo "[session] Menü beendet (rc=$mrc)" >>"$MENU/menu.log"; break; }

  id=; mode=
  IFS=' ' read -r id mode extra < "$REQ" || { echo "[session] leere Anfrage" >>"$MENU/menu.log"; break; }
  rm -f "$REQ"
  [ -n "$id" ] || break
  case "$mode" in
    native) script=start-native.sh ;;
    recomp) script=start.sh ;;
    *) echo "[session] unbekannter Modus: $mode" >>"$MENU/menu.log"; continue ;;
  esac
  G=$GAMES/$id
  if [ ! -x "$G/$script" ]; then
    echo "[session] fehlt: $G/$script" >>"$MENU/menu.log"
    continue
  fi
  echo "[session] Starte $id ($script)" >>"$MENU/menu.log"
  # Keine relative Mausfalle: der Touch-Exit muss den Zeiger erreichen können.
  RECOMP_SETTINGS_SHARED=$MENU/settings.ini RECOMP_RAW_LOOK=0 \
    sh -c 'cd "$1" && exec "./$2"' sh "$G" "$script" >"$MENU/last-game.log" 2>&1 &
  game=$!
  # Touch-Exit oben rechts (und F12/Esc), falls das Spiel den ganzen Bildschirm hält.
  "$RUN" "$MENU/vita-guard" "$game" >>"$MENU/menu.log" 2>&1 &
  guard=$!
  wait "$game"; rc=$?
  kill "$guard" 2>/dev/null || true
  wait "$guard" 2>/dev/null || true
  echo "[session] $id Ende (rc=$rc)" >>"$MENU/menu.log"
  tail -n 12 "$MENU/last-game.log" >>"$MENU/menu.log"
done
