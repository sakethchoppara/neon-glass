//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Wayland

// Neon Glass shell: the dynamic island on top, a pixel clock on the desktop, a glass dock below.
// Nothing reserves screen space. The dock stays hidden until the pointer touches the bottom edge where
// it sits; the island shows while its spot is free and hides under windows until you touch the top edge above it.
ShellRoot {
    Services { id: services }
    Binding { target: Theme; property: "lowPower"; value: services.powerSaver }
    Launcher { svc: services }      // Alt+Space
    PowerMenu { svc: services }     // Ctrl+Alt+Del

    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen
            required property ShellScreen modelData

            Island { screen: perScreen.modelData; svc: services }
            NowPlaying { id: nowPlaying; screen: perScreen.modelData; svc: services }   // Spotify full screen, under windows
            DesktopClock { screen: perScreen.modelData; visible: !nowPlaying.shown }
            Dock { screen: perScreen.modelData; svc: services }
        }
    }
}
