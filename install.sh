#!/usr/bin/env bash
# Neon Glass for KDE Plasma 6: installs the theme for the current user.
# Every file it changes is backed up first; ./restore.sh puts the previous setup back.
#
#   ./install.sh                  everything
#   ./install.sh --keep-ui-font   leave the system UI font alone (Pixelify Sans only in Konsole/fastfetch)
#   ./install.sh --keep-panels    leave your panels alone (no Neon Glass shell either)
#
# With Quickshell installed (tools/build-quickshell.sh) the top pills, dynamic island, desktop clock
# and dock are drawn by the Neon Glass shell in shell/; without it, Plasma panels stand in.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}/neon-glass"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
BIN="$HOME/.local/bin"
UI_FONT=1 PANELS=1
for a in "$@"; do
  case "$a" in
    --keep-ui-font) UI_FONT=0 ;;
    --keep-panels) PANELS=0 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

say() { printf '\033[38;2;200;255;46m✦\033[0m %s\n' "$*"; }
warn() { printf '\033[38;2;245;197;66m!\033[0m %s\n' "$*" >&2; }

# ---------- checks ----------
[[ ${XDG_CURRENT_DESKTOP:-} == *KDE* ]] || { echo "Neon Glass needs a KDE Plasma session." >&2; exit 1; }
missing=()
for b in kwriteconfig6 qdbus6 plasma-apply-colorscheme plasma-apply-wallpaperimage fc-cache; do
  command -v "$b" >/dev/null || missing+=("$b")
