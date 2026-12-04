#!/bin/sh
# phoenix-mirror-grab auf dem Tablet bauen und nach /usr/local/bin legen (scripts/mirror.sh ruft es per doas auf).
#   scripts/tablet/mirror/build.sh            vom Laptop: Quelle hinüber, dort bauen und einspielen
set -eu
P=$(cd "$(dirname "$0")/../../.." && pwd)
. "$P/scripts/tablet-target.sh" 2>/dev/null || true
TAB=$(bash -c ". '$P/scripts/tablet-target.sh'; tablet_target '$P'")
scp -q "$P/scripts/tablet/mirror/phoenix-mirror-grab.c" "$TAB:/data/vita/tmp/phoenix-mirror-grab.c"
ssh -o BatchMode=yes "$TAB" 'cd /data/vita/tmp && gcc -O2 -Wall -o phoenix-mirror-grab phoenix-mirror-grab.c -ldrm -lgbm -lEGL -lGLESv2 -I/usr/include/libdrm &&
	doas -n install -m 755 phoenix-mirror-grab /usr/local/bin/phoenix-mirror-grab && ls -la /usr/local/bin/phoenix-mirror-grab'
