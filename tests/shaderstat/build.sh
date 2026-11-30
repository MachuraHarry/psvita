#!/bin/sh
# tests/shaderstat/build.sh: shaderstat als armv7-Programm bauen (dynamisch gelinkt, lädt libvulkan.so.1 aus ~/vita/rt32).
set -e
D=$(cd "$(dirname "$0")" && pwd); P=$D/../..
X=$P/toolchain/ativ-linux-armv7
"$X/bin/cc" -O2 -marm -Wall -I"$P/src/mesa/mesa-26.3.1/include" "$D/shaderstat.c" -L"$X/SDL3/lib" -Wl,--no-as-needed -lSDL3 -ldl -o "$D/shaderstat"
echo "$D/shaderstat"
