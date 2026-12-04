# Spiele aufs Tablet portieren

Ein Spiel ist spielbar, wenn auf dem Tablet `~/vita/games/<TITEL-ID>/start-native.sh` liegt. Die Startseite listet nur Ordner mit diesem Skript. Ein kopiertes PKG, ein halber `app0`-Baum oder ein Ordner unter `~/vita/incoming` erscheint nicht und startet nicht.

Entschlüsselt wird nur auf dem Laptop. Das Tablet bekommt den fertigen direkten Modus: Abbilder, Tabelle, Spieldaten ohne ELF, ein Startskript. Kein Rekompilieren, kein C, kein Compiler.

## Was du brauchst

- Das Repo unter `/home/harry/psvita`. Python ist `src/nativ/.venv/bin/python`. Die Bibliothek ist `ATIV_DUMP=/home/harry/psvita/library`.
- Das Tablet in `local.conf` als `TABLET=user@…`. `native32/vita-native.sh` liest das selbst. Die Adresse wechselt. Vorher kurz per SSH prüfen, ob sie noch stimmt und unter `~/vita` (das ist `/data/vita`) genug frei ist. Die Spieldaten brauchen ungefähr so viel Platz wie das entschlüsselte `app0`, plus ein paar hundert MB für Abbilder und die gemeinsame Runtime.
- Eine Quelle, entweder ein Vita-PKG plus die passende 512-Byte-Lizenz (`.rif` oder `work.bin`), oder ein VPK, oder ein Ordner mit `sce_sys/param.sfo` und `eboot.bin`.
- Die Firmware einmal unter `library/firmware/` (für `libgxm_es4`, `libgpu_es4` und die Schriften `sa0`). Fehlt ein Modul, bricht der Import mit dem Namen ab. Dann zuerst `vitarecomp firmware`.

## PKG und Lizenz

Titel und Content-ID stehen im Paketkopf. Dieselbe Lizenzdatei taucht bei mehreren Spielen unter demselben Namen auf. Es zählt der Inhalt, nicht der Dateiname.

```sh
cd /home/harry/psvita
export ATIV_DUMP=/home/harry/psvita/library
src/nativ/.venv/bin/python src/nativ/pipeline/packs.py info /pfad/spiel.pkg
src/nativ/.venv/bin/python src/nativ/pipeline/vitarecomp.py add /pfad/spiel.pkg \
  --license /pfad/lizenz.rif --no-build
```

`add` legt `library/decrypted/<TITEL-ID>/app0` an und merkt sich die Lizenz als `license.rif`. `--no-build` stoppt vor Import und Übersetzung. Genau das ist der direkte Modus. Ein Zusatzpaket (DLC) lehnt `add` ab. Das gehört später nach `library/decrypted/<TITEL-ID>/addcont/<DLC-ID>/`, nicht in diesen Schritt.

Eine Warnung zu `sce_sys/about/right.suprx` (Prüfsumme stimmt nicht) bricht das Spiel nicht ab. Die Datei ist die Rechte-Anzeige, nicht der Code.

Liegt `app0` schon da und `app0/eboot.bin.elf` existiert, `add` nicht noch einmal starten.

## Auf das Tablet

```sh
native32/vita-native.sh <TITEL-ID>
```

Das Skript macht in dieser Reihenfolge:

