# Plan: Vita-Spiele auf dem SM-T510 flüssig – Leitspiel Need for Speed Most Wanted

## Kontext

Der Nutzer will, dass die Spiele flüssig laufen. Grundlage ist der direkte Modus (`native32/`, `vita32` + selbst gebautes
PanVK 26.3.1 armv7). Der 64-Bit-Rekompilier-Weg ruht: Er hängt am System-Mesa 25.2.7 (nur Vulkan 1.0), und bei
GPU-gebundenen Spielen bringt übersetzter CPU-Code nichts.

**Entscheidungen des Nutzers (2026-12-03)**
- Leitspiel ist **NFS Most Wanted (PCSB00183)**: heute 4–7 fps im Rennen, Ziel stabile 30 fps (das Spiel begrenzt selbst auf 30).
- **Kleine Bildabweichungen sind erlaubt**: schnelle, nicht bitgenaue Shader, F16, schmalere Formate.
  Nicht gewünscht: Auflösung unter 960×544 und abgeschaltete Effekte.
- **Ein großer Umbau ist erlaubt.**

**Warum es schwer ist.** Die Mali-G71 MP2 liefert bei 845 MHz ~40 GFLOPS FP32 bzw. ~81 FP16. Das ist nur etwa
das 1- bis 1,5-Fache der Vita-GPU. Jeder Mehraufwand der Übersetzung fehlt direkt an Bildrate.

**NFS-Rennen heute** (`library/measure/PCSB00183/B-f16.txt`, `Q-srgbvar.txt`)
- ~157 ms GPU pro Bild bei 9 Szenen und 370–440 Draws; die 3D-Szene selbst rendert NFS nur in 640×368.
- Fragment 58 %, Vertex/Tiler 43 %. Beide Seiten laufen nacheinander (Summe ~101 %).
- Ohne Pixel-Shader bleiben 68 ms. Für 33 ms müssen also **beide** Seiten auf etwa ein Fünftel.
- Der GPU-Takt liegt im Mittel bei 770–820 MHz statt 845 MHz.

**Ursachen laut Code-Analyse, grob nach erwartetem Gewinn**
1. **Shader:** Die übersetzten Pixel-Shader haben im Median ~420 Mali-Befehle.
   - Prädikation wird ein `if` je Befehl (`gfx/usse_spirv.c:2825`).
   - Sprünge ohne strukturierte Form werden eine Schleife um ein `switch` (`:2719`).
   - Indizierte Registerbänke landen als Scratch-Arrays im Speicher (`:405-437`).
   - Uniforms (~1,5 KB je Stufe) kommen per UBO statt aus der FAU.
   - Ein „opaque zero/one“ verhindert Konstantenfaltung (`:2260`).
2. **`robustBufferAccess` ist fest an** (`gfx/gfx_gpu.c:442`).
   - Bifrost kann keinen begrenzten Load, also verpackt PanVK jeden SSBO-Load in eine Verzweigung.
   - Das trifft den ganzen Vertex-Abruf (nur SSBO + `gl_VertexIndex`) und die LDST-Fenster, geschätzt 10–25 % der Vertexzeit.
   - `tests/shaderstat` legt sein Device ohne Robustheit an, seine Offline-Zahlen sind deshalb zu optimistisch.
3. **Breite Texturformate** (signed, 16 Bit, F16, U2F10F10F10) gehen als RGBA32F mit 16 B pro Texel auf die GPU
   (`gfx_gpu.c:1253`, `:1397`). Das ist die 2- bis 8-fache Texturbandbreite.
4. **Load/Store:**
   - Tiefe wird immer gespeichert, Farbe immer geladen und gespeichert.
   - Jeder Split durch View-Pässe oder FRAGCOLOR-Kopien kostet ≈1 ms (`gfx_gpu.c:5010-5074`).
5. **Bildtakt:**
   - Der VBlank wird doppelt abgewartet (`gfx/display.c:200`, `:297`). Das ergibt höchstens 30 fps, bei Verspätung 20 fps.
   - Der VBlank ist ein 60,00-Hz-Softwareraster ohne Bezug zum Panel, das erzeugt Judder.
