#!/usr/bin/env bash
# tablet-bildschirm.sh: den Bildschirm des Tablets auf dem PC ansehen.
#
#   scripts/tablet-bildschirm.sh            live ansehen (Fenster auf dem PC, schließen mit q oder Esc)
#   scripts/tablet-bildschirm.sh foto       ein Bildschirmfoto -> tablet-<Zeit>.png im aktuellen Ordner
#   scripts/tablet-bildschirm.sh -ip 192.168.178.156 [foto]   andere IP (wird gemerkt)
#
# Das Tablet behält seit 2026-12-03 seine IP (feste WLAN-MAC in NetworkManager): 192.168.178.158. Ändert sie sich doch,
# mit -ip angeben; sie gilt dann auch für die nächsten Aufrufe (gespeichert in ~/.config/phoenix-tablet-ip).
# Weiter einstellbar: TABLET=user@<ip> (geht vor allem anderen), FPS=20, BREITE=960 (Breite des Bildes auf dem PC).
#
# Das Bild kommt direkt aus dem Bildspeicher des Displays (ffmpeg kmsgrab, braucht doas auf dem Tablet), nicht über
# X: x11grab lässt den X-Server jedes Bild aus dem GPU-Speicher zurücklesen und auf die GPU warten -- ein Spiel fiel
# dabei auf ~7 Bilder/s. So rechnet nur die CPU (MJPEG, verkleinert, ~1,5 Kerne, ~8 Mbit/s). Das Display steht
# immer hochkant (1200x1920), gedreht wird auf dem PC. Live braucht ffmpeg auf dem Tablet (das Skript fragt).
set -euo pipefail

IPDATEI=${XDG_CONFIG_HOME:-$HOME/.config}/phoenix-tablet-ip
hilfe() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; }

# -ip <adresse> darf vor oder nach foto stehen
ARGS=()
while [ $# -gt 0 ]; do
	case "$1" in
		-ip|--ip)
			[ -n "${2:-}" ] || { echo "-ip braucht eine Adresse, z. B. -ip 192.168.178.156" >&2; exit 1; }
			IP=$2; shift 2
			mkdir -p "$(dirname "$IPDATEI")"; echo "$IP" > "$IPDATEI" ;;
		-ip=*|--ip=*)
			IP=${1#*=}; shift
			mkdir -p "$(dirname "$IPDATEI")"; echo "$IP" > "$IPDATEI" ;;
		-h|--help|hilfe) hilfe; exit 0 ;;
		*) ARGS+=("$1"); shift ;;
	esac
done
set -- "${ARGS[@]+"${ARGS[@]}"}"
if [ -z "${IP:-}" ] && [ -s "$IPDATEI" ]; then IP=$(head -n1 "$IPDATEI"); fi
IP=${IP:-192.168.178.158}
TABLET=${TABLET:-user@$IP}
FPS=${FPS:-20}
BREITE=${BREITE:-960}
MODUS=${1:-live}
ZEIT=$(date +%Y%m%d-%H%M%S)
# Der SSH-Hostschlüssel hängt am festen Namen phoenix-tablet statt an der wechselnden IP (Eintrag in ~/.ssh/known_hosts).
# accept-new: beim ersten Mal (z. B. auf einem anderen PC) wird der Schlüssel gemerkt, ein später geänderter abgelehnt.
SSHOPT=(-o ConnectTimeout=5 -o HostKeyAlias=phoenix-tablet -o StrictHostKeyChecking=accept-new)
SSH=(ssh -o BatchMode=yes "${SSHOPT[@]}" "$TABLET")

if ! fehler=$("${SSH[@]}" true 2>&1); then
	if [[ $fehler == *"Host key verification failed"* || $fehler == *"HOST IDENTIFICATION HAS CHANGED"* ]]; then
		echo "Unter $TABLET antwortet ein Gerät mit anderem SSH-Schlüssel als bisher." >&2
		echo "Ist es das Tablet (z. B. neu aufgesetzt), den Schlüssel einmal übernehmen:" >&2
		echo "  ssh-keygen -R phoenix-tablet; ssh -o HostKeyAlias=phoenix-tablet $TABLET true" >&2
	elif [[ $fehler == *"Permission denied"* ]]; then
		echo "Das Tablet lässt diesen PC nicht ohne Passwort hinein. Einmal den Schlüssel hinterlegen:" >&2
		echo "  ssh-copy-id -o HostKeyAlias=phoenix-tablet $TABLET" >&2
	else
		echo "Tablet $TABLET nicht erreichbar (an, im WLAN? Neue IP? -> -ip <adresse>)" >&2
		echo "  ssh: ${fehler##*$'\n'}" >&2
	fi
	exit 1
