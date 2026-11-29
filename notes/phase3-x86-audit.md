# Phase-3-Audit: Nativ → Linux/aarch64/musl  (2026-11-29, Nativ v0.1.6 @ 1707e50)

Quelle: ~/psvita/src/nativ

## Ergebnis: Der Port ist klein
- **Generiertes C** (recompiler/rt.h, recomp.py): portables C, keine x86-Intrinsics.
  NEON wird skalar nachgebildet (LANE8/PACK8/SATS ...). Es gibt aarch64-Fastpaths
  (FPCR.DN/FZ, NaN-Check per FPSR), denn macOS/arm64 ist schon eine unterstützte Plattform.
- **Runtime**: Alle Asm-Stellen haben einen `__aarch64__`-Zweig (main.c FPCR, kernel.c yield,
  verify.c uc_mcontext.pc). Gastspeicher: mmap(MAP_NORESERVE), Seitengröße per sysconf → OK.
- **build.py**: Wählt bei aarch64 schon `-mcpu=`. Cross-Build gibt es nur für Windows →
  für aarch64 Patch nötig, oder Workaround mit RECOMP_CPU=generic + RECOMP_CFLAGS + CC.
- **Toolchain**: Die Linux-Toolchain ist `zig cc` (Ziel x86_64-linux-gnu.2.28). zig kann
  `aarch64-linux-musl` direkt → idealer Cross-Compiler. setup-toolchain.sh hart auf x86_64.

## musl-Baustellen
1. `<execinfo.h>`/`backtrace()`: main.c, audio/ngs.c, platform/platform_posix.c.
   Unter musl nicht vorhanden → `#ifdef __GLIBC__` + Stub oder `__builtin_frame_address`-Walk
   (Frame-Pointer werden behalten).
2. `pthread_getname_np`: musl ≥ 1.2.3 hat es (Alpine edge ok).
3. `dladdr`: musl hat es.
4. debug/verify.c REG_RIP: nur VERIFY-Builds, aarch64-Zweig existiert.

## Vulkan-Anforderungen (SDL 3.4.16 GPU + Nativ)
- SDL3 hart: independentBlend, sampleRateShading, imageCubeArray.
- SDL3 Opt-out möglich (Nativ nutzt sie derzeit, abschaltbar per Property):
  samplerAnisotropy, depthClamp, shaderClipDistance, drawIndirectFirstInstance.
- Nativ zusätzlich: robustBufferAccess + fragmentStoresAndAtomics (fällt ohne zurück).
- API-Version 1.0 angefordert. Formate: BC1–BC4 werden abgefragt (Fallback vorhanden),
  D24S8, sonst D32S8 (G71/PanVK prüfen!), R11G11B10F, RGBA16F/32F.
- → Phase-1-Check auf dem Tablet: `vulkaninfo | grep -E 'independentBlend|sampleRateShading|imageCubeArray|depthClamp|shaderClipDistance|drawIndirectFirstInstance|samplerAnisotropy|robustBufferAccess|fragmentStoresAndAtomics'`

## Stand 2026-11-29 (nachts)
- Firmware 3.74 offiziell von Sony: ~/psvita/firmware/PSP2UPDAT.PUP (133834240 B, sha256 6ef6dc8d…86cf)
- Cross-Toolchain: ~/psvita/toolchain/ativ-linux-aarch64 (zig 0.15.2 → aarch64-musl, SDL 3.4.16, zlib, FFmpeg 7.1.1 mit
  Nativs Decodern). Neu bauen: ~/psvita/scripts/setup-aarch64-toolchain.sh. Sysroot: ~/psvita/sysroot-aarch64 (Alpine 3.23).
  Hinweis: Alpine 3.23 hat nur SDL 3.2.26 → Nativ braucht 3.4 (SDL_GPUVulkanOptions u. a.), daher eigenes SDL.
- Nativ-Patch (Branch aarch64-musl, nicht committet): ~/psvita/patches/nativ-0001-musl-backtrace.patch
  → backtrace_compat.h (_Unwind_Backtrace + dladdr), unter qemu verifiziert.
- Build: `ATIV_LINUX_TOOLCHAIN=~/psvita/toolchain/ativ-linux-aarch64 RECOMP_CPU=generic python3 runtime/build.py <base> <out>`
  → alle 61 Runtime-Dateien + ImGui kompilieren, Binary linkt, startet unter qemu. build.py braucht KEINE Änderung.
- Phase-1-Test: ~/psvita/tests/gpuprobe (build.sh → out/ aufs Tablet kopieren, ./gpuprobe 10)
- Tablet-UI laut pmbootstrap: xfce4 (X11) → SDL mit X11 + Wayland gebaut.

## Phase 1 – Ergebnis auf dem Tablet (2026-11-29)
Zugang: ssh user@tablet (WLAN, Key). USB liefert nur Gadget Serial (CONFIG_USB_G_SERIAL=y im 6.18-Kernel).
Tablet: Kernel 6.18.65, 1891 MB RAM (2-GB-Modell), zram 2,8 GB, Xorg+XFCE, **Mesa 25.2.7 (Alpine, KEIN Fork)**.
GPU-devfreq: simple_ondemand, 343–845 MHz.
PanVK 25.2.7 auf G71: nur mit PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1. Vulkan 1.0, meldet sich als nicht konform.
  Fehlend: shaderClipDistance, fragmentStoresAndAtomics, fillModeNonSolid, multiDrawIndirect, BC-Kompression, geometryShader.
  Vorhanden: alles andere, was SDL braucht; D24S8/D32S8/R11G11B10F/RGBA16F/RGBA32F; ETC2/ASTC.
SDL-Hürden: (1) Konformitätsprüfung → Patch sdl-0001 (Hint SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1)
            (2) shaderClipDistance → in Nativ abgewählt (nutzt es nicht), Patch in nativ-aarch64-musl-panvk.patch
**gpuprobe: Dreieck gezeichnet, 60 fps (VSync) → Phase-1-Kriterium technisch erfüllt.**
Aufruf: DISPLAY=:0 XAUTHORITY=~/.Xauthority PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1 PROBE_NOCLIP=1 ./gpuprobe 10
Offen: BC-Fallback von Nativ prüfen, GPU-DVFS unter Last, pstore (braucht root), Mesa 26.3 (Vulkan 1.3 für v6) testen.

## Homebrew-Test osu!octave (2026-11-29, abgebrochen)
- Firmware entschlüsselt: ~/psvita/library/firmware/3.74 (ATIV_DUMP=~/psvita/library, Python: src/nativ/.venv)
- osu!octave 1.12 (BSD, OSU000001): ~/psvita/homebrew/osu-octave (VPK + data-maps.zip). VitaDB-API lieferte [].
- Nativ-Patch: TITLE_RE akzeptiert jetzt Homebrew-IDs ([A-Z0-9]{9}), steckt im Nativ-Patch.
- add, import, analyze ok (11901 Funktionen, 2 min). recompile auf Wunsch abgebrochen → fortsetzen mit
  `ATIV_DUMP=~/psvita/library .venv/bin/python pipeline/vitarecomp.py recompile OSU000001` (dann build).
