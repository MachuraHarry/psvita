# Phoenix System auf dem Galaxy Tab A 10.1 (SM-T510, postmarketOS)

Vita-Spiele und -Homebrew laufen auf dem Tablet **nativ**. [Project Nativ](https://github.com/TheLostPantheon/nativ)
übersetzt den ARM-Code einer Vita-Anwendung **einmal** nach C. Daraus entsteht ein normales aarch64-Programm für
postmarketOS (musl) mit Grafik über SDL3-GPU → Vulkan (Mesa PanVK, Mali-G71).

Die Arbeitsteilung: **Der Laptop übersetzt und baut, das Tablet spielt.**

> In dieses Repo kommen weder Firmware noch Spiele, Lizenzen oder Fremdquellen (siehe `.gitignore`).
> Spiele nur aus eigenen Dumps oder freie Homebrew.

Der eigene Code steht unter der [GNU GPL, Version 2 oder später](LICENSE). Die Schrift Noto Sans steht gesondert unter der
SIL OFL 1.1 (`dashboard/assets/LICENSE-Noto.txt`).

## Stand (2026-12-03)

| Phase | Status |
|---|---|
| 0 Infrastruktur | ✅ SSH per WLAN (`$TABLET`, Schlüssel) und per USB-Netz (`ssh user@172.16.42.1`, seit 2026-12-03) |
| 1 Vulkan auf der G71 | ✅ SDL3-GPU-Dreieck mit 60 fps über PanVK 25.2.7 (mit SDL-Patch und Flags) |
| 2 Nativ auf dem Laptop | 🔶 Firmware 3.74 importiert, Homebrew osu!octave übersetzt |
| 3 Port aarch64 + musl | 🔶 Runtime kompiliert und linkt, osu!octave-Build fürs Tablet läuft |
| 4–7 | 🔶 Dashboard/Launcher läuft auf dem Tablet (Kacheln, Touch/Stick, Start + Rückkehr), Rest offen |
| **Direkter Weg** (ohne Übersetzen) | ✅ Vita-Code läuft nativ im 32-Bit-Modus (`native32/`), Mesa PanVK 26.3.1 als 32-Bit-Treiber (Vulkan 1.3 auf der G71). Spielbar: Rayman Origins, Minecraft (30 fps), osu!octave, Pingo, Borderlands 2 (~15 fps), Final Fantasy X-2 HD (bis in die erste Spielszene); NFS Most Wanted fährt mit ~15 fps statt 4–6 und bleibt dabei (seit 2026-12-04 ohne Speicherwachstum, siehe Leistungsanalyse) |
| **Lokaler Store** | ✅ Fertige Spielordner auf dem Laptop, **Store**-App (erste Kachel der Startseite) auf dem Tablet. Nur das Heimnetz, kein PKG und kein Entschlüsseln auf dem Tablet |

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

## Verbindung zum Tablet

Die Skripte erreichen das Tablet per **SSH mit Schlüssel** (ohne Passwort). Das Ziel steht in `TABLET`
(`user@rechner` oder `user@192.168.x.x`). Ist die Variable leer, lesen die Skripte `TABLET=` aus `local.conf`
im Repo-Root. Die Datei bleibt lokal (`.gitignore`); die Vorlage ist `local.conf.example`.

```sh
cp local.conf.example local.conf   # TABLET=user@192.168.x.x eintragen
set -a; . ./local.conf; set +a     # für die Beispiele in dieser Anleitung
ssh "$TABLET"
```

- **Feste Adresse:** im Router eine feste DHCP-Zuweisung für das Tablet vergeben, sonst wechselt die IP.
- **Schnelltest:** `ssh -o BatchMode=yes -o ConnectTimeout=5 "$TABLET" uname -a`. Kommt eine Ausgabe, ist das
  Tablet erreichbar.

Der Benutzer auf dem Tablet heißt in dieser Anleitung `user`.

### Einmalige Einrichtung (wenn SSH noch nicht geht)

Am Tablet (Terminal in XFCE oder serielle Konsole, siehe unten):

```sh
sudo apk add openssh
sudo rc-update add sshd default && sudo rc-service sshd start
ip -br addr show wlan0            # zeigt die WLAN-IP
```

Am Laptop den Schlüssel hinterlegen: `ssh-copy-id user@<IP>`. Danach am Tablet das Standardpasswort ändern
(`passwd`) oder in `/etc/ssh/sshd_config` `PasswordAuthentication no` setzen.

### Notfall: serielle Konsole über USB (IP vergessen, WLAN weg)

Der 6.18-Kernel stellt über USB eine serielle Konsole bereit (Gadget Serial). Am Laptop erscheint sie als
`/dev/ttyACM1`. `ttyACM0` ist das WWAN-Modem des Laptops. Prüfen mit
`journalctl -k | grep -A3 'Gadget Serial'`.

```sh
sudo chmod a+rw /dev/ttyACM1      # einmalig bis zum Abstecken; dauerhaft: sudo usermod -aG uucp $USER (neu anmelden)
picocom -b 115200 /dev/ttyACM1    # oder: screen /dev/ttyACM1 115200   (beenden: Strg-A Strg-X bzw. Strg-A k)
```

Dort einloggen und `ip -br addr show wlan0` ausführen, so findet man die IP wieder.

### Später: USB-Netz

Mit einem Kernel ohne `CONFIG_USB_G_SERIAL=y` (siehe Bekannte Probleme) legt postmarketOS wieder sein USB-Netz an.
Dann geht es ohne WLAN: `ssh user@172.16.42.1`. Am Laptop erscheint dafür ein neues Netzwerkinterface (`usb0` bzw.
`enp…u…`).

### Bildschirm und Rechte

- Programme mit Fenster brauchen per SSH `DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority` (XFCE-Sitzung von `user`).
- `sudo`/`doas` verlangen ein Passwort. Paketinstallationen (`apk add`) und Dinge wie `/sys/fs/pstore` muss deshalb
  der Mensch am Tablet erledigen.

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

## Bildschirm auf den PC spiegeln

```sh
scripts/tablet/mirror/build.sh        # einmalig: phoenix-mirror-grab auf dem Tablet bauen (/usr/local/bin)
scripts/mirror.sh                     # 960x600 mit 60 fps im mpv-Fenster; --size 1280x800, --fps 30, --record x.ts
```

Das Tablet hat keinen Hardware-Encoder. `phoenix-mirror-grab` holt den Scanout direkt vom Display (DRM, card1).
Die Mali-GPU verkleinert das Bild, dreht es und rechnet es in YUV um. Danach kodiert libx264 (ultrafast, zerolatency), und ssh trägt den Strom zu mpv.
Das kostet rund 3 der 8 Kerne. Bei 1280x800 reicht es nur für etwa 35 fps.

## Ein VPK-Spiel testen: Schritt für Schritt

Zum Begriff: Nativ **dekompiliert nicht** zu lesbarem Quellcode. Es **rekompiliert**, das heißt der ARM-Maschinencode
wird automatisch in C übersetzt und dieses C neu kompiliert. Das C ist Maschinencode in C-Form und nicht zum Lesen
gedacht.

Kopieren und Starten übernimmt `scripts/vita-deploy.sh <TITEL-ID> --run`. Die Schritte darunter sind dasselbe von Hand.

**1. Auf dem Laptop übersetzen und bauen** (siehe oben):

```sh
cd ~/psvita
scripts/vita-build.sh ~/Downloads/spiel.vpk        # gibt am Ende die TITEL-ID aus, z. B. OSU000001
```

**2. Aufs Tablet kopieren.** Mitkommen müssen das Binary samt `libSDL3.so.0` und `entry`, die Speicherabbilder
(`*.img`) und der Ordner `fs/`. `fs/app0` ist ein Link auf die Spieldateien, `tar -h` kopiert deshalb deren Inhalt.
Auf dem Tablet gibt es kein rsync.

```sh
T=OSU000001; TAB=$TABLET
O=~/psvita/library/decrypted/$T/recomp
ssh $TAB "mkdir -p vita/games/$T"
tar -C $O/aarch64 -c . | ssh $TAB "tar -C vita/games/$T -x"
tar -C $O -ch game.img $(cd $O && ls *.img | grep -v '^game.img$') fs | ssh $TAB "tar -C vita/games/$T -x"
```

Homebrew-Daten unter `ux0:data` gehören nach `fs/ux0/data/`. Bei osu!octave sind das die Beatmaps aus
`data-maps.zip` (Ordner `osu/`).

**3. Auf dem Tablet starten** (per SSH, das Bild erscheint auf dem Tablet-Bildschirm):

```sh
ssh $TAB
cd ~/vita/games/OSU000001
export DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority
export PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1
export RECOMP_MODULES=$(ls *.img | grep -v '^game.img$' | paste -sd,)   # z. B. libgxm_es4.img,libgpu_es4.img
export RECOMP_TITLE=OSU000001
./osu000001 game.img $(cat entry) 100000000000 2>&1 | tee session.log
```

- Mit `RECOMP_GFX=soft` läuft der Software-Renderer statt Vulkan: langsam, aber gut zum Eingrenzen.
- **Exit-Code 2** mit `missed_functions.txt` bedeutet, dass das Spiel auf Code gestoßen ist, den die Analyse übersehen
  hat. Dann die Datei zurück auf den Laptop holen, mit Nativ in die Seeds übernehmen (`vitarecomp run` macht das per
  `take_missed`) und `scripts/vita-build.sh --rebuild <ID>` ausführen. Das soll das Deploy-Werkzeug automatisieren.
- Absturz oder schwarzes Bild: `session.log` und `dmesg` ansehen.

**Speicherplatz:** Das Root-Dateisystem des Tablets hat nur 3,4 GB. Spiele liegen deshalb auf der userdata-Partition
(24 GB, als `/data` eingehängt; `~/vita` ist ein Link auf `/data/vita`). Pakete mit `apk --no-cache` installieren.

### GPU-Test (Phase-1-Abnahme)

```sh
tests/gpuprobe/build.sh && scp tests/gpuprobe/out/* "$TABLET":vita/gpuprobe/
ssh "$TABLET" 'cd vita/gpuprobe && DISPLAY=:0 XAUTHORITY=~/.Xauthority \
  PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1 PROBE_NOCLIP=1 ./gpuprobe 10'
```

`vkfeat` listet die Vulkan-Features, die für SDL/Nativ zählen, `present` prüft die X11-Präsentation.

## Direkter Weg: Vita-Code ohne Übersetzen (32 Bit)

Vita-Code ist 32-Bit-ARM. Das Tablet führt ihn in einem 32-Bit-Prozess direkt aus (`CONFIG_COMPAT=y`). Damit Spiel,
Runtime und Grafiktreiber im selben Prozess laufen und Sony-Aufrufe Nanosekunden statt 2,5 µs (Signal-Falle) kosten,
braucht es den ganzen Grafik-Stack in 32 Bit. Alpine liefert PanVK für armv7 nicht, wir bauen ihn selbst:

```sh
scripts/setup-armv7-mesa.sh --deploy      # Mesa PanVK 26.3.1 + SDL 3.4.16 für armv7-musl, Laufzeitordner rt32/ aufs Tablet
# auf dem Tablet (ohne root, ohne 32-Bit-Pakete im System):
~/vita/rt32/run32 ./programm32           # musl-Lader + Bibliotheken aus rt32/, PanVK per VK_DRIVER_FILES
```

| Ergebnis (2026-11-29) | |
|---|---|
| `native32/loader32` | osu!octave läuft nativ durch Startcode und Libc-Init (400 Sony-Aufrufe in 4 ms) |
| `native32/trapbench` | Signal-Falle 2,5 µs, Systemaufruf 0,18 µs, Funktionsaufruf 0,003 µs |
| Import-Übergang (nachgestellt, 2026-12-04) | ~0,35 µs: zweimal `set_tls` (je ~0,16 µs) plus Register-/VFP-Sicherung, siehe `platform/native_arm32.c`; 7× billiger als die Signal-Falle |
| PanVK 26.3.1 armv7 | **Mali-G71 MC2, Vulkan 1.3**, 162 Extensions, `fragmentStoresAndAtomics` ja (25.2.7/64 Bit: Vulkan 1.0) |
| gpuprobe 32 Bit | SDL3-GPU-Dreieck, 60 fps |

**Leistung (osu!octave):** Engpass war die Fragment-Engine der G71 (92 % ausgelastet, Fenster 3–7 fps), obwohl nur
1 Render-Pass mit ~30 Draws pro Frame. Ursache: PanVKs verschränktes Mali-Kachellayout für Bilder. Mit
`PANVK_DEBUG=linear` läuft das Fenster mit **60 fps**. Messwerkzeuge: `native32/gpumess.sh` (GPU-Engine-Zeit über
Panfrost-fdinfo, braucht `profiling=1` als root), `RECOMP_WINDOW_PROF=1` (Zeit pro Abschnitt der Fensterschleife),
`RECOMP_METRICS=1`.

**Mali-Leistungszähler** (`panquick` aus Mesa, `unstable_ioctls=Y` als root): GPU 97 % aktiv, ALU-Auslastung
~89 % je Kern, 11 Takte pro Pixel, Speicherbus unkritisch. Ursache: Nativs USSE→SPIR-V-Übersetzung bildet die
F32→F16-Rundung der Vita bitgenau nach (~25 Befehle pro Wert, je Pixel). Mit `RECOMP_GPU_F16=native` rundet die GPU
selbst: Fenster **18–30 fps** statt 5–10 bei Bewegung. Weitere Tablet-Einstellungen: `PANVK_DEBUG=linear`,
`RECOMP_ANISO=1`, `RECOMP_POST_AA=0`, `RECOMP_PRESENT_IDLE_MS=250` (siehe `native32/start-native.osu.sh`).
Offen: Audio-Aussetzer (~1 alle 3–4 s), weitere Shader-Verschlankung.

### Zentrale Runtime und gemeinsame Einstellungen (seit 2026-11-30)

Alle Spiele im direkten Modus nutzen **eine** Runtime und **eine** Einstellungsdatei auf dem Tablet:

| Datei auf dem Tablet | Quelle im Repo | Inhalt |
|---|---|---|
| `~/vita/rt32/vita32` | `native32/out/vita32` (`build-vita32.sh`) | die Runtime (vorige Fassung: `vita32.prev`) |
| `~/vita/rt32/nativ-env.sh` | `native32/nativ-env.sh` | gemeinsame Einstellungen: PanVK-Schalter, `PANVK_DEBUG=linear`, F16-Modus, Audio-Puffer, ... |
| `~/vita/games/<ID>/start-native.sh` | Vorlage `native32/start-native.osu.sh` | liest `nativ-env.sh` ein, setzt nur Spielspezifisches (Module, Titel, Einsprung, Sonderfälle wie `noidvs` bei FFX-2) |

```sh
native32/build-vita32.sh && native32/deploy-runtime.sh   # Runtime + Einstellungen für alle Spiele einspielen
```

Eine andere Runtime nur für ein Spiel (zum Testen): im Startskript vor dem `.`-Aufruf `VITA32=./vita32-test` setzen.
Die Umstellung der vorhandenen Spiele machte `native32/migrate-start-scripts.py` (Sicherungen `start-native.sh.vor-zentral`,
`vita32.vor-zentral`). Dabei bekamen PKGj, Pingo, osu!, PCSB00560 und Left Seat `RECOMP_GPU_F16_TYPES=1` dazu, das ihren
älteren Skripten fehlte.

### DLC (Zusatzinhalte)

Ein DLC gilt nur als gekauft, wenn sein Ordner da ist, wie auf der Vita: im Spielordner `fs/addcont0/<DLC-ID>/` (auf der
Vita `ux0:addcont/<Titel-ID>/<DLC-ID>/`). Sonst antwortet `sceAppUtilDrmOpen` mit `SCE_APPUTIL_ERROR_DRM_NO_ENTITLEMENT`
(`0x80100660`) und das Spiel spielt ohne. Vorher galt jedes DLC als gekauft: Valhalla Knights 3 meldete „Downloaded Content
has been added“. DLCs aus dem eigenen Dump: `library/decrypted/<ID>/addcont/<DLC-ID>/` -- `vita-native.sh` kopiert sie mit.
`RECOMP_ADDCONT_ALL=1` im Startskript: alle DLCs gekauft (altes Verhalten). Protokoll: `addcont: <ID> -> licensed / not
installed`.

### Lokaler Store (seit 2026-11-30)

Die Spiele passen nicht alle gleichzeitig auf das Tablet. Entschlüsselt wird weiterhin nur auf dem Laptop
(`vita-native.sh`, Abbilder und `app0` liegen unter `library/decrypted/<ID>/`). Der Store verteilt danach genau den
Ordner, den das Tablet schon spielt: kein PKG, kein RIF, kein Schlüssel und kein Entschlüsseln auf dem Tablet.
Dieselbe Serverdatei läuft zum Test auf dem Laptop und später auf dem Linux-Rechner; es gibt kein zweites Format.
Pakete und das Zugangstoken liegen unter `store/library/` und bleiben aus dem Git (die Regel `library/` in
`.gitignore`).

**Was ein Paket ist.** `native32/store-publish.sh <TITEL-ID>` schreibt den Baum, den `vita-native.sh` per `tar`
auf das Tablet legt. Grundspiel und jedes DLC sind getrennte Pakete.

| Paket | Inhalt |
|---|---|
| `store/library/packages/<ID>/base/` | `game.img`, Modul-Bilder, `native.tbl`, `start-native.sh`, `fs/app0/` ohne `*.elf` |
| `store/library/packages/<ID>/dlc/<DLC-ID>/` | `fs/addcont0/<DLC-ID>/` aus `library/decrypted/<ID>/addcont/` |

`manifest.json` nennt jeden relativen Pfad mit Größe, SHA-256 und Dateirechten. `meta.json` trägt Titel und Version
aus `app0/game.json`. Nicht im Paket: `vita32` und `~/vita/rt32/` (einmal auf dem Tablet), `fs/sa0` (nur ein Verweis
auf die gemeinsame Schrift), Spielstände (`fs/savedata0`), Trophäen (`fs/ux0`), Shader-Cache und Protokolle. Beim
erneuten Laden ersetzt das veröffentlichte `start-native.sh` eine danach von Hand geänderte Fassung auf dem Tablet.
`DEMO00001` bekommt wie bei `vita-native.sh` die Zeile `RECOMP_GAME_OPTIONS=online`; Sony-Hosts bleiben gesperrt.

```sh
native32/vita-native.sh PCSB00079          # wie bisher: entschlüsseln, Abbilder, einmal aufs Tablet
native32/store-publish.sh PCSB00079        # denselben Baum in den Store legen (Grundspiel und DLCs)
python3 store/server.py --self-test        # Bind, Token, Bereichsanfrage, Ablehnung einer öffentlichen Adresse
```

**Server** (`store/server.py`, nur die Python-Standardbibliothek, Port **8765**). Er bindet die LAN-Adresse, über die
der Rechner `192.168.178.1` erreicht (auf dem Laptop `192.168.178.95`), nie `0.0.0.0`. Eine öffentliche Adresse lehnt
er vor dem `listen` ab. Jede Verbindung, deren Gegenstelle nicht privat ist (`192.168.0.0/16`, `10.0.0.0/8`,
`172.16.0.0/12`), bekommt 403; `127.0.0.1` gilt dafür nicht als LAN (`--trust-loopback` nur für den Selbsttest).
Ohne `Authorization: Bearer <token>` kommt 401. Das Token erzeugt der erste Start (`store/library/token`, Modus
`0600`) und steht nicht in der mDNS-Antwort (`_phoenixstore._tcp`, leerer TXT-Eintrag). Bereichsanfragen (`Range`)
setzen einen abgebrochenen Download fort. Pfade mit `..` werden nicht ausgeliefert.

Die Firewall des Rechners muss den Port zusätzlich auf das Heimnetz begrenzen. Auf dem Laptop:

```sh
sudo ufw allow from 192.168.178.0/24 to any port 8765 proto tcp comment 'Phoenix store, LAN only'
systemd-run --user --unit=phoenix-store --description='Phoenix store, LAN only' \
  python3 -I /home/harry/psvita/store/server.py
```

`PHOENIX_STORE` (früher `NATIV_STORE`) oder `--root` setzt das Paketverzeichnis, `--bind` die Adresse, wenn der Rechner nicht über
`192.168.178.1` hinausgeht, `--port` einen anderen Port (ohne mDNS, etwa für einen Testserver neben dem Dienst).

Der Katalog liest Kategorie, Altersstufe und Content-ID aus der `param.sfo` im Paket, die Region aus dem Präfix der
Titel-ID und `added` aus der Zeit der `meta.json`. Beschreibung, Genre, Herausgeber und Jahr kommen optional aus einer
von Hand gepflegten Datei `<store>/info/<ID>.json` (bleibt wie die Pakete außerhalb von Git):

```json
{ "description": "…", "genre": "Rollenspiel", "publisher": "…", "year": "2014" }
``` `systemctl --user status phoenix-store` zeigt den laufenden Dienst; ein so gestarteter
Dienst gilt bis zum Abmelden.

**Tablet.** `home/build-on-tablet.sh` legt `store/client.py` nach `~/vita/store-client.py`. Daneben einmal
`~/vita/store.json` (Modus `0600`), der Rechner im URL muss eine private Adresse sein:

```json
{ "url": "http://192.168.178.95:8765", "token": "…" }
```

Der Client folgt keinen HTTP-Weiterleitungen. Er lädt nach `~/vita/incoming/<ID>/`, prüft Größe und SHA-256, setzt
die Rechte aus dem Manifest und benennt den Ordner erst dann auf `~/vita/games/<ID>/` um. Eine unvollständige Datei
wird per Bereichsanfrage fortgesetzt; stimmt die Prüfsumme danach nicht, lädt er sie einmal neu. Läuft das Spiel
(Arbeitsverzeichnis des `vita32`-Prozesses), wird nicht ersetzt und nicht gelöscht. Vor dem Löschen wandern
`fs/savedata0` und `fs/ux0` nach `~/vita/saves/<ID>/` und kommen bei der nächsten Installation desselben Titels
zurück. `fs/sa0` wird wieder auf `~/vita/system/sa0` gezeigt, wenn die Schrift dort liegt. Ein DLC löscht nur
`fs/addcont0/<DLC-ID>/`. Freier Platz: Paketgröße plus 64 MiB.

**Store-App im Dashboard.** Die erste Kachel der Startseite öffnet den Store (`home/qml/StoreApp.qml`,
`home/src/store_client.cpp`) im Aufbau des PS5-Stores: **Entdecken** (Motiv über den ganzen Bildschirm, wechselt alle
8 s, darunter Reihen), **Durchsuchen** (Raster, Sortierung Neu/Name/Größe, Filter, Suche über die Bildschirmtastatur)
und **Downloads** (laufender Download mit Tempo und Restzeit, Warteschlange, in dieser Sitzung fertige). ✕ auf einer
Karte öffnet die Produktseite mit Herunterladen/Spielen, „…“-Menü (Löschen, Abbrechen), Erweiterungen, Medien und
Spieldetails; △ lädt direkt. Downloads laufen nacheinander, jeder fertige meldet sich als Toast. Der Client meldet den
Fortschritt auch innerhalb großer Dateien (`progress`/`bytes`-Zeilen). Ein neuer Ordner mit `start-native.sh`
erscheint von selbst in der Bibliothek. Die App spricht nur mit `~/vita/store-client.py`.

Geprüft am 2026-11-30 mit Pingo (`GRZB00003`, etwa 10 MB, 148 Dateien): jede Datei des Pakets stimmt mit
`~/vita/games/GRZB00003` überein, außer dem dort von Hand ergänzten `start-native.sh`. Laden, Löschen und erneutes
Laden vom Tablet behält eine Marker-Datei in `fs/savedata0`. Das schon installierte Pingo wurde dafür nicht ersetzt.

### Hänger untersuchen (seit 2026-11-30)

`kill -USR1 <pid>` (Prozess `.../rt32/vita32 game.img`) schreibt ins Spielprotokoll: jeden Thread mit letztem Systemaufruf
und Rücksprungadressen auf seinem Gast-Stack, die Zahl aller Systemaufrufe (zwei Aufnahmen nebeneinander zeigen, was eine
Warteschleife aufruft) und wer welche Sperre hält. Dazu `RECOMP_CALLER_HIST=<import>,...` (von wo im Spielcode, gezählt) und
`RECOMP_STRCMP_LR=0x<adresse>` (welche Zeichenketten dort verglichen werden). `RECOMP_RTC_DATE=JJJJ-MM-TT` stellt die Uhr
des Spiels auf einen anderen Tag.

**Valhalla Knights 3 (PCSB00432), offen:** Nach „New Game“ bleibt es in „Now Loading“. Ausgeschlossen: DLC (behoben, s. o.),
Datum, `sceRtcGetAccumulativeTime` (war ein Platzhalter mit 0, jetzt echt), unvollständige Kopie (902 MB ≈ Europa-Fassung),
Spielstand. Befund: Nach dem Kartenwechsel-Skript liest das Spiel nichts mehr aus `masterPSP2/GxArchivedFile000.dat`; die
Arbeits-Threads 12/13 schlafen, der Hauptthread läuft im Bildtakt weiter. Verdacht: ein verlorenes Wecksignal bei
`sceKernelSignalLwCond`/`WaitLwCond` -- als Nächstes die Weckrufe dieser Bedingungen verfolgen.

### Weitere Spiele im direkten Modus: `native32/vita-native.sh <vpk>`

Ein Befehl, **ohne Rekompilieren** (Nativs Analyse genügt, Sekunden bis 2 Minuten): aufnehmen, Abbilder + Tabelle,
aufs Tablet, Startskript. Komprimierte FSELFs gehen über `fself2elf`, verschiebbare Hauptprogramme werden nach
0x81000000 gelegt. Systemdaten (Schriften, `sa0:`) aus Sonys offiziellem „systemdata“-PUP.

| Spiel | Ergebnis |
|---|---|
| Rayman Origins (PCSB00079) | läuft, im Level ≈ 51 fps (46–52, 4 min gemessen am 2026-12-04, `library/measure/PCSB00079/rayman-2026-12-04.txt`; vorher ≈ 36) |
| osu!octave (OSU000001) | läuft: Bild, Ton, Touch, 18–30 fps (GPU-gebunden) |
| Pingo (GRZB00003) | läuft auf Anhieb, 19–29 fps (CPU-gebunden) |
| Minecraft: PlayStation Vita Edition (PCSB00560) | spielbar, 30 fps (2026-12-04) |
| Left Seat (SKYH00001) | stürzt in libgxm ab: braucht `sceSharedFb*`, fehlt in Nativ (libpgf + sa0-Schriften laufen schon) |
| Need for Speed Most Wanted (PCSB00183) | spielbar: Fahrszene Fairhaven 14,4 fps konstant über 9 min (13,0–14,6), Downtown ~10 fps; GPU-gebunden, siehe unten |
| Borderlands 2 (PCSF00570) | spielbar: ~15 fps im Spiel, Intro-Video ~30 fps (2026-12-04); Himmel, Objekte und Bildflackern behoben, siehe unten |
| Final Fantasy X-2 HD (PCSB00394) | läuft: Launcher, Titelstart (`sceAppMgrLoadExec`), Magic-Plugins zur Laufzeit, Intro-Video (H.264); erste Spielszene (Konzert) 14–24 fps (2026-12-04, vorher ~10; GPU-gebunden, siehe unten) |

**NFS Most Wanted, blauer Film (behoben):** SNCs Farbumrechner (`0x81158462`) nutzt `vzip` mit gleichem Quell- und
Zielregister, laut ARM „UNPREDICTABLE“. Der A9 der Vita liefert das Gewünschte, auf dem Tablet ergibt Weiß beim A53
(0, 0, 1, 1) = blauer Film und beim A73 (0, 0, 0, 0) = fehlende Elemente. `native_arm32.c` ersetzt die Folge beim Laden
durch eine gleich lange, definierte (Tabelle `cpu_fixes`, greift für jedes Spiel mit dieser Bytefolge).

**Borderlands 2 (PCSF00570): Himmel, Objekte, Bildflackern (behoben 2026-12-04).** Drei Fehler, alle in der
gemeinsamen Runtime, sie gelten also für jedes Spiel. Danach liefen auch Minecraft mit 30 fps und NFS weiter mit ~15 fps.
Bau und Start: `docs/spiele-portieren.md`.

- **Schwarzer Himmel:** USSE-Befehle `VDUAL` mit skalarem Ergebnis (`frsq` bis `flog`) schrieben nur eine Lane. Auf der
  Vita geht das Ergebnis an alle Lanes der Maske. Der Höhennebel bekam deshalb in `.w` eine 0 statt `exp2`. Behoben in
  beiden Shader-Wegen (`usse.c`, `usse_spirv.c`).
- **Objekte kamen und gingen:** Die Sichtbarkeitsabfragen zählen in einem Fragment-Shader per `atomicAdd`. Ohne
  Farbausgabe übersprang PanVK diesen Shader, alle Zählungen waren 0. Jetzt schreibt der Shader eine Farbe, die das
  Blending (`ZERO, ONE`) wieder verwirft (`vis_query.frag`, `gfx_gpu.c`).
- **Ganz kurz alle Objekte weg (Flackern):** Das Spiel lief der Display Queue um bis zu zwei Einträge voraus und malte
  schon in einen Puffer, der noch gezeigt werden sollte. Auf der Konsole wartet die GPU auf den Fragment-Sync des
  Puffers, die Runtime zeichnete dagegen sofort. Jetzt wartet `BeginScene`, bis kein Eintrag der Queue den Sync mehr
  hält (Freigabe beim Flip, `gxm_sony.c`, `gpu.c`). Im Intro sind das 11–15 ms je Szene, die Bildrate bleibt gleich.
  `RECOMP_FLIP_WAIT_MS` (Standard 200 ms, 0 = aus) und der Dashboard-Schalter „Flackerschutz“ (Einstellungen > Spiele
  > Leistung) schalten es ab, falls ein Spiel damit hakt. Diagnose: `RECOMP_LOG_FLIP=1` zeigt Szenen, Queue-Einträge,
  Flips und Presents mit Zeitstempel.

**Final Fantasy X-2 HD (PCSB00394): zwei Programme, Plugins zur Laufzeit, Filme (behoben 2026-11-30).**

Das Spiel besteht aus dem Launcher (`eboot.bin` = `ffx2_GameLauncher`, Einsprung `0x81006900`) und dem eigentlichen
Spiel `ffx2_phyreApp.self` (Einsprung `0x810008d4`), das der Launcher per `sceAppMgrLoadExec` startet. Die Runtime
ersetzt dann den Prozess durch das vorbereitete Abbild `exec/<datei.self>/{game.img,native.tbl,entry}` neben `vita32`
(`apputil.c`). Last Mission (`SideStory.self`) ist noch nicht vorbereitet (gleicher Weg).

```sh
native32/vita-native.sh PCSB00394                       # Launcher, Module, Spieldaten (einmal)
native32/vita-native-exec.sh PCSB00394 ffx2_phyreApp.self --patch 2cb772:1e:9e   # phyre: Analyse, Abbild, Tabelle, Patch
src/nativ/.venv/bin/python native32/mkplugin.py library/decrypted/PCSB00394/app0/FFX-2_Data/GameData/PSVitaData/magic/Release
# die .nmod-Dateien neben die .suprx aufs Tablet (843 Stück, 496 MB, gepackt ~15 s):
R=library/decrypted/PCSB00394/app0/FFX-2_Data/GameData/PSVitaData/magic/Release
tar -C $R -c $(cd $R; ls *.nmod) | gzip -1 | ssh "$TABLET" "gzip -d | tar -C vita/games/PCSB00394/fs/app0/${R#*app0/} -x"
```

Fehlt auf dem Tablet `~/vita/games/PCSB00394/exec/ffx2_phyreApp.self/` (game.img, native.tbl, entry), hängt FFX-2 im
Launcher bei schwarzem Bild und 30 fps; das Log wiederholt endlos `sceAppMgrLoadExec: no prepared image at
exec/ffx2_phyreApp.self/` (2026-12-04 nach einer Neuinstallation gesehen). Abhilfe: das Skript oben erneut ausführen oder
`tar -C library/decrypted/PCSB00394/native -c exec | ssh … tar -C ~/vita/games/PCSB00394 -x`.

Drei Stellen waren zu lösen:

1. **Effektzeiger (Byte-Patch):** `0x812cb75c` führt `bfc r5, #28, #3` aus und löscht damit Markierungsbits über der
   Adresse. Auf der Vita liegen Heap-Adressen über `0x80000000`, hier bei `0x1xxxxxxx`: Bit 28 gehört zur Adresse,
   der Zugriff landete ungemappt. Im phyre-Abbild wird daraus `bfc r5, #30, #1` (Dateioffset `0x2cb772`: `0x1e` → `0x9e`,
   `vita-native-exec.sh --patch`).
2. **Magic-Plugins (`sceKernelLoadStartModule`):** Für jeden Zauber lädt phyre ein eigenes `magic_NNNN.suprx`
   (843 Stück, Modul `MagicScript`, ELF-Typ `0xfe04`, alle bei `0x81000000` gelinkt, also auf phyres Adresse). Jedes
   exportiert `DynamicLibrary_396E80E1` und `DynamicLibrary_6D5C7788`; phyre importiert genau diese und ruft über das
   zurückgegebene Objekt auf. Ohne Lader kam 0 zurück → Absturz bei `ldr r1, [r7]` (`0x8123cae4`).
   - `native32/mkplugin.py` wandelt jedes entschlüsselte `*.suprx.elf` in eine verschiebbare `*.suprx.nmod`
     (Segmente, absolute Relokationen mit Zielwert relativ zur Basis, Import-Stubs, Exporte, `module_start/stop`).
     Verträgt die Relokationstypen ABS32/TARGET1 und ARM/Thumb MOVW/MOVT; PC-relative bleiben, wie sie sind.
   - Die Runtime (`native_arm32.c`, `native_module_load`) legt das Modul in den ersten freien Bereich zwischen
     `0x98000000` und `0xa0000000` (innerhalb der Abbild-Abbildung, bis 32 Module zugleich), trägt die Relokationen
     ein, lenkt die Stubs in die Runtime, meldet die Exporte an (das neueste Modul gewinnt) und löst alle schon
     aufgelösten Importe neu auf (`hle_refresh_resolved` in `main.c`). Beim Entladen wird alles zurückgenommen und
     der Speicher freigegeben.
   - `kernel.c` (nur direkter Modus): `sceKernelLoadStartModule`, `sceKernelLoadModule`, `sceKernelStartModule`,
     `sceKernelStopUnloadModule`, `sceKernelStopModule`, `sceKernelUnloadModule`. Ohne `.nmod` neben der Datei:
     `0x8002d01c` (Modul nicht gefunden).
3. **Schwarzes Bild nach „New Game“:** Das Intro `Video/OPA_us_v1.mp4` lief über die Ersatz-`SceAvPlayer`-Funktionen
   der Runtime, die jede Quelle ablehnen; das Spiel wartete dann ewig auf den Film (10 fps, schwarz). Jetzt stehen
   Sonys `libscemp4` und `libsceavplayer` aus der Firmware in `MODULES` (`library/packs/PCSB00394/pack.toml`, ohne
   `GENERATED`, sonst überschreibt ein neuer Import die Liste); H.264 dekodiert `runtime/media/video.c` per FFmpeg.

`sceSas*` (Klänge des Launchers) kommt aus `runtime/audio/sas.c` (HEVAG/VAG-Stimmen, 48 kHz).

**Leistung FFX-2 (2026-11-30).** In der ersten Spielszene (Konzert, Karte `lchb19`) lief das Spiel mit 1,5–4 fps, obwohl
die GPU nur ~24 ms pro Bild rechnete: 7–9 Draws pro Bild gingen auf den Software-Weg („fragment LDST outside a GPU colour
target“). Zwei Pixel-Shader (`0x13111120`, `0x139f8744`) lesen per LDST eine Float-Tabelle aus normalem Gastspeicher
(Licht-/Positionsdaten); der GPU-Weg kannte nur Zeiger in Render-Ziele. Jetzt bekommt ein Pixel-Shader mit LDST den
LDST-Ring als Storage-Buffer (set 2 nach den Texturen); ein Fenster in normalem Speicher ist Art 2 (`win[w][3]`), die
Runtime kopiert dafür 64 KB Gastspeicher pro Fenster in den Ring wie beim Vertex-Weg (`usse_spirv.c` emit_ldst_target,
`gfx_gpu.c`). Ergebnis: 0 Software-Draws, **~10 fps** (5–13). Neue Diagnosezeile `gpu: fragment LDST: …` nennt bei
verbleibenden Fällen Programm, Zeiger und Ziel.

Danach ist FFX-2 GPU-gebunden: 100 % ausgelastet, ~91 ms GPU-Zeit pro Bild (Vertex/Tiler 77 %, Fragment 27 %,
gemessen über Panfrost-fdinfo mit `profiling=1`). Teuerste Posten laut `RECOMP_GPU_FLUSH_EACH=0x21180100`: Shader-Paar
`vs 0x13bb1ef0 / fs 0x13bb25d0` (39 Draws, ~17 ms), `vs 0x130c9db0 / fs 0x130d8bf0` (7 Draws mit 40 000 Indizes, ~13 ms),
ein View-Pass im Hauptbild (~10 ms) und die View-Pässe der kleinen Szenen `0x1bb00000`/`0x1be00000`/`0x1c100000`.

Genauer (2026-11-30): Die View-Pässe sind 1:1-Kopien des Hauptbildes `0x21180100` (960×544, Modus 0, nur andere
Kanalreihenfolge, `RECOMP_GPU_VIEW_LOG=1`) und kosten selbst ~1 ms; die teuren Mini-Szenen verdanken ihre Zeit dem
Effekt-Draw darin. Die teuersten Shader sind Skinning-Vertex-Shader (~4000 SPIR-V-Befehle, davon ~480 echte Rechnung).
Mesa (`tests/shaderstat`) teilt sie per IDVS in Positions- und Varying-Shader, **beide lade-gebunden** (69 bzw. 114 Takte
Laden/Speichern gegen 47 bzw. 63 Takte Rechnen) und beide mit dem kompletten Skinning; die Knochenmatrizen kommen als
einzelne `LOAD.i32` (Bifrost v6 bündelt nur bei beweisbarer 16-Byte-Ausrichtung).
- **Ohne Wirkung:** die Fenster als ausgerichtete uvec4-Blöcke lesen (`RECOMP_GPU_LDST_VEC=1`, im Übersetzer vorhanden,
  standardmäßig aus): Loads gebündelt, aber Lade-Takte gleich (69 → 70, 114 → 118) und mehr Spills -- auf der G71 zählen die
  geladenen Bytes, nicht die Zahl der Befehle.
- **Ohne IDVS** (`BIFROST_MESA_DEBUG=noidvs`) braucht derselbe Shader 120 statt 69 + 114 = 183 Takte (offline gemessen).
  Im Spiel (`native32/gpuload.py`, je 10 s): Kampf `lchb19_a` 7,6 → **8,5 fps** (Vertex/Tiler 79 → 74 %, Fragment 25 → 27 %),
  Konzert `lchb19` unverändert ~10 fps (Vertex/Tiler 77 → 61 %, Fragment 27 → 44 %): Ohne IDVS schreibt der Vertex-Job die
  Varyings in den Speicher, die Fragment-Seite liest sie wieder -- was die Vertex-Seite spart, zahlt dort zum Teil die
  Fragment-Seite. Kleiner Gewinn, kein Durchbruch. Für FFX-2 im Startskript gesetzt, mit eigenem Shader-Cache
  (`MESA_SHADER_CACHE_DIR=…/mesa-cache-noidvs`); `vita-native.sh` schreibt das Startskript neu, dann die Zeile wieder eintragen.
- **Vertex/Fragment-Überlappung** (`PANVK_OVERLAP=3`, A/B per `PANVK_OVERLAP_FILE` in derselben Sitzung, `native32/gpuload.py`):
  Die Jobs überlappen tatsächlich (Vertex/Tiler + Fragment 135–154 % statt ~100 %), aber **ohne Gewinn**: Konzert 9,8 → 9,1 fps,
  Kampf 10,9 → 9,1 fps. Vertex- und Fragment-Jobs teilen die Shader-Kerne der G71; sind die ausgelastet, verteilt Überlappen
  dieselbe Arbeit nur anders (bei Rayman war noch Luft: −12 % GPU-Zeit). Für FFX-2 kein Weg.
- **Bild-Zusammensetzung:** Die drei „kleinen Szenen“ `0x1bb00000`/`0x1be00000`/`0x1c100000` sind die Anzeigepuffer
  (Hauptbild + Oberfläche + Farbtabelle, je 2–3 Vollbild-Draws mit 1–2 Takten pro Pixel); weglassen
  (`RECOMP_GPU_SKIP_TARGET=…`, umschaltbar mit `RECOMP_GPU_SKIP_FILE`) friert das Bild ein, spart aber ~3 fps -- teuer war
  die Kopie des Hauptbildes davor: eine gefilterte 1:1-View wurde als RGBA32F angelegt (16 statt 4 Byte pro Texel).
  `RECOMP_GPU_VIEW_NARROW_FILTERED` (im direkten Modus Standard; A/B per `RECOMP_GPU_VIEW_NARROW_FILE`) erlaubt schmale
  Formate auch für gefilterte Identitäts-/Byte-Views: Anzeigeszene 15,8 → 11,2 ms, ~4,6 ms pro Bild (~4 %), ohne
  sichtbaren Unterschied (die Vita filtert selbst RGBA8-Texel). `RECOMP_GPU_SKIP_LOG=1` zeigt, was in übersprungenen
  Szenen gezeichnet wird.
- **Uniforms in die FAU-Register (`patches/mesa-0002-panvk-push-dyn-ubo.patch`, experimentell, FEHLERHAFT, nicht
  eingespielt).** Mesa (`tests/shaderstat`) zeigt: Die übersetzten Shader laden alle Uniforms (Matrizen, Konstanten) bei
  jedem Vertex/Pixel aus dem Speicher, weil PanVK UBO-Bereiche nie in die FAU legt (nur der GL-Treiber Panfrost tut das,
  `pushable_ubos`); `spirv-opt -O` vor dem Treiber ändert am Maschinencode nichts. Der Patch macht SDLs dynamische UBOs
  pushbar und füllt die FAU beim Aufzeichnen aus dem Puffer (`PANVK_PUSH_DYN_UBO=1|v|f`, `PANVK_PUSH_DYN_UBO_LOG=1`).
  Offline: Vertex-Shader 12/15 → 5/11 und 69/114 → 56/89 Takte. **Im Spiel falsch:** ohne IDVS falsche Vertex-Ausgaben
  (Farben), mit IDVS fehlen in manchen Bildern Draws (Flackern). Ausgeschlossen: FAU-Tabelle vs. Code (Disassembly passt),
  gelesene Adresse vs. UBO-Deskriptor (identisch), SDL-Pufferwiederverwendung (erst nach dem Fence), übersprungene
  Pipelines. Nächster Schritt: ein Vulkan-Test, der mit und ohne Push rendert und die Bilder vergleicht (reproduzierbar ohne
  Spiel). Der Quellbaum `src/mesa/mesa-26.3.1` enthält den Patch; ohne die Variablen verhält sich der Treiber wie zuvor,
  auf dem Tablet läuft trotzdem wieder die Fassung davor (`libvulkan_panfrost.so.vor-push`).


### Leistungsanalyse auf der Mali-G71

#### Befund 2026-12-03: indizierte Draws waren der Hauptengpass

NFS im Rennen (1070–1226 Draws) lag bei 254–264 ms GPU-Zeit pro Bild. Die Mali-Zähler zeigten 76 % der Zeit in der
Vertex/Tiler/Compute-Schiene (JS1) und nur 24 % bei den Pixeln, mit ~6500 Jobs pro Bild.

**Ursache.** PanVK schickt auf der G71 (JM-Pfad) jeden `vkCmdDrawIndexed` durch den indirekten Pfad
(`jm/panvk_vX_cmd_draw.c`): je Draw ein Write-Value-Job, eine Min/Max-Suche über die Indizes als Compute-Job, ein
Helfer-Job, der den eigentlichen Job auf der GPU ausfüllt, und erst dann der IDVS-Job, alle als Abhängigkeitskette.

**Beweis** (`tests/gpuprobe/drawbench.c`, 1000 Mini-Dreiecke pro Bild, Dashboard angehalten, GPU-Takt fest):

| Variante | GPU-Zeit je Draw |
|---|---|
| nicht indiziert | 3,0 µs |
| nicht indiziert, Uniforms je Draw neu | 5,5 µs |
| indiziert, Indexpuffer 4 KB | 63 µs |
| indiziert, Indexpuffer 16 MB | 68 µs |
| indiziert mit Indexbereich-Hinweis (Patch `mesa-0003`) | 5,5 µs |

**Abhilfe.** `patches/mesa-0003-panvk-jm-index-range-hint.patch` (nur lokal, nicht für Mesa upstream) und
`RECOMP_GPU_INDEX_HINT=1` in der Runtime: Die Runtime kennt den Indexbereich jedes Draws und nennt ihn dem Treiber über
die Instanz-Argumente (`firstInstance` = Zahl der Vertices im Bereich, `instanceCount` = kleinster Index + 1). Mit
`PANVK_INDEX_RANGE_HINT` zeichnet der Treiber dann eine Instanz auf dem direkten Pfad, ohne die Jobs davor.
**Ein Treiber ohne den Patch würde `lo + 1` Instanzen zeichnen: Schalter und Treiber gehören zusammen.**
Der Schalter steht in `native32/nativ-env.sh` und gilt für alle Spiele.

| NFS | vorher | mit Hinweis |
|---|---|---|
| Prüfbild `race-1`, ganzes Bild | 204 ms | 88 ms, Inhalt des Hauptziels bytegleich (siehe Bildvergleich unten) |
| davon Hauptszene (640×368, 452 Draws; die Runtime zeichnet einfach abgetastet) | 147,6 ms | 66,5 ms |
| davon Schattenkarte (1024×2048, 240 Draws) | 39 ms | 4,5 ms |
| Rennen live, GPU-Zeit je Bild | 254–264 ms | 64–99 ms |
| Rennen live, Bildrate | 3,9–4,3 fps | 10–15 fps |
| Fahrszene Fairhaven, 9 min (2026-12-04, mit den Fixes unten) | – | 14,4 fps Median (13,0–14,6), 807–826 MiB GPU-Speicher, flach |

Danach ist NFS pixelgebunden (JS0 99 %, JS1 2,5 %). Mit dem Schalter gegengeprüft: NFS und Rayman Origins (2026-12-04,
Bild richtig, 51 statt 36 fps); die anderen Spiele noch nicht.

**Behoben 2026-12-04: Hinweis still aus bei eingeschalteter Leistungsanzeige.** Der Treiber liest
`PANVK_INDEX_RANGE_HINT` nur einmal, beim ersten indizierten Draw. Die Runtime setzte die Variable erst bei ihrem
ersten eigenen Draw; mit Leistungsanzeige, Spielmenü oder Meldung zeichnete aber vorher schon ImGui (indiziert), der
Hinweis blieb für das ganze Spiel aus, während die Runtime weiter Bereiche schickte: NFS 6 fps / 160 ms GPU statt
12–14 fps. Jetzt setzt `gfx_gpu_create_device` die Variable vor jedem Draw, und `native32/nativ-env.sh` setzt sie
schon beim Start.

**Speicher (gelöst 2026-12-04).** Gemessen mit `PANVK_BO_STATS=1` (Patch `mesa-0004`, BOs je Pool) und
`SDL_VK_STATS=1` (Patch `sdl-0002`): Der GPU-Speicher wuchs, weil SDL hunderte fertige Command Buffer festhielt. Mit
Fenster sammelte SDL sie nur bei einer Einreichung mit Bildausgabe ein, die Runtime reicht aber ~300 Command Buffer je
Sekunde ohne Swapchain ein. Jeder hielt seinen Deskriptor-Cache (bis 3346 Deskriptor-Pools, 309 MB) und den
Treiberspeicher seines Command Buffers (Varying-Pool bis 350 MB). Drei Änderungen: `sdl-0002` sammelt ab 16
eingereichten Command Buffern auch ohne Bildausgabe ein, holt Deskriptor-Caches erst beim ersten Deskriptorsatz
(reine Kopier-Command-Buffer brauchen keinen) und lässt ruhende Command Buffer ihren Treiberspeicher freigeben;
`mesa-0004` legt Varyings in 1-MB-Blöcken an statt je Bild große BOs anzulegen und freizugeben. Ergebnis: 1150–1460
→ 807–826 MiB GPU-Speicher, Swap 400–800 → 151 MiB, keine sinkende Bildrate mehr. Achtung beim Messen:
`RECOMP_GPU_FENCE_STATS` erzeugt selbst ~110 Command Buffer je Sekunde und kostet Bildrate; `nfs-measure.sh` mit
`FENCE=0` misst ohne.

Der alte Befund, zur Einordnung: Mit dem Hinweis hielt der Treiber im Rennen ~1,4 GB GPU-Speicher fest (`drm-resident-memory` im
fdinfo, bei 1,9 GB RAM), das Spiel wanderte in den Swap, die Bildrate fiel nach einigen Minuten, und am Ende scheiterten
Abbildungen des Treibers (`MESA: error: mmap(..., size=2097152) failed`) und das Spiel stürzte ab. Der damalige Verdacht
(Varying-Puffer je Draw im Pool des Command Buffers, Indexbereich × Stride) war nur ein Teil davon, siehe oben. Der 32-Bit-Prozess steht außerdem schon beim Start bei ~3,7 von 4 GB
Adressraum (2,25 GB für den Vita-Speicher reserviert). `native32/pulse-client.conf` schaltet PulseAudios Shared Memory
ab und spart davon 256 MB.

**Widerlegt am selben Tag:**
- Die Deskriptor-Kopierjobs je Draw kosten nur ~2,5 µs je Draw.
- Puffer-Uploads sind billig (1 MB in 0,4–1,1 ms, `tests/gpuprobe/uploadbench.c`).
- `RECOMP_GPU_NO_INDEXED=1` greift im GPU-Fetch-Pfad nicht (das Job-Protokoll ist bytegleich); die Zeile „Zeichnen ohne
  Indexpuffer ohne Wirkung“ weiter unten war deshalb kein Test.
- `BIFROST_MESA_DEBUG=noidvs` (+4 %) und `PANVK_DEBUG=` ohne `linear` (±0) bringen auf dem NFS-Prüfbild nichts.

**Prüfstand.** `native32/build-replay32.sh` baut `replay32`, `scripts/bench-capture.sh` nimmt Prüfbilder auf,
`scripts/gpu-bench.sh` spielt sie ab. Gültig sind die Zeiten nur unter zwei Bedingungen, die `gpu-bench.sh` noch nicht
selbst herstellt:
- Das Dashboard lastet die GPU im Leerlauf zu ~95 % aus und läuft beim Replay weiter:
  vorher `pkill -STOP -x phoenix-home`, danach `pkill -CONT -x phoenix-home`.
- Der GPU-Takt fällt zwischen den Schüben auf 343 MHz: `min_freq` der GPU-devfreq für die Messung auf `845000000`
  (als root), danach zurück auf `343000000`.

So streut das Replay nur noch ±0,2 ms.

**Bildvergleich im Prüfstand.** Das Ausgabebild von `replay32` (`out.ppm`) ist bei NFS schwarz und beweist nichts.
Belastbar ist der Inhalt des Hauptziels nach der Hauptszene:
`RECOMP_REPLAY_TIMES=1 RECOMP_REPLAY_DRAWS=699 RECOMP_REPLAY_MEM=15e00000:1884160:/tmp/ziel.raw` (699 = letzter Draw der
Hauptszene von `race-1`), dann die `.raw`-Dateien zweier Läufe vergleichen. So geprüft: Indexbereich-Hinweis an/aus und
`BIFROST_MESA_DEBUG=noidvs` liefern exakt dasselbe Bild.

**Uniforms in den FAU-Registern, Stand 2026-12-03** (Patch 0002, weiter nicht eingespielt): zwei Fehler gefunden.
`panvk_push_dyn_ubo()` gab `bool` zurück, die Pixel-Stufe war deshalb nie aktiv; und `bi_opt_reorder_push` zerstört die
Belegung, wenn der Treiber vorne Register reserviert hat (`PANVK_PUSH_NOREORDER=1` umgeht es). Danach: Pixel-Stufe
(`PANVK_PUSH_DYN_UBO=f`) bytegleich, Hauptszene 67,4 → 64,4 ms. Vertex-Stufe (`=v`) 67,5 → 52–57 ms, aber noch falsch:
ohne IDVS weichen 0,14 % der Werte stabil ab, mit IDVS schwankt das Bild von Lauf zu Lauf. Die Korrekturen stehen im
Quellbaum, `patches/mesa-0002` ist noch nicht nachgezogen.

**Job-Protokoll.** `PANVK_DEBUG=linear,trace PANDECODE_DUMP_FILE=<pfad>` schreibt jede Job-Kette des Treibers als Text
(~550 MB für ein NFS-Bild, danach löschen). Damit fiel der indirekte Pfad auf: 437 Draws, 1309 Compute-Jobs.

Der Plan mit Reihenfolge und Abnahmewerten steht in `Plan.md`.

#### Werkzeuge und ältere Befunde

Alle Schalter kommen als `export …`-Zeile vor `exec` ins Startskript des Spiels (`~/vita/games/<ID>/start-native.sh`).

| Werkzeug | zeigt |
|---|---|
| `RECOMP_GPU_FENCE_STATS=1` (+ `RECOMP_GPU_FENCE_TRACE=1`) | GPU-Zeit pro Bild (pro Szene, mit Ziel, Draws, Views) |
| `RECOMP_GPU_FLUSH_EACH=0x<Ziel>` | dazu GPU-Zeit jedes einzelnen Draws und jeder View dieser Szene (mit Shader-Adressen) |
| `RECOMP_GPU_PASS_STATS=1` | Render-Passes, Blits, Kopien je Code-Stelle: Anzahl, Größe in Kacheln, Laden/Speichern |
| `RECOMP_SPIRV_DUMP=<dir>` | jedes übersetzte Programm als `.spv` (Gastadresse im Namen) |
| `BIFROST_MESA_DEBUG=shaderdb MESA_SHADER_CACHE_DISABLE=true` | Mesas Befehle/Takte je Shader |
| `RECOMP_GPU_SKIP_FS=0x…,0x…`, `RECOMP_GPU_ALL_NULL_FS=1` | Effekte abschalten (einzelne Fragment-Programme, alle) |
| `tests/mperf` (`build.sh`, auf dem Tablet `mperf 2 1 2`) | Mali-Hardwarezähler, auch als 32-Bit-Programm; braucht `unstable_ioctls=Y` als root |
| `native32/gpuload.py [s]` (auf dem Tablet) | GPU-Auslastung Vertex/Tiler und Fragment des laufenden Spiels (Panfrost-fdinfo, braucht `profiling=1` als root) plus fps |
| `tests/shaderstat` (`build.sh`; Aufruf siehe Kopf von `shaderstat.c`) | übersetzte Shader aus `RECOMP_SPIRV_DUMP` offline vom echten PanVK kompilieren: mit `BIFROST_MESA_DEBUG=shaderdb` Befehle, Takte (Rechnen/Laden), Spills, Register je Shader; `...=shaders` die Disassembly. Ein Vertex-Shader allein oder ein Paar `vs.spv,fs.spv` |
| `RECOMP_GPU_VIEW_LOG=1` | jede Art View-Pass einmal: Textur, Größe, Format, Dekodiermodus, Quelle |
| `tests/gpuprobe/drawbench.c`, `uploadbench.c` (32 Bit, Aufruf über `~/vita/rt32/run32`) | Kosten je Draw je nach Bindungsmuster und indiziert/nicht indiziert; Kosten eines Puffer-Uploads je Ausrichtung |
| `tests/shaderstat/build-host.sh`, `scripts/mesa-shim.sh` | `shaderstat` auf dem Laptop gegen PanVK mit Mesas drm-shim (`PAN_GPU_ID=6000`): Mali-Takte in Sekunden |
| `scripts/shader-autopsy.py` | Top-Liste „Mali-Takte je USSE-Befehl“ aus einer Aufnahme |

Befunde bei NFS (2026-11-29/30), Rennen ≈ 140–190 ms GPU-Zeit pro Bild:

- Behoben: Ein 512×512-F16-Ziel, das das Spiel jedes Bild auf der CPU liest, lief über eine Gleitkomma-Umrechnung
  pro Texel (3–4 → 6 fps). Die Schattenkarte (1024×2048) lud und speicherte ihr ungenutztes Farbziel bei jedem Bild
  (−15 % GPU-Zeit mit `DONT_CARE`).
- Die übersetzten Fragment-Shader haben 1 000–3 100 Befehle (Median ≈ 1 000). In einer Szene war das Rechenwerk zu
  77 % ausgelastet, in draw-lastigen Szenen (500–700 Draws) nur zu 39 %. Die Speicherbandbreite ist unkritisch.
- `RECOMP_GPU_F16_TYPES=1` (mit `RECOMP_GPU_F16=native`): F16-Register als 16-Bit-Floats statt Bitfeld/Pack/Unpack.
  Median der Fragment-Shader 1 063 → 423 Befehle, Fragment-Einheit 92 % → 49 % aktiv, Bild unverändert. Die Bildrate
  bleibt trotzdem gleich: Vertex-Arbeit (Varying-Teil der Vertex-Shader, Median ≈ 700 Befehle) und Pixel-Arbeit laufen
  nacheinander statt parallel (JS0 50 % + JS1 52 % = GPU 100 %).
- Grund für das Nacheinander: PanVK reicht auf v6 jeden Render-Pass als Vertex/Tiler- und als Fragment-Job ein, beide
  mit allen benutzten Speicherblöcken (auch dem gemeinsamen Tiler-Heap). Der Kernel lässt jeden Job auf die früheren
  mit denselben Blöcken warten, also gilt **GPU-Zeit = Vertex-Zeit + Fragment-Zeit**. Beide Seiten zählen voll.
- Vertex-Fetch im `native`-Modus mit GPU-eigenen Umwandlungen (F16→F32 exakt, normierte Ganzzahlen per Division)
  statt bitgenauer Ganzzahl-Routinen aus der Metal-Zeit: Varying-Teil der Vertex-Shader Median 668 → 427 Befehle
  (Summe −33 %), Vertex-Compute-Zeit −9 %.
- **sRGB-Umrechnung als Shader-Variante:** Die Gamma-Umrechnung nach Texturabfragen hing an einem Laufzeit-Flag. Mesa
  klopfte die Verzweigung flach und rechnete die sechs `pow` für **jedes** Pixel. Jetzt markiert die Runtime vor dem
  Shaderbau die Einheiten und **Richtungen**, die Gamma brauchen können (Decode für Gamma-Texturen, Encode über
  sRGB-Zielen/Views), und jede Variante enthält nur ihre Richtungen; die Laufzeitmaske pro Draw entscheidet weiter,
  ob sie überhaupt greift (`RECOMP_GPU_SRGB_RUNTIME=1`: altes Verhalten mit beiden Richtungen in jeder Variante).
  Das Recipe-Format ist dadurch Version 2; alte `recipes.txt`-Dateien werden verworfen.
  **Rayman: 19,5 → 35,7 fps, GPU 51 → 27 ms pro Bild** in derselben Szene, Bild unverändert.
- A/B dazu in NFS (2026-11-30, neue 32-Bit-Runtime, `# ativ shader recipes 2` im Cache): altes Verhalten
  (`RECOMP_GPU_SRGB_RUNTIME=1`) 6,8–7,0 fps / 144–146 ms GPU / 258–262 Draws, neue Varianten 6,4–6,5 fps /
  156–162 ms GPU / 384 Draws. Die Szenen sind nicht identisch (46 % mehr Draws, Screenshot-RMSE 0,21), daher ist
  **kein Gewinn für NFS nachgewiesen** — passend zur Job-/ALU-Serialisierung oben. Die ersten beiden Läufe
  (`N-srgb-alt`, `O-srgbvar`) liefen mit der alten `vita32` von 20:56 Uhr und sind in ihren `.txt` als ungültig markiert.
- Messen vom festen Spielstand: `scripts/nfs-measure.sh <name> 'export …'` (Basis `start-native.sh.base` je Spiel;
  Ergebnisse und Bildschirmfoto unter `library/measure/<ID>/`). Das Skript wartet auf die Logzeile `MARK` und dann
  zweimal auf `READY` im Fenstertitel (NFS: 9 Szenen = Fahrszene); `KICK=1` (NFS-Vorgabe) tippt bis dahin alle 15 s
  „Touch to start“ an und drückt Kreuz (Leertaste), sonst landet NFS im Demo-Modus mit wechselnden Szenen. Weitere
  Schalter: `TITLE`, `SAVE` (leer = Spielstand behalten), `SETTLE`, `SAMPLES`, `EVERY`, `TIMEOUT`, `FENCE=0` (ohne
  Fence-Statistik: echte Bildrate, aber keine GPU-Zeit). Rayman: `TITLE=PCSB00079 SAVE= MARK=. READY= KICK=0
  SETTLE=60` -- der Spielstand startet direkt im Level.
  Wichtig: `start-native.sh.base` startet **`vita32`**, nicht die von `scripts/vita-deploy.sh` kopierte aarch64-Binary
  `pcsb00183`. Nach einer Runtime-Änderung `native32/deploy-runtime.sh` ausführen, sonst misst man den alten Code. Nach einem Reboot kann die Tablet-IP wechseln;
  KDE Connect meldet die neue Adresse, der SSH-Key bleibt derselbe. Die Hardwarezähler brauchen `unstable_ioctls=Y`;
  ohne sie meldet `mperf` nur `PERFCNT_ENABLE: Function not implemented` (die Fence-Zeiten bleiben nutzbar).
- Ohne Wirkung: `PANVK_DEBUG=linear` aus, SSAO/weiche Schatten aus, Zeichnen ohne Indexpuffer, die elf teuersten
  Fragment-Programme abgeschaltet. Die Schattenkarte ganz wegzulassen ist schlechter, weil die Runtime ihre
  Tiefentextur dann jedes Bild auf der CPU dekodiert.

Nächste Schritte: Da NFS draw- und job-limitiert ist, an den Render-Passes/Draw-Batches ansetzen (mit
`RECOMP_GPU_PASS_STATS=1` die teuersten Pass-Stellen finden), nicht an weiteren Fragment-Einsparungen.

**Vertex/Fragment-Überlappung in PanVK (2026-11-30, `patches/mesa-0001-panvk-jm-overlap.patch`): technisch möglich,
sicher aber ohne Gewinn.** PanVKs JM-Pfad (v6) serialisiert dreifach: Jede Vertex/Tiler-Kette wartet explizit auf
`queue->sync` (den letzten Fragment-Job), jede Batch reicht alle BOs des Command Buffers ein (der Panfrost-Kernel macht
daraus exklusive implizite Abhängigkeiten; die BO-Zugriffsflags von 2021 wurden nie gemergt), und es gibt nur einen
Tiler-Heap. Der Patch hebt das auf: eigene Syncobjs je Jobart (das Ende einer Übergabe wird per `SYNCOBJ_TRANSFER` nach
`queue->sync` kopiert), zwei Tiler-Heaps im Wechsel (auch über Bildgrenzen), BO-Liste nur mit Framebuffer/Blit-BOs am
Fragment-Job. Voll gewartet wird nur, wenn eine Barriere Fragment-Ergebnisse vor Vertex/Compute/Transfer verlangt und
beim Einreichen noch Fragment-Jobs offen sind. Ohne Variablen verhält sich der Treiber wie upstream.

| Schalter | Wirkung |
|---|---|
| `PANVK_OVERLAP=1` | Überlappung mit Vulkan-genauen Regeln |
| `PANVK_OVERLAP=2` | dazu: Vertex-Shader-Lesen zählt nicht (SDL meldet Sampler als `VERTEX\|FRAGMENT`), Transfer zählt nur nach einer Grafik-Batch als Fragment-Arbeit, Transfer-Ziele warten nicht in Grafik-Batches (Kopie per Draw) |
| `PANVK_OVERLAP=3` | dazu: Uploads in **Puffer** warten nie -- **Bildfehler in Rayman**, nur zum Messen |
| `PANVK_OVERLAP_FILE=/tmp/panvk-overlap` | Überlappung nur, solange die Datei existiert (jede Sekunde geprüft) -- A/B in derselben Szene |
| `PANVK_OVERLAP_STATS=1`/`2` | Übergaben/Batches/Wartegründe pro Sekunde, jede Barrieren-Stufenkombination einmal; `2`: nach 20 s 80 Batches mit Stufenmasken |

Gemessen mit `scripts/ab-toggle.sh` (schaltet die Datei im Wechsel, liest GPU-Zeit, Fenstertitel und Mali-Zähler; die
Zähler brauchen `unstable_ioctls=Y`, als root zur Laufzeit setzbar: `echo Y > /sys/module/panfrost/parameters/unstable_ioctls`).
Maß für echte Überlappung: (JS0_ACTIVE + JS1_ACTIVE) / GPU_ACTIVE > 1.

| Rayman | (JS0+JS1)/GPU an | GPU-Zeit aus → an | Bild |
|---|---|---|---|
| Stufe 1, 2 | 1,01–1,02 | gleich | ok |
| Stufe 3 | 1,20–1,26 | 31,7 → 27,9 ms (−12 %), 31,5 → 35,9 fps | flackernde Texturen in falschen Farben |

Warum die sicheren Stufen nicht überlappen: Nativ übergibt pro Bild ~5 Command Buffer mit ~7 Batches. Am Bildanfang
lädt die Runtime Vertex-/Index-/Fensterdaten in Ringpuffer und nullt die Sichtbarkeitszähler (`qbuf`); SDL setzt dafür
Barrieren über den **ganzen** Puffer (Lesen in Vertex+Fragment → Transfer). Die Kopien laufen als Compute-Jobs, also muss
jedes Bild auf alle Fragment-Jobs des vorigen warten -- das kettet die Bilder aneinander. Teilweise ist das echt: Der
Fragment-Shader **schreibt** `qbuf`, obwohl SDL ihn nur zum Lesen gebunden hat, und Stufe 3 zeigt Bildfehler. Eine
Lösung bräuchte Abhängigkeiten pro Ressource (welcher Fragment-Job hat diesen Puffer zuletzt benutzt) statt pro Queue,
oder eine Runtime, die nicht über SDL3-GPU geht. Obergrenze laut Stufe 3: ~12 % in Rayman. Nicht weiter verfolgt.
Die frühere Deutung („Vertex und Fragment teilen die Shader-Kerne“) ist widerlegt: Mit Stufe 3 laufen die Jobs
parallel und die GPU-Zeit sinkt.

## Patches

| Datei | Wofür |
|---|---|
| `patches/nativ-aarch64-musl-panvk.patch` | Alles an Nativ (v0.1.6 + Fork-Stand), erzeugt mit `git -C src/nativ diff HEAD` (neue Dateien vorher `git add -N`). musl ohne `execinfo.h` → `backtrace_compat.h`; `shaderClipDistance` abgewählt; Homebrew-Titel-IDs. **Direkter Modus** `native_arm32.c` (Übergänge Gast/Host, Stub-Tabelle, CPU-Eigenheiten, Module zur Laufzeit), `sceKernel*Module`, `sceAppMgrLoadExec`, `sceSas*` (`sas.c`), Mali-Optimierungen in `gfx_gpu.c`/`usse_spirv.c` (F16, sRGB-Varianten, Vertex-Fetch), GPU-Statistiken, Fensterdrehung. |
| `patches/mesa-0002-panvk-push-dyn-ubo.patch` | Experimentell, fehlerhaft: SDLs dynamische Uniform-Puffer in die FAU-Register (`PANVK_PUSH_DYN_UBO`), siehe Leistungsanalyse FFX-2. Wird von `setup-armv7-mesa.sh` nicht angewendet. |
| `patches/mesa-0001-panvk-jm-overlap.patch` | PanVK (JM/v6): `PANVK_OVERLAP` (1–3), `PANVK_OVERLAP_FILE`, `PANVK_OVERLAP_STATS` (siehe Leistungsanalyse); ohne Variablen wie upstream. `setup-armv7-mesa.sh` wendet ihn an. |
| `patches/mesa-0003-panvk-jm-index-range-hint.patch` | PanVK (JM/v6): `PANVK_INDEX_RANGE_HINT`, indizierte Draws mit bekanntem Indexbereich auf dem direkten Pfad (siehe Leistungsanalyse). Ohne die Variable wie vorher. `setup-armv7-mesa.sh` wendet ihn an. Mit KI-Hilfe entstanden und deshalb nur lokal: Mesas Panfrost-Regeln schließen solche Patches upstream aus. |
| `patches/sdl-0001-allow-nonconformant-vulkan.patch` | SDL lehnt nicht-konforme Vulkan-Treiber ab. Mit `SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1` wird PanVK trotzdem genutzt. |

Beide sind so gehalten, dass sie upstream gehen können (Nativ: aarch64/musl-Support, SDL: Testschalter).

## Verzeichnisse

| Pfad | Inhalt | im Git |
|---|---|---|
| `scripts/` | Bauen, Deploy, Toolchain, Tablet-Helfer | ja |
| `native32/` | Direkter Modus: `vita32` bauen und zentral einspielen (`build-vita32.sh`, `deploy-runtime.sh`, `nativ-env.sh`), Spiele vorbereiten (`vita-native.sh`, `vita-native-exec.sh`), Store füllen (`store-publish.sh`), Tabelle (`mktable.py`), Laufzeit-Module (`mkplugin.py`), Startskript-Vorlage | ja |
| `store/` | Lokaler Store: `publish.py`, `server.py`, `client.py`. Pakete und Token unter `store/library/` | Programme ja, Pakete **nie** |
| `home/` | Phoenix, Qt-Quick-Startbildschirm | ja |
| `dashboard/` | SDL-Launcher, Touch-Wächter, Sitzungs-Wrapper, Schrift (OFL) | ja |
| `patches/` | Patches für Nativ und SDL | ja |
| `tests/gpuprobe/` | Vulkan/SDL3-GPU-Tests fürs Tablet | ja |
| `tests/mperf/` | Mali-Hardwarezähler lesen (Zählernamen aus Mesas Datenbank, MIT) | ja |
| `local.conf` | SSH-Ziel des eigenen Tablets (Vorlage: `local.conf.example`) | nein |
| `src/nativ` | Nativ-Klon (Branch `aarch64-musl`) | nein |
| `toolchain/`, `sysroot-aarch64/` | Cross-Toolchain, Alpine-Sysroot | nein |
| `firmware/`, `library/`, `homebrew/`, `dumps/` | Firmware, Nativ-Bibliothek, Spiele | **nie** |

## Bekannte Probleme

- **NFS stürzt nach einigen Minuten ab:** Speichermangel mit `RECOMP_GPU_INDEX_HINT=1`, siehe Leistungsanalyse
  („Offen: Speicher“). Zurück zum alten Verhalten: die Zeile in `~/vita/rt32/nativ-env.sh` auskommentieren.
- **Dashboard und GPU:** gelöst seit 2026-12-03 abends, siehe „Bildrate im Leerlauf“ im Abschnitt Phoenix. Bei Messungen
  neben dem Dashboard muss es trotzdem angehalten werden (`pkill -STOP -x phoenix-home`).
- **USB-Netz:** gelöst seit 2026-12-03 mit dem Bootargument `initcall_blacklist=gserial_init`
  (`scripts/kernel/konsole-bootargs.txt`); das fest eingebaute Serial-Gadget belegte vorher den USB-Controller.
- **Mesa:** Das System-Mesa (Alpine 25.2.7, 64 Bit) hat PanVK auf der G71 nur als Vulkan 1.0, nicht konform, ohne
  `shaderClipDistance`, `fragmentStoresAndAtomics` und BC-Texturen. Der direkte Modus nutzt deshalb das selbst gebaute
  Mesa 26.3.1 (armv7, Vulkan 1.3) aus `~/vita/rt32`; der rekompilierte 64-Bit-Weg hängt weiter am System-Mesa.
- **RAM:** 2-GB-Modell (1891 MB) + 2,8 GB zram. Für die großen 3D-Titel wird das eng.

## Dashboard (Launcher) fürs Tablet

Vollbild-Menü (SDL3 + ImGui, 32 Bit über `~/vita/rt32/run32`) mit Spielkacheln. Es liest
`~/vita/games/<TITEL-ID>/fs/app0/sce_sys/param.sfo` (Titel, Version) und `icon0.png` (Cover). Badges zeigen, ob
`start-native.sh` (direkt), `start.sh` (rekompiliert) oder beides vorhanden ist; eine nicht leere
`missed_functions.txt` markiert „nachbauen nötig“.

- **Querformat:** `session.sh` dreht den Bildschirm per `xrandr --rotate left` auf 1920×1200 und dreht den
  Touchscreen per libinput (`Rotation Angle 90`, sonst CTM) mit – Menü und Spiele laufen immer landscape und
  Tippen trifft die richtige Stelle.
- **Touch:** Karte antippen = auswählen, nochmal antippen = starten. Während des Spiels liegt oben rechts eine
  rote Schaltfläche: antippen beendet das Spiel und öffnet das Menü erneut (alternativ F12/Esc). Dazu verhindert
  `dashboard/settings.ini` (`input_mode=pad`, `mouse_look=0`) die relative Mausfalle der Nativ-Runtime.
- **Pfeile/Stick:** Auswahl ändern; **A/Enter:** Start; **M/Start:** Modus wechseln; **B/Esc:** Beenden.

```sh
dashboard/build.sh               # armv7-Binaries bauen (Dashboard + Touch-Wächter)
scripts/menu-deploy.sh           # bauen und nach ~/vita/menu kopieren
scripts/menu-deploy.sh --run     # zusätzlich die Sitzung auf dem Tablet starten
```

Auf dem Tablet steuert `~/vita/menu/session.sh` die Sitzung: Menü → Anfrage `~/vita/menu/.launch` → `start-native.sh`
oder `start.sh` im Spielordner (mit `vita-guard` als Touch-Exit) → nach Spielende zurück ins Menü. Der
`.desktop`-Eintrag heißt „PS Vita Dashboard“. Logs: `~/vita/menu/menu.log` und `~/vita/menu/last-game.log`. Die
Schrift `dashboard/assets/NotoSans-Regular.ttf` steht unter SIL OFL 1.1 (Lizenz liegt daneben); kein Sony-Asset.

Noch nicht enthalten: ein Overlay/HUD **im Spiel** – dieses Repo liefert zunächst nur den Launcher.

## Später: `vita-deploy` auf dem Laptop

Neue Spiele aufs Tablet bringen, Fundstellen (`missed_functions.txt`) zurückholen, nachbauen und Spielstände sichern.

### Drehung und Touch (auto-rotate)

`scripts/tablet/auto-rotate.sh` (auf dem Tablet `~/.local/bin/auto-rotate.sh`, Autostart `~/.config/autostart/auto-rotate.desktop`)
dreht Display und Touchscreen nach dem Lagesensor (lis2ds12); nach einem Neustart steht das Display sonst wieder im
Hochformat und Tippen trifft daneben. Modus in `~/.config/phoenix-rotation` (alte Datei `nativ-rotation` wird weiter gelesen): `landscape` (Standard, nur die beiden
Querformat-Lagen), `auto` (alle vier) oder fest `left`/`right`/`normal`/`inverted`. `auto-rotate.sh --status` zeigt
Sensor und Lage, `--once` wendet sie einmal an.

    scp scripts/tablet/auto-rotate.sh "$TABLET":.local/bin/

### Phoenix: Startseite, Bedienung mit Controller und Touch

Qt-Quick-Dashboard (`home/`, gebaut auf dem Tablet mit `home/build-on-tablet.sh`) im Aufbau der PS5: Reiter **Spiele**
und **Medien** (Musik, Videos, Bilder aus `~/vita/media/{musik,videos,bilder}`). Die Kachelreihe der Spiele beginnt
mit der **Store**-Kachel (eigene App, siehe „Lokaler Store“), dann die Spiele (zuletzt gespielt vorne, Name neben der
gewählten Kachel), am Ende die **Spielbibliothek** (eigene App: Raster, sortierbar, Suche). ↓ unter den Knöpfen
scrollt in den **Spiel-Hub** (Aktivitäten, Medien, Spielinfo). Dazu Spiel-Optionsmenü, Spielstände-Verwaltung und das
**Kontrollzentrum**.

| Eingabe | Wirkung |
|---|---|
| Steuerkreuz / Stick | Fokus bewegen, ↑/↓ wechselt die Zone (Leiste, Kacheln, Knöpfe, Karten) |
| ✕ / Start | auswählen, starten |
| ○ | eine Ebene zurück (Apps schließen); ganz oben: Rückfrage „Dashboard beenden?“ |
| △ | Optionen des Spiels (Infos, Spielstände, Protokoll des letzten Laufs) |
| □ | Bibliothek: Sortierung; Medien: Pause |
| L / R (auch LT/RT) | Reiter wechseln (im Store: Entdecken / Durchsuchen / Downloads) |
| Guide / Select / Steam | Kontrollzentrum: Startseite, Benachrichtigungen, Downloads, Ton, Anzeige, WLAN, Controller, Strom |
| Touch | Kachel tippen = wählen, nochmal = starten; lange drücken = Optionen; vom unteren Rand wischen = Kontrollzentrum |

- **Spielstände:** Sicherungen von `fs/savedata0` unter `/data/vita/saves/<ID>/<Zeitstempel>/`; ältere Kopien
  `fs/savedata0.<name>` im Spielordner erscheinen mit. Zurückspielen sichert vorher automatisch den aktuellen Stand.
- **Übergänge:** Das Dashboard blendet beim Start aus Schwarz ein und beim Spielstart (Icon fliegt aus der Kachel) nach
  Schwarz aus; die Nativ-Runtime legt ihr Fenster unsichtbar und gleich im Vollbild an (kein Fensterrahmen beim Start).
- **Gestaltung (Phoenix System 0.5 Beta):** die Farben des Phoenix-Logos -- Rot `#DE2601`, Orange `#F55704`,
  helles Orange `#FD860C`, Gelb `#FFC857` (`Theme.fire*`); warme dunkle Flächen, weißer Text. Fokus weiß mit Glut
  (weißer Rahmen, außen ein glimmender Schein in Orange und Rot; steht im Leerlauf still), weiß gefüllte Knöpfe mit
  orangem Schein. Noto Sans in vier Schnitten fest im Programm (`home/assets/fonts`, SIL OFL). Nachgebaut sind Aufbau
  und Bewegung, kein Sony-Material: Symbole selbst gezeichnet (`Glyph.qml`).
- **Version:** `home/VERSION` (`0.5 Beta`); `home/build-on-tablet.sh` schreibt sie mit dem Bau (Datum, Commit) nach
  `~/vita/home/system-version`, Einstellungen → System → Systemsoftware zeigt „Phoenix System 0.5 Beta“.
- **Bootbild und Logo:** Quellen in `home/assets/src/` (Bootbild 1792×1008, Logo-Silhouette als SVG);
  `home/assets/make-assets.sh` erzeugt `phoenix-boot.png` (1920×1200, auf volle Höhe skaliert, Fast-Schwarz auf `#000`
  geklemmt), `phoenix-logo.svg` mit Feuerverlauf, `phoenix-logo-512/128.png` und `glow.png` (Schein der Übergänge).
- **Schleier (`phoenix-curtain`):** beim Spielstart Icon und Titel mit warmem Schein, oranger Ladebalken (Lauflicht
  Rot → Orange → Gelb) und glühendes Logo unten rechts; auf dem Rückweg das Logo in der Mitte über dem Balken. Das Ende
  der Startanimation (`Main.qml` launchAnim) zeichnet dasselbe Bild, die Phase des Balkens wird übergeben
  (`--phase-ms`). Gezeichnet mit 16-ms-Takt, nur Balken und Logo neu; Abblenden zeitbasiert in 350 ms. Offline prüfen:
  `PHOENIX_CURTAIN_SHOT=<ms>:<datei.png>` mit `QT_QPA_PLATFORM=offscreen`.
- **Übergänge:** Bootbild → Dashboard: das Bild wächst leicht und blendet aus, in der Mitte glüht es kurz orange auf;
  die Startsequenz (Leiste, Kacheln) wartet, bis das Bootbild bzw. nach einem Spiel die Abdeckung ausblendet. „Spiel
  beenden“ im Spielmenü der Runtime blendet in 250 ms auf den Grund des Schleiers (`#070201`) ab, dann Schleier →
  Dashboard.
- **Animationen/Klänge:** Ken-Burns-Zoom des Spielmotivs, Lichtpartikel, Einflug-Sequenz, Kacheln wachsen ohne
  Nachfedern, Apps zoomen herein, Hub mit unscharfem Motiv; UI-Klänge sind eigene Synthese (`home/sounds/gen.py`).
- Leistungsmessung: `PHOENIX_PROBE=fps` (Anzeige), `nobg,noshadow,notiles,noparticles,noblur` (Elemente abschalten). Der alte Name `NATIV_PROBE` gilt noch, wenn der neue leer ist.
- Tests ohne Bildschirm (Laptop, `QT_QPA_PLATFORM=offscreen`): `PHOENIX_KEYS="1500:Right,2000:Return"` spielt Tasten,
  `PHOENIX_SHOT=/pfad/bild.png:3000` speichert das Fenster, `PHOENIX_QUIT=4000` beendet. Offscreen zeichnet Qt in
  Software, Shader-Effekte (Motiv, Hintergrund, Partikel) fehlen dort.

### Bildrate im Leerlauf (seit 2026-12-03)

Die langsam treibenden Lichtpunkte im Hintergrund zwangen das Dashboard zu 60 vollen Bildern pro Sekunde: ~740 Mio.
GPU-Takte pro Sekunde im Leerlauf, 845 MHz Dauertakt. `src/frame_pacer.*` senkt die Bildrate 4 s nach der letzten
Eingabe über das Swap-Intervall auf 20 Bilder (einstellbar: 60, 30, 20, 15); jede Taste, jeder Controller-Druck und
jede Berührung schaltet sofort auf 60 zurück, ebenso Spielstart, Boot-Übergang und Video. Partikel und Lichtkegel sind
unverändert. Gemessen: ~257 Mio. Takte pro Sekunde im Leerlauf. Dazu wird das Hintergrundmotiv einmal in eine Textur
gerechnet statt bei jedem Bild neu (`HeroBackground.qml`).

Messen: `PHOENIX_PROBE=fpslog` schreibt jede Sekunde Bildrate und Zustand nach stderr; `noparticles`, `nobg`,
`noherolayer`, `notiles`, `noshadow` blenden Teile aus.

### Ruckeln beim Spielwechsel (behoben 2026-12-03)

Gemessen mit `PHOENIX_PROBE=fpslog` (lange Bilder je Sekunde, Dauer jedes Tastendrucks) und
`QT_LOGGING_RULES=qt.scenegraph.time.renderloop=true`. Vier Ursachen, keine davon die Animation oder das Bildladen:

| Ursache | Wirkung | Abhilfe |
|---|---|---|
| Controller-Erkennung öffnete alle 2–3 s jedes `/dev/input/event*`; jedes `close()` wartet im Kernel 20–45 ms | 150–530 ms Stillstand alle 3 s, auch der Ton stockte | `src/input_probe.h`: Name und Tasten aus sysfs lesen, nichts öffnen |
| Qt packt kleine Bilder in eine 2048er-Atlas-Textur; Panfrost kopiert sie bei jedem Nachladen ganz um | 50–100 ms beim Zeichnen und bei der Ausgabe je Wechsel | `QSG_ATLAS_SIZE_LIMIT=1` (`main.cpp`) |
| Hub-Karten, Medien und Store-Angaben entstanden bei jedem Tastendruck neu | Tastendruck 63–100 ms | „beruhigte Auswahl“ (`HomePage.qml`, `calm`): folgt erst nach dem Überblenden; Karten werden wiederverwendet. Tastendruck jetzt 14–34 ms |
| Jede Temperaturänderung meldete `changed`, daran hing u. a. die ganze Einstellungsliste | ~100 ms alle 3 s | getrennte Signale `statsChanged`, `padsChanged`, `settingsChanged` (`console_info.h`) |

Dazu ist der Wechsel ruhiger eingestellt (`Theme.qml`): Kachelreihe 480 ms, Kachel wächst 440 ms, Text gleitet 460 ms
gestaffelt herein, Motiv blendet 900 ms über.

Offen: Der X-Server schaltet Bilder nicht direkt aufs Display, sondern kopiert jedes einmal (im Kernel-Debug bleibt
es bei einem Framebuffer). Ein leeres Vollbild kostet so ~11 ms GPU-Zeit, gut die Hälfte davon die Kopie; das Dashboard
liegt mit ~15 ms knapp unter den 16,7 ms für 60 Bilder. Das trifft auch jedes Spielbild. Ursache noch nicht gesucht.

### Einstellungen > Spiele (seit 2026-12-03)

Gilt für alle Spiele, wirkt ab dem nächsten Spielstart. Das Dashboard schreibt `~/vita/home/settings.ini`
(`RECOMP_SETTINGS_SHARED`); Schlüssel mit `phoenix_` liest `native32/nativ-env.sh` und setzt daraus Umgebungsvariablen.

| Seite | Eintrag | Schlüssel |
|---|---|---|
| Grafik | Bildformat, Interne Auflösung, Texturfilter, Schatten | `aspect`, `render_scale`, `anisotropy`, `shadow_filter` |
| Leistung | Leistungsanzeige im Spiel (Aus, Bildrate, Ausführlich) | `osd` |
| Leistung | Schneller Zeichenpfad, Grafikspeicher für Texturen | `phoenix_index_hint`, `phoenix_tex_budget` |
| Leistung | Flackerschutz (Szene wartet, bis ihr Anzeigepuffer gezeigt ist; aus = `RECOMP_FLIP_WAIT_MS=0`) | `phoenix_flip_wait` |
| Leistung | Shader vorbereiten | `shader_prep` |
| Steuerung | L/R-Tasten, Totzone, Tempo des Touch-Cursors, Bewegungssensor | `shoulder_buttons`, `stick_deadzone`, `touch_cursor_speed`, `gyro` |
| Ton, Sprache, Speichern | Lautstärke, Sprache, Rückfragen | `volume`, `game_language`, `save_dialog` |
| Bildschirm > Startbildschirm | Bildrate im Leerlauf, Lichtpunkte | `phoenix_idle_fps`, `phoenix_particles` |

`RECOMP_ANISO=1 RECOMP_POST_AA=0` setzt `nativ-env.sh` nur noch ohne Sitzung (Messläufe, Replay); in der Sitzung stehen
beide als Vorgabe in `settings.ini`. `RECOMP_OSD` setzt `session.sh` nur noch im Entwicklermodus.

Bewusst nicht dabei: Kantenglättung (`post_aa`) und Nachschärfen (`sharpen`) – im gedrehten Ausgabepfad des Tablets
(`post_present_rot`) laufen beide nicht. `frame_rate`, `ssao`, `full_res_world` und `online` gelten nur für Spiele, die
sie anmelden; `frame_gen` ist auf der G71 ungetestet.

Auf dem Tablet geprüft (Rayman): Leistungsanzeige im Bild, interne Auflösung 2× (Log, 60 → 18 fps), Zeichenpfad und
Texturspeicher in der Umgebung des Spiels. Nur am Code geprüft: Texturfilter, Schatten, Steuerung, Rückfragen.

### Benachrichtigungen (phoenix-notify)

Dienst der Phoenix-Sitzung (`home/src/notify_*.cpp`, startet aus `phoenix-session` vor KDE Connect): Server für
`org.freedesktop.Notifications`, also `notify-send`, KDE Connect (Benachrichtigungen des Handys) und jede Linux-App.
Jede Meldung erscheint als **Toast oben rechts** im Stil der PS5 (gleitet herein, Zweiklang), auch über laufenden Spielen:
ein Qt-Widgets-Fenster über allem, ohne Fokus, Touch geht durch; während eines Spiels liest es die Drehung aus
`/tmp/phoenix-game-rotate` (`session.sh`) und dreht die Karte mit. Verlauf in `~/vita/home/notifications.json` (60);
das Dashboard zeigt ihn hinter der **Glocke** in der oberen Leiste (Zähler, Zentrale: □ entfernen, △ alle löschen) und
ändert ihn über `org.phoenix.Notifications`. Eigene Meldungen: Controller verbunden/getrennt, Handy-Gamepad, Laden,
Akku 20/10/5 %, Spielstände.

    notify-send -a "Test" "Titel" "Text"     # in der Sitzung (per SSH: DBUS_SESSION_BUS_ADDRESS der Sitzung setzen)

Läuft schon ein anderer Dienst (z. B. per D-Bus aktiviertes `xfce4-notifyd`), meldet `phoenix-notify` „belegt“ und endet;
in der Phoenix-Sitzung startet er zuerst. Protokoll: `/data/vita/tmp/phoenix-notify.log`.

**Mehrere Gamepads in Spielen:** Nativ öffnet alle Gamepads; aktiv ist das, an dem zuletzt eine Taste gedrückt (oder ein
Stick weit bewegt) wurde. Vorher las es nur das erste -- auf dem Tablet das stets vorhandene virtuelle Handy-Gamepad --,
der Steam Controller blieb ungeöffnet im Lizard Mode (Tasten kamen als Tastatur an). Meldet sich der Steam Controller nach
einem Neu-Anmelden des Empfängers nur noch als Tastatur, einmal aus- und einschalten (Steam-Taste lange, dann kurz).

### Steam Controller (Model 1001) über den Funk-Dongle

Der Dongle steckt per USB-C-OTG-Adapter am Tablet. Zwei Dinge waren nötig (Stand 2026-11-30):

1. **USB-Host-Modus:** DWC3 schaltet erst in den Host-Modus, wenn die serielle Gadget-Konsole (`CONFIG_USB_G_SERIAL=y`)
   frei ist; die Login-Konsole auf `ttyGS0` hielt sie fest (Umschalt-Thread hing in `gserial_free_port`). Abhilfe:
   die Zeile `ttyGS0::respawn:…` in `/etc/inittab` auskommentiert (Sicherung `/etc/inittab.vor-steam-controller`).
   Dauerhaft besser: `CONFIG_USB_G_SERIAL=n` im Kernel.
2. **Treiber:** `CONFIG_HID_STEAM` fehlt im Tablet-Kernel. `hid-steam.ko` wurde aus demselben Kernel-Stand (Commit
   `57b3b268`, Konfiguration aus `/proc/config.gz`, nur `CONFIG_HID_STEAM=m` dazu) gebaut und nach
   `/lib/modules/$(uname -r)/extra/` gelegt (`depmod`, lädt beim Einstecken). Passt nur zu genau diesem Kernel; für
   Dauerhaftigkeit `CONFIG_HID_STEAM=m` in die pmaports-Config des Kernels.

```sh
# Modul passend zum laufenden Kernel bauen (Laptop, aarch64-Cross-GCC)
git -C ~/Projects/kernel/linux-gta3xl archive <commit> | tar -x -C kbuild
ssh "$TABLET" 'zcat /proc/config.gz' > kbuild/.config && sed -i 's/^# CONFIG_HID_STEAM is not set/CONFIG_HID_STEAM=m/' kbuild/.config
make -C kbuild ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig modules_prepare
make -C kbuild ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=drivers/hid KBUILD_MODPOST_WARN=1 modules
```

Der Controller meldet sich als „Wireless Steam Controller“ (dazu „Steam Controller Motion Sensors“); SDL3 kennt die
Belegung (`28DE:1142`). Vita-Belegung für alle Spiele über `shoulder_buttons = bumpers` (`~/vita/home/settings.ini`,
`session.sh` setzt es): A/B/X/Y = ✕/○/□/△, Bumper = L/R, Trigger halten = Touch-Cursor (links vorne, rechts hinten),
linkes Touchpad = Steuerkreuz, rechtes Touchpad = rechter Stick, Back/Start = Select/Start, Steam = Menü.
Das Handy-Gamepad sendet L/R dafür ebenfalls als Schultertasten.

### Handy als Gamepad (vita-pad)

`scripts/tablet/vita-pad.py` + `vita-pad.html` (auf dem Tablet in `~/.local/bin/`, Autostart `~/.config/autostart/vita-pad.desktop`):
das Handy öffnet `http://<ip-des-tablets>:8080` im Browser (quer halten, „Vollbild“ antippen) und wird zum Gamepad.
Die Eingaben kommen per WebSocket an und werden zu einem virtuellen Xbox-360-Controller (Linux uinput), den SDL
und damit Nativ und alle Spiele erkennen. Einmalig als root: udev-Regel `/etc/udev/rules.d/70-vita-pad-uinput.rules`
(`/dev/uinput` für die Gruppe `input`) und Firewall `/etc/nftables.d/61_vita-pad.nft` (TCP 8080).
Zuordnung: ✕ = A (unten), ○ = B (rechts), □ = X, △ = Y; L/R senden die Trigger (LT/RT), auf die Nativ die Vita-Tasten
L und R legt (die Schultertasten LB/RB sind dort der Touch-Cursor, ui/padbind.h).
Das Dashboard liest Gamepads selbst (home/src/gamepad_input.cpp, /dev/input): Steuerkreuz/Stick = Pfeile, ✕/Start = Spielen, ○ = Zurück.

    scp scripts/tablet/vita-pad.py scripts/tablet/vita-pad.html "$TABLET":.local/bin/

### Konsolenmodus (Phoenix-Sitzung statt XFCE)

LightDM meldet beim Start automatisch in die Sitzung **Phoenix** an (`/etc/lightdm/lightdm.conf.d/80-phoenix.conf`,
`/usr/share/xsessions/phoenix.desktop` → `dbus-run-session ~/.local/bin/phoenix-session`): `phoenix-wm` ohne
Rahmen (Rückfall xfwm4, wenn `~/vita/home/use-xfwm4` liegt), auto-rotate, vita-pad, KDE Connect, Power-Taste und das Dashboard in einer Endlosschleife -- kein Panel,
kein Desktop, kein Bildschirmschoner, keine Energieverwaltung (Gamepad-Eingaben zählen für X nicht als Aktivität).

**Bootkette ohne Text** (vom Einschalten bis zum Dashboard ein Bild, `home/assets/phoenix-boot.png`):

1. **Bootloader (S-Boot):** zeigt `logo.jpg` aus der param-Partition -- ersetzt durch das Phoenix-Bild, ebenso der
   Hinweis „bootloader is unlocked“ (`svb_orange.jpg`) und das Ladebild (`lpm.jpg`). Werkzeug:
   `scripts/tablet/param-logo.py` (baut aus der Sicherung `out/param/param-phoenix.img`; Reihenfolge, Rechte und der
   Parameterblock von S-Boot bei 7 MiB bleiben unverändert). **Immer aus einer frischen Sicherung bauen**
   (`--backup`): S-Boot ändert den Parameterblock im Betrieb. Stand 2026-12-03: Phoenix-System-Bootbild geflasht,
   Sicherung davor `library/backup/2026-12-03-vor-phoenix-0.5/param.img`.
2. **uniLoader:** löscht das Bild nicht mehr und schreibt keinen Text (`patches/uniloader-t510-silent.patch`, kein
   simplefb-Gerät).
3. **Kernel:** Bootargs im eingebetteten DTB (`scripts/kernel/konsole-bootargs.txt`): `console=ttynull` als letzte
   Konsole (OpenRC schreibt ins Leere), `fbcon=map:9` (fbcon bindet sich an kein Display), `logo.nologo`, `quiet`,
   `panic=10`. Kernelmeldungen weiter auf der seriellen USB-Konsole (`console=ttyGS0`), das Bootprotokoll von OpenRC
   in `/var/log/rc.log` (`rc_logger`), keine gettys auf tty1-6.
4. **phoenix-splash** (Bootrunlevel): legt dasselbe Bild einmal in den fbdev-Puffer und setzt dessen Modus
   (`scripts/tablet/phoenix-splash-hold`); X startet mit `-nocursor -background none` und übernimmt es.
5. **X:** `phoenix-display-setup` zeigt zuerst den Vorhang (dasselbe Bild), dreht erst dahinter; das Dashboard blendet
   es nach seinem ersten Bild in 900 ms aus (wächst dabei leicht, kurzes oranges Aufglühen). Ein Neustart des Dashboards in derselben Sitzung zeigt den Übergang nicht
   noch einmal.

Beim Ausschalten blendet das Dashboard auf „Wird ausgeschaltet …“, `phoenix-power` legt Schwarz (Neustart: das
Bootbild) in den fbdev-Puffer -- das bleibt stehen, wenn X endet.

**boot.img bauen** (`scripts/kernel/make-bootimg.py`): uniLoader-t510 (`~/Projects/kernel/uniLoader-t510`,
`gta3xl_defconfig`) mit eingebettetem Image, DTB und Initramfs aus seinem `blob/`, darüber ein Android-Kopf v0.
`--verify` baut unverändert und muss bytegleich mit dem laufenden boot.img sein (Sicherung in
`library/backup/2026-11-30-vor-konsole/`); ohne Option die Konsolen-Fassung nach `out/bootimg/boot.img`.
Schreiben auf dem Tablet (root): `scripts/tablet/flash-partition.sh boot|param <abbild> <sha256>` (liest zurück und
vergleicht). Rückweg: die Sicherung genauso schreiben, notfalls im Download-Modus mit heimdall.

- **Fenstermanager `phoenix-wm`** (`home/src/wm_main.cpp`, statt xfwm4): jedes Fenster ist Vollbild ohne Rahmen,
  bevor es sichtbar wird; Anwendungen stapeln sich nicht selbst. **Halten** (`phoenix-wm --hold 1|0`, Root-Property
  `_NATIV_HOLD`): neue Fenster entstehen *unter* dem Vorhang -- kein aufblitzendes Spielfenster mehr. Rückfall auf
  xfwm4: `touch ~/vita/home/use-xfwm4`, Sitzung neu. Protokoll `/data/vita/tmp/phoenix-wm.log`.
- **X bleibt hochkant** (Panel-Lage 1200×1920, kein `xrandr` mehr in der Phoenix-Sitzung): `auto-rotate.sh --self`
  meldet nur die Lage nach `/tmp/phoenix-orientation` (links/rechts), Touch bleibt bei der Einheitsmatrix. Das
  Dashboard rechnet in 1920×1200 und dreht sein `contentItem` selbst (Wechsel links↔rechts als 400-ms-Drehung), Vorhang
  und Toasts zeichnen gedreht, Spiele bekommen die Lage als `RECOMP_WINDOW_ROTATE`. Kein Modeset beim Spielwechsel,
  kein Drehpass des X-Servers auf der GPU.
- **Übergänge Dashboard ↔ Spiel:** `phoenix-curtain` (`home/src/curtain_main.cpp`) zeigt Spiel-Icon und Titel, das
  Dashboard öffnet ihn am Ende seiner Startanimation mit demselben Bild und setzt Halten. Die Runtime legt nach den
  ersten drei Bildern des Spiels `$RECOMP_READY_FILE` an (`/tmp/phoenix-game.ready`); dann blendet der Vorhang auf
  Schwarz ab, geht und nimmt Halten weg. Rückkehr: Vorhang sofort (Halten), das Dashboard entsteht darunter und blendet
  sich nach dem Vorhang aus dem Hintergrund ein. Kein `raise()`-Takt mehr (früher 50 ms gegen das Touch-Kreuz).
- **Spielmenü statt Kreuz:** kein Knopf mehr über dem Spiel. Guide/Steam-Taste (oder Back+Start, F10, ein Finger 1,5 s
  in der oberen rechten Ecke) öffnet das Spielmenü der Runtime im Konsolenmodus (`RECOMP_CONSOLE_MENU=1`,
  `RECOMP_UI_FONT`, beides aus `session.sh`): „Fortsetzen“, „Spiel beenden“ mit Rückfrage, deutsch, in der Optik des
  Dashboards; Menüleiste, Zug-Tab und Hinweise der Runtime sind dann aus. **Notbremse:** `phoenix-watchdog`
  (`home/src/watchdog_main.cpp`) liest die Gamepads mit -- Guide 3 s halten (oder F12) beendet ein hängendes Spiel.
- **Keine Linux-Spuren:** Einstellungen > System zeigt Konsolenname (`~/vita/home/console-name`, sonst „Phoenix“) und
  Systemsoftware (`~/vita/home/system-version`, schreibt `build-on-tablet.sh`: Datum und Commit). Absturzkarte mit
  Fehlercode (`PX-S<signal>` / `PX-E<exit>`) statt Protokoll; Fehler von nmcli/bluetoothctl/pactl als deutsche Sätze
  (`home/src/console_proc.h`). ○ auf der Startseite beendet nichts.
- **Entwicklermodus:** 7× auf „Systemsoftware“ tippen (oder ✕ darauf) -- `~/vita/home/devmode`. Dann sichtbar: Gerät,
  OS, Kernel, „Zum Desktop“, „Dashboard beenden“, Protokoll in der Absturzkarte, Rohtext von Systemfehlern.
- **Leistungsanzeige** (Entwicklermodus, Einstellungen > System, `~/vita/home/perf-overlay`): im Dashboard unten
  rechts Bildrate, längstes Bild, CPU-Last und -Takte, GPU-Last (Fragment/Vertex) und -Takt, Temperaturen, RAM, Akku;
  im Spiel die Anzeige der Runtime (`RECOMP_OSD=2`) mit denselben Systemzeilen (`RECOMP_OSD_SYSTEM=1`, dazu Shader,
  Pipelines und was gerade gebaut wird) -- im Spielmenü an- und abschaltbar. GPU-Last braucht Panfrost-Profiling:
  `phoenix-power gpuprof on|off` (schaltet die Einstellung selbst; beim Booten `phoenix-splash`).
- **Strom-Menü** (Symbol in der oberen Leiste, `home/qml/PowerMenu.qml`): Bildschirm aus, Neustart, Ausschalten.
  Neustart/Ausschalten gehen über `doas /usr/local/sbin/phoenix-power off|reboot` (`scripts/tablet/phoenix-power`); dafür
  in `/etc/doas.conf` (root) eine Regel, die genau dieses Programm ohne Passwort erlaubt, etwa
  `permit nopass user as root cmd /usr/local/sbin/phoenix-power`. Der alte Pfad bleibt ein Symlink.
- Power-Taste: Display aus/an, Touch dabei gesperrt (`scripts/tablet/phoenix-powerkey.py`)
- Zum Desktop: `touch ~/vita/home/.to-desktop`, dann das Dashboard beenden → Anmeldebildschirm, dort „Xfce Session“
- Zurück zur Konsole: abmelden oder neu starten; Protokoll `/data/vita/tmp/phoenix-session.log`

    scp scripts/tablet/phoenix-session scripts/tablet/phoenix-powerkey.py "$TABLET":.local/bin/

Systemdateien: `scripts/tablet/konsole-system.sh` spielt sie als root ein (`--check` zeigt vorher die Unterschiede;
ersetzte Dateien liegen in `/etc/phoenix-konsole-backup/`): inittab (keine gettys), rc.conf (`rc_logger`), `80-phoenix.conf` →
`/etc/lightdm/lightdm.conf.d/` (Autologin, X ohne Zeiger), `90-phoenix-xorg.conf` → `/etc/X11/xorg.conf.d/` (keine
VT-Wechsel, kein Bildschirmschoner), `phoenix-display-setup` und `phoenix-splash-hold` → `/usr/local/bin/`, `phoenix-splash`
→ `/etc/init.d/` (Bootrunlevel), `phoenix-power` → `/usr/local/sbin/`. Die alten `nativ-*`-Namen werden Symlinks.

    scp -r scripts/tablet "$TABLET":/data/vita/tmp/konsole
    ssh "$TABLET" doas sh /data/vita/tmp/konsole/konsole-system.sh --check

Das Framebuffer-Rohbild `~/vita/home/phoenix-boot.fb` entsteht mit
`magick home/assets/phoenix-boot.png -rotate 90 -depth 8 bgra:phoenix-boot.fb` (nicht im Git). `home/build-on-tablet.sh` macht das mit.
