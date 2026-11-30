#!/bin/sh
# NATIV-Konsole: Systemdateien auf dem Tablet einspielen (root). Mehrfach ausführbar; ersetzte Dateien werden einmal als
# <datei>.vor-konsole gesichert.
#
#   (Laptop)  scp -r scripts/tablet "$TABLET":/data/vita/tmp/konsole
#   (Tablet)  doas sh /data/vita/tmp/konsole/konsole-system.sh --check    # nur zeigen, was sich ändert
#             doas sh /data/vita/tmp/konsole/konsole-system.sh            # einspielen
#
# Was es tut:
#   /etc/inittab                          keine Login-Konsolen auf tty1-6 (die Konsole zeigt nie Text; SSH bleibt)
#   /etc/rc.conf                          rc_logger="YES": das Bootprotokoll steht in /var/log/rc.log statt auf dem Display
#   /etc/lightdm/lightdm.conf.d/80-nativ.conf   Autologin NATIV, X ohne Zeiger, Bild beim Start übernehmen
#   /etc/X11/xorg.conf.d/90-nativ.conf    keine VT-Wechsel, kein Bildschirmschoner (90-nativ-xorg.conf)
#   /usr/local/bin/nativ-display-setup, nativ-splash-hold; /etc/init.d/nativ-splash; /usr/local/sbin/nativ-power
set -eu
SRC=$(cd "$(dirname "$0")" && pwd)
CHECK=0; [ "${1:-}" = --check ] && CHECK=1
[ "$(id -u)" = 0 ] || [ $CHECK = 1 ] || { echo "als root starten (doas)"; exit 1; }

say() { echo "konsole-system: $*"; }
backup() { [ -e "$1" ] && [ ! -e "$1.vor-konsole" ] && cp -p "$1" "$1.vor-konsole"; return 0; }

put() {   # put <quelle> <ziel> <modus>
	src=$SRC/$1 dst=$2 mode=$3
	if [ -f "$dst" ] && cmp -s "$src" "$dst"; then return 0; fi
	say "${dst} <- $1"
	[ $CHECK = 1 ] && { [ -f "$dst" ] && diff -u "$dst" "$src" | head -40 || true; return 0; }
	mkdir -p "$(dirname "$dst")"
	backup "$dst"
	cp "$src" "$dst.neu" && chmod "$mode" "$dst.neu" && mv "$dst.neu" "$dst"
}

# Login-Konsolen tty1-6 aus
if grep -qE '^tty[1-6]::respawn:' /etc/inittab; then
	say "/etc/inittab: getty tty1-6 aus"
	if [ $CHECK = 0 ]; then
		backup /etc/inittab
		sed -i -E 's/^(tty[1-6]::respawn:.*)$/#\1   # NATIV-Konsole: kein Text auf dem Display/' /etc/inittab
	fi
fi
# Bootprotokoll in eine Datei
if ! grep -qE '^rc_logger="?YES"?' /etc/rc.conf; then
	say "/etc/rc.conf: rc_logger=YES"
	if [ $CHECK = 0 ]; then
		backup /etc/rc.conf
		printf '%s\n' '# NATIV-Konsole: das Display zeigt keinen Text; Bootprotokoll in /var/log/rc.log' 'rc_logger="YES"' >> /etc/rc.conf
	fi
fi

put 80-nativ.conf /etc/lightdm/lightdm.conf.d/80-nativ.conf 644
put 90-nativ-xorg.conf /etc/X11/xorg.conf.d/90-nativ.conf 644
put nativ-display-setup /usr/local/bin/nativ-display-setup 755
put nativ-splash-hold /usr/local/bin/nativ-splash-hold 755
put nativ-splash /etc/init.d/nativ-splash 755
put nativ-power /usr/local/sbin/nativ-power 755
if [ $CHECK = 0 ] && [ ! -e /etc/runlevels/boot/nativ-splash ]; then rc-update add nativ-splash boot; fi
say "fertig$([ $CHECK = 1 ] && echo ' (nur geprüft)')"