6. **CPU:**
   - Aufrufe zwischen Gastmodulen kosten 4 Systemaufrufe (≈1–2 µs, `platform/native_arm32.c`, `core/main.c`).
   - Der Kernel hat keinen 32-Bit-vDSO (`CONFIG_COMPAT_VDSO` fehlt), jedes Uhrlesen ist also ein Systemaufruf.
     `RECOMP_HITCH_LOG=50` steht in jedem Startskript und schaltet ~20 davon pro Draw ein.
   - Es gibt keine Thread-Affinität, und LwMutex hat keinen Schnellpfad.
   - `AllocMemBlock` nullt alles vorab, das erzeugt zram-Druck.
7. **System:**
   - `scripts/tablet/auto-rotate.sh:111` ruft auch im Spiel alle 0,5 s `xrandr --query` auf.
   - Es gibt keinen Spiel-Taktmodus (GPU-devfreq simple_ondemand, Drosselung ab 76 °C).

**Nicht im Plan:**
- der 64-Bit-Weg;
- Auflösung unter 1× und Effekte aus (`RECOMP_GPU_SKIP_*`), weil der Nutzer das nicht will;
- ein Mesa-Update: 26.3.1 ist aktuell, und der neue Kraid-Compiler gilt erst ab Valhall;
- Vertex/Fragment-Überlappung ohne Abhängigkeiten pro Ressource (Bildfehler, höchstens 12 %).

## Befund 2026-12-03 (Live-Zähler, synthetische Tests, Prüfstand) – ändert die Reihenfolge

Daten: `library/measure/PCSB00183/lagebild-1203-*`, `noindexed-1203*`; Tests `tests/gpuprobe/drawbench.c`, `uploadbench.c`.

**Gemessen**
- NFS-Rennen live (1070–1226 Draws, 254–264 ms GPU/Bild): JS1 (Vertex/Tiler/Compute) 76 %, JS0 (Fragment) 24 %.
- Prüfbild `race-1` mit festem Takt: 205 ms. Hauptszene (640×368, 4×MSAA, 452 Draws) 147,6 ms, davon ~57 ms Pixel
  (`RECOMP_GPU_ALL_NULL_FS=1`: 90,6 ms). Schattenkarte (240 Draws, nur Tiefe) 39 ms. Vertex/Job-Seite zusammen ~129 ms (63 %).
- **Indizierte Draws kosten auf PanVK/G71 das 21-Fache:** 1000 Mini-Dreiecke je Bild, nicht indiziert 3,0 µs je Draw,
  indiziert 63 µs (Indexpuffer 4 KB) bis 68 µs (16 MB). Grund: `CmdDrawIndexed` läuft immer über den indirekten Pfad
  (`jm/panvk_vX_cmd_draw.c:1771-1809`): je Draw Write-Value-Job, Min/Max-Suche als Compute-Job, Helfer-Job, dann der IDVS-Job,
  als Abhängigkeitskette. Das Job-Protokoll des Prüfbilds zeigt genau das (437 Draws: 1309 Compute, 438 Write value).
- Hochrechnung für das Prüfbild: 692 Draws × ~60 µs ≈ 42 ms von 205 ms. Im Spiel noch nicht per A/B bestätigt.

**Widerlegt**
- Die Deskriptor-Kopierjobs je Draw kosten nur ~2,5 µs je Draw (~3 ms je Bild).
- Puffer-Uploads sind billig (1 MB in 0,4–1,1 ms).
- `RECOMP_GPU_NO_INDEXED=1` greift im Native-Fetch-Pfad nicht (Job-Protokoll bytegleich); die alte Notiz „wirkungslos“ war kein Test.
- `noidvs` (+4 %) und `PANVK_DEBUG=` ohne linear (±0) bringen auf dem Prüfbild nichts.

**Prüfstand**
- Das Dashboard lastet die GPU im Leerlauf zu ~95 % aus: vor jedem Replay `pkill -STOP -x phoenix-home`, danach `-CONT`.
- GPU-devfreq `min_freq` für die Messung auf 845000000 (doas), danach zurück auf 343000000.
- So streut das Replay nur noch ±0,2 ms. `scripts/gpu-bench.sh` macht beides noch nicht; die Zeilen in `results.tsv` sind ungültig.

**Umgesetzt (2026-12-03):** `patches/mesa-0003-panvk-jm-index-range-hint.patch` + `RECOMP_GPU_INDEX_HINT=1`
(in `native32/nativ-env.sh`). Prüfbild 204 → 88 ms, Bild bytegleich; Rennen live 254–264 → 64–99 ms GPU, 4 → 10–15 fps.
NFS ist danach pixelgebunden (JS0 99 %).

