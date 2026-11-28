# NeonGlass.Blur: a tiny QML module that asks KWin to blur exact shapes behind Quickshell windows,
# plus Bridge (bridge.h): the shell's D-Bus side, for KWin script events and D-Bus calls.
# KWin 6.3 has no ext-background-effect, but its blur effect honours KDE's blur protocol (protocols/blur.xml,
# from plasma-wayland-protocols, LGPL-2.1-or-later). The plugin keeps one blur object per window and only
# changes its region, so shapes can follow an animation frame by frame without flicker.
cmake_minimum_required(VERSION 3.16)
project(neonglass-blur LANGUAGES C CXX)   # C for the protocol code wayland-scanner generates
set(CMAKE_CXX_STANDARD 17)
find_package(Qt6 REQUIRED COMPONENTS Quick WaylandClient DBus)
qt_policy(SET QTP0001 NEW)
qt_add_qml_module(neonglassblur
    URI NeonGlass.Blur
    VERSION 1.0
    PLUGIN_TARGET neonglassblur
    SOURCES blur.h blur.cpp bridge.h bridge.cpp)
qt6_generate_wayland_protocol_client_sources(neonglassblur FILES ${CMAKE_CURRENT_SOURCE_DIR}/protocols/blur.xml)
target_link_libraries(neonglassblur PRIVATE Qt6::Quick Qt6::DBus Qt6::GuiPrivate Qt6::WaylandClient Qt6::WaylandClientPrivate Wayland::Client)
install(TARGETS neonglassblur DESTINATION NeonGlass/Blur)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/qmldir ${CMAKE_CURRENT_BINARY_DIR}/neonglassblur.qmltypes DESTINATION NeonGlass/Blur)
