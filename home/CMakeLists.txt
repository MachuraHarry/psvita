cmake_minimum_required(VERSION 3.21)
project(phoenix-home LANGUAGES CXX)

# Phoenix: Startoberfläche fürs Tablet (Qt Quick, 64 Bit, OpenGL ES über Panfrost).
# Gebaut auf dem Tablet selbst (home/build-on-tablet.sh): Qt 6.10 aus Alpine.
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick QuickControls2 Network ShaderTools Concurrent DBus Widgets)
qt_standard_project_setup(REQUIRES 6.5)

qt_add_executable(phoenix-home
    src/main.cpp
    src/system_status.cpp src/system_status.h
    src/game_library.cpp src/game_library.h
    src/gamepad_input.cpp src/gamepad_input.h
    src/display_control.cpp src/display_control.h
    src/audio_control.cpp src/audio_control.h
    src/wifi_control.cpp src/wifi_control.h
    src/bluetooth_control.cpp src/bluetooth_control.h
    src/console_info.cpp src/console_info.h
    src/save_manager.cpp src/save_manager.h
    src/media_library.cpp src/media_library.h
    src/notification_store.cpp src/notification_store.h
    src/store_client.cpp src/store_client.h
    src/frame_pacer.cpp src/frame_pacer.h
)

set_source_files_properties(qml/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(phoenix-home
    URI Phoenix
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/Theme.qml
        qml/GameTile.qml
        qml/TopBar.qml
        qml/IconButton.qml
        qml/MoreButton.qml
        qml/ShelfCard.qml
        qml/HeroBackground.qml
        qml/SettingsPage.qml
        qml/FocusFrame.qml
        qml/MenuButton.qml
        qml/ConfirmDialog.qml
        qml/HomePage.qml
        qml/LibraryPage.qml
        qml/StoreApp.qml
        qml/MediaPage.qml
        qml/GameOptions.qml
        qml/SavesPage.qml
        qml/ControlCenter.qml
        qml/OnScreenKeyboard.qml
        qml/SearchOverlay.qml
        qml/NotificationCenter.qml
        qml/PsButton.qml
        qml/PsCard.qml
        qml/Glyph.qml
)

qt_add_shaders(phoenix-home "shaders"
    PREFIX "/"
    FILES shaders/background.frag shaders/overlay.frag shaders/hero.frag
)

# UI-Klänge (eigene Synthese: sounds/gen.py)
qt_add_resources(phoenix-home "sounds"
    PREFIX "/"
    FILES sounds/move.wav sounds/select.wav sounds/back.wav sounds/open.wav sounds/start.wav sounds/notify.wav
)

# Schrift: Noto Sans in vier Schnitten (SIL OFL 1.1, assets/fonts/LICENSE-Noto.txt). Fest im Programm, das Tablet hat sie nicht.
qt_add_resources(phoenix-home "fonts"
    PREFIX "/"
    BASE assets
    FILES assets/fonts/NotoSans-Light.ttf assets/fonts/NotoSans-Regular.ttf assets/fonts/NotoSans-Medium.ttf assets/fonts/NotoSans-Bold.ttf
)

# Phoenix-Logo in Feuerfarben und der warme Schein (assets/make-assets.sh)
qt_add_resources(phoenix-home "brand"
    PREFIX "/"
    BASE assets
    FILES assets/phoenix-logo-512.png assets/phoenix-logo-128.png assets/glow.png
)

target_link_libraries(phoenix-home PRIVATE Qt6::Quick Qt6::QuickControls2 Qt6::Network Qt6::Concurrent Qt6::DBus EGL)

# phoenix-notify: Benachrichtigungsdienst der Sitzung (org.freedesktop.Notifications, Toasts auch über Spielen).
# Absichtlich Qt Widgets statt Quick: im Spiel kein zweiter GL-Kontext, die Karte wird in Software gezeichnet.
qt_add_executable(phoenix-notify
    src/notify_main.cpp
    src/notify_server.cpp src/notify_server.h
    src/level_window.cpp src/level_window.h
    src/toast_window.cpp src/toast_window.h
)
qt_add_resources(phoenix-notify "notify_sounds" PREFIX "/" FILES sounds/notify.wav)
qt_add_resources(phoenix-notify "notify_brand" PREFIX "/" BASE assets FILES assets/phoenix-logo-128.png)
qt_add_resources(phoenix-notify "notify_fonts" PREFIX "/" BASE assets FILES assets/fonts/NotoSans-Regular.ttf assets/fonts/NotoSans-Medium.ttf)
target_link_libraries(phoenix-notify PRIVATE Qt6::Widgets Qt6::DBus)
# phoenix-curtain: schwarzer Vorhang über den Übergängen Dashboard <-> Spiel (Fensterwechsel und Bildschirmdrehung unsichtbar)
qt_add_executable(phoenix-curtain src/curtain_main.cpp)
qt_add_resources(phoenix-curtain "curtain_brand" PREFIX "/" BASE assets FILES assets/phoenix-logo-512.png)
target_link_libraries(phoenix-curtain PRIVATE Qt6::Widgets)

# phoenix-watchdog: Notbremse neben jedem Spiel (Guide 3 s halten oder F12), ohne Fenster -- ersetzt das Touch-Kreuz
add_executable(phoenix-watchdog src/watchdog_main.cpp)
set_target_properties(phoenix-watchdog PROPERTIES AUTOMOC OFF)

# phoenix-wm: Fenstermanager der Phoenix-Sitzung (Vollbild ohne Rahmen; "Halten": neue Fenster entstehen unter dem Vorhang)
find_package(X11 REQUIRED)
add_executable(phoenix-wm src/wm_main.cpp)
set_target_properties(phoenix-wm PROPERTIES AUTOMOC OFF)
target_link_libraries(phoenix-wm PRIVATE X11::X11)

install(TARGETS phoenix-home phoenix-notify phoenix-curtain phoenix-watchdog phoenix-wm RUNTIME DESTINATION bin)
