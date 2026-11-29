#!/bin/sh
# Cross-Build der GPU-Tests fürs Tablet (aarch64-musl) nach out/; libSDL3.so.0 kommt neben die Binaries.
# Aufs Tablet: scp out/* user@<tablet>:vita/gpuprobe/   (Aufruf siehe README.md)
set -e; cd "$(dirname "$0")"
T=${ATIV_AARCH64_TOOLCHAIN:-$(cd ../.. && pwd)/toolchain/ativ-linux-aarch64}
mkdir -p out
glslc tri.vert -o out/tri.vert.spv && glslc tri.frag -o out/tri.frag.spv
$T/bin/cc -O2 -Wall gpuprobe.c -o out/gpuprobe -I$T/SDL3/include -L$T/SDL3/lib -lSDL3 -Wl,-rpath,'$ORIGIN'
$T/bin/cc -O2 vkfeat.c -o out/vkfeat -lvulkan
$T/bin/cc -O2 present.c -o out/present -I$T/SDL3/include -L$T/SDL3/lib -lSDL3 -lvulkan -Wl,-rpath,'$ORIGIN'
cp -L $T/SDL3/lib/libSDL3.so.0 out/