fi

# Das Display des Tablets ist hochkant (1200x1920), man hält es quer: auf dem PC eine Vierteldrehung gegen den Uhrzeigersinn
DREH=(-vf transpose=2)
# Auf dem Tablet: die Display-Karte (nicht die GPU panfrost), daraus mit kmsgrab lesen. Läuft als root (doas).
KDEV='dev=; for c in /sys/class/drm/card[0-9]; do [ "$(basename "$(readlink -f $c/device/driver)")" = panfrost ] || { dev=/dev/dri/${c##*/}; break; }; done;
doas -n true 2>/dev/null || { echo "doas ohne Passwort fehlt auf dem Tablet" >&2; exit 3; };'
KMS="$KDEV exec doas -n ffmpeg -loglevel error -nostdin -f kmsgrab -device \$dev"

ffmpeg_auf_tablet() {
	"${SSH[@]}" 'command -v ffmpeg >/dev/null' && return 0
	echo "Auf dem Tablet fehlt ffmpeg."
	read -r -p "Jetzt installieren (doas apk add ffmpeg)? [j/N] " a
	[[ $a == [jJ]* ]] || exit 1
	ssh -t "${SSHOPT[@]}" "$TABLET" doas apk add ffmpeg
}

# Bildspeicher lesen, verkleinern, als Folge einzelner JPEG-Bilder nach stdout. (Die lange Seite wird BREITE Pixel.)
# Beim Wechsel zwischen Dashboard und Spiel bekommt das Display einen anderen Bildspeicher (anderes Format), kmsgrab
# steigt dann aus. Die Schleife auf dem Tablet startet ffmpeg sofort neu, in derselben Verbindung: die JPEG-Folge geht
# einfach weiter, das Fenster auf dem PC bleibt offen. Ist der PC weg, scheitert das echo nach stderr und die Schleife
# endet. Scheitert ffmpeg dreimal hintereinander gleich nach dem Start, gibt sie auf und zeigt den Fehler.
grab() {
	"${SSH[@]}" "$KDEV n=0; while :; do t=\$(date +%s);
		doas -n ffmpeg -loglevel error -nostdin -f kmsgrab -device \$dev -framerate $FPS -i - \
			-vf hwdownload,format=bgr0,scale=-2:$BREITE:flags=fast_bilinear -c:v mjpeg -q:v 5 -f mjpeg - 2>/tmp/phoenix-grab.err;
		if [ \$((\$(date +%s) - t)) -lt 2 ]; then n=\$((n + 1)); else n=0; fi;
		[ \$n -lt 3 ] || { echo 'kmsgrab startet nicht:' >&2; tail -n 3 /tmp/phoenix-grab.err >&2; exit 1; };
		echo '(Bild auf dem Tablet gewechselt, läuft weiter)' >&2 || exit 0;
		sleep 0.2; done"
}

GT=$(mktemp); PT=$(mktemp); trap 'rm -f "$GT" "$PT"' EXIT

case "$MODUS" in
	live)
		ffmpeg_auf_tablet
		command -v ffplay >/dev/null || { echo "ffplay fehlt auf dem PC (Paket ffmpeg)" >&2; exit 1; }
		echo "Live-Bild von $TABLET ($FPS Bilder/s). Fenster schließen mit q oder Esc."
		while :; do
			# Wer zuerst aufhört, entscheidet: endet der Strom vor ffplay (Drehung, Verbindung weg), neu verbinden;
			# endet ffplay zuerst (Fenster geschlossen), Schluss.
			{ grab || true; date +%s%N > "$GT"; } | { ffplay -loglevel fatal -autoexit -window_title "Tablet $TABLET" \
				-fflags nobuffer -flags low_delay -framedrop -f mjpeg -use_wallclock_as_timestamps 1 "${DREH[@]}" -i - || true; date +%s%N > "$PT"; }
			[ "$(cat "$GT")" -lt "$(cat "$PT")" ] || break
			echo "Übertragung abgebrochen: verbinde neu ..."
			sleep 1
			"${SSH[@]}" true 2>/dev/null || { echo "Tablet nicht mehr erreichbar." >&2; exit 1; }
		done
		;;
	foto)
		out=tablet-$ZEIT.png
		"${SSH[@]}" "$KMS -i - -frames:v 1 -vf hwdownload,format=bgr0,transpose=2 -f image2pipe -c:v png -" > "$out"
		echo "$PWD/$out"
		;;
	*)
		hilfe
		exit 1
		;;
esac
