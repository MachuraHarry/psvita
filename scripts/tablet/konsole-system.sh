#!/bin/sh
# Phoenix-Konsole: Systemdateien auf dem Tablet einspielen (root). Mehrfach ausführbar; ersetzte Dateien werden einmal nach
# /etc/phoenix-konsole-backup/<pfad> gesichert.
#
#   (Laptop)  scp -r scripts/tablet "$TABLET":/data/vita/tmp/konsole
#   (Tablet)  doas sh /data/vita/tmp/konsole/konsole-system.sh --check    # nur zeigen, was sich ändert
#             doas sh /data/vita/tmp/konsole/konsole-system.sh            # einspielen
#
# Was es tut:
#   /etc/inittab                          keine Login-Konsolen auf tty1-6 (die Konsole zeigt nie Text; SSH bleibt)
#   /etc/rc.conf                          rc_logger="YES": das Bootprotokoll steht in /var/log/rc.log statt auf dem Display
#   /etc/lightdm/lightdm.conf.d/80-phoenix.conf   Autologin Phoenix, X ohne Zeiger, Bild beim Start übernehmen
#   /usr/share/xsessions/phoenix.desktop        Sitzung Phoenix; nativ.desktop bleibt ein Symlink darauf
#   /etc/X11/xorg.conf.d/90-phoenix.conf    keine VT-Wechsel, kein Bildschirmschoner (90-phoenix-xorg.conf)
#   /usr/local/bin/phoenix-display-setup, phoenix-splash-hold; /etc/init.d/phoenix-splash; /usr/local/sbin/phoenix-power
set -eu
SRC=$(cd "$(dirname "$0")" && pwd)
CHECK=0; [ "${1:-}" = --check ] && CHECK=1
[ "$(id -u)" = 0 ] || [ $CHECK = 1 ] || { echo "als root starten (doas)"; exit 1; }

say() { echo "konsole-system: $*"; }
BAK=/etc/phoenix-konsole-backup   # (nicht neben den Dateien: in /etc/init.d oder *.conf.d würden Kopien mitgelesen)
backup() { b=$BAK$1; [ -e "$1" ] && [ ! -e "$b" ] && mkdir -p "$(dirname "$b")" && cp -p "$1" "$b"; return 0; }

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
		sed -i -E 's/^(tty[1-6]::respawn:.*)$/#\1   # Phoenix-Konsole: kein Text auf dem Display/' /etc/inittab
	fi
fi
# Bootprotokoll in eine Datei
if ! grep -qE '^rc_logger="?YES"?' /etc/rc.conf; then
	say "/etc/rc.conf: rc_logger=YES"
	if [ $CHECK = 0 ]; then
		backup /etc/rc.conf
		printf '%s\n' '# Phoenix-Konsole: das Display zeigt keinen Text; Bootprotokoll in /var/log/rc.log' 'rc_logger="YES"' >> /etc/rc.conf
	fi
fi

# link <ziel-des-symlinks> <alter-pfad>: der alte Name bleibt, damit ein halb umgestellter Boot weiter startet
link() {
	neu=$1 alt=$2
	[ -L "$alt" ] && [ "$(readlink "$alt")" = "$neu" ] && return 0
	say "symlink $alt -> $neu"
	[ $CHECK = 1 ] && return 0
	[ -e "$alt" ] && [ ! -L "$alt" ] && backup "$alt" && rm -f "$alt"
	ln -sfn "$neu" "$alt"
}

put 80-phoenix.conf /etc/lightdm/lightdm.conf.d/80-phoenix.conf 644
put 90-phoenix-xorg.conf /etc/X11/xorg.conf.d/90-phoenix.conf 644
put phoenix.desktop /usr/share/xsessions/phoenix.desktop 644
put phoenix-display-setup /usr/local/bin/phoenix-display-setup 755
put phoenix-splash-hold /usr/local/bin/phoenix-splash-hold 755
put phoenix-splash /etc/init.d/phoenix-splash 755
put phoenix-power /usr/local/sbin/phoenix-power 755
link 80-phoenix.conf /etc/lightdm/lightdm.conf.d/80-nativ.conf
link 90-phoenix.conf /etc/X11/xorg.conf.d/90-nativ.conf
link phoenix.desktop /usr/share/xsessions/nativ.desktop
link phoenix-display-setup /usr/local/bin/nativ-display-setup
link phoenix-splash-hold /usr/local/bin/nativ-splash-hold
link phoenix-splash /etc/init.d/nativ-splash
link phoenix-power /usr/local/sbin/nativ-power
# Ein Runlevel-Eintrag genügt. Liegt schon nativ-splash (jetzt ein Symlink), nicht zusätzlich phoenix-splash.
if [ $CHECK = 0 ] && [ ! -e /etc/runlevels/boot/phoenix-splash ] && [ ! -e /etc/runlevels/boot/nativ-splash ]; then
	rc-update add phoenix-splash boot
fi
say "fertig$([ $CHECK = 1 ] && echo ' (nur geprüft)')"
