#!/bin/bash
# 32-Bit-Grafik-Stack fürs Tablet: Mesa PanVK 26.3.1 + SDL 3.4.16 für armv7-musl, dazu der Laufzeitordner rt32/,
# mit dem 32-Bit-Programme auf dem (reinen 64-Bit-)postmarketOS ohne root laufen.
#
#   scripts/setup-armv7-mesa.sh            alles bauen: Sysroot, Wrapper, Mesa-Host-Werkzeuge, Mesa armv7, SDL armv7, rt32
#   scripts/setup-armv7-mesa.sh --deploy   zusätzlich rt32/ aufs Tablet kopieren ($TABLET oder local.conf)
#
# Auf dem Tablet:  ~/vita/rt32/run32 <32-Bit-Programm>   (musl-Lader + Bibliotheken aus rt32/, PanVK über VK_DRIVER_FILES)
# Voraussetzungen (Arch): clang llvm libclc spirv-llvm-translator spirv-tools meson ninja python-mako python-yaml
#   glslang, und die aarch64-Toolchain (scripts/setup-aarch64-toolchain.sh: zig, cmake-venv, SDL-Quellen).
# Stolpersteine, hier gelöst: zig liest keine Thin-Archive (ar ohne "T"); Meson übergibt "-Wl,--version-script <datei>"
# getrennt (Wrapper fügt zusammen); PanVK braucht eine Build-ID im ELF (--build-id=sha1); SDL lädt X11 per dlopen (rt32
# bekommt die Bibliotheken ausdrücklich); wayland-scanner der Host-Version passt nicht zur Sysroot (nur X11).
set -euo pipefail
DEPLOY=0; [[ ${1:-} == --deploy ]] && DEPLOY=1   # (früh: die Schleife unten überschreibt $1 mit set --)
P=$(cd "$(dirname "$0")/.." && pwd)
A=$P/toolchain/ativ-linux-aarch64            # zig, cmake-venv, SDL-Tarball
X=$P/toolchain/ativ-linux-armv7
S=$P/sysroot-armv7
M=$P/src/mesa; MV=26.3.1; MS=$M/mesa-$MV
H=$M/host-tools
R=$P/native32/rt32
APK=${APK_STATIC:-$(pmbootstrap config work)/apk.static}; KEYS=$(dirname "$APK")/config_apk_keys
Z=$A/zig/zig; J=$(nproc)
export PATH=$H/bin:$PATH:$A/venv/bin   # (venv nur für cmake: hinten, sonst fehlt Mesas Python mako/packaging)
[[ -x $Z ]] || { echo "zig fehlt: erst scripts/setup-aarch64-toolchain.sh"; exit 1; }

