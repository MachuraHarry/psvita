# PS Vita nativ auf dem Galaxy Tab A 10.1 (SM-T510, postmarketOS)

Vita-Spiele und -Homebrew laufen auf dem Tablet **nativ**. [Project Nativ](https://github.com/TheLostPantheon/nativ)
übersetzt den ARM-Code einer Vita-Anwendung **einmal** nach C. Daraus entsteht ein normales aarch64-Programm für
postmarketOS (musl) mit Grafik über SDL3-GPU → Vulkan (Mesa PanVK, Mali-G71).

Die Arbeitsteilung: **Der Laptop übersetzt und baut, das Tablet spielt.**

> In dieses Repo kommen weder Firmware noch Spiele, Lizenzen oder Fremdquellen (siehe `.gitignore`).
> Spiele nur aus eigenen Dumps oder freie Homebrew.

## Stand (2026-11-29)

| Phase | Status |
|---|---|
| 0 Infrastruktur | ✅ SSH per WLAN (`user@tablet`), USB liefert nur Gadget Serial (siehe Probleme) |
| 1 Vulkan auf der G71 | ✅ SDL3-GPU-Dreieck mit 60 fps über PanVK 25.2.7 (mit SDL-Patch und Flags) |
| 2 Nativ auf dem Laptop | 🔶 Firmware 3.74 importiert, Homebrew osu!octave übersetzt |
| 3 Port aarch64 + musl | 🔶 Runtime kompiliert und linkt, osu!octave-Build fürs Tablet läuft |
| 4–7 | offen (Menü/Launcher fürs Tablet geplant, siehe unten) |

Details und Messwerte: [`notes/phase3-x86-audit.md`](notes/phase3-x86-audit.md).

## Kurzfassung: ein Spiel übersetzen und bauen

```sh
# komplett: VPK (oder entpackter Ordner) -> Tablet-Programm
scripts/vita-build.sh ~/Downloads/spiel.vpk

# nur neu übersetzen + bauen (Nativ-Update, nachgefundener Code)
scripts/vita-build.sh --rebuild OSU000001

# nur das C neu kompilieren
scripts/vita-build.sh --build OSU000001

# zusätzlich die Laptop-Version (x86) als Referenz
scripts/vita-build.sh --rebuild OSU000001 --laptop
```

Ergebnis: `library/decrypted/<TITEL-ID>/recomp/aarch64/<titel-id>`.

Die einzelnen Schritte hinter dem Skript (`vitarecomp` = `src/nativ/.venv/bin/python src/nativ/pipeline/vitarecomp.py`,
mit `ATIV_DUMP=~/psvita/library`):

| Schritt | Befehl | Wie oft | Dauer (osu!octave) |
|---|---|---|---|
| Aufnehmen | `vitarecomp add <ordner> --no-build` | einmal | < 1 s |
| Einlesen | `vitarecomp import <ID>` | einmal / Update | < 1 s |
| Analysieren | `vitarecomp analyze <ID>` | einmal / nach Funden | ~2 min |
| ARM → C | `vitarecomp recompile <ID>` | einmal / nach Funden | ~5,5 min |
| C → aarch64 | `ATIV_LINUX_TOOLCHAIN=… RECOMP_CPU=generic python3 runtime/build.py …` | einmal / nach Funden | ~15–20 min |

**Jede Anwendung wird einmal übersetzt, danach startet sie sofort.** Neu übersetzt wird nur nach einem Spiel-Update,
nach einem Nativ-Update oder wenn das Spiel auf Code trifft, den die Analyse übersehen hat (Exit-Code 2,
`missed_functions.txt`).

## Einrichtung (einmalig, Laptop)

```sh
cd ~/psvita
# 1. Nativ klonen und Patches anwenden
git clone https://github.com/TheLostPantheon/nativ.git src/nativ
git -C src/nativ checkout v0.1.6 -b aarch64-musl
git -C src/nativ apply ../../patches/nativ-aarch64-musl-panvk.patch
python3 -m venv src/nativ/.venv && src/nativ/.venv/bin/pip install -r src/nativ/requirements.txt

# 2. Cross-Toolchain (zig -> aarch64-musl, SDL 3.4.16 mit Patch, zlib, FFmpeg) samt Alpine-Sysroot, ~5 min, ohne root
scripts/setup-aarch64-toolchain.sh

# 3. Firmware (offiziell von Sony, 3.74) importieren
ATIV_DUMP=~/psvita/library src/nativ/.venv/bin/python src/nativ/pipeline/vitarecomp.py firmware firmware/PSP2UPDAT.PUP
```

Die Firmware-URL steht in Sonys Update-Liste:
`http://fus01.psp2.update.playstation.net/update/psp2/list/eu/psp2-updatelist.xml`.

## Auf dem Tablet starten

Nötige Umgebung für PanVK auf der G71 (Mesa 25.2.7):

```sh
export DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority          # XFCE/Xorg-Sitzung
export PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1             # PanVK auf Bifrost v6 freischalten
export SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1            # unser SDL-Patch: nicht-konformen Treiber zulassen
```

Ein Spiel startet (wie `vitarecomp run`) im Ordner `recomp/` mit
`./<binary> game.img <einsprung-hex> 100000000000`. Der Einsprung steht nach dem Build in `recomp/aarch64/entry`.
Das Deploy-Werkzeug, das das automatisiert, ist geplant.

### GPU-Test (Phase-1-Abnahme)

```sh
tests/gpuprobe/build.sh && scp tests/gpuprobe/out/* user@tablet:vita/gpuprobe/
ssh user@tablet 'cd vita/gpuprobe && DISPLAY=:0 XAUTHORITY=~/.Xauthority \
  PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1 PROBE_NOCLIP=1 ./gpuprobe 10'
```

`vkfeat` listet die Vulkan-Features, die für SDL/Nativ zählen, `present` prüft die X11-Präsentation.

## Patches

| Datei | Wofür |
|---|---|
| `patches/nativ-aarch64-musl-panvk.patch` | musl hat kein `execinfo.h` → `backtrace_compat.h` (`_Unwind_Backtrace` + `dladdr`). `shaderClipDistance` wird abgewählt (G71 hat es nicht, Nativ nutzt es nicht), dazu ein Fallback ohne Extras. Titel-IDs von Homebrew (`[A-Z0-9]{9}`) werden akzeptiert. |
| `patches/sdl-0001-allow-nonconformant-vulkan.patch` | SDL lehnt nicht-konforme Vulkan-Treiber ab. Mit `SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1` wird PanVK trotzdem genutzt. |

Beide sind so gehalten, dass sie upstream gehen können (Nativ: aarch64/musl-Support, SDL: Testschalter).

## Verzeichnisse

| Pfad | Inhalt | im Git |
|---|---|---|
| `scripts/` | `vita-build.sh`, `setup-aarch64-toolchain.sh` | ja |
| `patches/` | Patches für Nativ und SDL | ja |
| `tests/gpuprobe/` | Vulkan/SDL3-GPU-Tests fürs Tablet | ja |
| `notes/` | Audit, Messwerte, Stand | ja |
| `src/nativ` | Nativ-Klon (Branch `aarch64-musl`) | nein |
| `toolchain/`, `sysroot-aarch64/` | Cross-Toolchain, Alpine-Sysroot | nein |
| `firmware/`, `library/`, `homebrew/`, `dumps/` | Firmware, Nativ-Bibliothek, Spiele | **nie** |

## Bekannte Probleme

- **USB-Netz fehlt:** Der 6.18-Kernel hat `CONFIG_USB_G_SERIAL=y`. Das legacy-Gadget belegt den USB-Controller, sodass
  postmarketOS kein NCM/RNDIS anlegen kann. Abhilfe: im Kernel `=n` setzen (configfs-ACM/NCM bleiben an).
- **Mesa:** Auf dem Tablet läuft Alpines Mesa 25.2.7. PanVK auf der G71 ist dort Vulkan 1.0 und nicht konform. Es fehlen
  `shaderClipDistance`, `fragmentStoresAndAtomics` und BC-Texturen (Nativ hat einen BC-Fallback). Mesa 26.3 (Vulkan 1.3
  für Bifrost v6) ist noch zu testen.
- **RAM:** 2-GB-Modell (1891 MB) + 2,8 GB zram. Für die großen 3D-Titel wird das eng.

## Geplant: Menü fürs Tablet

- **Tablet:** Vollbild-Menü (SDL3 + ImGui) mit Spielkacheln, Touch und Controller. Startet Spiele aus
  `~/vita/games/<TITEL-ID>/`, zeigt „muss nachgebaut werden“ an, mit `.desktop`-Eintrag.
- **Laptop:** `vita-deploy` bringt neue Spiele aufs Tablet, holt Fundstellen (`missed_functions.txt`) zurück, baut nach
  und sichert Spielstände.