1. Import. Kennt Nativ das Spiel nicht, entsteht `library/packs/<TITEL-ID>/pack.toml` mit `TIER = "experimental"` und `GENERATED = "1"`. Keine Hooks, keine besondere Unterstützung. Die Module sind die, deren Bibliotheken das Hauptprogramm importiert (`libc`, `libgxm_es4`, `libgpu_es4`, `libfios2`, manchmal mehr). `GENERATED = "1"` heißt: der nächste Import schreibt die Datei neu. Eigene Zeilen bleiben nur, wenn du `GENERATED` vorher löschst.
2. Analyse von `eboot.bin.elf` und den Modulen nach `library/decrypted/<TITEL-ID>/analysis/`. Bei einem 20–30 MB großen Programm dauert das eine Weile und schreibt `eboot.data.json` erst am Ende. Ein zweiter Analyselauf auf dieselbe Datei gleichzeitig zerstört das Ergebnis. Läuft schon einer, nicht noch einen starten.
3. Liegt der Code unter `0x10000000` (verschiebbares Hauptprogramm), wird er noch einmal bei `0x81000000` analysiert. Dort lädt ihn die Vita, und dort erwartet ihn die Runtime. Ein ELF, dessen `PT_LOAD` schon bei `0x81000000` liegt, braucht das nicht.
4. Abbilder `game.img` und `lib*.img` plus `native.tbl` nach `library/decrypted/<TITEL-ID>/native/`.
5. Kopie auf das Tablet nach `~/vita/games/<TITEL-ID>/`. Die Spieldaten kommen aus `app0` nach `fs/app0`, ohne `*.elf`. Ist die Dateizahl und die Bytezahl dort schon gleich, wird nichts erneut übertragen. DLC aus `addcont/` landet in `fs/addcont0/<DLC-ID>/`. Ohne diesen Ordner gilt der Zusatzinhalt als nicht gekauft. Die Schriften `sa0` liegen einmal unter `~/vita/system/sa0`, jedes Spiel bekommt nur einen Verweis.
6. `start-native.sh` aus `native32/start-native.osu.sh`: Module, Titel-ID, Einsprung. Die Runtime und die gemeinsamen Schalter kommen aus `~/vita/rt32/` (`deploy-runtime.sh` spielt sie bei diesem Lauf mit ein). Danach legt das Skript kurz `~/vita/games/.rescan-<TITEL-ID>` an, damit die Startseite den neuen Ordner sieht.

Am Ende steht eine Zeile `fertig: …/start-native.sh (Einsprung 0x…, Module: …)`. Die ist die Prüfung, dass der Lauf durch ist.

Ein VPK oder ein schon entschlüsselter Ordner braucht kein `add`. Dafür reicht `native32/vita-native.sh <datei.vpk>` oder `native32/vita-native.sh <ordner>`. Ein komprimiertes FSELF, das `add` nicht öffnet, wandelt das Skript über `fself2elf` um.

## Prüfen, bevor du es startest

Auf dem Tablet:

- `~/vita/games/<TITEL-ID>/start-native.sh` ist ausführbar.
- Daneben liegen `game.img`, `native.tbl` und die Modul-Abbilder aus `pack.toml`.
- `fs/app0` hat die Spieldaten. `fs/ux0/data` ist angelegt.
- Die Startseite zeigt den Titel. Fehlt er, die `.rescan-`-Datei noch einmal anlegen: `: > ~/vita/games/.rescan-<TITEL-ID> && rm -f ~/vita/games/.rescan-<TITEL-ID>`.

Start aus der Startseite, oder `cd ~/vita/games/<TITEL-ID> && ./start-native.sh`. Protokoll: `~/vita/home/last-game.log`.

## Was du nicht tust

- Das PKG nicht aufs Tablet kopieren. Dort wird nichts entschlüsselt.
- Nicht rekompilieren (`vitarecomp recompile` / `build`). Der direkte Modus spielt den ARM-Code.
- Keinen zweiten Analyselauf starten, solange einer auf demselben `eboot.bin.elf` läuft.
- `vita-native.sh` schreibt `start-native.sh` jedes Mal neu. Von Hand ergänzte Zeilen (bei Pingo `RECOMP_GXM_FINISH_LAZY=1` und `RECOMP_GPU_NO_READ_WATCH=1`) gehen dabei verloren. Pingo (`GRZB00003`) nicht neu veröffentlichen und nicht per Store neu installieren, ohne das Startskript vorher zu sichern.
- Eine Store-Neuinstallation ersetzt auch sonst ein von Hand geändertes Startskript. Spielstände unter `fs/savedata0` und `fs/ux0` wandern beim Löschen nach `~/vita/saves/<TITEL-ID>/` und kommen bei der nächsten Installation desselben Titels zurück.
- Die gemeinsame Runtime `~/vita/rt32/vita32` nicht durch die Datei in einem einzelnen Spielordner ersetzen, während ein Spiel läuft. Eine Test-Runtime setzt du im Startskript mit `VITA32=./vita32-test` vor dem Einlesen von `nativ-env.sh`.
- Die Boot-Partition und `param` gehören nicht zu einem Spiel.

