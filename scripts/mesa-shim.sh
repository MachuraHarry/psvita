#!/bin/bash
# PanVK-drm-shim im vorhandenen Host-Build (src/mesa/mesa-26.3.1/build-host).
# PAN_GPU_ID=6000 ist die Mali-G71: der Kernel meldet die Produkt-ID 0x6000, Mesa schiebt sie um 16 Bit.
#
#   scripts/mesa-shim.sh
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
MS=$P/src/mesa/mesa-26.3.1
B=$MS/build-host
[[ -f $B/build.ninja ]] || { echo "build-host fehlt"; exit 1; }
meson setup --reconfigure "$B" "$MS" -Dtools=drm-shim
ninja -C "$B" src/panfrost/drm-shim/libpanfrost_noop_drm_shim.so
echo "$B/src/panfrost/drm-shim/libpanfrost_noop_drm_shim.so"