# --- armv7-Sysroot (Alpine 3.23) ---
if [[ ! -f $S/usr/include/xf86drm.h ]]; then
  mkdir -p "$S/etc/apk/keys"; cp "$KEYS"/* "$S/etc/apk/keys/"
  printf '%s\n' http://dl-cdn.alpinelinux.org/alpine/v3.23/main http://dl-cdn.alpinelinux.org/alpine/v3.23/community > "$S/etc/apk/repositories"
  "$APK" --root "$S" --arch armv7 --initdb --usermode --no-scripts --no-cache add musl-dev linux-headers libdrm-dev libxcb-dev \
    libx11-dev libxshmfence-dev libxrandr-dev libxext-dev libxxf86vm-dev wayland-dev wayland-protocols expat-dev zlib-dev zstd-dev \
    vulkan-loader-dev libdisplay-info-dev libstdc++-dev libxcursor-dev libxi-dev libxfixes-dev libxscrnsaver-dev libxtst-dev \
    libxkbcommon-dev alsa-lib-dev pulseaudio-dev pipewire-dev dbus-dev eudev-dev libdecor-dev
fi

# --- Wrapper: zig -> arm-linux-musleabihf ---
mkdir -p "$X/bin"
for n in cc c++; do cat > "$X/bin/$n" <<EOF
#!/bin/sh
: "\${ZIG_GLOBAL_CACHE_DIR:=$X/cache}"; export ZIG_GLOBAL_CACHE_DIR
# "-Wl,--version-script <datei>" (zwei Argumente, so übergibt es Meson/Mesa) -> eins, wie zig es versteht
n=\$#; vs=0
for a in "\$@"; do
  if [ \$vs = 1 ]; then set -- "\$@" "-Wl,--version-script,\$a"; vs=0
  elif [ "\$a" = "-Wl,--version-script" ]; then vs=1
  else set -- "\$@" "\$a"; fi
done
shift \$n
exec "$Z" $n -target arm-linux-musleabihf -mcpu=cortex_a53 -mfpu=neon-fp-armv8 -idirafter $S/usr/include "\$@" -L$S/usr/lib
EOF
done
cat > "$X/bin/ar" <<EOF
#!/bin/sh
op=\$(printf '%s' "\$1" | tr -d T); shift   # (keine Thin-Archive: zigs Linker liest sie nicht)
exec "$Z" ar "\$op" "\$@"
EOF
printf '#!/bin/sh\nexec "%s" ranlib "$@"\n' "$Z" > "$X/bin/ranlib"
printf '#!/bin/sh\nexec /usr/bin/strip "$@"\n' > "$X/bin/strip"
printf '#!/bin/sh\nPKG_CONFIG_SYSROOT_DIR=%s PKG_CONFIG_LIBDIR=%s/usr/lib/pkgconfig:%s/usr/share/pkgconfig exec /usr/bin/pkg-config "$@"\n' "$S" "$S" "$S" > "$X/bin/pkg-config"
chmod +x "$X/bin/"*
cat > "$X/meson-cross.ini" <<EOF
[binaries]
c = '$X/bin/cc'
cpp = '$X/bin/c++'
ar = '$X/bin/ar'
ranlib = '$X/bin/ranlib'
strip = '$X/bin/strip'
pkg-config = '$X/bin/pkg-config'

[host_machine]
system = 'linux'
cpu_family = 'arm'
cpu = 'armv8l'
endian = 'little'
EOF

# --- Mesa-Quellen (GPG-Signatur der Mesa-Release-Manager) ---
mkdir -p "$M"; cd "$M"
if [[ ! -d $MS ]]; then
  curl -fLO "https://archive.mesa3d.org/mesa-$MV.tar.xz"; curl -fLO "https://archive.mesa3d.org/mesa-$MV.tar.xz.sig"
  export GNUPGHOME=$(mktemp -d)
  gpg --batch --keyserver hkps://keys.openpgp.org --keyserver-options auto-key-retrieve --verify "mesa-$MV.tar.xz.sig" "mesa-$MV.tar.xz"
  tar xJf "mesa-$MV.tar.xz"
  # PANVK_OVERLAP (aus, solange nicht gesetzt): Vertex/Fragment-Überlappung + Barrieren-Diagnose, siehe README
  patch -d "$MS" -p1 < "$P/patches/mesa-0001-panvk-jm-overlap.patch"
  # PANVK_INDEX_RANGE_HINT (aus, solange nicht gesetzt): indizierte Draws ohne GPU-seitige Min/Max-Suche, die Runtime
  # nennt den Indexbereich (RECOMP_GPU_INDEX_HINT=1). NFS-Prüfbild 204 -> 88 ms GPU. Nur lokal, nicht für Mesa upstream.
  patch -d "$MS" -p1 < "$P/patches/mesa-0003-panvk-jm-index-range-hint.patch"
  # Varying-Pool in 1-MB-Blöcken (kein Anlegen/Freigeben großer BOs je Bild); PANVK_BO_STATS=1 zählt BOs je Pool
  patch -d "$MS" -p1 < "$P/patches/mesa-0004-panvk-jm-varying-slab-bo-stats.patch"
fi

# --- Host-Werkzeuge (mesa_clc, vtn_bindgen2, panfrost_compile) nativ ---
if [[ ! -x $H/bin/panfrost_compile ]]; then
  meson setup "$MS/build-host" "$MS" --buildtype=release -Dgallium-drivers= -Dvulkan-drivers=panfrost -Dplatforms= \
    -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dllvm=enabled \
    -Dmesa-clc=enabled -Dprecomp-compiler=enabled -Dvalgrind=disabled -Dlibunwind=disabled -Dbuild-tests=false
  ninja -C "$MS/build-host" -j"$J" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
  mkdir -p "$H/bin"
  cp "$MS/build-host/src/compiler/clc/mesa_clc" "$MS/build-host/src/compiler/spirv/vtn_bindgen2" "$MS/build-host/src/panfrost/clc/panfrost_compile" "$H/bin/"
fi

# --- Mesa PanVK armv7 ---
[[ -f $MS/build-armv7/build.ninja ]] || meson setup "$MS/build-armv7" "$MS" --cross-file "$X/meson-cross.ini" --prefix=/usr \
  --libdir=lib --buildtype=release -Db_ndebug=true -Dc_link_args=-Wl,--build-id=sha1 -Dcpp_link_args=-Wl,--build-id=sha1 \
  -Dgallium-drivers= -Dvulkan-drivers=panfrost -Dplatforms=x11 -Dglx=disabled -Degl=disabled -Dgbm=disabled \
  -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dllvm=disabled -Dmesa-clc=system -Dprecomp-compiler=system \
  -Dvalgrind=disabled -Dlibunwind=disabled -Dzstd=enabled -Dbuild-tests=false -Dvulkan-layers= -Dtools=
ninja -C "$MS/build-armv7" -j"$J" src/panfrost/vulkan/libvulkan_panfrost.so

# --- SDL 3.4.16 armv7 (mit PanVK-Patch) ---
if [[ ! -f $X/SDL3/lib/libSDL3.so.0 ]]; then
  cat > "$X/armv7-musl.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR arm)
set(CMAKE_C_COMPILER $X/bin/cc)
set(CMAKE_CXX_COMPILER $X/bin/c++)
set(CMAKE_AR $X/bin/ar)
set(CMAKE_RANLIB $X/bin/ranlib)
set(CMAKE_FIND_ROOT_PATH $S)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(PKG_CONFIG_EXECUTABLE $X/bin/pkg-config)
EOF
  rm -rf "$X/sdl-src" "$X/sdl-build"; mkdir "$X/sdl-src"; tar xzf "$A/dl/SDL3-3.4.16.tar.gz" -C "$X/sdl-src" --strip-components 1
  patch -d "$X/sdl-src" -p1 < "$P/patches/sdl-0001-allow-nonconformant-vulkan.patch"
  # ruhende Command Buffer geben Treiberspeicher frei, Deskriptor-Caches nur bei Bedarf (NFS: 1,4 GB -> 840 MB)
  patch -d "$X/sdl-src" -p1 < "$P/patches/sdl-0002-vulkan-release-idle-cmdbufs.patch"
  cmake -S "$X/sdl-src" -B "$X/sdl-build" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$X/armv7-musl.cmake" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$X/SDL3" -DCMAKE_INSTALL_LIBDIR=lib -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
    -DSDL_INSTALL_DOCS=OFF -DSDL_X11=ON -DSDL_WAYLAND=OFF -DSDL_KMSDRM=OFF -DSDL_VULKAN=ON -DSDL_PIPEWIRE=ON -DSDL_PULSEAUDIO=ON \
    -DSDL_ALSA=ON -DSDL_JACK=OFF -DSDL_SNDIO=OFF -DSDL_HIDAPI_LIBUSB=OFF -DSDL_RPATH=OFF > "$X/sdl-configure.log"
  cmake --build "$X/sdl-build" -j"$J" > "$X/sdl-build.log" 2>&1 && cmake --install "$X/sdl-build" > /dev/null
fi

# --- rt32: musl-Lader, PanVK, SDL, alle Abhängigkeiten (auch die per dlopen geladenen) ---
rm -rf "$R"; mkdir -p "$R/lib" "$R/icd"
cp "$S/lib/ld-musl-armhf.so.1" "$R/lib/"
llvm-strip --strip-debug -o "$R/lib/libvulkan_panfrost.so" "$MS/build-armv7/src/panfrost/vulkan/libvulkan_panfrost.so"
cp -L "$X/SDL3/lib/libSDL3.so.0" "$R/lib/"
for l in libvulkan.so.1 libX11.so.6 libXext.so.6 libXrandr.so.2 libXrender.so.1 libXcursor.so.1 libXi.so.6 libXfixes.so.3 \
         libXss.so.1 libXtst.so.6 libxkbcommon.so.0 libdbus-1.so.3 libasound.so.2 libpulse.so.0 libpipewire-0.3.so.0 libcurl.so.4; do
  [[ -f $S/usr/lib/$l ]] && cp -L "$S/usr/lib/$l" "$R/lib/"
done
todo=$(ls "$R"/lib/*.so*)
while [[ -n $todo ]]; do
  set -- $todo; f=$1; shift; todo="$*"
  for need in $(readelf -d "$f" 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p'); do
    [[ $need == libc.so || -f $R/lib/$need ]] && continue
    src=$(ls "$S/usr/lib/$need" "$S/lib/$need" 2>/dev/null | head -1) || true
    [[ -n $src ]] || { echo "fehlt in der Sysroot: $need"; continue; }
    cp -L "$src" "$R/lib/$need"; todo="$todo $R/lib/$need"
  done
done
printf '{"file_format_version":"1.0.1","ICD":{"library_path":"/home/user/vita/rt32/lib/libvulkan_panfrost.so","api_version":"1.4"}}\n' > "$R/icd/panfrost_icd.armv7.json"
cat > "$R/run32" <<'EOF'
#!/bin/sh
# run32 <32-Bit-Programm> [args]: ein armv7-musl-Programm mit den 32-Bit-Bibliotheken aus rt32/ starten (ohne root, ohne /lib)
R=$(cd "$(dirname "$0")" && pwd)
export VK_DRIVER_FILES=$R/icd/panfrost_icd.armv7.json VK_ICD_FILENAMES=$R/icd/panfrost_icd.armv7.json
exec "$R/lib/ld-musl-armhf.so.1" --library-path "$R/lib:${RT32_EXTRA_LIBS:-}" "$@"
EOF
chmod +x "$R/run32"
echo "rt32: $R ($(du -sh "$R" | cut -f1), $(ls "$R/lib" | wc -l) Bibliotheken)"

if [[ $DEPLOY == 1 ]]; then
  . "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
  ssh "$TAB" 'rm -rf vita/rt32 && mkdir -p vita/rt32'
  tar -C "$R" -c . | ssh "$TAB" 'tar -C vita/rt32 -x'
  echo "auf dem Tablet: ~/vita/rt32/run32 <programm>"
fi
