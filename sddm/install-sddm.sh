#!/usr/bin/env bash
# Installs the Neon Glass login screen (SDDM) and selects it. Run with sudo:
#   sudo ~/workspace/neon-glass/sddm/install-sddm.sh            install, or refresh the wallpaper and colours
#   sudo ~/workspace/neon-glass/sddm/install-sddm.sh --remove   back to Debian's Breeze login
# SDDM cannot read the home folder, so the lock screen's current wallpaper (video and still), its colours
# and the fonts are copied into the theme.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo" >&2; exit 1; }
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DST=/usr/share/sddm/themes/neon-glass
CONF=/etc/sddm.conf.d/zz-neon-glass.conf
if [[ ${1:-} == --remove ]]; then rm -rf "$DST" "$CONF"; echo "Back to the Breeze login screen"; exit 0; fi

HOME_DIR=$(getent passwd "${SUDO_USER:-$(logname)}" | cut -d: -f6)
COLORS="$HOME_DIR/.local/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/colors.js"
get() { sed -n "s/^var $1 = \"\(.*\)\";/\1/p" "$COLORS" 2>/dev/null; }
video=$(get current); video=${video#file://}
accent=$(get accent); glass=$(get glass)

rm -rf "$DST"; mkdir -p "$DST/fonts"
cp "$DIR/Main.qml" "$DIR/metadata.desktop" "$DST/"
cp "$DIR"/../fonts/PixelifySans-*.ttf "$DIR/../fonts/OFL-PixelifySans.txt" "$DST/fonts/"
{
  echo "[General]"
  echo "accent=${accent:-#c8ff2e}"
  echo "glass=${glass:-#9e0e0e0e}"
  if [[ -f $video ]]; then cp "$video" "$DST/bg.mp4"; echo "video=bg.mp4"; fi
  if [[ -f ${video%.mp4}.png ]]; then cp "${video%.mp4}.png" "$DST/bg.png"; echo "background=bg.png"; fi
} > "$DST/theme.conf"
chmod -R a+rX "$DST"

mkdir -p /etc/sddm.conf.d
printf '[Theme]\nCurrent=neon-glass\n' > "$CONF"
echo "Installed the Neon Glass login screen ($(basename "$video" 2>/dev/null)); see it with: sddm-greeter-qt6 --test-mode --theme $DST"