done
((${#missing[@]} == 0)) || { echo "Missing KDE tools: ${missing[*]}" >&2; exit 1; }
# fastfetch and chafa are optional: without them the terminal logo is skipped until they are installed
for b in fastfetch chafa; do
  command -v "$b" >/dev/null || warn "$b is not installed (sudo apt install fastfetch chafa); the terminal logo will start once it is"
done

# ---------- backup ----------
# Files that exist are archived; files that do not are listed, so restore.sh can remove what install created.
TRACK=(.config/kdeglobals .config/kwinrc .config/kscreenlockerrc .config/plasmarc .config/plasmashellrc
       .config/plasma-org.kde.plasma.desktop-appletsrc .config/konsolerc
       .local/share/konsole/NeonGlass.profile .local/share/konsole/NeonGlass.colorscheme
       .local/share/color-schemes/NeonGlass.colors .config/fastfetch/neon-glass.jsonc .local/bin/neon-fetch .bashrc
       .config/quickshell/neon-glass .config/autostart/neon-glass-shell.desktop .config/kglobalshortcutsrc)
mkdir -p "$DATA/backups"
backup="$DATA/backups/$(date +%Y%m%d-%H%M%S).tar.gz"
present=() absent=()
for f in "${TRACK[@]}"; do if [[ -e $HOME/$f ]]; then present+=("$f"); else absent+=("$f"); fi; done
tar -czf "$backup" -C "$HOME" "${present[@]}"
printf '%s\n' "${absent[@]}" > "${backup%.tar.gz}.absent"
say "Backed up your current setup to $backup"

# ---------- fonts ----------
mkdir -p "$HOME/.local/share/fonts/neon-glass"
cp "$REPO"/fonts/*.ttf "$REPO"/fonts/OFL-*.txt "$HOME/.local/share/fonts/neon-glass/"
fc-cache -f "$HOME/.local/share/fonts" >/dev/null
say "Installed Pixelify Sans and VT323"
if ((UI_FONT)); then
  kwriteconfig6 --file kdeglobals --group General --key font "Pixelify Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
  kwriteconfig6 --file kdeglobals --group General --key menuFont "Pixelify Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
  kwriteconfig6 --file kdeglobals --group General --key toolBarFont "Pixelify Sans,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
  kwriteconfig6 --file kdeglobals --group General --key smallestReadableFont "Pixelify Sans,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
  kwriteconfig6 --file kdeglobals --group General --key fixed "VT323,13,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
  kwriteconfig6 --file kdeglobals --group WM --key activeFont "Pixelify Sans,10,-1,5,600,0,0,0,0,0,0,0,0,0,0,1"
  say "Set Pixelify Sans as the system UI font (VT323 for monospace)"
fi

# ---------- colours, Plasma style, wallpaper ----------
mkdir -p "$HOME/.local/share/color-schemes"
cp "$REPO/config/plasma/NeonGlass.colors" "$HOME/.local/share/color-schemes/"
plasma-apply-colorscheme NeonGlass >/dev/null
kwriteconfig6 --file kdeglobals --group General --key AccentColor "200,255,46"
command -v plasma-apply-desktoptheme >/dev/null && plasma-apply-desktoptheme breeze-dark >/dev/null || true
say "Applied the Neon Glass colours"

mkdir -p "$DATA/wallpapers"
cp "$REPO"/wallpapers/* "$DATA/wallpapers/"
plasma-apply-wallpaperimage "$DATA/wallpapers/neon-ring.png" >/dev/null
kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group org.kde.image --group General \
  --key Image "file://$DATA/wallpapers/neon-ring.png"
say "Set the neon ring wallpaper on the desktop and lock screen"

# colours from the wallpaper (matugen: https://github.com/InioX/matugen, a single binary in ~/.local/bin)
if command -v matugen >/dev/null; then
  "$REPO/bin/neon-theme" --force "$DATA/wallpapers/neon-ring.png" >/dev/null && say "Took the colours from the wallpaper"
else
  warn "matugen is not installed; colours stay lime until it is (the shell then follows each wallpaper change)"
fi

# ---------- live wallpapers: the org.neonglass.video plugin (neon-wallpaper <video> sets one) ----------
mkdir -p "$HOME/.local/share/plasma/wallpapers"
rm -rf "$HOME/.local/share/plasma/wallpapers/org.neonglass.video"
cp -r "$REPO/wallpaper/org.neonglass.video" "$HOME/.local/share/plasma/wallpapers/"

# ---------- lock screen: Pixel Sakura-style login in Pixelify Sans (a per-user copy of Plasma's package) ----------
if "$REPO/lockscreen/install-lockscreen.sh" >/dev/null; then
  say "Installed the Neon Glass lock screen (test it without locking: /usr/lib/x86_64-linux-gnu/libexec/kscreenlocker_greet --testing)"
else
  warn "Could not install the lock screen; Plasma's own stays in place"
fi
grep -qs neon-glass /etc/sddm.conf.d/zz-neon-glass.conf ||
  say "For the same look on the login screen after boot: sudo $REPO/sddm/install-sddm.sh"

# ---------- KWin: blur behind translucent windows and panels ----------
kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled true
kwriteconfig6 --file kwinrc --group Plugins --key contrastEnabled true
kwriteconfig6 --file kwinrc --group Effect-blur --key BlurStrength 10
kwriteconfig6 --file kwinrc --group Effect-blur --key NoiseStrength 3
# Alt+Tab: the Neon Glass switcher (switcher/, linked so edits apply on the next Alt+Tab)
mkdir -p "$HOME/.local/share/kwin/tabbox"
ln -sfn "$REPO/switcher" "$HOME/.local/share/kwin/tabbox/neon-glass"
kwriteconfig6 --file kwinrc --group TabBox --key LayoutName neon-glass
# window decorations: the Neon Glass Aurorae theme (decoration/NeonGlass, made by decoration/make.py)
mkdir -p "$HOME/.local/share/aurorae/themes"
ln -sfn "$REPO/decoration/NeonGlass" "$HOME/.local/share/aurorae/themes/NeonGlass"
kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key library org.kde.kwin.aurorae
kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme __aurorae__svg__NeonGlass
qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
say "Turned on glass blur, the Neon Glass Alt+Tab switcher and window decorations"

# ---------- Konsole + fastfetch ----------
mkdir -p "$HOME/.local/share/konsole" "$CONF/fastfetch" "$DATA/logos" "$BIN"
cp "$REPO"/config/konsole/NeonGlass.{profile,colorscheme} "$HOME/.local/share/konsole/"
kwriteconfig6 --file konsolerc --group "Desktop Entry" --key DefaultProfile NeonGlass.profile
cp "$REPO/config/fastfetch/neon-glass.jsonc" "$CONF/fastfetch/"
find "$REPO/logos" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \
  -o -iname '*.gif' -o -name straw-hat.txt \) -exec cp {} "$DATA/logos/" \;
install -m 755 "$REPO/bin/neon-fetch" "$BIN/neon-fetch"
install -m 755 "$REPO/bin/neon-theme" "$BIN/neon-theme"
install -m 755 "$REPO/bin/neon-wallpaper" "$BIN/neon-wallpaper"
install -m 755 "$REPO/bin/neon-terminal-colors" "$BIN/neon-terminal-colors"
install -m 755 "$REPO/bin/neon-keyboard" "$BIN/neon-keyboard"
# a Redragon K673 Pro (258a:010c) follows the accent too; its lighting channel needs a udev rule (once, with sudo)
if lsusb -d 258a:010c >/dev/null 2>&1 && [[ ! -f /etc/udev/rules.d/60-redragon-k673.rules ]]; then
  say "For the keyboard lights to follow the accent: echo 'KERNEL==\"hidraw*\", ATTRS{idVendor}==\"258a\", ATTRS{idProduct}==\"010c\", TAG+=\"uaccess\"' | sudo tee /etc/udev/rules.d/60-redragon-k673.rules && sudo udevadm control --reload-rules && sudo udevadm trigger"
fi
if ! grep -q '>>> neon-glass >>>' "$HOME/.bashrc" 2>/dev/null; then
  cat >> "$HOME/.bashrc" <<'EOF'
# >>> neon-glass >>>
# fastfetch with the alternating logo, only in interactive Konsole shells
if [[ $- == *i* && -n "${KONSOLE_VERSION:-}" ]] && command -v neon-fetch >/dev/null && command -v fastfetch >/dev/null; then neon-fetch; fi
# <<< neon-glass <<<
EOF
fi
say "Set up Konsole (VT323, glass) and fastfetch with the alternating logo"

# ---------- shell: Quickshell draws the pills, island, desktop clock and dock ----------
QS=$(command -v qs || true)
[[ -z $QS && -x $BIN/qs ]] && QS="$BIN/qs"
if ((PANELS)) && [[ -n $QS ]]; then
  # the blur plugin: KWin blurs exactly the island's and dock's shapes (needs cmake and the Qt 6 Wayland dev files)
  QMLDIR="$HOME/.local/lib/qml"
  if cmake -S "$REPO/plugin" -B "$REPO/plugin/build" -DCMAKE_INSTALL_PREFIX="$QMLDIR" >/dev/null &&
     cmake --build "$REPO/plugin/build" -j"$(nproc)" >/dev/null && cmake --install "$REPO/plugin/build" >/dev/null; then
    say "Built the glass blur plugin"
  else
    warn "Could not build plugin/ (sudo apt install cmake qt6-declarative-dev qt6-wayland-dev qt6-base-private-dev); the shell needs it"
  fi
  mkdir -p "$CONF/quickshell" "$CONF/autostart"
  ln -sfn "$REPO/shell" "$CONF/quickshell/neon-glass"     # linked, so pulling the repo updates the shell
  printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=Neon Glass shell" \
    "Comment=Dynamic island, desktop clock and dock" "Exec=env QML_IMPORT_PATH=$QMLDIR $QS -c neon-glass -d" \
    "X-KDE-autostart-phase=2" > "$CONF/autostart/neon-glass-shell.desktop"
  qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'for (const p of panels()) p.remove();' >/dev/null || true
  # Alt+Space / Alt+F2 open the Neon Glass launcher and Alt+V / Meta+V its clipboard history (registered by
  # shell/kwin/covered.js), so KRunner and Plasma's old clipboard popup give those keys up
  qdbus6 org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel.unregister org.kde.krunner.desktop _launch >/dev/null 2>&1 || true
  qdbus6 org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel.unregister plasmashell show-on-mouse-pos >/dev/null 2>&1 || true
  kwriteconfig6 --file kglobalshortcutsrc --group services --group org.kde.krunner.desktop --key _launch none
  # Ctrl+Alt+Del opens the Neon Glass power menu (shell/PowerMenu.qml) instead of Plasma's logout screen
  gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel --method org.kde.KGlobalAccel.setForeignShortcutKeys \
    "['ksmserver','Log Out','Session Management','Show Logout Screen']" "@a(ai) []" >/dev/null 2>&1 || true
  # stop every running copy (qs kill stops one per call), then start one
  for _ in 1 2 3 4 5 6 7 8; do "$QS" kill -c neon-glass >/dev/null 2>&1 || break; done
  QML_IMPORT_PATH="$QMLDIR" "$QS" -c neon-glass -d >/dev/null 2>&1 || warn "The shell did not start; see: $QS log -c neon-glass"
  say "Started the Neon Glass shell (it also starts at login) and removed the Plasma panels"
elif ((PANELS)); then
  warn "Quickshell is not installed (tools/build-quickshell.sh); using Plasma panels as a stand-in"
  if qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$(cat "$REPO/config/plasma/panels.js")" >/dev/null; then
    say "Rebuilt the panels: a floating top bar (workspaces, clock, tray) and a floating dock"
  else
    warn "Could not rebuild the panels; your old layout is unchanged"
  fi
fi

# ---------- tell running apps about the new fonts and colours, then reload the shell ----------
# (KGlobalSettings change types: 0 palette, 1 font)
for t in 0 1; do
  dbus-send --session --type=signal /KGlobalSettings org.kde.KGlobalSettings.notifyChange int32:$t int32:0 2>/dev/null || true
done
systemctl --user restart plasma-plasmashell.service 2>/dev/null || true
say "Reloaded Plasma. Apps that were already open pick up the font when restarted; log out and back in to be sure."

echo
say "Done. Open a new Konsole window to see fastfetch."
say "To undo everything: $REPO/restore.sh"
