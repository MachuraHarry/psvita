#!/bin/bash
# vita32: Nativs Runtime als 32-Bit-ARM-Programm im direkten Modus (RECOMP_NATIVE). Kein rekompilierter Spielcode:
# das Spiel läuft als echter ARM-Code, die Runtime ersetzt nur Sonys Systemfunktionen (runtime/platform/native_arm32.c).
#
#   native32/build-vita32.sh            -> native32/out/vita32 (+ libSDL3.so.0 aus rt32)
# Voraussetzungen: scripts/setup-armv7-mesa.sh (armv7-Toolchain, SDL3 armv7), Nativ-Klon mit Patch.
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
N=${NATIV:-$P/src/nativ}; RT=$N/runtime
X=$P/toolchain/ativ-linux-armv7
O=$P/native32/out; OBJ=$O/obj; mkdir -p "$OBJ/imgui"
INC=(); for d in core gfx audio media input net ui platform debug; do INC+=(-I"$RT/$d"); done
INC+=(-I"$N/recompiler" -I"$N" -I"$X/SDL3/include")
CFLAGS=(-O2 -marm -ffp-contract=off -w -DRECOMP_NATIVE -DRECOMP_CURL -DRECOMP_AVCODEC -I"$X/ffmpeg/include" "${INC[@]}")   # (RECOMP_AVCODEC: H.264-Videos und AAC/MP3 über FFmpeg)   # (RECOMP_CURL: echtes HTTP/HTTPS für Spiele, net/http.c)
J=$(nproc)

host="main hle libc io sysmem apputil trophy fios psarc gxp_index kernel gpu video audiodec audioin sas display gesture gxm_sony
usse usse_spirv gfx_soft gfx_gpu gfx_dispatch gfx_coverage gfx_capture guestwatch metrics settings hooks motion window gpulock
ngs stallprof waitstats memscan jpeg camera post ssao fsr/fsr framegen/framegen net np http sha1 ssl_local online/m2_server
online/m2_wire online/m2_rooms online/m2_proxy online/discovery online/basic_msg online/stun online/overlay online/dht
online/upnp online/aes128 online/status online/crypto platform_posix native_arm32"
srcs=(); for f in $host; do s=$(ls "$RT"/*/"$f".c 2>/dev/null | head -1); [[ -n $s ]] || { echo "fehlt: $f.c"; exit 1; }; srcs+=("$s"); done
srcs+=("$N"/third_party/libatrac9/*.c)

# Overlay-Icons wie runtime/build.py (prompts.png als C-Array)
python3 - "$N/third_party/kenney-prompts/prompts.png" "$OBJ/imgui/prompts_png.h" <<'EOF'
import sys
d = open(sys.argv[1], "rb").read()
open(sys.argv[2], "w").write("static const unsigned char prompts_png[] = {\n" + ",\n".join(",".join(map(str, d[i:i+40])) for i in range(0, len(d), 40)) + "\n};\n")
EOF

echo "== C (${#srcs[@]} Dateien)"
printf '%s\n' "${srcs[@]}" | xargs -P"$J" -I{} sh -c 'o="$0/$(echo "{}" | sed "s|.*/runtime/||; s|.*/third_party/||; s|/|_|g; s|\.c$|.o|")"; [ "$o" -nt "{}" ] || "$1"/bin/cc -c '"${CFLAGS[*]}"' "{}" -o "$o" || { echo "FEHLER {}"; exit 255; }' "$OBJ" "$X" || { echo "Abbruch: C-Fehler"; exit 1; }

IM=$N/third_party/imgui
cxx=("$IM/imgui.cpp" "$IM/imgui_draw.cpp" "$IM/imgui_tables.cpp" "$IM/imgui_widgets.cpp" "$IM/backends/imgui_impl_sdl3.cpp" "$IM/backends/imgui_impl_sdlgpu3.cpp" "$RT/ui/overlay.cpp")
echo "== C++ (${#cxx[@]} Dateien)"
printf '%s\n' "${cxx[@]}" | xargs -P"$J" -I{} sh -c 'o="$0/imgui/$(basename "{}" .cpp).o"; [ "$o" -nt "{}" ] || "$1"/bin/c++ -c -O2 -marm -std=c++17 -w -DRECOMP_NATIVE -I'"$IM"' -I'"$IM"'/backends -I"$0/imgui" '"${INC[*]}"' "{}" -o "$o" || { echo "FEHLER {}"; exit 255; }' "$OBJ" "$X" || { echo "Abbruch: C++-Fehler"; exit 1; }

echo "== Linken"
"$X/bin/c++" -O2 -marm "$OBJ"/*.o "$OBJ"/imgui/*.o -L"$X/SDL3/lib" "$X/ffmpeg/lib/libavcodec.a" "$X/ffmpeg/lib/libavutil.a" -lSDL3 -lcurl -lz -lm -lpthread -ldl -Wl,--build-id=sha1 -o "$O/vita32"
file "$O/vita32" | cut -d, -f1-3
