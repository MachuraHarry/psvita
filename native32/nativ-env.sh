# nativ-env.sh: gemeinsame Einstellungen aller Spiele im direkten Modus. Auf dem Tablet ~/vita/rt32/nativ-env.sh (eingespielt
# von native32/deploy-runtime.sh); jedes ~/vita/games/<ID>/start-native.sh liest sie ein und setzt danach nur, was zum Spiel
# gehört (Module, Titel, Sonderfälle). Eine Änderung hier gilt nach dem Einspielen für alle Spiele.
export DISPLAY=${DISPLAY:-:0} XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
export PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 SDL_GPU_VULKAN_ALLOW_NONCONFORMANT=1
export SDL_AUDIO_DRIVER=pulseaudio
export PANVK_DEBUG=linear   # Bilder linear statt im Mali-Kachellayout: Fenster 60 statt 3-7 fps (gemessen 2026-11-29)
export RECOMP_PRESENT_IDLE_MS=250   # ohne neues Spielbild nicht neu ausgeben (spart GPU)
export RECOMP_FRAMES_IN_FLIGHT=2   # das Fenster wartet nicht auf sein letztes Bild: jedes Spielbild auf den Schirm (Rayman 14 statt 12 fps sichtbar, 2026-11-29)
export RECOMP_AUDIO_QUEUE=4   # bis 4 Tonpuffer vorhalten: PulseAudio holt größere Portionen als einen Puffer ab -- mit 1 kam nur die Hälfte an (Rayman: Ton und Spiel in Zeitlupe, knackend; 2026-11-29)
# keine 16x-Anisotropie, kein FXAA: Menü 60 statt 7 fps auf der Mali-G71. In der Phoenix-Sitzung stehen beide als
# Vorgabe in settings.ini (session.sh) und sind dort einstellbar; ohne Sitzung (Messläufe, Replay) gelten sie fest.
[ -n "${RECOMP_SETTINGS_SHARED:-}" ] || export RECOMP_ANISO=1 RECOMP_POST_AA=0
export RECOMP_GPU_F16=native   # F32->F16 von der GPU runden statt Vita-genau nachbauen: Fenster ~29 statt 5-15 fps
export RECOMP_GPU_F16_TYPES=1   # F16-Register als 16-Bit-Floats im Übersetzer (NFS: Pixel-Shader halb so lang, Rayman +11 %)
export RECOMP_GPU_INDEX_HINT=1   # indizierte Draws nennen dem Treiber ihren Indexbereich (PanVK-Patch mesa-0003 in rt32/lib nötig!): keine Min/Max-Suche auf der GPU je Draw. NFS-Rennen ~255 -> ~95 ms GPU je Bild, 4 -> 10-15 fps (2026-12-03)
# Einstellungen > Spiele > Leistung (Schlüssel phoenix_* in settings.ini, vom Dashboard geschrieben)
phoenix_setting() { [ -f "${RECOMP_SETTINGS_SHARED:-}" ] && sed -n "s/^$1 *= *//p" "$RECOMP_SETTINGS_SHARED" | tail -n 1; }
[ "$(phoenix_setting phoenix_index_hint)" = 0 ] && export RECOMP_GPU_INDEX_HINT=0
[ "$(phoenix_setting phoenix_flip_wait)" = 0 ] && export RECOMP_FLIP_WAIT_MS=0   # Flackerschutz aus: Szenen warten nicht, bis ihr Puffer gezeigt ist (gxm_sony.c dq_wait_free, Standard 200 ms)
# Der Treiber liest PANVK_INDEX_RANGE_HINT nur einmal, beim ersten indizierten Draw. Setzte erst die Runtime die Variable,
# kam das ImGui-Overlay (Entwickleranzeige, Spielmenü) bei eingeschalteter Anzeige zuerst und der Hinweis blieb das ganze
# Spiel aus (NFS 115 statt 60 ms je Bild, 2026-12-03). Deshalb schon hier; ohne Runtime-Hinweis (firstInstance 0) wirkungslos.
[ "${RECOMP_GPU_INDEX_HINT:-0}" != 0 ] && export PANVK_INDEX_RANGE_HINT=1 || unset PANVK_INDEX_RANGE_HINT
case "$(phoenix_setting phoenix_tex_budget)" in 256|384|512|1024) export RECOMP_GPU_TEX_BUDGET_MB=$(phoenix_setting phoenix_tex_budget) ;; esac
export PULSE_CLIENTCONFIG=$HOME/vita/rt32/pulse-client.conf   # PulseAudio ohne Shared Memory: spart 256 MB Adressraum im 32-Bit-Prozess (NFS lief sonst nach ~10 min bei 4 GB voll)
# die Runtime: die gemeinsame, außer ein Spiel setzt VITA32 selbst (zum Testen einer anderen Fassung)
VITA32=${VITA32:-$HOME/vita/rt32/vita32}
