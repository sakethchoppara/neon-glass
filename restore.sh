#!/usr/bin/env bash
# Put back the setup that install.sh backed up.
#   ./restore.sh                 restore the first backup: your setup from before Neon Glass
#   ./restore.sh --latest        restore the most recent backup (the state before the last install run)
#   ./restore.sh <backup.tar.gz> restore a specific one
#   ./restore.sh --list          show the backups, oldest first
set -euo pipefail

DATA="${XDG_DATA_HOME:-$HOME/.local/share}/neon-glass"
dir="$DATA/backups"

case "${1:-}" in
  --list) ls -1tr "$dir"/*.tar.gz 2>/dev/null || echo "No backups yet."; exit 0 ;;
  --latest) backup=$(ls -1t "$dir"/*.tar.gz 2>/dev/null | head -1) ;;
  "") backup=$(ls -1tr "$dir"/*.tar.gz 2>/dev/null | head -1) ;;
  *) backup=$1 ;;
esac
[[ -n $backup && -f $backup ]] || { echo "No backup found in $dir" >&2; exit 1; }

echo "Restoring $backup"

# stop the Neon Glass shell; its autostart entry and config link are removed with the other new files
QS=$(command -v qs || echo "$HOME/.local/bin/qs")
if [[ -x $QS ]]; then for _ in 1 2 3 4 5 6 7 8; do "$QS" kill -c neon-glass >/dev/null 2>&1 || break; done; fi
# unload the shell's KWin script (fullscreen detection, hiding Plasma's volume pop-up)
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript neon-glass-covered >/dev/null 2>&1 || true
# the video wallpaper plugin (the restored configs point back at the old wallpapers)
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/wallpapers/org.neonglass.video"
# the lock screen: back to Plasma's own
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/shells/org.kde.plasma.desktop" "$DATA/lockscreen.source"
# older backups predate the shell, so remove its two files explicitly
rm -f "$HOME/.config/autostart/neon-glass-shell.desktop"
[[ -L $HOME/.config/quickshell/neon-glass ]] && rm -f "$HOME/.config/quickshell/neon-glass"
tar -xzf "$backup" -C "$HOME"

# remove what install.sh created where nothing existed before
absent="${backup%.tar.gz}.absent"
if [[ -f $absent ]]; then
  while IFS= read -r f; do
    [[ -n $f && $f != *..* && $f != /* ]] || continue
    rm -rf -- "${HOME:?}/$f"
  done < "$absent"
fi

# the backed-up .bashrc has no fastfetch hook; this also covers a .bashrc edited since
sed -i '/# >>> neon-glass >>>/,/# <<< neon-glass <<</d' "$HOME/.bashrc" 2>/dev/null || true

# re-apply what the restored files describe
scheme=$(kreadconfig6 --file kdeglobals --group General --key ColorScheme 2>/dev/null || true)
[[ -n $scheme ]] && plasma-apply-colorscheme "$scheme" >/dev/null 2>&1 || true
qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
systemctl --user restart plasma-plasmashell.service 2>/dev/null || { kquitapp6 plasmashell 2>/dev/null; (plasmashell >/dev/null 2>&1 &) ; }

echo "Restored. Fonts stay installed in ~/.local/share/fonts/neon-glass (delete that folder to remove them)."
