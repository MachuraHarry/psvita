#!/bin/bash
# Cross-Toolchain für Nativ → postmarketOS/Alpine aarch64 (musl), im Layout von Nativs Linux-Toolchain
# (runtime/platform/linux/setup-toolchain.sh), damit runtime/build.py sie über ATIV_LINUX_TOOLCHAIN nutzt:
#   $D/bin/{cc,c++,ar,ranlib}   zig 0.15.2, -target aarch64-linux-musl, Header/Libs aus der Sysroot
#   $D/SDL3                      SDL 3.4.16 (shared; Wayland, X11, KMSDRM, PipeWire, Pulse, ALSA, Vulkan)
#   $D/zlib                      zlib 1.3.1 statisch
#   $D/ffmpeg                    FFmpeg 7.1.1 statisch, nur Nativs Decoder (H.264, AAC, MP3, Parser H.264/HEVC)
# Sysroot: Alpine 3.23 / pmOS v25.12 aarch64, per apk.static aus pmbootstrap (kein root nötig).
# Aufruf: scripts/setup-aarch64-toolchain.sh      Benötigt: pmbootstrap-Workdir, curl, make, pkg-config, python3
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
D=${ATIV_AARCH64_TOOLCHAIN:-$P/toolchain/ativ-linux-aarch64}
S=${AARCH64_SYSROOT:-$P/sysroot-aarch64}
APK=${APK_STATIC:-$(pmbootstrap config work)/apk.static}
KEYS=$(dirname "$APK")/config_apk_keys
ZIG=0.15.2;    ZIG_SHA=02aa270f183da276e5b5920b1dac44a63f1a49e55050ebde3aecc9eb82f93239
SDL=3.4.16;    SDL_SHA=7322236cd12090c3eb40b9728be4d49c76f66ad17d04369584d4ecad5cf77c68
ZLIB=1.3.1;    ZLIB_SHA=9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23
FFMPEG=7.1.1;  FFMPEG_SHA=733984395e0dbbe5c046abda2dc49a5544e7e0e1e2366bba849222ae9e3a03b1
J=$(nproc)