**Nächste Schritte, in dieser Reihenfolge**
1. Speicher: Mit dem Hinweis hält der Treiber ~1,4 GB GPU-Speicher, das Spiel swappt und stürzt nach Minuten ab.
   Am Prüfbild `drm-total-memory` mit/ohne Hinweis messen; Verdacht Varying-Puffer je Draw (Indexbereich × Stride).
2. Gegenprobe der anderen Spiele mit dem Schalter (Rayman, FFX-2, osu!, Pingo): Bild und Bildrate.
3. `scripts/gpu-bench.sh`: Dashboard anhalten und GPU-Takt festhalten, Referenzen neu aufnehmen.
4. Pixel-Seite (jetzt der Engpass): Hauptszene 640×368 mit 4×MSAA, ~57 ms Pixel-Shader im Prüfbild.

## Phase 0 – Messbasis, die ohne den Nutzer läuft (1–2 Tage)

Heute kostet ein NFS-A/B ~4 min (`scripts/nfs-measure.sh`), und die Ergebnisse streuen.
- **0.1 Replayer fürs Tablet:** `native32/build-replay32.sh` baut `runtime/debug/gfxreplay.c` als armv7 → `~/vita/rt32/replay32`.
  Quellen wie in `runtime/debug/build_replay.sh`, Flags wie in `native32/build-vita32.sh`.
- **0.2 Prüfbilder:** 3 NFS-Rennbilder aus dem festen Spielstand (`savedata0.nach-prolog`) per `RECOMP_CAPTURE_FRAMES`
  → `library/bench/PCSB00183/` (git-ignoriert). Gegenproben: Rayman-Level, FFX-2 im Konzert und im Kampf.
- **0.3 Prüfstand `scripts/gpu-bench.sh`:**
  - prüft zuerst `pgrep -f "vita32 game"`;
  - spielt jedes Bild N-mal mit `RECOMP_GPU_FENCE_STATS=1` ab;
  - schreibt GPU-ms je Szene, GPU- und CPU-Takt (devfreq `trans_stat`) und Temperaturen;
  - vergleicht das Bild mit der Referenz (`src/nativ/dev/framediff.py`);
  - Ergebnis nach `library/bench/results.tsv`.
- **0.4 Shader-Autopsie:** je Draw die Original-USSE-Befehle (`RECOMP_DUMP_GXP` + `runtime/debug/usse_dis.c`), die
  SPIR-V-Größe, die Mali-Takte und die GPU-Zeit (`RECOMP_GPU_FLUSH_EACH`).
  - Die Mali-Takte kommen aus `tests/shaderstat`, das dafür ein Device mit denselben Features wie die Runtime anlegt.
  - Ergebnis: Top-20-Tabelle mit dem Faktor „Mali-Takte je USSE-Befehl“ und der Ursache.
- **0.5 Offline auf dem Laptop:** PanVK für x86 mit Mesas drm-shim (`src/panfrost/drm-shim/panfrost_noop.c`,
  `PAN_GPU_ID=6000` = G71) und `shaderstat` für x86. Das liefert Mali-Takte in Sekunden.
- **0.6 CPU-Obergrenze:** neuer Schalter `RECOMP_GPU_NULL_DRAWS=1` (nichts wird eingereicht, sonst läuft alles gleich)
  → NFS-fps bei „kostenloser GPU“. Dazu `RECOMP_GPU_STATS`, `RECOMP_WAIT_STATS=60`, das SIGUSR1-Importhistogramm,
  `strace -c -f` und `/proc/pressure/memory`.
- **0.7 Darstellung:** `native32/gpuload.py` zeigt zusätzlich die GPU-Zeit des Xorg-Prozesses (glamor-Kopie statt Flip?)
  und des Present-Passes.

**Abnahme:**
- Die Replay-GPU-Zeit stimmt mit der Live-Zeit auf ±10 % überein.
- Ein Prüfstandslauf dauert unter 1 min.
- Autopsie-Tabelle und CPU-Obergrenze für NFS liegen vor.

## Phase 1 – Schnelle Gewinne (wenige Tage, jeweils A/B auf dem Prüfstand)

- **1.1 Robustheit aus:** `robustBufferAccess` per Schalter abschaltbar (`RECOMP_GPU_ROBUST=0`, `gfx_gpu.c:442`).
  Auf GPU-Fehler prüfen (dmesg, Bildvergleich), dann auf Mali Standard.
