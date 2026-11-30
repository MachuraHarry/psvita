#!/bin/sh
# auto-rotate.sh: dreht Display (DSI-1) und Touchscreen (fts1ba90a) nach dem Lagesensor (lis2ds12) des SM-T510.
# Läuft als Dienst der X-Sitzung (Autostart: ~/.config/autostart/auto-rotate.desktop), nur eine Instanz.
#
#   ~/.config/phoenix-rotation   (eine Zeile; ohne Datei: landscape; alte Datei nativ-rotation wird gelesen)
#     landscape   automatisch, nur die beiden Querformat-Lagen (Dashboard und Spiele brauchen Querformat)
#     auto        automatisch, alle vier Lagen
#     left | right | normal | inverted   fest
#   auto-rotate.sh --self      X nicht drehen (bleibt hochkant), nur die Lage melden: /tmp/phoenix-orientation (left/right).
#                              Das Dashboard und die Spiele drehen ihr Bild selbst; die Touch-Matrix bleibt die Einheitsmatrix.
#                              (die Phoenix-Sitzung; kombinierbar mit --once/--status)
#   auto-rotate.sh --once      die aktuelle Lage einmal anwenden und beenden
#   auto-rotate.sh --status    Sensorwerte und erkannte Lage anzeigen
#   /tmp/auto-rotate-<uid>.pause vorhanden: nichts drehen (ein Spiel dreht sein Bild selbst, RECOMP_WINDOW_ROTATE)
#
# Das Display steht nach dem Start auf "normal" (Hochformat 1200x1920); der Touchscreen meldet immer
# Hochformat-Koordinaten, daher braucht jede Drehung auch ihre Coordinate Transformation Matrix.
export DISPLAY=${DISPLAY:-:0}
SELF=0; [ "${1:-}" = --self ] && { SELF=1; shift; }
ORIENT=/tmp/phoenix-orientation
OUT=DSI-1
TOUCH="pointer:fts1ba90a"
if [ -r "$HOME/.config/phoenix-rotation" ]; then CONF=$HOME/.config/phoenix-rotation
elif [ -r "$HOME/.config/nativ-rotation" ]; then CONF=$HOME/.config/nativ-rotation
else CONF=$HOME/.config/phoenix-rotation; fi
LOCK=/tmp/auto-rotate-$(id -u).pid   # (fester Ort: per SSH und per Autostart gestartet dieselbe Sperre)

acc=
for d in /sys/bus/iio/devices/iio:device*; do
	[ -r "$d/in_accel_x_raw" ] && { acc=$d; break; }
done

mode() { m=$(head -n1 "$CONF" 2>/dev/null | tr -d ' \t\r'); echo "${m:-landscape}"; }

current() {
	if [ $SELF = 1 ]; then o=$(cat "$ORIENT" 2>/dev/null); echo "${o:-right}"; return; fi
	xrandr --query 2>/dev/null | awk -v o="$OUT" '$1 == o && $2 == "connected" { r = "normal"; for (k = 3; k <= NF; k++) { if ($k ~ /^\(/) break; if ($k ~ /^(left|right|inverted)$/) r = $k } print r; exit }'
}

# Lage aus dem Sensor: die Rohwerte durch die Mount-Matrix des Geräts (in Gerätekoordinaten), dann wie
# iio-sensor-proxy: die größere waagrechte Achse entscheidet, ihr Vorzeichen die Richtung. Flach (die
# Schwerkraft fast nur auf z) oder unentschieden: leer -- die Drehung bleibt.
sense() {
	[ -n "$acc" ] || return
	rx=$(cat "$acc/in_accel_x_raw") ry=$(cat "$acc/in_accel_y_raw") rz=$(cat "$acc/in_accel_z_raw")
	set -- $(tr ',;' '  ' < "$acc/mount_matrix" 2>/dev/null)
	[ $# -eq 9 ] || set -- 1 0 0 0 1 0 0 0 1
	x=$(( $1 * rx + $2 * ry + $3 * rz )); y=$(( $4 * rx + $5 * ry + $6 * rz )); z=$(( $7 * rx + $8 * ry + $9 * rz ))
	ax=${x#-} ay=${y#-} az=${z#-}
	# geneigt genug: die waagrechte Komponente mindestens 60 % von z (gut 30 Grad aus der Waagrechten)
	[ $(( (ax > ay ? ax : ay) * 10 )) -ge $(( az * 6 )) ] || return
	if [ $(( ay * 10 )) -ge $(( ax * 13 )) ]; then
		[ "$y" -lt 0 ] && echo normal || echo inverted
	elif [ $(( ax * 10 )) -ge $(( ay * 13 )) ]; then
		[ "$x" -lt 0 ] && echo right || echo left
	fi
}

touch_matrix() {
	[ $SELF = 1 ] && { echo "1 0 0 0 1 0 0 0 1"; return; }   # (X ungedreht: Touch ohne Umrechnung, die Anwendung dreht)
	case $1 in
		left)     echo "0 -1 1 1 0 0 0 0 1" ;;
		right)    echo "0 1 0 -1 0 1 0 0 1" ;;
		inverted) echo "-1 0 1 0 -1 1 0 0 1" ;;
		*)        echo "1 0 0 0 1 0 0 0 1" ;;
	esac
}

