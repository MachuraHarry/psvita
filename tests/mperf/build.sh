#!/bin/sh
# Mali-G71-Leistungszähler (panfrost PERFCNT-ioctls) lesen. Auf dem Tablet vorher als root:
#   echo Y > /sys/module/panfrost/parameters/unstable_ioctls
# Aufruf: mperf <Sekunden> <L2-Slices> <Shader-Kerne>   (G71 im SM-T510: 2 1 2)
# names.h stammt aus Mesa src/panfrost/perf/database/hardwarelayout/Mali-G71.xml (MIT, Arm).
cd "$(dirname "$0")" && ../../toolchain/ativ-linux-armv7/bin/cc -O1 -static mperf.c -o mperf