# --- Sysroot ---
if [[ ! -f $S/usr/include/SDL3/SDL.h ]]; then
  mkdir -p "$S/etc/apk/keys"; cp "$KEYS"/* "$S/etc/apk/keys/"
  printf '%s\n' http://mirror.postmarketos.org/postmarketos/v25.12 http://dl-cdn.alpinelinux.org/alpine/v3.23/main \
    http://dl-cdn.alpinelinux.org/alpine/v3.23/community > "$S/etc/apk/repositories"
  "$APK" --root "$S" --arch aarch64 --initdb --usermode --no-scripts --no-cache add \
    musl-dev linux-headers vulkan-loader-dev vulkan-headers zlib-dev sdl3-dev \
    wayland-dev wayland-protocols libxkbcommon-dev pipewire-dev pulseaudio-dev alsa-lib-dev libdecor-dev dbus-dev eudev-dev libdrm-dev \
    libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxfixes-dev libxscrnsaver-dev libxtst-dev
fi

mkdir -p "$D/dl" "$D/bin"; cd "$D/dl"
verify() { [[ $(sha256sum "$1" | awk '{print $1}') == "$2" ]] || { echo "Prüfsumme falsch: $1"; rm -f "$1"; exit 1; }; }
fetch() { [[ -f $2 ]] || { curl -fL --retry 3 -o "$2.part" "$1" && verify "$2.part" "$3" && mv -f "$2.part" "$2"; }; }
fetch "https://ziglang.org/download/$ZIG/zig-x86_64-linux-$ZIG.tar.xz" "zig-$ZIG.tar.xz" "$ZIG_SHA"
fetch "https://github.com/libsdl-org/SDL/releases/download/release-$SDL/SDL3-$SDL.tar.gz" "SDL3-$SDL.tar.gz" "$SDL_SHA"
fetch "https://github.com/madler/zlib/releases/download/v$ZLIB/zlib-$ZLIB.tar.gz" "zlib-$ZLIB.tar.gz" "$ZLIB_SHA"
fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG.tar.xz" "ffmpeg-$FFMPEG.tar.xz" "$FFMPEG_SHA"
cd "$D"
[[ -d zig ]] || { tar xJf "dl/zig-$ZIG.tar.xz"; mv "zig-x86_64-linux-$ZIG" zig; }

# --- Compiler-Wrapper (Sysroot-Libs NACH den eigenen -L, damit SDL 3.4 vor Alpines 3.2 gefunden wird) ---
for n in cc c++; do cat > "bin/$n" <<EOF
#!/bin/sh
: "\${ZIG_GLOBAL_CACHE_DIR:=$D/cache}"; export ZIG_GLOBAL_CACHE_DIR
exec "$D/zig/zig" $n -target aarch64-linux-musl -mcpu=\${AARCH64_MCPU:-cortex_a53} -idirafter $S/usr/include "\$@" -L$S/usr/lib
EOF
done
for n in ar ranlib; do printf '#!/bin/sh\nexec "%s/zig/zig" %s "$@"\n' "$D" "$n" > "bin/$n"; done
cat > bin/pkg-config <<EOF
#!/bin/sh
PKG_CONFIG_SYSROOT_DIR=$S PKG_CONFIG_LIBDIR=$S/usr/lib/pkgconfig:$S/usr/share/pkgconfig exec /usr/bin/pkg-config "\$@"
EOF
chmod +x bin/*
CC=$D/bin/cc

# --- cmake/ninja ohne root ---
[[ -x venv/bin/cmake ]] || { python3 -m venv venv && venv/bin/pip -q install cmake ninja; }
export PATH=$D/venv/bin:$PATH

# --- zlib ---
if [[ ! -f zlib/lib/libz.a ]]; then
  rm -rf zlib-src; mkdir zlib-src; tar xzf "dl/zlib-$ZLIB.tar.gz" -C zlib-src --strip-components 1
  mkdir -p zlib/lib zlib/include
  ( cd zlib-src && for f in adler32 crc32 deflate infback inffast inflate inftrees trees zutil compress uncompr gzclose gzlib gzread gzwrite; do
      "$CC" -O2 -fPIC -D_LARGEFILE64_SOURCE=1 -DHAVE_UNISTD_H -c $f.c -o $f.o; done
    "$D/bin/ar" rcs ../zlib/lib/libz.a *.o; cp zlib.h zconf.h ../zlib/include/ )
fi

# --- SDL3 ---
if [[ ! -f SDL3/lib/libSDL3.so.0 ]]; then
  cat > aarch64-musl.cmake <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER $D/bin/cc)
set(CMAKE_CXX_COMPILER $D/bin/c++)
set(CMAKE_AR $D/bin/ar)
set(CMAKE_RANLIB $D/bin/ranlib)
set(CMAKE_FIND_ROOT_PATH $S)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(PKG_CONFIG_EXECUTABLE $D/bin/pkg-config)
EOF
  rm -rf sdl-src sdl-build; mkdir sdl-src; tar xzf "dl/SDL3-$SDL.tar.gz" -C sdl-src --strip-components 1
  # PanVK auf der Mali-G71 meldet sich als nicht konform: SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1 lässt ihn trotzdem zu
  patch -d sdl-src -p1 < "$P/patches/sdl-0001-allow-nonconformant-vulkan.patch"
  cmake -S sdl-src -B sdl-build -G Ninja -DCMAKE_TOOLCHAIN_FILE="$D/aarch64-musl.cmake" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$D/SDL3" -DCMAKE_INSTALL_LIBDIR=lib -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
    -DSDL_INSTALL_DOCS=OFF -DSDL_X11=ON -DSDL_WAYLAND=ON -DSDL_KMSDRM=ON -DSDL_VULKAN=ON -DSDL_PIPEWIRE=ON -DSDL_PULSEAUDIO=ON \
    -DSDL_ALSA=ON -DSDL_JACK=OFF -DSDL_SNDIO=OFF -DSDL_HIDAPI_LIBUSB=OFF -DSDL_RPATH=OFF > sdl-configure.log
  cmake --build sdl-build -j"$J" > sdl-build.log 2>&1 && cmake --install sdl-build >> sdl-build.log 2>&1
fi

# --- FFmpeg (wie Nativ: nur die Decoder, die die Runtime nutzt; NEON-Assembler an) ---
FF_CODECS="--enable-decoder=h264 --enable-decoder=aac --enable-decoder=mp3float --enable-parser=h264 --enable-parser=hevc"
if [[ ! -f ffmpeg/lib/libavcodec.a ]]; then
  rm -rf ffmpeg-src; mkdir ffmpeg-src; tar xJf "dl/ffmpeg-$FFMPEG.tar.xz" -C ffmpeg-src --strip-components 1
  ( cd ffmpeg-src && ./configure --prefix="$D/ffmpeg" --enable-cross-compile --arch=aarch64 --target-os=linux \
      --cc="$CC" --cxx="$D/bin/c++" --ar="$D/bin/ar" --ranlib="$D/bin/ranlib" --nm=nm --host-cc=gcc \
      --enable-static --disable-shared --enable-pic --disable-everything --disable-programs --disable-doc --disable-network \
      --disable-autodetect --disable-avdevice --disable-avformat --disable-swscale --disable-swresample --disable-avfilter \
      --disable-debug $FF_CODECS > ../ffmpeg-configure.log \
    && make -j"$J" > ../ffmpeg-build.log 2>&1 && make install >> ../ffmpeg-build.log 2>&1 \
    && echo "$FFMPEG $FF_CODECS" > "$D/ffmpeg/.nativ-codecs" )
fi
echo "Toolchain: $D (zig $("$D/zig/zig" version), aarch64-musl; SDL3 $SDL $([[ -f SDL3/lib/libSDL3.so.0 ]] && echo ok || echo FEHLT); zlib $([[ -f zlib/lib/libz.a ]] && echo ok || echo FEHLT); FFmpeg $([[ -f ffmpeg/lib/libavcodec.a ]] && echo ok || echo FEHLT))"
