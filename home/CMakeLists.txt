cmake_minimum_required(VERSION 3.21)
project(nativ-home LANGUAGES CXX)

# NATIV Home: Startoberfläche fürs Tablet (Qt Quick, 64 Bit, OpenGL ES über Panfrost).
# Gebaut auf dem Tablet selbst (home/build-on-tablet.sh): Qt 6.10 aus Alpine.
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick QuickControls2 Network ShaderTools)
qt_standard_project_setup(REQUIRES 6.5)

qt_add_executable(nativ-home
    src/main.cpp
    src/system_status.cpp src/system_status.h
    src/game_library.cpp src/game_library.h
    src/gamepad_input.cpp src/gamepad_input.h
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
)

qt_add_shaders(nativ-home "shaders"
    PREFIX "/"
    FILES shaders/background.frag shaders/overlay.frag shaders/hero.frag
)

target_link_libraries(nativ-home PRIVATE Qt6::Quick Qt6::QuickControls2 Qt6::Network)
install(TARGETS nativ-home RUNTIME DESTINATION bin)
