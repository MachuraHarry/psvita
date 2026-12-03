#!/bin/bash
# replay32: gfxreplay (runtime/debug/gfxreplay.c) als armv7, gleiche Quellen wie
# runtime/debug/build_replay.sh, gleiche Flags wie native32/build-vita32.sh.
#
#   native32/build-replay32.sh           -> native32/out/replay32
#   native32/build-replay32.sh --deploy  zusätzlich nach ~/vita/rt32/replay32
#
# Auf dem Tablet:  ~/vita/rt32/run32 ~/vita/rt32/replay32 frame.vfc out.ppm
#   mit RECOMP_GFX=gpu und denselben Exporten wie das Spiel (nativ-env.sh).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
N=${NATIV:-$P/src/nativ}; RT=$N/runtime
X=$P/toolchain/ativ-linux-armv7
O=$P/native32/out; OBJ=$O/obj-replay; mkdir -p "$OBJ"
DEPLOY=0; [[ ${1:-} == --deploy ]] && DEPLOY=1
INC=(); for d in core gfx audio media input net ui platform debug; do INC+=(-I"$RT/$d"); done
INC+=(-I"$N/recompiler" -I"$N" -I"$X/SDL3/include")
CFLAGS=(-O2 -marm -ffp-contract=off -w "${INC[@]}")
SRCS=(
	"$RT/debug/gfxreplay.c" "$RT/platform/platform_posix.c"
	"$RT/gfx/gfx_dispatch.c" "$RT/gfx/gfx_soft.c" "$RT/gfx/gfx_gpu.c" "$RT/gfx/post.c" "$RT/gfx/gpulock.c"
	"$RT/debug/gfx_coverage.c" "$RT/debug/gfx_capture.c" "$RT/debug/waitstats.c"
	"$RT/gfx/guestwatch.c" "$RT/core/metrics.c" "$RT/core/settings.c"
	"$RT/gfx/usse.c" "$RT/gfx/usse_spirv.c" "$RT/core/psarc.c" "$RT/gfx/gxp_index.c"
	"$RT/gfx/ssao.c" "$RT/gfx/fsr/fsr.c"
)
echo "== replay32 (${#SRCS[@]} Dateien)"
J=$(nproc)
printf '%s\n' "${SRCS[@]}" | xargs -P"$J" -I{} sh -c 'o="$0/$(echo "{}" | sed "s|.*/runtime/||; s|/|_|g; s|\.c$|.o|")"; [ "$o" -nt "{}" ] || "$1"/bin/cc -c '"${CFLAGS[*]}"' "{}" -o "$o" || { echo "FEHLER {}"; exit 255; }' "$OBJ" "$X" || { echo "Abbruch: C-Fehler"; exit 1; }
echo "== Linken"
objs=(); for s in "${SRCS[@]}"; do objs+=("$OBJ/$(echo "$s" | sed 's|.*/runtime/||; s|/|_|g; s|\.c$|.o|')"); done
# platform_posix.c's musl-Backtrace braucht libgcc_s (_Unwind_Backtrace). vita32 bekommt sie über den C++-Link.
"$X/bin/cc" -O2 -marm "${objs[@]}" -L"$X/SDL3/lib" -lSDL3 -lgcc_s -lz -lm -lpthread -Wl,--build-id=sha1 -o "$O/replay32"
file "$O/replay32" | cut -d, -f1-3
if [[ $DEPLOY == 1 ]]; then
	. "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
	ssh -o BatchMode=yes "$TAB" 'pgrep -f "vita32 game" >/dev/null && echo "Spiel läuft, replay32 wird trotzdem daneben gelegt" || true'
	scp -q "$O/replay32" "$TAB:vita/rt32/replay32.neu"
	ssh -o BatchMode=yes "$TAB" 'mv vita/rt32/replay32.neu vita/rt32/replay32 && chmod +x vita/rt32/replay32 && ls -la vita/rt32/replay32'
fi