## Wenn es danach nicht läuft

Der experimentelle Pack hat keine Hooks. Startskript und Abbilder heißen nur, dass die Runtime den Einsprung erreicht. Hängt es, `kill -USR1` an den Prozess `vita32 game.img` schreibt Threads und den letzten Systemaufruf nach `last-game.log`.

Zwei Programme in einem Spiel (der Launcher startet eine zweite `.self` über `sceAppMgrLoadExec`) brauchen einen zweiten Durchgang: `native32/vita-native-exec.sh <TITEL-ID> <datei.self>`. Das Abbild liegt dann unter `exec/<datei.self>/`. Final Fantasy X-2 ist so gebaut. Borderlands 2 nicht: das Hauptprogramm ist `eboot.bin`.

Zusätzliche Dateien unter `app0/sce_module/` (`libsmart`, `libface`, `libult` und ähnliche) kommen nur ins Startskript, wenn das Hauptprogramm ihre Bibliothek importiert. Sonst bleiben sie Daten in `fs/app0` und werden nicht geladen.

## Borderlands 2

`PCSF00570`, Content-ID `EP9000-PCSF00570_00-BORDERLANDS2PSV1`, Version 1.00, etwa 3,2 GB. Quelle: PKG plus 512-Byte-RIF unter `~/Downloads/Borderlands`. Entschlüsselt liegt es in `library/decrypted/PCSF00570/app0`. Die Spieldaten sind schon nach `~/vita/games/PCSF00570/fs/app0` kopiert (1298 Dateien).

Die Startseite zeigt den Ordner erst mit einem ausführbaren `start-native.sh`. Das Skript folgt den anderen Spielen im direkten Modus (`native32/start-native.osu.sh`, dasselbe Muster wie Minecraft `PCSB00560`). Die Module kommen aus dem Pack. Der Einsprung ist `module_start` aus dem Export des ELF (`0x8168b31d`), das unterste Bit gelöscht, also `8168b31c`. Dafür braucht es keine fertige Analyse. Liegt die Datei, kurz `~/vita/games/.rescan-PCSF00570` anlegen und wieder löschen, sonst merkt die Startseite den neuen Ordner nicht.

`~/vita/games/PCSF00570/start-native.sh`:

```sh
#!/bin/sh
# PCSF00570 im direkten Modus (vita-native.sh)
cd "$(dirname "$0")"
. "$HOME/vita/rt32/nativ-env.sh"   # gemeinsame Einstellungen und Runtime aller Spiele (native32/nativ-env.sh, deploy-runtime.sh)
export RECOMP_MODULES=libc.img,libgxm_es4.img,libgpu_es4.img,libfios2.img RECOMP_NATIVE_TABLE=native.tbl RECOMP_TITLE=PCSF00570 RECOMP_HITCH_LOG=50
exec ~/vita/rt32/run32 "$VITA32" game.img 8168b31c 100000000000
```

`chmod +x` nicht vergessen. Ein Start aus der Kachel braucht danach noch `game.img`, `native.tbl` und die vier Modul-Abbilder. Die schreibt `native32/vita-native.sh PCSF00570`, sobald die Analyse von `eboot.bin` fertig ist.

Stand 2026-12-04: spielbar mit rund 15 fps im Spiel. Das Intro-Video (etwa 7 Minuten) läuft bei jedem Start und lässt sich nicht überspringen. Die Fehler mit Himmel, Objekten und Flackern sind behoben, siehe README (Abschnitt „Borderlands 2“).
