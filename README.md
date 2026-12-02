# Neon Glass

A minimal neon, glassmorphism theme for KDE Plasma 6, in a pixel font. Lime is only the default
accent: the design takes its colours from the wallpaper.

Open `design/neon-glass.html` in a browser for the interactive mockup of the whole desktop:
the dynamic island, the notification pill, the launcher, the terminal and the lock screen.

## What the installer sets up

- **Fonts:** Pixelify Sans for the UI and VT323 for the terminal, both under the SIL Open Font License.
- **Colours:** the Neon Glass colour scheme and a lime accent on Breeze Dark.
- **Wallpaper:** the neon ring, on both the desktop and the lock screen.
- **Glass:** blur behind translucent windows and panels.
- **Konsole:** VT323, a translucent glass background and a neon block cursor.
- **fastfetch:** runs when Konsole opens, with a logo that alternates between the images in `logos/`.
- **Shell** (`shell/`, written in Quickshell): the dynamic island (a small pill with the time, music, battery and status dots; short alerts for volume, brightness, charging and more; hover for Media, Calendar, System with the tray apps and lock, and a file Shelf) and the glass dock, which shows up on hover and carries the virtual-desktop dots. The island and dock are real frosted glass: `plugin/` asks KWin to blur exactly their shapes. A large pixel clock sits on the desktop. It replaces Plasma's panels and starts at login.
- **Without Quickshell:** a plain floating top bar and dock from Plasma panels stand in.

## Install

Needs KDE Plasma 6 on Wayland.

```sh
git clone https://github.com/sakethchoppara/neon-glass && cd neon-glass
# 1. build dependencies: see the apt line at the top of tools/build-quickshell.sh
./tools/build-quickshell.sh     # builds Quickshell into ~/.local (takes a few minutes)
./install.sh
```

The island also has keyboard hooks: `qs ipc -c neon-glass call island toggle`.

Options:

- `--keep-ui-font` leaves your system font alone.
- `--keep-panels` leaves your panels alone.

## Undo

The installer backs up everything it changes to `~/.local/share/neon-glass/backups/`.

```sh
./restore.sh            # back to your setup from before the first install
./restore.sh --latest   # undo only the most recent install run
./restore.sh --list     # list the backups
```

## Layout

| Path | Contents |
|---|---|
| `install.sh`, `restore.sh` | install, and undo |
| `config/` | Plasma colour scheme and panel layout, Konsole profile, fastfetch layout |
| `bin/neon-fetch` | fastfetch with the alternating logo |
| `wallpapers/` | `neon-ring.png`; `tools/make-wallpaper.py` renders it at any size |
| `shell/` | the Quickshell shell: pills, island, desktop clock, dock |
| `tools/build-quickshell.sh` | builds Quickshell into ~/.local |
| `fonts/` | Pixelify Sans (fixed weights) and VT323, with their licences |
| `logos/` | terminal logos; your own images stay out of git |
| `design/` | the interactive mockup |

## Roadmap

- Colours generated from the wallpaper (matugen)
- Notifications in the dynamic island
- Launcher on Alt+Space
- Real blur behind the pills (KWin 6.3 needs an extra effect for that)
- Lock screen in the Pixel Sakura style
