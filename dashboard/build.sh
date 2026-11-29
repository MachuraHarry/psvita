#!/bin/bash
# Dashboard fürs Tablet bauen (armv7-musl, 32 Bit). Läuft über ~/vita/rt32/run32.
# ImGui, SDL-GPU-Backend und stb_image kommen aus Nativs third_party (Build-Zeit, nicht eingecheckt).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
X=$P/toolchain/ativ-linux-armv7
N=${NATIV:-$P/src/nativ}
IM=$N/third_party/imgui
CXX=$X/bin/c++
CC=$X/bin/cc
O=$P/dashboard/out
mkdir -p "$O"
[[ -x $CXX && -x $CC ]] || { echo "armv7-Toolchain fehlt: scripts/setup-armv7-mesa.sh"; exit 1; }
[[ -f $IM/imgui.cpp ]] || { echo "ImGui fehlt: $IM (src/nativ klonen)"; exit 1; }
[[ -f $P/dashboard/assets/NotoSans-Regular.ttf ]] || { echo "Schrift fehlt: dashboard/assets/NotoSans-Regular.ttf"; exit 1; }

INC=(-I"$P/dashboard/src" -I"$X/SDL3/include" -I"$IM" -I"$IM/backends" -I"$N/third_party")
FLAGS=(-O2 -marm -std=c++17 -ffp-contract=off -Wall -Wextra -Wno-unused-parameter "${INC[@]}")
SRC=("$P/dashboard/src/main.cpp" "$P/dashboard/src/games.cpp" "$P/dashboard/src/sfo.cpp"
     "$IM/imgui.cpp" "$IM/imgui_draw.cpp" "$IM/imgui_tables.cpp" "$IM/imgui_widgets.cpp"
     "$IM/backends/imgui_impl_sdl3.cpp" "$IM/backends/imgui_impl_sdlgpu3.cpp")
echo "== Dashboard bauen (${#SRC[@]} Quellen)"
"$CXX" "${FLAGS[@]}" "${SRC[@]}" -L"$X/SDL3/lib" -lSDL3 -lz -lm -lpthread -ldl \
  -Wl,--build-id=sha1 -o "$O/vita-dashboard"
echo "== Touch-Wächter bauen"
"$CC" -O2 -marm -std=gnu11 -Wall -Wextra "$P/dashboard/guard.c" -lX11 -o "$O/vita-guard"
file "$O/vita-dashboard" "$O/vita-guard" | cut -d, -f1-3