- **1.2 VBlank-Doppelwarten beheben:** Die abgewartete Kante wird je Thread gemerkt, ein WaitVblankStart in derselben
  Periode kehrt sofort zurück. Vorher je Spiel mit `RECOMP_PRESENT_AT_VBLANK=0` und `RECOMP_VBLANK_TRACE` bestätigen (Pingo, NFS).
- **1.3 Uhrlesen ohne Systemaufruf:**
  - `RECOMP_HITCH_LOG` nur noch in Messläufen. Es kommt raus aus der Vorlage `native32/start-native.osu.sh`, aus
    `native32/vita-native.sh` und aus `store/publish.py`.
  - Die Runtime-Uhr liest den ARM-Zähler (CNTVCT/CNTFRQ) statt `clock_gettime`. Vorher auf dem Tablet prüfen.
- **1.4 auto-rotate:** `xrandr --current` bzw. eine billige Lebendprüfung statt `--query`; während Spielen (Pause-Datei) ganz still.
- **1.5 Schalter auf dem NFS-Prüfstand messen:**
  - `BIFROST_MESA_DEBUG=noidvs`
  - `RECOMP_GPU_HDR_RG11B10=1`
  - `MESA_VK_WSI_DEBUG=linear` statt `PANVK_DEBUG=linear`, damit interne Ziele AFBC/Kachelung behalten
  - `RECOMP_GXM_FINISH_LAZY=1`
  - „opaque zero/one“ auf Mali weglassen

  Was hilft, wird Standard oder Spieleinstellung.
- **1.6 Spieleinstellungen dauerhaft:** `store/publish.py` baut jedes Startskript aus der osu-Vorlage, Handänderungen gehen
  dabei verloren (z. B. `noidvs` bei FFX-2). Spielspezifische Zeilen kommen künftig aus `library/packs/<ID>/`.
- **1.7 Taktmodus:** `scripts/tablet/phoenix-power game on|off` (doas ohne Passwort ist dafür schon eingerichtet).
  - Setzt die GPU-devfreq `min_freq` auf 845 MHz und für den A73-Cluster ein hohes Minimum.
  - `home/session.sh` schaltet um Spielstart und -ende herum.
  - Danach ein 10-min-Temperaturlauf. Das Einspielen braucht einmal root; das frage ich beim Nutzer an.
- **1.8 Thread-Lage:** Hauptthread, Draw-Thread und libgxm-Displayqueue auf die A73 (cpu6–7), Shaderbau-Worker auf
  die A53 (`core/kernel.c` `thread_main`, `core/main.c` `game()`).

**Abnahme:**
- NFS-GPU-Zeit im Replay messbar gesunken, Ziel −15 bis −25 %.
- Pingo hat keinen 20/30-fps-Deckel mehr.
- Im Hitch-Log gibt es keine periodischen Ausreißer über 50 ms.
- Der Takt bleibt im Spiel bei 845 MHz, oder die Drosselung ist dokumentiert.

## Phase 2 – Shader (Kern)

- **2a Gezielt im vorhandenen Übersetzer** (`gfx/usse_spirv.c`), Reihenfolge nach der Autopsie:
  - Prädikation als `select` statt als `if` je Befehl;
  - indizierte Bänke ohne Scratch, wo die Indizes begrenzt sind;
  - Uniforms nur einmal laden;
  - Umwandlungen und Packen streichen, die im Fast-Modus unnötig sind.
- **2b IR-Compiler nach `src/nativ/docs/shader-compiler.md`** (der große Umbau). Er kommt, wenn nach 2a der Faktor
  „Mali-Takte je USSE-Befehl“ der Top-Programme über ~2 bleibt.
  - Lifter USSE → SSA-IR: Repeats über die Adressierung aus `usse.c`, Prädikate als bool, Sprünge als strukturierte
    Schleifen statt Schleife um ein switch.
  - IR-Interpreter mit Differenztest gegen `usse.c` auf dem Laptop.
  - SPIR-V-Ausgabe, dann Passes (tote Werte, Umwandlungen, CSE, Konstanten), dann Fast-Modus (GPU-Rundung, F16-Ketten).
  - Neue Dateien im eigenen Repo (`native32/shaderc/`). In Nativ nur der Einhängepunkt mit
    `RECOMP_SHADER_COMPILER=old|fast` und Rückfall je Programm.

