cmake_minimum_required(VERSION 3.21)
project(nativ-home LANGUAGES CXX)

# NATIV Home: Startoberfläche fürs Tablet (Qt Quick, 64 Bit, OpenGL ES über Panfrost).
# Gebaut auf dem Tablet selbst (home/build-on-tablet.sh): Qt 6.10 aus Alpine.
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick QuickControls2 Network ShaderTools Concurrent DBus Widgets)
qt_standard_project_setup(REQUIRES 6.5)

qt_add_executable(nativ-home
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
)

set_source_files_properties(qml/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(nativ-home
    URI Nativ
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

qt_add_shaders(nativ-home "shaders"
    PREFIX "/"
    FILES shaders/background.frag shaders/overlay.frag shaders/hero.frag
)

# UI-Klänge (eigene Synthese: sounds/gen.py)
qt_add_resources(nativ-home "sounds"
    PREFIX "/"
    FILES sounds/move.wav sounds/select.wav sounds/back.wav sounds/open.wav sounds/start.wav sounds/notify.wav
)

# Schrift: Noto Sans in vier Schnitten (SIL OFL 1.1, assets/fonts/LICENSE-Noto.txt). Fest im Programm, das Tablet hat sie nicht.
qt_add_resources(nativ-home "fonts"
    PREFIX "/"
    BASE assets
    FILES assets/fonts/NotoSans-Light.ttf assets/fonts/NotoSans-Regular.ttf assets/fonts/NotoSans-Medium.ttf assets/fonts/NotoSans-Bold.ttf
)

target_link_libraries(nativ-home PRIVATE Qt6::Quick Qt6::QuickControls2 Qt6::Network Qt6::Concurrent Qt6::DBus)

# nativ-notify: Benachrichtigungsdienst der Sitzung (org.freedesktop.Notifications, Toasts auch über Spielen).
# Absichtlich Qt Widgets statt Quick: im Spiel kein zweiter GL-Kontext, die Karte wird in Software gezeichnet.
qt_add_executable(nativ-notify
    src/notify_main.cpp
    src/notify_server.cpp src/notify_server.h
    src/toast_window.cpp src/toast_window.h
)
qt_add_resources(nativ-notify "notify_sounds" PREFIX "/" FILES sounds/notify.wav)
qt_add_resources(nativ-notify "notify_fonts" PREFIX "/" BASE assets FILES assets/fonts/NotoSans-Regular.ttf assets/fonts/NotoSans-Medium.ttf)
target_link_libraries(nativ-notify PRIVATE Qt6::Widgets Qt6::DBus)
# nativ-curtain: schwarzer Vorhang über den Übergängen Dashboard <-> Spiel (Fensterwechsel und Bildschirmdrehung unsichtbar)
qt_add_executable(nativ-curtain src/curtain_main.cpp)
target_link_libraries(nativ-curtain PRIVATE Qt6::Widgets)

install(TARGETS nativ-home nativ-notify nativ-curtain RUNTIME DESTINATION bin)
