#!/bin/sh
# shaderstat für den Laptop: gegen den Host-PanVK, Mali-G71 über Mesas drm-shim.
#
#   tests/shaderstat/build-host.sh
#   PAN_GPU_ID=6000 LD_PRELOAD=…/libpanfrost_noop_drm_shim.so \
#     VK_DRIVER_FILES=…/panfrost_icd.json BIFROST_MESA_DEBUG=shaderdb \
#     MESA_SHADER_CACHE_DISABLE=true PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 \
#     native32/out/shaderstat-host a.spv,b.spv
#
# Den Shim baut scripts/mesa-shim.sh (meson -Dtools=drm-shim im vorhandenen build-host).
set -e
D=$(cd "$(dirname "$0")" && pwd); P=$D/../..
cc -O2 -Wall -I"$P/src/mesa/mesa-26.3.1/include" "$D/shaderstat.c" -ldl -o "$P/native32/out/shaderstat-host"
echo "$P/native32/out/shaderstat-host"
