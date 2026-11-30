#!/bin/sh
# osu!octave im direkten Modus (ohne Übersetzung): echter ARM-Code + Nativ-Runtime (32 Bit) + PanVK 26.3.1 (32 Bit)
cd "$(dirname "$0")"
. "$HOME/vita/rt32/nativ-env.sh"   # gemeinsame Einstellungen und Runtime aller Spiele (native32/nativ-env.sh, deploy-runtime.sh)
export RECOMP_MODULES=libgxm_es4.img,libgpu_es4.img RECOMP_NATIVE_TABLE=native.tbl RECOMP_TITLE=OSU000001 RECOMP_HITCH_LOG=50
exec ~/vita/rt32/run32 "$VITA32" game.img 810035c4 100000000000
