#!/usr/bin/env bash
# Bildschirm des Tablets auf den PC spiegeln, 60 fps, ~100 ms Verzögerung.
#
#   scripts/mirror.sh                    960x600, 60 fps, 10 Mbit/s, Fenster mit mpv
#   scripts/mirror.sh --size 1280x800    schärfer, schafft aber nur ~35 fps
#   scripts/mirror.sh --fps 30 --bitrate 6M
#   scripts/mirror.sh --record aufnahme.ts   zusätzlich mitschneiden (ohne neu zu kodieren)
#   TABLET=user@172.16.42.1 scripts/mirror.sh   über USB statt WLAN
#
# Auf dem Tablet: phoenix-mirror-grab (scripts/tablet/mirror/build.sh) nimmt den Scanout des Displays per DRM ab, die GPU
# verkleinert, dreht ins Querformat und rechnet in YUV um; libx264 (ultrafast, zerolatency) kodiert, ssh trägt einen
# MPEG-TS-Strom zum PC, mpv zeigt ihn ohne Puffer an. Kostet auf dem Tablet ~3 der 8 CPU-Kerne (x264 mit nice): in fordernden Spielen
# kann das Bildrate kosten. Beenden: q im Fenster oder Strg+C.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
. "$P/scripts/tablet-target.sh"
TAB=$(tablet_target "$P")

SIZE=960x600 FPS=60 RATE=10M ROTATE=auto RECORD=
while [[ $# -gt 0 ]]; do
	case $1 in
		--size) SIZE=$2; shift 2 ;;
		--fps) FPS=$2; shift 2 ;;
		--bitrate) RATE=$2; shift 2 ;;
		--rotate) ROTATE=$2; shift 2 ;;
		--record) RECORD=$2; shift 2 ;;
		-h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) echo "unbekannte Option: $1 (siehe --help)" >&2; exit 2 ;;
	esac
done
[[ $SIZE =~ ^[0-9]+x[0-9]+$ ]] || { echo "--size BREITExHÖHE, z. B. 960x600" >&2; exit 2; }

# Auf dem Tablet: Abgreifer | x264. Bricht die Verbindung ab, endet ffmpeg (Schreibfehler) und damit der Abgreifer.
REMOTE="doas -n env DISPLAY=:0 XAUTHORITY=/home/user/.Xauthority phoenix-mirror-grab --size $SIZE --fps $FPS --rotate $ROTATE |
	nice -n 10 ffmpeg -hide_banner -loglevel error -f rawvideo -pix_fmt yuv420p -s $SIZE -r $FPS -i - \
	-c:v libx264 -preset ultrafast -tune zerolatency -threads 6 -g $((FPS * 2)) -b:v $RATE -maxrate $RATE -bufsize $RATE \
	-color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv -f mpegts -"

PLAYER=(mpv --really-quiet --profile=low-latency --untimed --no-cache --cache-pause=no --demuxer-lavf-probesize=32
	--demuxer-lavf-analyzeduration=0 --framedrop=vo --title="Phoenix System – $TAB" --force-window=immediate -)

echo "Spiegeln von $TAB ($SIZE, $FPS fps, $RATE) – Beenden mit q oder Strg+C" >&2
# Endet mpv (q, Fenster zu), bricht ssh mit einem Schreibfehler ab: zählt nicht als Fehler, nur mpvs Ergebnis
set +e +o pipefail
if [[ -n $RECORD ]]; then
	ssh -o BatchMode=yes -o Compression=no -T "$TAB" "$REMOTE" | tee "$RECORD" | "${PLAYER[@]}"
else
	ssh -o BatchMode=yes -o Compression=no -T "$TAB" "$REMOTE" | "${PLAYER[@]}"
fi