apply() {
	if [ $SELF = 1 ]; then   # nur melden: das Dashboard (DisplayControl) und der Vorhang lesen die Datei, Spiele beim Start
		case $1 in left|right) ;; *) return ;; esac
		[ "$(cat "$ORIENT" 2>/dev/null)" = "$1" ] || { echo "$1" > "$ORIENT.neu" && mv "$ORIENT.neu" "$ORIENT"; echo "auto-rotate: $1 (selbst gedreht)"; }
		xinput set-prop "$TOUCH" "Coordinate Transformation Matrix" $(touch_matrix "$1") 2>/dev/null
		return
	fi
	[ "$(current)" = "$1" ] || xrandr --output "$OUT" --rotate "$1"
	xinput set-prop "$TOUCH" "Coordinate Transformation Matrix" $(touch_matrix "$1") 2>/dev/null
	echo "auto-rotate: $1"
}

# die gewünschte Lage für den Modus: fest, oder aus dem Sensor (landscape: nur left/right; im Hochformat
# gehalten oder flach bleibt es bei der jetzigen Querformat-Lage, beim ersten Mal left)
want() {
	m=$(mode); s=$(sense); c=$(current)
	[ $SELF = 1 ] && case $m in normal|inverted|auto) m=landscape ;; esac   # (selbst gedreht: nur die Querformat-Lagen)
	case $m in
		left|right|normal|inverted) echo "$m" ;;
		auto) echo "${s:-$c}" ;;
		*) case $s in left|right) echo "$s" ;; *) case $c in left|right) echo "$c" ;; *) echo left ;; esac ;; esac ;;
	esac
}

i=0; while [ $i -lt 30 ] && ! xrandr --query >/dev/null 2>&1; do i=$((i+1)); sleep 1; done

case $1 in
	--status) echo "Sensor: ${acc:-keiner}  Modus: $(mode)  Display: $(current)  Sensor sagt: $(sense)  gewünscht: $(want)"; exit 0 ;;
	--once) apply "$(want)"; exit 0 ;;
esac

if [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK")" 2>/dev/null; then echo "auto-rotate läuft schon (pid $(cat "$LOCK"))"; exit 0; fi
echo $$ > "$LOCK"; trap 'rm -f "$LOCK"' EXIT; trap 'exit 0' INT TERM   # (ein TERM-Handler ersetzt das Beenden: ausdrücklich exit)

sleep 2   # (xfsettingsd setzt beim Anmelden seine Display-Einstellung zuerst)
last=$(want); apply "$last"
same=0; tick=0
PAUSE=/tmp/auto-rotate-$(id -u).pause   # (home/session.sh legt sie an, solange ein Spiel selbst dreht: X bleibt dann ungedreht)
gone=0
while sleep 0.5; do
	# ohne X-Server (die Sitzung ist vorbei, LightDM neu gestartet) beenden: sonst hielte der Dienst die Sperre und die nächste
	# Sitzung bekäme keinen eigenen
	if xrandr --query >/dev/null 2>&1; then gone=0; else gone=$((gone+1)); [ $gone -ge 10 ] && { echo "auto-rotate: kein X-Server mehr, Ende"; exit 0; }; continue; fi
	[ -f "$PAUSE" ] && { same=0; continue; }
	w=$(want)
	if [ "$w" != "$(current)" ]; then
		# erst nach einer stabilen Sekunde drehen (kein Flackern beim Bewegen)
		if [ "$w" = "$last" ]; then same=$((same+1)); else same=0; last=$w; fi
		[ $same -ge 2 ] && { apply "$w"; same=0; }
	else
		same=0; last=$w
	fi
	# alle 10 s die Touch-Matrix nachziehen (ein neu erkanntes Eingabegerät beginnt ohne)
	tick=$((tick+1)); [ $((tick % 20)) -eq 0 ] && xinput set-prop "$TOUCH" "Coordinate Transformation Matrix" $(touch_matrix "$(current)") 2>/dev/null
done