**Abnahme:** NFS-Fragment-Zeit im Replay ≤ 35 ms (heute ~91), Bild innerhalb der framediff-Toleranz, danach A/B im Spiel.

## Phase 3 – Vertex-Seite und Bandbreite

- **Fester Vertex-Abruf** über Vulkan-Vertex-Attribute (`SDL_GPUVertexAttribute`) für alle direkt unterstützten Formate;
  der SSBO-Abruf (`usse_spirv.c:2252-2323`) bleibt nur als Rückfall.
- **Uniforms in die FAU:** Mesa-Patch 0002 mit dem geplanten Bildvergleichstest reparieren (offline −20 bis −58 % Vertex-Takte).
- **Schmale Texturformate** statt RGBA32F: R16G16B16A16_SFLOAT, 16-Bit-SNORM/UNORM, A2B10G10R10 usw.

**Abnahme:** NFS Vertex/Tiler im Replay ≤ 25 ms (heute ~67).

## Phase 4 – CPU-Seite und gleichmäßiger Bildtakt

Kommt vor Phase 3, wenn 0.6 eine CPU-Grenze unter 30 fps zeigt.
- Stubs zwischen Gastmodulen direkt aufs Ziel patchen (`native_patch_stubs`). Nur echte HLE-Funktionen laufen noch
  durch die Runtime.
- TLS ohne set_tls: Gast-`mrc p15,0,Rt,c13,c0,3` beim Laden auf `c13,c0,2` (TPIDRURW) umschreiben.
- LwMutex/LwCond-Schnellpfad mit ldrex/strex statt Übergang + globalem `klock`.
- Present ohne Renderer-Lock (`ui/window.c`, Present-Pfad). Den VBlank an die tatsächlichen Presents koppeln, damit die
  60,00-Hz-Drift keinen Judder mehr erzeugt.
- Speicher: frische Seiten nicht nullen, beim Freigeben `MADV_DONTNEED` (`core/sysmem.c`).

**Abnahme:**
- NFS-CPU-Zeit pro Bild unter 30 ms mit `RECOMP_GPU_NULL_DRAWS=1`.
- Present-Abstände 33,3 ms ± 2 ms (`RECOMP_PRESENT_TRACE`).

## Phase 5 – Pass-Struktur (nur, was dann noch fehlt)

- Tiefe und Farbe auf DONT_CARE, wo niemand liest.
- Weniger Splits durch View-Pässe und FRAGCOLOR-Kopien.
- Sichtbarkeitsabfragen ohne zweiten Draw mit einem Atomic je Pixel.
- rot-Pass liest direkt aus dem Ziel und spart Blit und Submit.

**Gesamtziel:** NFS-Rennen stabil mit 30 fps, also GPU und CPU je ≤ 30 ms pro Bild.

## Arbeitsregeln

- Vor jedem Test auf dem Tablet `pgrep -f "vita32 game"`. Die Tablet-IP über `kdeconnect-cli -l` oder einen Netzscan
  finden, Host-Key vergleichen.
- Nie den Nutzer testen lassen. Ich prüfe selbst über Prüfstand, Spielstand-Läufe, `xwd`-Bilder und Logs und melde mich
  erst am Ende.
- root-Schritte (phoenix-power einspielen, profiling, unstable_ioctls) nur mit ausdrücklicher Freigabe je Aktion.
- Nativ-Änderungen in `patches/nativ-aarch64-musl-panvk.patch` sichern (`git -C src/nativ diff HEAD`, neue Dateien vorher
  `add -N`), nie nach upstream pushen. Mesa-Änderungen als `patches/mesa-*.patch`.
- Jede Änderung bleibt hinter einem Schalter, bis A/B und Bildvergleich bestanden sind.

## Verifikation

- **Prüfstand (Phase 0):** GPU-ms je Bild und Szene, Bildvergleich mit Toleranz, Takt und Temperatur in jeder Zeile.
- **Im Spiel:** `scripts/nfs-measure.sh` vom festen Spielstand (fps, GPU-ms, Mali-Zähler), `native32/gpuload.py`,
  `RECOMP_PRESENT_TRACE`, `RECOMP_HITCH_LOG` nur in Messläufen.
- **Gegenproben nach jeder Phase:** Rayman (Ziel 60 fps), FFX-2, osu! und Pingo. Kein Rückschritt, Bild gleich.
